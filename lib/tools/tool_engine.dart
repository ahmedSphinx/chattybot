/// The [ToolEngine] is a convenience facade that holds the complete Phase 3A
/// tool runtime as a single composable unit.
///
/// It bundles:
///   - [ToolRegistry]         — tool definitions and handlers
///   - [PermissionGrantStore] — session permission grants
///   - [ToolConfirmationService] — user confirmation integration
///   - [ToolExecutionPolicy]  — pre-flight check orchestrator
///   - [ToolExecutor]         — full execution pipeline
///   - [ToolCallAssembler]    — streaming call assembler (per-response)
///
/// Usage in Phase 3B:
/// ```dart
/// final engine = ToolEngine.create();
/// engine.registry.register(myEntry, handler: myHandler);
/// engine.grants.grant(ToolPermission.network);
///
/// // In the stream loop:
/// engine.assembler.addDelta(delta);
/// // When stream ends:
/// final results = engine.assembler.completeAll();
/// for (final item in results) {
///   if (item is ToolCall) {
///     final result = await engine.executor.execute(item);
///     // append result to conversation
///   }
/// }
/// ```
///
/// Phase 3A: this object exists as an integration seam on [ChatProvider].
/// Normal chat is unaffected — [ChatProvider.toolEngine] returns null.
library;

import 'tool_confirmation.dart';
import 'tool_execution_policy.dart';
import 'tool_executor.dart';
import 'tool_call_assembler.dart';
import 'tool_permission.dart';
import 'tool_registry.dart';
import 'implementations/calculator_tool.dart';
import 'implementations/web_search_tool.dart';
import 'implementations/url_fetch_tool.dart';
import 'implementations/brave_search_backend.dart';

/// A composable bundle of all Tool Engine Phase 3A/3B components.
class ToolEngine {
  final ToolRegistry registry;
  final PermissionGrantStore grants;
  final ToolConfirmationService confirmationService;
  final ToolExecutionPolicy policy;
  final ToolExecutor executor;
  final ToolExecutionConfig config;

  /// Maximum number of tool-execution rounds per conversation turn.
  /// Prevents infinite loops. Default: 5.
  final int maxToolRounds;

  /// A per-response assembler.
  ///
  /// Create a new one at the start of each model response that may contain
  /// tool calls. Reusing across responses leads to stale call state.
  ToolCallAssembler get assembler => ToolCallAssembler();

  ToolEngine._({
    required this.registry,
    required this.grants,
    required this.confirmationService,
    required this.policy,
    required this.executor,
    required this.config,
    this.maxToolRounds = 5,
  });

  /// Creates a [ToolEngine] with the given configuration.
  ///
  /// Wires all components together. Override [confirmationService] to
  /// integrate with the application UI.
  factory ToolEngine.create({
    ToolExecutionConfig? config,
    ToolConfirmationService? confirmationService,
    int maxToolRounds = 5,
  }) {
    final cfg = config ?? const ToolExecutionConfig();
    final registry = ToolRegistry();
    final grants = PermissionGrantStore();
    final confirmation =
        confirmationService ?? const AlwaysDenyConfirmationService();
    final policy = ToolExecutionPolicy(
      registry: registry,
      grants: grants,
      confirmationService: confirmation,
      config: cfg,
    );
    final executor = ToolExecutor(
      registry: registry,
      policy: policy,
      config: cfg,
    );
    return ToolEngine._(
      registry: registry,
      grants: grants,
      confirmationService: confirmation,
      policy: policy,
      executor: executor,
      config: cfg,
      maxToolRounds: maxToolRounds,
    );
  }

  // ── Built-in tool registration ────────────────────────────────────────────

  /// Registers the three built-in tools: calculator, web_search, url_fetch.
  ///
  /// [searchBackend] — production backend to use for web_search.
  ///   If null, [NotConfiguredSearchBackend] is used, which returns a clear
  ///   error to the model when search is attempted without a configured key.
  ///   Pass a [BraveSearchBackend] (or any [SearchBackend]) to enable live search.
  ///
  /// [fetchConfig] — defaults to [UrlFetchConfig()] when null.
  ///
  /// Security note on network grants:
  ///   This method grants [ToolPermission.network] so that web_search and
  ///   url_fetch can execute. The grant is scoped to this engine instance
  ///   (in-memory, session-lifetime). It does NOT grant destructive or
  ///   local-data permissions. Tools that require user confirmation are
  ///   still subject to the [confirmationService].
  void registerBuiltInTools({
    SearchBackend? searchBackend,
    UrlFetchConfig? fetchConfig,
  }) {
    final effectiveBackend =
        searchBackend ?? const NotConfiguredSearchBackend();
    final searchService = WebSearchService(backend: effectiveBackend);
    final fetchService = UrlFetchService(config: fetchConfig);

    registry.register(calculatorEntry, handler: calculatorHandler);
    registry.register(webSearchEntry, handler: webSearchHandler(searchService));
    registry.register(urlFetchEntry, handler: urlFetchHandler(fetchService));

    // Grant network permission so web_search and url_fetch can execute.
    // readOnly is always granted; only network is added here.
    grants.grant(ToolPermission.network);
  }
}
