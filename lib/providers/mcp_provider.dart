import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';

import '../models/mcp_server.dart';
import '../services/database_service.dart';
import '../services/mcp_client.dart';
import '../tools/mcp_tool_adapter.dart';
import '../tools/tool_engine.dart';
import '../tools/tool_registry.dart';

/// State and lifecycle management for MCP server connections.
///
/// Responsibilities:
///   - Persist server definitions to DB
///   - Connect / disconnect servers
///   - Run tool discovery and register tools via [McpToolAdapter]
///   - Unregister tools when a server disconnects
///   - Surface connection status and discovered tool counts to UI
///
/// The [ToolEngine] / [ToolRegistry] passed in is the SAME instance used
/// by [ChatProvider] and [AgentProvider] — no parallel systems.
class McpProvider extends ChangeNotifier {
  final _uuid = const Uuid();
  final _db = DatabaseService.instance;

  List<McpServerDefinition> _servers = [];
  final Map<String, McpConnectionState> _connectionStates = {};
  final Map<String, McpClient> _clients = {};
  final Map<String, McpToolAdapter> _adapters = {};

  // Per-server last error detail (why the last connect failed).
  final Map<String, String> _serverErrors = {};

  bool _isLoading = false;
  String? _errorMessage;

  /// The shared [ToolRegistry] that MCP tools are registered into.
  ToolRegistry? _registry;

  // ── Getters ───────────────────────────────────────────────────────────────

  List<McpServerDefinition> get servers => List.unmodifiable(_servers);
  bool get isLoading => _isLoading;
  String? get errorMessage => _errorMessage;

  /// Last connect error for [serverId], if any (tap-to-expand detail).
  String? errorFor(String serverId) => _serverErrors[serverId];

  McpConnectionState stateFor(String serverId) =>
      _connectionStates[serverId] ?? McpConnectionState.disconnected;

  int discoveredToolCount(String serverId) =>
      _adapters[serverId]?.registeredNames.length ?? 0;

  int get totalRegisteredTools =>
      _adapters.values.fold(0, (s, a) => s + a.registeredNames.length);

  // ══════════════════════════════════════════════════════════════════════════
  // INIT
  // ══════════════════════════════════════════════════════════════════════════

  /// Loads persisted server definitions and sets the shared [ToolRegistry].
  ///
  /// Call once from [main.dart] after the [ToolEngine] is initialised.
  Future<void> init(ToolRegistry registry) async {
    _registry = registry;
    await reload();
  }

  /// Reloads server definitions from the DB without touching the registry.
  ///
  /// Used by the MCP screen on open / pull-to-refresh — the registry and any
  /// live connections are left untouched.
  Future<void> reload() async {
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    try {
      final rows = await _db.getAllMcpServers();
      _servers = rows.map(McpServerDefinition.fromDb).toList();
    } catch (e) {
      _errorMessage = 'Failed to load MCP servers: $e';
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  // ══════════════════════════════════════════════════════════════════════════
  // SERVER MANAGEMENT
  // ══════════════════════════════════════════════════════════════════════════

  /// Adds a new MCP server definition and persists it.
  Future<McpServerDefinition?> addServer({
    required String name,
    required String baseUrl,
  }) async {
    final trimmedName = name.trim();
    final trimmedUrl = baseUrl.trim();

    if (trimmedName.isEmpty) {
      _errorMessage = 'Server name cannot be empty.';
      notifyListeners();
      return null;
    }
    if (trimmedUrl.isEmpty) {
      _errorMessage = 'Server URL cannot be empty.';
      notifyListeners();
      return null;
    }

    final now = DateTime.now().toUtc();
    final server = McpServerDefinition(
      id: _uuid.v4(),
      name: trimmedName,
      baseUrl: trimmedUrl,
      createdAt: now,
      updatedAt: now,
    );

    try {
      await _db.upsertMcpServer(server.toDb());
      _servers = [server, ..._servers];
      notifyListeners();
      return server;
    } catch (e) {
      _errorMessage = 'Failed to add server: $e';
      notifyListeners();
      return null;
    }
  }

  /// Removes a server and unregisters all its tools.
  Future<void> removeServer(String serverId) async {
    await _disconnectInternal(serverId);
    await _db.deleteMcpServer(serverId);
    _servers = _servers.where((s) => s.id != serverId).toList();
    _serverErrors.remove(serverId);
    notifyListeners();
  }

  /// Updates the enabled state of a server.
  Future<void> setEnabled(String serverId, {required bool enabled}) async {
    final idx = _servers.indexWhere((s) => s.id == serverId);
    if (idx == -1) return;

    final updated = _servers[idx].copyWith(
      isEnabled: enabled,
      updatedAt: DateTime.now().toUtc(),
    );
    await _db.upsertMcpServer(updated.toDb());
    _servers = List.of(_servers)..[idx] = updated;

    if (!enabled) await _disconnectInternal(serverId);
    notifyListeners();
  }

  // ══════════════════════════════════════════════════════════════════════════
  // CONNECT / DISCONNECT
  // ══════════════════════════════════════════════════════════════════════════

  /// Connects to [serverId], discovers tools, and registers them.
  Future<void> connect(String serverId) async {
    if (_registry == null) return;

    final server = _servers.where((s) => s.id == serverId).firstOrNull;
    if (server == null || !server.isEnabled) return;

    _setConnectionState(serverId, McpConnectionState.connecting);

    try {
      final client = McpClient(server);
      await client.initialize();
      _clients[serverId] = client;

      final tools = await client.discoverTools();
      final adapter = McpToolAdapter(client: client, registry: _registry!);
      final count = adapter.registerAll(tools: tools);
      _adapters[serverId] = adapter;

      debugPrint(
        'McpProvider: connected to "${server.name}", registered $count tools',
      );
      _serverErrors.remove(serverId);
      _setConnectionState(serverId, McpConnectionState.connected);
    } on McpException catch (e) {
      debugPrint('McpProvider: connect failed for $serverId: $e');
      _serverErrors[serverId] = e.message;
      _setConnectionState(serverId, McpConnectionState.error);
    } catch (e) {
      _serverErrors[serverId] = 'Connection failed: $e';
      _setConnectionState(serverId, McpConnectionState.error);
    }
  }

  /// Disconnects from [serverId] and unregisters its tools.
  Future<void> disconnect(String serverId) async {
    await _disconnectInternal(serverId);
    notifyListeners();
  }

  Future<void> _disconnectInternal(String serverId) async {
    _adapters[serverId]?.unregisterAll();
    _adapters.remove(serverId);
    _clients.remove(serverId);
    _connectionStates.remove(serverId);
    _serverErrors.remove(serverId);
  }

  void _setConnectionState(String serverId, McpConnectionState state) {
    _connectionStates[serverId] = state;
    notifyListeners();
  }

  void clearError() {
    _errorMessage = null;
    notifyListeners();
  }
}

/// Connection lifecycle states for an MCP server.
enum McpConnectionState {
  disconnected,
  connecting,
  connected,
  error,
}
