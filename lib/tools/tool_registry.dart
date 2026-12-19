/// The single source of truth for all registered tools.
///
/// The registry:
///   - Stores [ToolEntry] objects (definition + runtime metadata).
///   - Prevents duplicate names.
///   - Validates tool names before registration.
///   - Maintains deterministic insertion-order listing.
///   - Does NOT execute tools (execution is in [ToolExecutor]).
///   - Does NOT store credentials or secrets.
///
/// Security contract:
///   - Tools must be registered explicitly by application code.
///   - A tool name from model output NEVER dynamically selects or imports
///     an arbitrary class or function. The name is only used as a key to
///     look up a previously registered, explicitly trusted [ToolEntry].
library;

import 'package:chattybot/providers/ai_provider.dart' show ToolDefinition;

import 'tool_definition_ext.dart';
import 'tool_execution_request.dart';
import 'tool_execution_result.dart';

// ═══════════════════════════════════════════════════════════════════════════
// CANCELLATION TOKEN
// ═══════════════════════════════════════════════════════════════════════════

/// A simple cancellation signal passed to every [ToolHandler].
///
/// Handlers must check [isCancelled] at natural pause points
/// (between network calls, between loop iterations, etc.).
///
/// This is intentionally simple — Phase 3A does not need CancellationToken
/// hierarchies or linked tokens. The contract is: check, don't block.
class ToolCancellationToken {
  bool _cancelled = false;

  /// Whether cancellation has been requested.
  bool get isCancelled => _cancelled;

  /// Request cancellation. Idempotent.
  void cancel() {
    _cancelled = true;
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// TOOL HANDLER TYPE
// ═══════════════════════════════════════════════════════════════════════════

/// Function signature for a tool's execution logic.
///
/// Receives a fully validated [ToolExecutionRequest] and returns a
/// [ToolExecutionResult]. Must never:
///   - Execute arbitrary code from arguments.
///   - Access credentials or secrets.
///   - Ignore the cancellation token.
///   - Run indefinitely (the [ToolExecutor] enforces a timeout).
typedef ToolHandler =
    Future<ToolExecutionResult> Function(
      ToolExecutionRequest request,
      ToolCancellationToken cancellationToken,
    );

// ═══════════════════════════════════════════════════════════════════════════
// REGISTRY EXCEPTION
// ═══════════════════════════════════════════════════════════════════════════

/// Thrown by [ToolRegistry] when a registration or lookup constraint fails.
class ToolRegistryException implements Exception {
  final String message;
  const ToolRegistryException(this.message);

  @override
  String toString() => 'ToolRegistryException: $message';
}

// ═══════════════════════════════════════════════════════════════════════════
// REGISTRY
// ═══════════════════════════════════════════════════════════════════════════

/// The central registry for all tool definitions and their handlers.
///
/// Holds [ToolEntry] records (definition + permission + category + handler
/// wrapper). Execution is handled by [ToolExecutor], which reads entries
/// from this registry.
///
/// Usage:
/// ```dart
/// final registry = ToolRegistry();
/// registry.register(
///   ToolEntry(
///     definition: ToolDefinition(name: 'calculator', ...),
///     permission: ToolPermission.readOnly,
///     category: ToolCategory.computation,
///   ),
///   handler: (request, token) async => ToolExecutionResult.success(...),
/// );
/// ```
class ToolRegistry {
  // Insertion-order map: name → entry
  final Map<String, ToolEntry> _entries = {};

  // Name → handler function
  final Map<String, ToolHandler> _handlers = {};

  // ── Registration ──────────────────────────────────────────────────────────

  /// Registers a tool with its execution handler.
  ///
  /// Throws [ToolRegistryException] if:
  ///   - The name is empty or contains invalid characters.
  ///   - A tool with the same name is already registered.
  void register(ToolEntry entry, {required ToolHandler handler}) {
    _validateName(entry.name);
    if (_entries.containsKey(entry.name)) {
      throw ToolRegistryException(
        'Tool "${entry.name}" is already registered. '
        'Unregister it first or use a unique name.',
      );
    }
    _entries[entry.name] = entry;
    _handlers[entry.name] = handler;
  }

  /// Removes a tool from the registry.
  ///
  /// No-op if the tool is not registered.
  void unregister(String name) {
    _entries.remove(name);
    _handlers.remove(name);
  }

  // ── Lookup ────────────────────────────────────────────────────────────────

  /// Returns the [ToolEntry] for the given name, or null if not found.
  ToolEntry? lookup(String name) => _entries[name];

  /// Returns the [ToolHandler] for the given name, or null if not found.
  ToolHandler? handlerFor(String name) => _handlers[name];

  /// True when a tool with [name] is registered (enabled or disabled).
  bool contains(String name) => _entries.containsKey(name);

  // ── Listing ───────────────────────────────────────────────────────────────

  /// All registered entries in insertion order (enabled and disabled).
  List<ToolEntry> get allEntries => List.unmodifiable(_entries.values);

  /// Only enabled entries, in insertion order.
  List<ToolEntry> get enabledEntries =>
      _entries.values.where((e) => e.isEnabled).toList();

  /// The [ToolDefinition] objects for all enabled tools.
  /// This is what adapters send to providers in [ChatRequest.tools].
  List<ToolDefinition> get enabledDefinitions =>
      enabledEntries.map((e) => e.definition).toList();

  /// Number of registered tools (enabled and disabled).
  int get length => _entries.length;

  /// True when no tools are registered.
  bool get isEmpty => _entries.isEmpty;

  // ── Mutation ──────────────────────────────────────────────────────────────

  /// Enables or disables a tool by name.
  /// Does nothing if the tool is not registered.
  void setEnabled(String name, {required bool enabled}) {
    final entry = _entries[name];
    if (entry == null) return;
    _entries[name] = entry.copyWith(isEnabled: enabled);
  }

  // ── Validation ────────────────────────────────────────────────────────────

  /// Valid tool name pattern: letters, digits, underscores; starts with letter.
  /// Length: 1–64 characters.
  static final _namePattern = RegExp(r'^[a-zA-Z][a-zA-Z0-9_]{0,63}$');

  static void _validateName(String name) {
    if (name.isEmpty) {
      throw ToolRegistryException('Tool name must not be empty.');
    }
    if (!_namePattern.hasMatch(name)) {
      throw ToolRegistryException(
        'Invalid tool name "$name". '
        'Names must start with a letter and contain only letters, '
        'digits, and underscores (max 64 characters).',
      );
    }
  }
}
