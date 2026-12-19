/// Phase 3A/3B/3C Tool Engine — public surface.
library;

export 'tool_permission.dart';
export 'tool_definition_ext.dart';
export 'tool_call.dart';
export 'tool_call_assembler.dart';
export 'tool_execution_status.dart';
export 'tool_execution_result.dart';
export 'tool_execution_request.dart';
export 'tool_registry.dart';
export 'tool_argument_validator.dart';
export 'tool_confirmation.dart';
export 'tool_execution_policy.dart';
export 'tool_executor.dart';
export 'tool_engine.dart';
export 'implementations/web_search_tool.dart'
    show SearchBackend, SearchResult, WebSearchService, StubSearchBackend;
export 'implementations/brave_search_backend.dart'
    show
        BraveSearchBackend,
        BraveSearchConfig,
        NotConfiguredSearchBackend,
        SearchNotConfiguredException,
        SearchRateLimitException,
        SearchServerException;
export 'implementations/grounded_web_search.dart'
    show GroundedWebSearchBackend, GroundedSearchConfig;
export 'implementations/url_fetch_tool.dart'
    show SsrfGuard, UrlFetchService, UrlFetchConfig;
