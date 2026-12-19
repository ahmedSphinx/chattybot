import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import '../../errors.dart';
import '../../models/model_info.dart';
import '../../models/usage_info.dart';
import '../../tools/tool_call_assembler.dart';
import '../ai_provider.dart';

/// Anthropic Messages API adapter.
///
/// Phase 3B adds:
///   - Tool definition serialisation (Anthropic format: `tools` top-level array)
///   - Tool-call streaming: `content_block_start` (tool_use type) +
///     `content_block_delta` (input_json_delta type) events
///   - Tool-result message encoding
class AnthropicAdapter extends AIProvider {
  static const _baseUrl = 'https://api.anthropic.com';
  static const _apiVersion = '2023-06-01';

  late final Dio _dio;

  AnthropicAdapter() {
    _dio = Dio(
      BaseOptions(
        baseUrl: _baseUrl,
        connectTimeout: const Duration(seconds: 30),
        receiveTimeout: const Duration(seconds: 120),
        sendTimeout: const Duration(seconds: 30),
        headers: {
          'Content-Type': 'application/json',
          'anthropic-version': _apiVersion,
        },
      ),
    );
  }

  @override
  String get providerId => 'anthropic';

  @override
  Set<String> get providerCapabilities => {
    ProviderCapability.text,
    ProviderCapability.streaming,
    ProviderCapability.vision,
    ProviderCapability.tools,
  };

  // ── Static model catalog ──────────────────────────────────────────────────

  static final List<ModelInfo> _knownModels = [
    ModelInfo(
      providerId: 'anthropic',
      modelId: 'claude-opus-4-5',
      displayName: 'Claude Opus 4.5',
      contextWindow: 200000,
      inputPricePer1M: 15.0,
      outputPricePer1M: 75.0,
      capabilities: const ModelCapabilities(vision: true, tools: true),
      discoverySource: ModelDiscoverySource.static_,
    ),
    ModelInfo(
      providerId: 'anthropic',
      modelId: 'claude-sonnet-4-5',
      displayName: 'Claude Sonnet 4.5',
      contextWindow: 200000,
      inputPricePer1M: 3.0,
      outputPricePer1M: 15.0,
      capabilities: const ModelCapabilities(vision: true, tools: true),
      discoverySource: ModelDiscoverySource.static_,
    ),
    ModelInfo(
      providerId: 'anthropic',
      modelId: 'claude-3-5-sonnet-20241022',
      displayName: 'Claude 3.5 Sonnet',
      contextWindow: 200000,
      inputPricePer1M: 3.0,
      outputPricePer1M: 15.0,
      capabilities: const ModelCapabilities(vision: true, tools: true),
      discoverySource: ModelDiscoverySource.static_,
    ),
    ModelInfo(
      providerId: 'anthropic',
      modelId: 'claude-3-5-haiku-20241022',
      displayName: 'Claude 3.5 Haiku',
      contextWindow: 200000,
      inputPricePer1M: 0.8,
      outputPricePer1M: 4.0,
      capabilities: const ModelCapabilities(vision: true, tools: true),
      discoverySource: ModelDiscoverySource.static_,
    ),
    ModelInfo(
      providerId: 'anthropic',
      modelId: 'claude-3-opus-20240229',
      displayName: 'Claude 3 Opus',
      contextWindow: 200000,
      inputPricePer1M: 15.0,
      outputPricePer1M: 75.0,
      capabilities: const ModelCapabilities(vision: true, tools: true),
      discoverySource: ModelDiscoverySource.static_,
    ),
    ModelInfo(
      providerId: 'anthropic',
      modelId: 'claude-3-haiku-20240307',
      displayName: 'Claude 3 Haiku',
      contextWindow: 200000,
      inputPricePer1M: 0.25,
      outputPricePer1M: 1.25,
      capabilities: const ModelCapabilities(vision: true, tools: true),
      discoverySource: ModelDiscoverySource.static_,
    ),
  ];

  @override
  Future<List<ModelInfo>> fetchModels(String credentialSecret) async =>
      _knownModels
          .map((m) => m.copyWith(lastDiscoveredAt: DateTime.now()))
          .toList();

  // ── Streaming chat ────────────────────────────────────────────────────────

  @override
  Stream<ChatStreamChunk> streamChat(
    ChatRequest request,
    String credentialSecret, {
    void Function()? onCancel,
  }) async* {
    final body = _buildBody(request, stream: true);
    final hasTools = request.tools.isNotEmpty;

    try {
      final response = await _dio.post<ResponseBody>(
        '/v1/messages',
        data: body,
        options: Options(
          responseType: ResponseType.stream,
          headers: {'x-api-key': credentialSecret},
        ),
      );

      final lineBuffer = StringBuffer();
      bool receivedDone = false;
      UsageInfo? finalUsage;

      // Track the current tool_use block being assembled.
      // Anthropic streams tool calls block-by-block, not mixed with text.
      String? currentToolCallId;
      String? currentToolName;
      int currentToolIndex = 0;

      await for (final chunk in response.data!.stream) {
        lineBuffer.write(utf8.decode(chunk, allowMalformed: true));
        final raw = lineBuffer.toString();
        lineBuffer.clear();

        final lines = raw.split('\n');

        for (var i = 0; i < lines.length - 1; i++) {
          final line = lines[i].trim();
          if (line.startsWith('event: ')) continue;
          if (!line.startsWith('data: ')) continue;

          final data = line.substring(6).trim();
          if (data.isEmpty) continue;

          try {
            final json = jsonDecode(data) as Map<String, dynamic>;
            final type = json['type'] as String?;

            switch (type) {
              case 'content_block_start':
                // A new content block is starting.
                final block = json['content_block'] as Map<String, dynamic>?;
                final blockType = block?['type'] as String?;
                final blockIndex = json['index'] as int? ?? 0;

                if (blockType == 'tool_use' && hasTools) {
                  currentToolCallId = block?['id'] as String?;
                  currentToolName = block?['name'] as String?;
                  currentToolIndex = blockIndex;
                  // Emit the first fragment carrying tool name + id
                  if (currentToolCallId != null) {
                    yield ChatStreamChunk.toolDelta(
                      ToolCallDelta(
                        callId: currentToolCallId,
                        toolName: currentToolName,
                        argumentFragment: '',
                        index: currentToolIndex,
                      ),
                    );
                  }
                }

              case 'content_block_delta':
                final delta = json['delta'] as Map<String, dynamic>?;
                final deltaType = delta?['type'] as String?;

                if (deltaType == 'text_delta') {
                  final text = delta?['text'] as String?;
                  if (text != null && text.isNotEmpty) {
                    yield ChatStreamChunk(delta: text);
                  }
                } else if (deltaType == 'input_json_delta' &&
                    hasTools &&
                    currentToolCallId != null) {
                  final fragment = delta?['partial_json'] as String? ?? '';
                  yield ChatStreamChunk.toolDelta(
                    ToolCallDelta(
                      callId: currentToolCallId,
                      argumentFragment: fragment,
                      index: currentToolIndex,
                    ),
                  );
                }

              case 'content_block_stop':
                // Clear current tool block tracking.
                currentToolCallId = null;
                currentToolName = null;

              case 'message_delta':
                final usage = json['usage'] as Map<String, dynamic>?;
                if (usage != null) {
                  final input = usage['input_tokens'] as int? ?? 0;
                  final output = usage['output_tokens'] as int? ?? 0;
                  finalUsage = UsageInfo(
                    inputTokens: input,
                    outputTokens: output,
                    totalTokens: input + output,
                  );
                }

              case 'message_stop':
                receivedDone = true;
                yield ChatStreamChunk(
                  delta: '',
                  isDone: true,
                  finalUsage: finalUsage,
                );
                return;

              case 'error':
                final err = json['error'] as Map<String, dynamic>?;
                final msg = err?['message'] as String? ?? 'Unknown error';
                throw ProviderUnavailableError('Anthropic: $msg');
            }
          } catch (e) {
            if (e is AppError) rethrow;
          }
        }

        if (lines.last.isNotEmpty) lineBuffer.write(lines.last);
      }

      if (!receivedDone) {
        throw NetworkError(
          'Anthropic: stream ended without a completion signal.',
        );
      }
    } on DioException catch (e) {
      if (e.type == DioExceptionType.cancel) {
        yield ChatStreamChunk(delta: '', isDone: true);
        return;
      }
      throw _mapError(e);
    } catch (e) {
      if (e is AppError) rethrow;
      throw ParseError('Anthropic: $e');
    }
  }

  // ── Credential validation ─────────────────────────────────────────────────

  @override
  Future<ProviderHealthResult> validateCredential(
    String credentialSecret,
  ) async {
    try {
      await _dio.post<void>(
        '/v1/messages',
        data: {
          'model': 'claude-3-haiku-20240307',
          'max_tokens': 1,
          'messages': [
            {'role': 'user', 'content': 'Hi'},
          ],
        },
        options: Options(headers: {'x-api-key': credentialSecret}),
      );
      return ProviderHealthResult.ok('Anthropic: connection successful.');
    } on DioException catch (e) {
      final err = _mapError(e);
      return ProviderHealthResult.fail(err.userMessage, err);
    } catch (e) {
      return ProviderHealthResult.fail('Anthropic: $e');
    }
  }

  @override
  AppError normalizeError(Object error, StackTrace stackTrace) {
    if (error is AppError) return error;
    if (error is DioException) return _mapError(error);
    return ParseError('Anthropic: $error');
  }

  // ── Request body ──────────────────────────────────────────────────────────

  Map<String, dynamic> _buildBody(ChatRequest request, {required bool stream}) {
    String? system;
    final chatMessages = <Map<String, dynamic>>[];

    for (final m in request.messages) {
      if (m.role == 'system') {
        system = m.content;
      } else {
        chatMessages.add(_encodeAnthropicMessage(m));
      }
    }

    final maxTokens = (request.params['max_tokens'] as int?) ?? 8096;
    final temperature = request.params['temperature'] as double?;

    final body = <String, dynamic>{
      'model': request.modelId,
      'messages': chatMessages,
      'system': ?system,
      'max_tokens': maxTokens,
      'temperature': ?temperature,
      'stream': stream,
    };

    // Anthropic tool format: top-level `tools` array.
    // Each tool: {"name": ..., "description": ..., "input_schema": {...}}
    if (request.tools.isNotEmpty) {
      body['tools'] = request.tools
          .map(
            (t) => {
              'name': t.name,
              'description': t.description,
              'input_schema': t.parameters,
            },
          )
          .toList();
      // tool_choice: {"type": "auto"} | {"type": "any"} | {"type": "tool", "name": ...}
      body['tool_choice'] = _encodeToolChoice(request.toolChoice);
    }

    return body;
  }

  Map<String, dynamic> _encodeToolChoice(ToolChoice choice) => switch (choice) {
    ToolChoice.auto => {'type': 'auto'},
    ToolChoice.none => {'type': 'none'},
    ToolChoice.required => {'type': 'any'},
  };

  /// Encodes a [ChatMessage] to the Anthropic Messages API format.
  ///
  /// Handles: text-only, images, tool_calls (assistant), tool results.
  Map<String, dynamic> _encodeAnthropicMessage(ChatMessage m) {
    // ── Tool result message ─────────────────────────────────────────────────
    // Anthropic uses role='user' with content blocks for tool results.
    if (m.role == 'tool') {
      final resultPart = m.parts.whereType<ToolResultPart>().firstOrNull;
      if (resultPart != null) {
        return {
          'role': 'user',
          'content': [
            {
              'type': 'tool_result',
              'tool_use_id': resultPart.callId,
              'content': resultPart.output,
              if (!resultPart.isSuccess) 'is_error': true,
            },
          ],
        };
      }
      return {'role': 'user', 'content': m.content};
    }

    // ── Assistant message with tool calls ───────────────────────────────────
    final toolCallParts = m.parts.whereType<ToolCallPart>().toList();
    if (toolCallParts.isNotEmpty) {
      final content = <Map<String, dynamic>>[];
      if (m.content.isNotEmpty) {
        content.add({'type': 'text', 'text': m.content});
      }
      for (final tc in toolCallParts) {
        Map<String, dynamic> inputMap = {};
        try {
          inputMap = jsonDecode(tc.argumentsJson) as Map<String, dynamic>;
        } catch (_) {}
        content.add({
          'type': 'tool_use',
          'id': tc.callId,
          'name': tc.toolName,
          'input': inputMap,
        });
      }
      return {'role': 'assistant', 'content': content};
    }

    // ── Image message ───────────────────────────────────────────────────────
    final imageParts = m.parts.whereType<ImagePart>().toList();
    if (imageParts.isNotEmpty) {
      final content = <Map<String, dynamic>>[];
      final text = m.parts.whereType<TextPart>().map((p) => p.text).join('\n');
      if (text.isNotEmpty) {
        content.add({'type': 'text', 'text': text});
      } else if (m.content.isNotEmpty) {
        content.add({'type': 'text', 'text': m.content});
      }
      for (final img in imageParts) {
        content.add({
          'type': 'image',
          'source': {
            'type': 'base64',
            'media_type': img.mimeType,
            'data': img.base64Data,
          },
        });
      }
      return {'role': m.role, 'content': content};
    }

    // ── Plain text ──────────────────────────────────────────────────────────
    return {'role': m.role, 'content': m.content};
  }

  // ── Error mapping ─────────────────────────────────────────────────────────

  AppError _mapError(DioException e) {
    debugPrint('Anthropic error: ${e.type} status=${e.response?.statusCode}');
    if (e.type == DioExceptionType.cancel) return const CancelledError();
    if (e.type == DioExceptionType.badResponse) {
      final status = e.response?.statusCode;
      if (status == 401 || status == 403) {
        return const AuthError('Anthropic: invalid API key.');
      }
      if (status == 429) return const RateLimitError();
      if (status == 400) return const InvalidRequestError();
      if (status == 529) {
        return const ProviderUnavailableError('Anthropic: overloaded.');
      }
      if (status != null && status >= 500) {
        return ProviderUnavailableError('Anthropic: server error ($status).');
      }
    }
    if (e.type == DioExceptionType.connectionError ||
        e.type == DioExceptionType.connectionTimeout ||
        e.type == DioExceptionType.receiveTimeout) {
      return const NetworkError('Anthropic: connection error.');
    }
    return const NetworkError('Anthropic: unexpected error.');
  }
}
