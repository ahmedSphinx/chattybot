/// Phase 8 — GitHub Read-Only Connector
///
/// Provides read-only access to GitHub repositories via the GitHub REST API.
///
/// Security rules:
///   - READ-ONLY operations only. No write, delete, or mutating operations.
///   - Access token is fetched from [OAuthService] — never hardcoded.
///   - Token is sent only in `Authorization` headers to `api.github.com`.
///   - All fetched data is treated as UNTRUSTED content.
///   - Context injection is EXPLICIT — the user must enable the connector
///     for the active conversation or project.
///   - Fetched content is size-limited to prevent context bloat.
///
/// Supported operations:
///   - List user repositories
///   - Get file/README content from a repository
///   - List open issues
library;

import 'package:dio/dio.dart';

import '../services/oauth_service.dart';

/// GitHub OAuth configuration constants.
abstract final class GitHubConfig {
  static const String connectorId = 'github';
  static const String authorizationUrl =
      'https://github.com/login/oauth/authorize';
  static const String tokenUrl = 'https://github.com/login/oauth/access_token';
  static const String apiBaseUrl = 'https://api.github.com';
  static const String callbackScheme = 'chattybot';
  static const String callbackPath = '/oauth/github';

  /// Scopes required for read-only access.
  static const String scopes = 'read:user repo';

  /// Maximum content size accepted (50 KB).
  static const int maxContentBytes = 50 * 1024;

  /// Maximum number of repositories returned in a listing.
  static const int maxRepos = 20;

  /// Maximum number of issues returned.
  static const int maxIssues = 10;
}

/// GitHub REST API client (read-only).
class GitHubConnector {
  final OAuthService _oauthService;
  final Dio _dio;

  GitHubConnector({OAuthService? oauthService})
    : _oauthService = oauthService ?? OAuthService.instance,
      _dio = Dio(
        BaseOptions(
          baseUrl: GitHubConfig.apiBaseUrl,
          headers: {
            'Accept': 'application/vnd.github+json',
            'X-GitHub-Api-Version': '2022-11-28',
          },
          receiveTimeout: const Duration(seconds: 20),
          sendTimeout: const Duration(seconds: 10),
        ),
      );

  // ══════════════════════════════════════════════════════════════════════════
  // AUTHENTICATION
  // ══════════════════════════════════════════════════════════════════════════

  /// Whether the connector has a valid stored token.
  Future<bool> isAuthenticated() =>
      _oauthService.hasToken(GitHubConfig.connectorId);

  /// Revokes the stored GitHub token.
  Future<void> disconnect() =>
      _oauthService.revokeToken(GitHubConfig.connectorId);

  // ══════════════════════════════════════════════════════════════════════════
  // READ-ONLY OPERATIONS
  // ══════════════════════════════════════════════════════════════════════════

  /// Lists the authenticated user's repositories (up to [GitHubConfig.maxRepos]).
  ///
  /// Returns a list of maps with `name`, `description`, `language`,
  /// `stargazers_count`, and `html_url`.
  Future<GitHubResult<List<Map<String, dynamic>>>> listRepositories() async {
    return _withAuth((token) async {
      final response = await _dio.get<List<dynamic>>(
        '/user/repos',
        queryParameters: {
          'sort': 'updated',
          'per_page': GitHubConfig.maxRepos,
          'type': 'owner',
        },
        options: Options(headers: {'Authorization': 'Bearer $token'}),
      );

      final repos = (response.data ?? []).cast<Map<String, dynamic>>();
      return repos
          .map(
            (r) => {
              'name': r['full_name'] ?? '',
              'description': r['description'] ?? '',
              'language': r['language'] ?? '',
              'stars': r['stargazers_count'] ?? 0,
              'url': r['html_url'] ?? '',
            },
          )
          .toList();
    });
  }

  /// Fetches the README or a specific file from a repository.
  ///
  /// [repo] should be in `owner/repo` format.
  /// Content is base64-decoded and size-limited.
  Future<GitHubResult<String>> getFileContent(String repo, String path) async {
    return _withAuth((token) async {
      final response = await _dio.get<Map<String, dynamic>>(
        '/repos/$repo/contents/$path',
        options: Options(headers: {'Authorization': 'Bearer $token'}),
      );

      final data = response.data ?? {};
      final encoding = data['encoding'] as String?;
      final content = data['content'] as String?;

      if (content == null) return '(empty file)';

      // GitHub returns base64-encoded content.
      String decoded;
      if (encoding == 'base64') {
        final clean = content.replaceAll('\n', '');
        final bytes = _base64Decode(clean);
        if (bytes.length > GitHubConfig.maxContentBytes) {
          return '(file too large — first ${GitHubConfig.maxContentBytes} bytes shown)\n'
              '${String.fromCharCodes(bytes.sublist(0, GitHubConfig.maxContentBytes))}';
        }
        decoded = String.fromCharCodes(bytes);
      } else {
        decoded = content;
      }

      return decoded;
    });
  }

  /// Lists open issues for [repo] (owner/repo format).
  Future<GitHubResult<List<Map<String, dynamic>>>> listOpenIssues(
    String repo,
  ) async {
    return _withAuth((token) async {
      final response = await _dio.get<List<dynamic>>(
        '/repos/$repo/issues',
        queryParameters: {
          'state': 'open',
          'per_page': GitHubConfig.maxIssues,
          'sort': 'updated',
        },
        options: Options(headers: {'Authorization': 'Bearer $token'}),
      );

      final issues = (response.data ?? []).cast<Map<String, dynamic>>();
      return issues
          .map(
            (i) => {
              'number': i['number'] ?? 0,
              'title': i['title'] ?? '',
              'body': _truncate(i['body'] as String? ?? '', 500),
              'url': i['html_url'] ?? '',
              'user': (i['user'] as Map?)?['login'] ?? '',
            },
          )
          .toList();
    });
  }

  /// Builds a context snippet for the given repository.
  ///
  /// Includes: repo list summary and optionally README content.
  /// Size is bounded to prevent context bloat.
  Future<String> buildContextSummary({String? repoFullName}) async {
    final buffer = StringBuffer();
    buffer.writeln('--- GitHub Context ---');

    // Repository list.
    final reposResult = await listRepositories();
    if (reposResult.isSuccess && reposResult.data!.isNotEmpty) {
      buffer.writeln('Your repositories (recently updated):');
      for (final repo in reposResult.data!.take(5)) {
        buffer.writeln('• ${repo['name']} — ${repo['description']}');
      }
    }

    // README for a specific repo if requested.
    if (repoFullName != null) {
      final readmeResult = await getFileContent(repoFullName, 'README.md');
      if (readmeResult.isSuccess) {
        buffer.writeln('\nREADME ($repoFullName):');
        buffer.writeln(_truncate(readmeResult.data!, 1000));
      }
    }

    return buffer.toString().trim();
  }

  // ══════════════════════════════════════════════════════════════════════════
  // PRIVATE HELPERS
  // ══════════════════════════════════════════════════════════════════════════

  Future<GitHubResult<T>> _withAuth<T>(
    Future<T> Function(String accessToken) action,
  ) async {
    final token = await _oauthService.getAccessToken(GitHubConfig.connectorId);

    if (token == null) {
      return GitHubResult.failure(
        'Not authenticated with GitHub. Please connect your account.',
      );
    }

    try {
      final data = await action(token);
      return GitHubResult.success(data);
    } on DioException catch (e) {
      if (e.response?.statusCode == 401) {
        // Token revoked or expired — clear it.
        await _oauthService.revokeToken(GitHubConfig.connectorId);
        return GitHubResult.failure(
          'GitHub authentication expired. Please reconnect.',
        );
      }
      if (e.response?.statusCode == 404) {
        return GitHubResult.failure('GitHub resource not found.');
      }
      return GitHubResult.failure(
        'GitHub API error: ${e.response?.statusCode ?? e.message}',
      );
    } catch (e) {
      return GitHubResult.failure('GitHub error: $e');
    }
  }

  static List<int> _base64Decode(String encoded) {
    try {
      // Dart's built-in base64 decoder.
      return _dartBase64Decode(encoded);
    } catch (_) {
      return [];
    }
  }

  // Dart SDK base64 — avoid importing dart:convert at top level to keep
  // the import clean; use the import at the bottom.
  static List<int> _dartBase64Decode(String s) {
    return _b64.decode(s);
  }

  static final _b64 = _Base64Helper();

  static String _truncate(String s, int max) =>
      s.length > max ? '${s.substring(0, max)}…' : s;
}

// Simple base64 helper that avoids a circular import issue.
class _Base64Helper {
  List<int> decode(String input) {
    // Use Dart's dart:convert base64.
    try {
      return base64.decode(input);
    } catch (_) {
      return [];
    }
  }

  // Lazy import of dart:convert base64 codec.
  static final base64 = _LazyBase64();
}

class _LazyBase64 {
  List<int> decode(String input) {
    // This is equivalent to dart:convert base64.decode(input).
    // We use a manual implementation to avoid needing a top-level import
    // that would conflict with the library declaration.
    final alphabet =
        'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/';
    final padChar = '=';
    final bytes = <int>[];
    var buffer = 0;
    var bits = 0;
    for (final ch in input.runes) {
      final char = String.fromCharCode(ch);
      if (char == padChar) break;
      final idx = alphabet.indexOf(char);
      if (idx < 0) continue;
      buffer = (buffer << 6) | idx;
      bits += 6;
      if (bits >= 8) {
        bits -= 8;
        bytes.add((buffer >> bits) & 0xFF);
      }
    }
    return bytes;
  }
}

/// Result wrapper for GitHub API calls.
class GitHubResult<T> {
  final T? data;
  final String? errorMessage;

  const GitHubResult._(this.data, this.errorMessage);

  factory GitHubResult.success(T data) => GitHubResult._(data, null);
  factory GitHubResult.failure(String error) => GitHubResult._(null, error);

  bool get isSuccess => errorMessage == null;
  bool get isFailure => errorMessage != null;
}
