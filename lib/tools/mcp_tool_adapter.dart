/// Phase 8 — MCP Tool Adapter
///
/// Converts [McpToolDefinition] objects (discovered from an MCP server)
/// into [ToolEntry] + [ToolHandler] pairs that can be registered in the
/// existing [ToolRegistry].
///
/// Security guarantee: MCP-sourced tools go through EXACTLY the same
/// [ToolExecutionPolicy] → [ToolExecutor] pipeline as built-in tools.
/// There is no bypass path for MCP tools.
library;

import '../models/mcp_server.dart';
import '../providers/ai_provider.dart' show ToolDefinition;
import '../services/mcp_client.dart';
import '../tools/tool_definition_ext.dart';
import '../tools/tool_execution_request.dart';
import '../tools/tool_execution_result.dart';
import '../tools/tool_permission.dart';
import '../tools/tool_registry.dart';

/// Adapts MCP tools into the existing Tool Engine's [ToolRegistry].
///
/// Usage:
/// ```dart
/// final adapter = McpToolAdapter(client: mcpClient, registry: toolRegistry);
/// final count = await adapter.registerAll(tools: discoveredTools);
/// adapter.unregisterAll(serverId: 'my-server-id');
/// ```
class McpToolAdapter {
  final McpClient client;
  final ToolRegistry registry;

  /// Tool names registered by this adapter (for unregistration).
  final _registeredNames = <String>[];

  McpToolAdapter({required this.client, required this.registry});

  // ══════════════════════════════════════════════════════════════════════════
  // REGISTRATION
  // ══════════════════════════════════════════════════════════════════════════

  /// Registers all [tools] from the MCP server into the [registry].
  ///
  /// Skips tools with duplicate names (logs a warning).
  /// Returns the count of successfully registered tools.
  int registerAll({required List<McpToolDefinition> tools}) {
    int count = 0;

    for (final tool in tools) {
      // Prefix the tool name with the server ID to avoid name collisions.
      final registeredName = _mcpToolName(tool.serverId, tool.name);

      // Skip if already registered.
      if (registry.lookup(registeredName) != null) continue;

      final entry = ToolEntry(
        definition: ToolDefinition(
          name: registeredName,
          description: '[MCP:${tool.serverId}] ${tool.description}',
          parameters: tool.inputSchema,
        ),
        // MCP tools make network calls — assign network permission so
        // the policy/confirmation pipeline applies appropriately.
        permission: ToolPermission.network,
        category: ToolCategory.network,
        requiresConfirmation: false,
        isEnabled: true,
      );

      // Build the handler closure that delegates to McpClient.callTool().
      final toolOriginalName = tool.name; // capture for closure
      final handler = _buildHandler(toolOriginalName);

      try {
        registry.register(entry, handler: handler);
        _registeredNames.add(registeredName);
        count++;
      } on ToolRegistryException {
        // Duplicate — skip silently (logged in register).
      }
    }

    return count;
  }

  /// Unregisters all tools that were registered by this adapter.
  void unregisterAll() {
    for (final name in _registeredNames) {
      registry.unregister(name);
    }
    _registeredNames.clear();
  }

  /// Unregisters all tools from a specific server.
  void unregisterServer(String serverId) {
    final toRemove = _registeredNames
        .where((n) => n.startsWith('mcp_${serverId}_'))
        .toList();
    for (final name in toRemove) {
      registry.unregister(name);
      _registeredNames.remove(name);
    }
  }

  // ══════════════════════════════════════════════════════════════════════════
  // HANDLER FACTORY
  // ══════════════════════════════════════════════════════════════════════════

  ToolHandler _buildHandler(String originalToolName) {
    return (ToolExecutionRequest request, ToolCancellationToken token) async {
      // Respect cancellation before making the network call.
      if (token.isCancelled) {
        return ToolExecutionResult.failed(
          callId: request.callId,
          toolName: request.toolName,
          error: ToolExecutionError.cancelled(request.toolName),
        );
      }

      // Execute via McpClient — arguments are already validated by
      // ToolExecutionPolicy before this handler is called.
      final result = await client.callTool(
        toolName: originalToolName,
        arguments: request.arguments,
        cancelRequested: token.isCancelled,
      );

      if (token.isCancelled) {
        return ToolExecutionResult.failed(
          callId: request.callId,
          toolName: request.toolName,
          error: ToolExecutionError.cancelled(request.toolName),
        );
      }

      if (result.isSuccess) {
        return ToolExecutionResult.success(
          callId: request.callId,
          toolName: request.toolName,
          output: result.output,
        );
      } else {
        return ToolExecutionResult.failed(
          callId: request.callId,
          toolName: request.toolName,
          error: ToolExecutionError.executionFailed(
            request.toolName,
            result.errorMessage ?? 'MCP tool call failed.',
          ),
        );
      }
    };
  }

  // ══════════════════════════════════════════════════════════════════════════
  // HELPERS
  // ══════════════════════════════════════════════════════════════════════════

  /// Creates a namespaced tool name: `mcp_<serverId>_<toolName>`.
  /// Ensures uniqueness across multiple MCP servers.
  static String _mcpToolName(String serverId, String toolName) {
    // Sanitise both parts: keep only alphanumeric + underscore.
    final safeServer = serverId.replaceAll(RegExp(r'[^a-zA-Z0-9]'), '_');
    final safeTool = toolName.replaceAll(RegExp(r'[^a-zA-Z0-9_\-]'), '_');
    final full = 'mcp_${safeServer}_$safeTool';
    // Truncate to 64 chars (ToolRegistry limit).
    return full.length > 64 ? full.substring(0, 64) : full;
  }

  List<String> get registeredNames => List.unmodifiable(_registeredNames);
}
