/// Manages the Brave Search API key in secure on-device storage.
///
/// The search API key is NOT an AI provider credential — it does not belong
/// in the [CredentialManager] / [credentials_metadata] table, which is
/// designed for per-provider AI API keys. Storing it separately avoids
/// polluting the AI provider registry with a search backend that serves
/// a different purpose.
///
/// Storage key: 'search_brave_api_key' in [FlutterSecureStorage].
///
/// Security:
///   - Secret is written only to secure storage, never to SQLite.
///   - Never logged, never included in exports, never forwarded to the model.
///   - Clearing calls the underlying secure storage delete — not just nulling
///     a variable.
library;

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../tools/implementations/brave_search_backend.dart';
import '../tools/implementations/grounded_web_search.dart';
import '../tools/implementations/url_fetch_tool.dart';
import '../tools/implementations/web_search_tool.dart';

// ═══════════════════════════════════════════════════════════════════════════
// SERVICE
// ═══════════════════════════════════════════════════════════════════════════

class SearchCredentialService {
  SearchCredentialService._();
  static final SearchCredentialService instance = SearchCredentialService._();

  static const _storageKey = 'search_brave_api_key';

  final _storage = const FlutterSecureStorage(aOptions: AndroidOptions());

  // ── Read ──────────────────────────────────────────────────────────────────

  /// Returns the stored Brave Search API key, or null if not configured.
  ///
  /// Callers must treat the returned value as sensitive — never log or expose it.
  Future<String?> getBraveApiKey() => _storage.read(key: _storageKey);

  /// Returns true when a Brave API key has been stored.
  Future<bool> get isConfigured async {
    final key = await getBraveApiKey();
    return key != null && key.isNotEmpty;
  }

  // ── Write ─────────────────────────────────────────────────────────────────

  /// Stores the Brave Search API key securely.
  ///
  /// Overwrites any previously stored key.
  Future<void> saveBraveApiKey(String key) async {
    if (key.isEmpty) {
      throw ArgumentError('Brave Search API key must not be empty.');
    }
    await _storage.write(key: _storageKey, value: key);
    debugPrint('SearchCredentialService: Brave API key saved.');
  }

  /// Removes the stored Brave Search API key.
  Future<void> clearBraveApiKey() async {
    await _storage.delete(key: _storageKey);
    debugPrint('SearchCredentialService: Brave API key cleared.');
  }

  // ── Backend factory ───────────────────────────────────────────────────────

  /// Creates the appropriate [SearchBackend] based on the stored configuration.
  ///
  /// - If a Brave API key is stored and [grounded] is true → [GroundedWebSearchBackend]
  ///   (search + optional URL fetch for richer context).
  /// - If a Brave API key is stored and [grounded] is false → [BraveSearchBackend]
  ///   (search-only, snippets).
  /// - If no key is stored → [NotConfiguredSearchBackend] (returns a clear error).
  ///
  /// [fetchConfig] is forwarded to [UrlFetchService] when [grounded] is true.
  /// [groundedConfig] controls fetch depth and context limits.
  Future<SearchBackend> buildBackend({
    bool grounded = true,
    GroundedSearchConfig? groundedConfig,
    UrlFetchConfig? fetchConfig,
  }) async {
    final key = await getBraveApiKey();
    if (key == null || key.isEmpty) {
      return const NotConfiguredSearchBackend();
    }

    final braveBackend = BraveSearchBackend(apiKey: key);

    if (!grounded) return braveBackend;

    return GroundedWebSearchBackend(
      searchBackend: braveBackend,
      fetchService: UrlFetchService(config: fetchConfig),
      config: groundedConfig ?? const GroundedSearchConfig(),
    );
  }
}
