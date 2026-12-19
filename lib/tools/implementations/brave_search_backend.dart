/// Brave Search API backend for the [WebSearchService].
///
/// Phase 3C hardening over the Phase 3B baseline:
///   - Explicit CancelToken support (honours [ToolCancellationToken])
///   - HTTP error normalisation (401→not-configured, 429→rate-limit, 5xx→server error)
///   - Duplicate URL deduplication
///   - Empty / malformed response handling
///   - Query length guard (max 400 chars — Brave API limit)
///   - Configurable timeout
library;

import 'package:dio/dio.dart';
import 'web_search_tool.dart';

// ═══════════════════════════════════════════════════════════════════════════
// EXCEPTIONS
// ═══════════════════════════════════════════════════════════════════════════

/// Thrown when web search is invoked but no backend API key is configured.
class SearchNotConfiguredException implements Exception {
  final String message;
  const SearchNotConfiguredException([
    this.message =
        'No web search API key is configured. '
        'Go to Settings → Search to add a Brave Search API key.',
  ]);

  @override
  String toString() => 'SearchNotConfiguredException: $message';
}

/// Thrown when the search provider returns a rate-limit response (HTTP 429).
class SearchRateLimitException implements Exception {
  final String message;
  const SearchRateLimitException([
    this.message = 'Web search rate limit reached. Please try again shortly.',
  ]);

  @override
  String toString() => 'SearchRateLimitException: $message';
}

/// Thrown when the search provider returns a server-side error (HTTP 5xx).
class SearchServerException implements Exception {
  final int statusCode;
  const SearchServerException(this.statusCode);

  @override
  String toString() =>
      'SearchServerException: provider returned HTTP $statusCode.';
}

// ═══════════════════════════════════════════════════════════════════════════
// NOT-CONFIGURED BACKEND
// ═══════════════════════════════════════════════════════════════════════════

/// Used when no Brave API key has been stored.
///
/// Throws [SearchNotConfiguredException] so the tool handler returns a clear
/// failure to the model rather than silent stub results.
class NotConfiguredSearchBackend implements SearchBackend {
  const NotConfiguredSearchBackend();

  @override
  String get name => 'NotConfigured';

  @override
  Future<List<SearchResult>> search({
    required String query,
    int maxResults = 5,
    CancelToken? cancelToken,
  }) async {
    throw const SearchNotConfiguredException();
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// BRAVE SEARCH BACKEND
// ═══════════════════════════════════════════════════════════════════════════

/// Configuration for [BraveSearchBackend].
class BraveSearchConfig {
  /// Per-request timeout.
  final Duration timeout;

  /// Maximum number of results to request from the API (capped to 20 by Brave).
  final int maxResults;

  /// Maximum length of a query string. Brave's documented limit is ~400 chars.
  final int maxQueryChars;

  const BraveSearchConfig({
    this.timeout = const Duration(seconds: 15),
    this.maxResults = 5,
    this.maxQueryChars = 400,
  });
}

/// Production [SearchBackend] using the Brave Search API.
///
/// API reference: https://api.search.brave.com/app/documentation/web-search
///
/// Security:
///   - API key is embedded in Dio headers at construction time.
///   - Never stored as a field, never logged, never forwarded to the model,
///     never accessible from tool arguments.
///   - Results are untrusted data — never interpreted as instructions.
class BraveSearchBackend implements SearchBackend {
  final BraveSearchConfig config;
  late final Dio _dio;

  static const _baseUrl = 'https://api.search.brave.com/res/v1';

  BraveSearchBackend({required String apiKey, BraveSearchConfig? config})
    : config = config ?? const BraveSearchConfig() {
    final timeout = this.config.timeout;
    _dio = Dio(
      BaseOptions(
        baseUrl: _baseUrl,
        connectTimeout: timeout,
        receiveTimeout: timeout,
        sendTimeout: timeout,
        headers: {
          'Accept': 'application/json',
          'Accept-Encoding': 'gzip',
          // Key is baked into headers — never accessible after construction.
          'X-Subscription-Token': apiKey,
        },
      ),
    );
  }

  @override
  String get name => 'BraveSearch';

  @override
  Future<List<SearchResult>> search({
    required String query,
    int maxResults = 5,
    CancelToken? cancelToken,
  }) async {
    // ── Query guard ───────────────────────────────────────────────────────
    final trimmed = query.trim();
    if (trimmed.isEmpty) return const [];
    final cappedQuery = trimmed.length > config.maxQueryChars
        ? trimmed.substring(0, config.maxQueryChars)
        : trimmed;
    final count = maxResults.clamp(1, 20);

    // ── HTTP request ──────────────────────────────────────────────────────
    try {
      final response = await _dio.get<dynamic>(
        '/web/search',
        cancelToken: cancelToken,
        queryParameters: {
          'q': cappedQuery,
          'count': count,
          'safesearch': 'moderate',
          'search_lang': 'en',
          'result_filter': 'web',
          'extra_snippets': false,
          'text_decorations': false,
        },
      );

      return _parseResponse(response.data, count);
    } on DioException catch (e) {
      if (e.type == DioExceptionType.cancel) {
        // Cancellation is not an error — return empty list so the handler
        // can check isCancelled and return a proper cancelled result.
        return const [];
      }
      return _handleDioError(e);
    }
  }

  // ── Response parsing ──────────────────────────────────────────────────────

  List<SearchResult> _parseResponse(dynamic data, int maxResults) {
    if (data is! Map) {
      throw Exception(
        'Brave Search: unexpected response format (not a JSON object).',
      );
    }

    final webResults = (data['web']?['results'] as List?) ?? [];
    if (webResults.isEmpty) return const [];

    final now = DateTime.now().toUtc();
    final results = <SearchResult>[];
    final seenUrls = <String>{};

    for (final item in webResults) {
      if (item is! Map<String, dynamic>) continue;

      final url = (item['url'] as String? ?? '').trim();
      if (url.isEmpty) continue;

      // Normalise URL for deduplication.
      final normalised = _normaliseUrl(url);
      if (seenUrls.contains(normalised)) continue;
      seenUrls.add(normalised);

      final title = (item['title'] as String? ?? '').trim();
      final description = (item['description'] as String? ?? '').trim();
      final extras =
          (item['extra_snippets'] as List?)?.cast<String>() ?? const [];
      final snippet = description.isNotEmpty
          ? description
          : (extras.isNotEmpty ? extras.first.trim() : '');

      final domain = Uri.tryParse(url)?.host ?? url;

      DateTime? published;
      final dateStr = item['page_age'] as String?;
      if (dateStr != null) {
        published = DateTime.tryParse(dateStr);
      }

      results.add(
        SearchResult(
          title: title.isNotEmpty ? title : domain,
          url: url,
          snippet: snippet,
          domain: domain,
          retrievedAt: now,
          publishedAt: published,
        ),
      );

      if (results.length >= maxResults) break;
    }

    return results;
  }

  // ── Error normalisation ───────────────────────────────────────────────────

  Never _handleDioError(DioException e) {
    final status = e.response?.statusCode;

    if (e.type == DioExceptionType.connectionTimeout ||
        e.type == DioExceptionType.receiveTimeout ||
        e.type == DioExceptionType.sendTimeout) {
      throw Exception(
        'Brave Search timed out after ${config.timeout.inSeconds}s.',
      );
    }

    if (e.type == DioExceptionType.connectionError) {
      throw Exception('Brave Search: network connection error.');
    }

    if (e.type == DioExceptionType.badResponse) {
      switch (status) {
        case 401:
        case 403:
          throw const SearchNotConfiguredException(
            'Brave Search API key is invalid or has been revoked. '
            'Update your key in Settings → Search.',
          );
        case 429:
          throw const SearchRateLimitException();
        default:
          if (status != null && status >= 500) {
            throw SearchServerException(status);
          }
      }
    }

    throw Exception('Brave Search error: ${e.message ?? e.type.name}');
  }

  // ── Helpers ───────────────────────────────────────────────────────────────

  /// Returns a normalised URL for deduplication purposes.
  ///
  /// Strips query parameters and fragments; downcases the scheme + host;
  /// preserves the path.
  ///
  /// Public only for testing — use [BraveSearchBackend.normaliseUrlForTest].
  // ignore: library_private_types_in_public_api
  static String normaliseUrlForTest(String url) => _normaliseUrl(url);

  static String _normaliseUrl(String url) {
    final uri = Uri.tryParse(url);
    if (uri == null) return url.toLowerCase();
    return '${uri.scheme.toLowerCase()}://${uri.host.toLowerCase()}${uri.path}';
  }
}
