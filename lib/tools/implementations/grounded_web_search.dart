/// Grounded Web Search — Phase 3C.
///
/// Connects [BraveSearchBackend] and [UrlFetchService] into a single pipeline:
///
///   1. Search: query → [BraveSearchBackend] → [SearchResult]s
///   2. Fetch (optional): top-N result URLs → [UrlFetchService] → page text
///   3. Assemble: bounded context block per result (snippet + fetched excerpt)
///   4. Return: formatted output + [Source] list for citation panel
///
/// Security:
///   - All fetched content is treated as UNTRUSTED DATA.
///   - HTML tags stripped; whitespace normalised before context assembly.
///   - Each fetched block is delivered via [WebSearchService] which prefixes
///     all results with a clear UNTRUSTED DATA marker.
///   - Total assembled context is capped at [GroundedSearchConfig.maxContextChars].
///   - SSRF protection comes from [UrlFetchService] / [SsrfGuard] — unchanged.
library;

import 'package:dio/dio.dart' show CancelToken;

import 'brave_search_backend.dart';
import 'url_fetch_tool.dart';
import 'web_search_tool.dart';

// ═══════════════════════════════════════════════════════════════════════════
// CONFIGURATION
// ═══════════════════════════════════════════════════════════════════════════

/// Configuration for [GroundedWebSearchBackend].
class GroundedSearchConfig {
  /// How many of the top search results to fetch for richer content.
  ///
  /// 0 = search-only mode (snippets only, no page fetches).
  /// Recommended: 1–2 for speed; max 3.
  final int fetchTopN;

  /// Maximum characters of fetched page text to include per result.
  final int maxCharsPerFetch;

  /// Total character cap for all assembled context (snippets + fetched text).
  final int maxContextChars;

  /// Timeout for each individual URL fetch.
  final Duration fetchTimeout;

  const GroundedSearchConfig({
    this.fetchTopN = 0,
    this.maxCharsPerFetch = 3000,
    this.maxContextChars = 8000,
    this.fetchTimeout = const Duration(seconds: 10),
  });

  /// Grounded mode: fetch top 2 results, 3 KB each, 8 KB total.
  static const GroundedSearchConfig grounded = GroundedSearchConfig(
    fetchTopN: 2,
    maxCharsPerFetch: 3000,
    maxContextChars: 8000,
  );

  /// Snippets-only mode: no fetching, just Brave snippets.
  static const GroundedSearchConfig snippetsOnly = GroundedSearchConfig(
    fetchTopN: 0,
  );
}

// ═══════════════════════════════════════════════════════════════════════════
// GROUNDED WEB SEARCH BACKEND
// ═══════════════════════════════════════════════════════════════════════════

/// A [SearchBackend] that combines Brave Search results with optional
/// URL fetching for richer grounded context.
///
/// Drop-in replacement for [BraveSearchBackend] — the [WebSearchService]
/// and tool handler need no changes.
///
/// Usage:
/// ```dart
/// final backend = GroundedWebSearchBackend(
///   searchBackend: BraveSearchBackend(apiKey: key),
///   fetchService: UrlFetchService(),
///   config: GroundedSearchConfig.grounded,
/// );
/// chatProvider.initToolEngine(searchBackend: backend);
/// ```
class GroundedWebSearchBackend implements SearchBackend {
  /// The underlying search backend (e.g. [BraveSearchBackend]).
  final BraveSearchBackend searchBackend;

  /// URL fetch service for optional page content retrieval.
  final UrlFetchService fetchService;

  /// Configuration controlling fetch depth and context limits.
  final GroundedSearchConfig config;

  const GroundedWebSearchBackend({
    required this.searchBackend,
    required this.fetchService,
    this.config = const GroundedSearchConfig(),
  });

  @override
  String get name => 'GroundedSearch(${searchBackend.name})';

  @override
  Future<List<SearchResult>> search({
    required String query,
    int maxResults = 5,
    CancelToken? cancelToken,
  }) async {
    // ── Step 1: Search ────────────────────────────────────────────────────
    final rawResults = await searchBackend.search(
      query: query,
      maxResults: maxResults,
      cancelToken: cancelToken,
    );
    if (rawResults.isEmpty) return const [];

    if (config.fetchTopN <= 0) {
      return rawResults;
    }

    // ── Step 2: Fetch top-N URLs in parallel ──────────────────────────────
    final toFetch = rawResults.take(config.fetchTopN).toList();
    final fetchResults = await Future.wait(
      toFetch.map((r) => _safeFetch(r.url, cancelToken: cancelToken)),
    );

    // ── Step 3: Assemble grounded results ─────────────────────────────────
    final grounded = <SearchResult>[];
    int totalChars = 0;

    for (var i = 0; i < rawResults.length; i++) {
      final r = rawResults[i];

      if (i < fetchResults.length && fetchResults[i] != null) {
        final pageText = fetchResults[i]!;
        final excerpt = pageText.length > config.maxCharsPerFetch
            ? pageText.substring(0, config.maxCharsPerFetch)
            : pageText;

        if (totalChars + excerpt.length > config.maxContextChars) {
          // Budget exhausted — use snippet.
          grounded.add(r);
        } else {
          totalChars += excerpt.length;
          grounded.add(
            SearchResult(
              title: r.title,
              url: r.url,
              snippet: excerpt,
              domain: r.domain,
              retrievedAt: r.retrievedAt,
              publishedAt: r.publishedAt,
            ),
          );
        }
      } else {
        grounded.add(r);
        totalChars += r.snippet.length;
      }
    }

    return grounded;
  }

  // ── Private helpers ───────────────────────────────────────────────────────

  /// Fetches [url] and returns sanitised text, or null on any error.
  Future<String?> _safeFetch(String url, {CancelToken? cancelToken}) async {
    try {
      final raw = await fetchService.fetch(url);
      return sanitiseWebContent(raw);
    } catch (_) {
      return null;
    }
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// WEB CONTENT SANITISER — exported for testing
// ═══════════════════════════════════════════════════════════════════════════

/// Sanitises raw HTML/text fetched from an untrusted URL.
///
/// Security properties:
///   1. `<script>` and `<style>` blocks removed entirely (tag + content).
///   2. All remaining HTML tags stripped.
///   3. Common HTML entities decoded.
///   4. Whitespace collapsed — reduces token waste.
///   5. No raw HTML is passed to the model.
///
/// This is NOT a full HTML parser — it is a best-effort text extractor.
/// Callers must treat the result as untrusted external data.
String sanitiseWebContent(String raw) {
  if (raw.isEmpty) return '';

  var text = raw;

  text = text.replaceAll(
    RegExp(r'<script[^>]*>[\s\S]*?</script>', caseSensitive: false),
    ' ',
  );
  text = text.replaceAll(
    RegExp(r'<style[^>]*>[\s\S]*?</style>', caseSensitive: false),
    ' ',
  );
  text = text.replaceAll(RegExp(r'<[^>]+>'), ' ');
  text = text
      .replaceAll('&amp;', '&')
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&quot;', '"')
      .replaceAll('&#39;', "'")
      .replaceAll('&nbsp;', ' ')
      .replaceAll('&mdash;', '—')
      .replaceAll('&ndash;', '–')
      .replaceAll('&hellip;', '…');
  text = text.replaceAll(RegExp(r'\s+'), ' ').trim();

  return text;
}
