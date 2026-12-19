import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import '../models/mcp_server.dart';

/// MCP (Model Context Protocol) client — HTTP/SSE transport.
///
/// Implements the MCP specification subset required for:
///   1. Server initialization (capabilities negotiation)
///   2. Tool discovery (`tools/list`)
///   3. Tool invocation (`tools/call`)
///
/// Transport: HTTP POST for all JSON-RPC messages.
/// SSE streaming is reserved for future streaming tool results.
///
/// Security:
///   - Only contacts the URL configured in [McpServerDefinition.baseUrl].
///   - Treats all tool inputs and outputs as untrusted data.
///   - Validates tool names before sending.
///   - Enforces [callTimeout] on every invocation.
///   - Never logs argument values (only tool names and server IDs).
class McpClient {
  /// Maximum time to wait for a tool call response.
  static const Duration callTimeout = Duration(seconds: 30);

  /// Maximum time to wait for server initialization.
  static const Duration initTimeout = Duration(seconds: 15);

  /// Maximum output size accepted from a tool call response (100 KB).
  static const int maxOutputBytes = 100 * 1024;

  final McpServerDefinition server;
  final Dio _dio;

  // MCP protocol version negotiated during initialization.
  String? _negotiatedVersion;

  // Whether the server has been successfully initialized this session.
  bool _initialized = false;

  int _requestId = 1;

  McpClient(this.server) : _dio = Dio() {
    _dio.options.baseUrl = server.baseUrl;
    _dio.options.headers['Content-Type'] = 'application/json';
    _dio.options.headers['Accept'] = 'application/json';
  }

  // ══════════════════════════════════════════════════════════════════════════
  // INITIALIZATION
  // ══════════════════════════════════════════════════════════════════════════

  /// Performs the MCP initialization handshake.
  ///
  /// Must be called before [discoverTools] or [callTool].
  /// Throws [McpException] if the server is unreachable or returns an error.
  Future<void> initialize() async {
    final result = await _sendRequest(
      method: 'initialize',
      params: {
        'protocolVersion': '2024-11-05',
        'capabilities': {
          'tools': {'listChanged': false},
        },
        'clientInfo': {'name': 'ChattyBot', 'version': '2.0.0'},
      },
      timeout: initTimeout,
    );

    _negotiatedVersion =
        result['protocolVersion'] as String? ?? '2024-11-05';

    // Send initialized notification (no response expected).
    try {
      await _dio.post<void>(
        '/mcp',
        data: jsonEncode({
          'jsonrpc': '2.0',
          'method': 'notifications/initialized',
        }),
        options: Options(sendTimeout: const Duration(seconds: 5)),
      );
    } catch (_) {
      // Notification failure is non-fatal.
    }

    _initialized = true;
    debugPrint(
      'McpClient: initialized server "${server.name}" '
      '(protocol=$_negotiatedVersion)',
    );
  }

  // ══════════════════════════════════════════════════════════════════════════
  // TOOL DISCOVERY
  // ══════════════════════════════════════════════════════════════════════════

  /// Returns all tools advertised by the MCP server.
  ///
  /// Paginates automatically using the `nextCursor` field.
  Future<List<McpToolDefinition>> discoverTools() async {
    _assertInitialized();

    final tools = <McpToolDefinition>[];
    String? cursor;

    do {
      final params = <String, dynamic>{};
      if (cursor != null) params['cursor'] = cursor;

      final result = await _sendRequest(
        method: 'tools/list',
        params: params,
        timeout: initTimeout,
      );

      final rawTools = result['tools'] as List<dynamic>? ?? [];
      for (final t in rawTools) {
        if (t is Map<String, dynamic>) {
          try {
            final tool = McpToolDefinition.fromJson(t, server.id);
            // Validate tool name — reuse the same 64-char limit as ToolRegistry.
            if (_isValidToolName(tool.name)) {
              tools.add(tool);
            } else {
              debugPrint(
                'McpClient: skipping tool with invalid name: ${tool.name}',
              );
            }
          } catch (e) {
            debugPrint('McpClient: failed to parse tool definition: $e');
          }
        }
      }

      cursor = result['nextCursor'] as String?;
    } while (cursor != null);

    debugPrint(
      'McpClient: discovered ${tools.length} tools '
      'from server "${server.name}"',
    );
    return tools;
  }

  // ══════════════════════════════════════════════════════════════════════════
  // TOOL INVOCATION
  // ══════════════════════════════════════════════════════════════════════════

  /// Invokes [toolName] on the MCP server with [arguments].
  ///
  /// Returns a [McpToolResult] — never throws.
  /// All errors are surfaced as [McpToolResult.failure].
  Future<McpToolResult> callTool({
    required String toolName,
    required Map<String, dynamic> arguments,
    bool cancelRequested = false,
  }) async {
    if (!_initialized) {
      return McpToolResult.failure('MCP server not initialized.');
    }

    if (cancelRequested) {
      return McpToolResult.failure('Cancelled before execution.');
    }

    try {
      final result = await _sendRequest(
        method: 'tools/call',
        params: {
          'name': toolName,
          'arguments': arguments,
        },
        timeout: callTimeout,
      );

      // MCP spec: result may have 'content' (list) or 'text'.
      final output = _extractOutput(result);

      // Enforce output size limit.
      if (output.length > maxOutputBytes) {
        return McpToolResult.success(
          '${output.substring(0, maxOutputBytes)}… [truncated]',
        );
      }

      return McpToolResult.success(output);
    } on McpException catch (e) {
      return McpToolResult.failure(e.message);
    } catch (e) {
      return McpToolResult.failure('MCP tool call failed: $e');
    }
  }

  // ══════════════════════════════════════════════════════════════════════════
  // PRIVATE HELPERS
  // ══════════════════════════════════════════════════════════════════════════

  Future<Map<String, dynamic>> _sendRequest({
    required String method,
    Map<String, dynamic> params = const {},
    required Duration timeout,
  }) async {
    final id = _requestId++;
    final body = {
      'jsonrpc': '2.0',
      'id': id,
      'method': method,
      'params': params,
    };

    try {
      final response = await _dio.post<Map<String, dynamic>>(
        '/mcp',
        data: jsonEncode(body),
        options: Options(
          receiveTimeout: timeout,
          sendTimeout: const Duration(seconds: 10),
        ),
      );

      final data = response.data;
      if (data == null) {
        throw McpException('Empty response from MCP server.');
      }

      // Check for JSON-RPC error.
      final error = data['error'];
      if (error != null && error is Map) {
        final msg = error['message'] as String? ?? 'Unknown MCP error';
        throw McpException('MCP error: $msg');
      }

      final result = data['result'];
      if (result == null) {
        throw McpException('No result in MCP response.');
      }

      return Map<String, dynamic>.from(result as Map);
    } on DioException catch (e) {
      if (e.type == DioExceptionType.receiveTimeout ||
          e.type == DioExceptionType.sendTimeout ||
          e.type == DioExceptionType.connectionTimeout) {
        throw McpException('MCP request timed out ($method).');
      }
      throw McpException('MCP request failed: ${e.message}');
    }
  }

  String _extractOutput(Map<String, dynamic> result) {
    // MCP spec: 'content' is a list of content blocks.
    final content = result['content'];
    if (content is List) {
      final buffer = StringBuffer();
      for (final block in content) {
        if (block is Map) {
          final type = block['type'] as String?;
          if (type == 'text') {
            buffer.writeln(block['text'] as String? ?? '');
          } else if (type == 'image') {
            buffer.writeln('[image]');
          }
        }
      }
      return buffer.toString().trim();
    }

    // Fallback: 'text' field directly.
    return result['text'] as String? ?? result.toString();
  }

  void _assertInitialized() {
    if (!_initialized) {
      throw McpException(
        'McpClient: call initialize() before using the client.',
      );
    }
  }

  static bool _isValidToolName(String name) {
    if (name.isEmpty || name.length > 64) return false;
    return RegExp(r'^[a-zA-Z0-9_\-]+$').hasMatch(name);
  }

  bool get isInitialized => _initialized;
  String? get negotiatedVersion => _negotiatedVersion;
}

/// Thrown when the MCP server returns an error or communication fails.
class McpException implements Exception {
  final String message;
  const McpException(this.message);

  @override
  String toString() => 'McpException: $message';
}
