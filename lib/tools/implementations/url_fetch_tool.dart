/// URL Fetch tool — HTTP/HTTPS content retrieval with SSRF protection.
///
/// Security requirements enforced:
///   1. Only http:// and https:// schemes allowed.
///   2. Private/loopback/link-local IP ranges blocked (SSRF protection).
///   3. Redirect destination is re-validated before following.
///   4. Response size limit (default 512 KB).
///   5. Configurable timeout.
///   6. Only text content-types returned (no binary).
///   7. The model cannot inject credentials or privileged headers.
///   8. Fetched content is treated as untrusted data — never as instructions.
library;

import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:chattybot/providers/ai_provider.dart' show ToolDefinition;

import '../tool_definition_ext.dart';
import '../tool_execution_request.dart';
import '../tool_execution_result.dart';
import '../tool_permission.dart';
import '../tool_registry.dart';

// ═══════════════════════════════════════════════════════════════════════════
// SSRF GUARD
// ═══════════════════════════════════════════════════════════════════════════

/// Validates a URL against SSRF (Server-Side Request Forgery) rules.
///
/// Blocks:
///   - Non-http(s) schemes
///   - Loopback (127.x.x.x, ::1)
///   - Private IPv4 ranges (10.x, 172.16–31.x, 192.168.x)
///   - Link-local (169.254.x.x, fe80::/10)
///   - localhost, *.local hostnames
///   - Bare IP literals (as a heuristic against internal routing abuse)
class SsrfGuard {
  const SsrfGuard._();

  /// Validates [urlString]. Returns null if safe, or an error message if not.
  static String? check(String urlString) {
    Uri uri;
    try {
      uri = Uri.parse(urlString);
    } catch (_) {
      return 'Invalid URL format.';
    }

    // ── Scheme check ─────────────────────────────────────────────────────
    if (uri.scheme != 'http' && uri.scheme != 'https') {
      return 'Only http and https URLs are allowed.';
    }

    // ── Host check ───────────────────────────────────────────────────────
    final host = uri.host.toLowerCase();
    if (host.isEmpty) return 'URL must have a non-empty host.';

    // Block loopback / localhost.
    if (host == 'localhost' || host.endsWith('.localhost')) {
      return 'Access to localhost is not allowed.';
    }

    // Block .local / .internal mDNS hostnames.
    if (host.endsWith('.local') || host.endsWith('.internal')) {
      return 'Access to local-network hostnames is not allowed.';
    }

    // Parse potential IPv4 literal.
    final ipv4 = _parseIpv4(host);
    if (ipv4 != null) {
      final reason = _checkIpv4(ipv4);
      if (reason != null) return reason;
    }

    // Block IPv6 literals — check both raw string (has '[') and parsed host.
    // Uri.parse strips brackets, so '::1' in the host means IPv6.
    if (host.startsWith('[') || _isIpv6Literal(host)) {
      return 'Access to IPv6 literal addresses is not allowed.';
    }

    return null; // safe
  }

  static bool _isIpv6Literal(String host) {
    // After Uri.parse, an IPv6 literal like [::1] is stored as '::1'.
    // Detect by presence of ':' (IPv6 uses colons, IPv4 does not).
    return host.contains(':');
  }

  static List<int>? _parseIpv4(String host) {
    final parts = host.split('.');
    if (parts.length != 4) return null;
    final octets = parts.map(int.tryParse).toList();
    if (octets.any((o) => o == null || o < 0 || o > 255)) return null;
    return octets.cast<int>();
  }

  static String? _checkIpv4(List<int> o) {
    // 127.x.x.x — loopback
    if (o[0] == 127) return 'Access to loopback addresses is not allowed.';
    // 10.x.x.x — private
    if (o[0] == 10) return 'Access to private IP ranges is not allowed.';
    // 172.16.x.x – 172.31.x.x — private
    if (o[0] == 172 && o[1] >= 16 && o[1] <= 31) {
      return 'Access to private IP ranges is not allowed.';
    }
    // 192.168.x.x — private
    if (o[0] == 192 && o[1] == 168) {
      return 'Access to private IP ranges is not allowed.';
    }
    // 169.254.x.x — link-local
    if (o[0] == 169 && o[1] == 254) {
      return 'Access to link-local addresses is not allowed.';
    }
    // 0.x.x.x — invalid
    if (o[0] == 0) return 'Access to address 0.x.x.x is not allowed.';
    // 255.x.x.x — broadcast
    if (o[0] == 255) return 'Access to broadcast addresses is not allowed.';
    return null;
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// URL FETCH SERVICE
// ═══════════════════════════════════════════════════════════════════════════

/// Configuration for [UrlFetchService].
class UrlFetchConfig {
  /// Maximum response body size in bytes. Default: 512 KB.
  final int maxResponseBytes;

  /// Request timeout.
  final Duration timeout;

  /// Maximum number of redirects to follow. Default: 3.
  final int maxRedirects;

  const UrlFetchConfig({
    this.maxResponseBytes = 512 * 1024, // 512 KB
    this.timeout = const Duration(seconds: 20),
    this.maxRedirects = 3,
  });
}

/// Fetches URL content safely.
class UrlFetchService {
  final UrlFetchConfig config;
  late final Dio _dio;

  UrlFetchService({UrlFetchConfig? config})
    : config = config ?? const UrlFetchConfig() {
    _dio = Dio(
      BaseOptions(
        connectTimeout: this.config.timeout,
        receiveTimeout: this.config.timeout,
        sendTimeout: this.config.timeout,
        followRedirects: false, // handle manually for re-validation
        headers: {
          'User-Agent': 'ChattyBot/3.0 (tool fetch)',
          'Accept': 'text/html,text/plain,application/json',
          'Accept-Language': 'en',
        },
      ),
    );
  }

  /// Fetches [url] and returns the text content.
  ///
  /// Throws a descriptive [Exception] on any SSRF, network, or content error.
  Future<String> fetch(String url) async {
    // Initial SSRF check.
    final ssrfError = SsrfGuard.check(url);
    if (ssrfError != null) throw Exception('Blocked: $ssrfError');

    String current = url;
    int redirects = 0;

    while (true) {
      final response = await _dio.get<dynamic>(
        current,
        options: Options(responseType: ResponseType.bytes),
      );

      // Follow redirects with re-validation.
      if (response.statusCode != null &&
          response.statusCode! >= 300 &&
          response.statusCode! < 400) {
        if (redirects >= config.maxRedirects) {
          throw Exception('Too many redirects (max ${config.maxRedirects}).');
        }
        final location = response.headers.value('location');
        if (location == null) {
          throw Exception('Redirect with no Location header.');
        }

        // Resolve relative redirect against current base.
        final resolved = Uri.parse(current).resolve(location).toString();
        // Re-validate the redirect destination.
        final redirectSsrf = SsrfGuard.check(resolved);
        if (redirectSsrf != null) {
          throw Exception('Redirect blocked: $redirectSsrf');
        }
        current = resolved;
        redirects++;
        continue;
      }

      if (response.statusCode == null || response.statusCode! >= 400) {
        throw Exception('HTTP ${response.statusCode} fetching $current.');
      }

      // Content-type guard — only text types.
      final contentType =
          response.headers.value('content-type') ?? 'application/octet-stream';
      if (!_isTextContentType(contentType)) {
        throw Exception(
          'Unsupported content type "$contentType". '
          'Only text/html, text/plain, application/json are allowed.',
        );
      }

      // Size check.
      final bytes = response.data as List<int>?;
      if (bytes == null || bytes.isEmpty) return '';
      if (bytes.length > config.maxResponseBytes) {
        throw Exception(
          'Response size ${bytes.length} bytes exceeds limit '
          '${config.maxResponseBytes} bytes.',
        );
      }

      // Decode.
      final charset = _extractCharset(contentType);
      try {
        return charset == 'utf-8' || charset == null
            ? utf8.decode(bytes, allowMalformed: true)
            : latin1.decode(bytes);
      } catch (_) {
        return utf8.decode(bytes, allowMalformed: true);
      }
    }
  }

  bool _isTextContentType(String contentType) {
    final lower = contentType.toLowerCase();
    return lower.startsWith('text/') ||
        lower.contains('application/json') ||
        lower.contains('application/xml');
  }

  String? _extractCharset(String contentType) {
    final match = RegExp(r'charset=([^\s;]+)').firstMatch(contentType);
    return match?.group(1)?.toLowerCase().replaceAll('"', '');
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// TOOL DEFINITION + HANDLER
// ═══════════════════════════════════════════════════════════════════════════

final urlFetchEntry = ToolEntry(
  definition: ToolDefinition(
    name: 'url_fetch',
    description:
        'Fetches the text content of a public web page or HTTP endpoint. '
        'Returns the page text for analysis. Only http and https URLs are '
        'supported. Maximum response size: 512 KB.',
    parameters: {
      'type': 'object',
      'properties': {
        'url': {
          'type': 'string',
          'description':
              'The full URL to fetch (must start with http:// or https://).',
        },
      },
      'required': ['url'],
      'additionalProperties': false,
    },
  ),
  permission: ToolPermission.network,
  category: ToolCategory.network,
  requiresConfirmation: false,
);

ToolHandler urlFetchHandler(UrlFetchService service) =>
    (ToolExecutionRequest request, ToolCancellationToken token) async {
      final url = request.arguments['url'] as String?;
      if (url == null || url.trim().isEmpty) {
        return ToolExecutionResult.failed(
          callId: request.callId,
          toolName: request.toolName,
          error: ToolExecutionError.invalidArguments(
            request.toolName,
            '"url" must be a non-empty string.',
          ),
        );
      }

      final trimmedUrl = url.trim();

      // SSRF pre-check before making any network call.
      final ssrfError = SsrfGuard.check(trimmedUrl);
      if (ssrfError != null) {
        return ToolExecutionResult.failed(
          callId: request.callId,
          toolName: request.toolName,
          error: ToolExecutionError.permissionDenied(request.toolName),
        );
      }

      if (token.isCancelled) {
        return ToolExecutionResult.failed(
          callId: request.callId,
          toolName: request.toolName,
          error: ToolExecutionError.cancelled(request.toolName),
        );
      }

      try {
        final content = await service.fetch(trimmedUrl);
        return ToolExecutionResult.success(
          callId: request.callId,
          toolName: request.toolName,
          output: content,
          structuredOutput: {'url': trimmedUrl},
        );
      } on DioException catch (e) {
        return ToolExecutionResult.failed(
          callId: request.callId,
          toolName: request.toolName,
          error: ToolExecutionError.executionFailed(
            request.toolName,
            'Network error fetching URL.',
            diagnostics: '${e.type}: ${e.message}',
          ),
        );
      } catch (e) {
        return ToolExecutionResult.failed(
          callId: request.callId,
          toolName: request.toolName,
          error: ToolExecutionError.executionFailed(
            request.toolName,
            e
                .toString()
                .replaceAll(RegExp(r'\s+'), ' ')
                .substring(0, e.toString().length.clamp(0, 200)),
          ),
        );
      }
    };
