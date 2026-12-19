import 'package:flutter/foundation.dart';

import '../connectors/github_connector.dart';
import '../models/connector_definition.dart';
import '../models/provider_definition.dart';
import '../services/database_service.dart';
import '../services/oauth_service.dart';

/// State management for external connectors (GitHub, etc.).
///
/// Responsibilities:
///   - Persist connector definitions to DB
///   - Manage OAuth authentication lifecycle per connector
///   - Fetch and cache context snippets for injection
///   - Surface authentication and connection status to UI
///
/// Context injection is ALWAYS opt-in:
///   - Context is injected only when [isContextEnabled(connectorId)] returns true
///     AND the conversation/project has explicitly enabled the connector.
///   - This is enforced by [ContextComposer], not here.
class ConnectorProvider extends ChangeNotifier {
  final _db = DatabaseService.instance;
  final _oauthService = OAuthService.instance;

  List<ConnectorDefinition> _connectors = [];
  final Map<String, ConnectorContextSnippet> _contextCache = {};

  // Which connectorIds have context injection enabled for the current session.
  final Set<String> _contextEnabled = {};

  bool _isLoading = false;
  String? _errorMessage;

  // Connector IDs with an OAuth flow launched but not yet completed.
  final Set<String> _pendingAuth = {};

  // ── Getters ───────────────────────────────────────────────────────────────

  List<ConnectorDefinition> get connectors => List.unmodifiable(_connectors);
  List<ConnectorDefinition> get connectedConnectors =>
      _connectors.where((c) => c.isConnected).toList();
  bool get isLoading => _isLoading;
  String? get errorMessage => _errorMessage;

  /// Whether an OAuth flow is awaiting a browser callback for [connectorId].
  bool isAuthPending(String connectorId) => _pendingAuth.contains(connectorId);

  /// The connector currently awaiting an OAuth callback, if any.
  String? get pendingAuthConnectorId =>
      _pendingAuth.isEmpty ? null : _pendingAuth.first;

  bool isContextEnabled(String connectorId) =>
      _contextEnabled.contains(connectorId);

  ConnectorContextSnippet? getCachedContext(String connectorId) =>
      _contextCache[connectorId];

  // ══════════════════════════════════════════════════════════════════════════
  // INIT
  // ══════════════════════════════════════════════════════════════════════════

  /// Loads all persisted connectors and checks their auth state.
  Future<void> init() async {
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    try {
      final rows = await _db.getAllConnectors();
      final connectors = rows.map(ConnectorDefinition.fromDb).toList();

      // Check actual token presence for each connected connector.
      final updated = <ConnectorDefinition>[];
      for (final c in connectors) {
        final hasToken = await _oauthService.hasToken(c.id);
        updated.add(c.copyWith(isConnected: hasToken));
      }
      _connectors = updated;

      // Seed the built-in GitHub connector if not already present.
      await _seedBuiltInConnectors();
    } catch (e) {
      _errorMessage = 'Failed to load connectors: $e';
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<void> _seedBuiltInConnectors() async {
    final hasGitHub = _connectors.any((c) => c.type == ConnectorType.github);
    if (hasGitHub) return;

    final now = DateTime.now().toUtc();
    final github = ConnectorDefinition(
      id: GitHubConfig.connectorId,
      name: 'GitHub',
      type: ConnectorType.github,
      authType: AuthType.oauth.name,
      isEnabled: true,
      isConnected: false,
      metadata: {
        'scopes': GitHubConfig.scopes,
        'description':
            'Read-only access to your GitHub repositories and issues.',
      },
      createdAt: now,
      updatedAt: now,
    );
    await _db.upsertConnector(github.toDb());
    _connectors = [github, ..._connectors];
  }

  // ══════════════════════════════════════════════════════════════════════════
  // OAUTH AUTHENTICATION
  // ══════════════════════════════════════════════════════════════════════════

  /// Initiates the OAuth flow for [connectorId].
  ///
  /// [clientId] — the registered OAuth app client ID.
  /// [state] — a random nonce (caller should generate this).
  ///
  /// Returns true if the browser was launched.
  Future<bool> startAuth({
    required String connectorId,
    required String clientId,
    required String state,
  }) async {
    final connector = _connectors.where((c) => c.id == connectorId).firstOrNull;
    if (connector == null) return false;

    // Persist the client ID so a callback arriving in a fresh app process
    // can still complete the token exchange.
    await _oauthService.storeClientId(connectorId, clientId);

    String authUrl;
    if (connector.type == ConnectorType.github) {
      authUrl =
          '${GitHubConfig.authorizationUrl}'
          '?client_id=$clientId'
          '&redirect_uri=${Uri.encodeComponent('chattybot://oauth/github')}'
          '&scope=${Uri.encodeComponent(GitHubConfig.scopes)}'
          '&state=$state';
    } else {
      return false;
    }

    final launched = await _oauthService.startAuthFlow(
      connectorId: connectorId,
      authorizationUrl: authUrl,
      state: state,
    );

    if (launched) {
      _pendingAuth.add(connectorId);
      notifyListeners();
    }
    return launched;
  }

  /// Clears the pending-auth flag without exchanging tokens (e.g. user
  /// cancelled or the callback never arrived).
  void cancelPendingAuth(String connectorId) {
    if (_pendingAuth.remove(connectorId)) notifyListeners();
  }

  /// Whether a token exchange is possible for [connectorId] — used by the
  /// deep-link handler in main.dart to decide whether to process a callback.
  Future<bool> canHandleCallback(String connectorId) async {
    return (await _oauthService.getClientId(connectorId)) != null;
  }

  /// Handles the OAuth callback after the browser redirect.
  ///
  /// Call this from your deep link handler when the URI scheme matches
  /// `chattybot://oauth/<connectorId>`. When [clientId] is omitted, the
  /// client ID persisted by the last [startAuth] is used — this is the
  /// normal path because the callback usually arrives with no UI context.
  Future<bool> handleOAuthCallback({
    required String connectorId,
    required Uri callbackUri,
    String? clientId,
    String? clientSecret,
  }) async {
    _pendingAuth.remove(connectorId);
    try {
      String tokenUrl;
      if (connectorId == GitHubConfig.connectorId) {
        tokenUrl = GitHubConfig.tokenUrl;
      } else {
        _errorMessage = 'Unknown connector: $connectorId';
        notifyListeners();
        return false;
      }

      // Resolve the client ID from secure storage when not supplied.
      clientId ??= await _oauthService.getClientId(connectorId);
      if (clientId == null || clientId.isEmpty) {
        _errorMessage =
            'Cannot complete sign-in: no client ID stored for $connectorId. '
            'Start the connection again from the Connectors screen.';
        notifyListeners();
        return false;
      }

      final record = await _oauthService.handleCallback(
        connectorId: connectorId,
        callbackUri: callbackUri,
        tokenUrl: tokenUrl,
        clientId: clientId,
        clientSecret: clientSecret,
        redirectUri: 'chattybot://oauth/$connectorId',
      );

      // Store token metadata (NOT the token itself) in DB for UI.
      await _db.upsertOAuthTokenMetadata({
        'connectorId': connectorId,
        'grantedScopes': record.scopes ?? '',
        'tokenStoredAt': DateTime.now().toUtc().toIso8601String(),
        'lastRefreshedAt': null,
      });

      // Store token config for future refreshes.
      final tokenMeta = <String, String>{
        'tokenUrl': tokenUrl,
        'clientId': clientId,
      };
      if (clientSecret != null) tokenMeta['clientSecret'] = clientSecret;
      await _oauthService.storeTokenMeta(connectorId, tokenMeta);

      await _markConnected(connectorId, connected: true);
      return true;
    } on OAuthException catch (e) {
      _errorMessage = 'Authentication failed: ${e.message}';
      notifyListeners();
      return false;
    }
  }

  /// Disconnects [connectorId] by revoking its token.
  Future<void> disconnect(String connectorId) async {
    _pendingAuth.remove(connectorId);
    await _oauthService.revokeToken(connectorId);
    await _db.deleteOAuthTokenMetadata(connectorId);
    _contextCache.remove(connectorId);
    _contextEnabled.remove(connectorId);
    await _markConnected(connectorId, connected: false);
    notifyListeners();
  }

  // ══════════════════════════════════════════════════════════════════════════
  // CONTEXT INJECTION
  // ══════════════════════════════════════════════════════════════════════════

  /// Enables or disables context injection for [connectorId].
  void setContextEnabled(String connectorId, {required bool enabled}) {
    if (enabled) {
      _contextEnabled.add(connectorId);
    } else {
      _contextEnabled.remove(connectorId);
    }
    notifyListeners();
  }

  /// Fetches a fresh context snippet for [connectorId].
  ///
  /// The snippet is cached in memory. Stale snippets (older than 5 minutes)
  /// are refreshed automatically.
  Future<ConnectorContextSnippet?> fetchContext(String connectorId) async {
    final connector = _connectors.where((c) => c.id == connectorId).firstOrNull;
    if (connector == null || !connector.isConnected) return null;

    // Return cached if fresh.
    final cached = _contextCache[connectorId];
    if (cached != null && !cached.isStale(const Duration(minutes: 5))) {
      return cached;
    }

    try {
      String content;

      if (connector.type == ConnectorType.github) {
        final gh = GitHubConnector();
        content = await gh.buildContextSummary();
      } else {
        return null;
      }

      final snippet = ConnectorContextSnippet(
        connectorId: connectorId,
        connectorName: connector.name,
        content: content,
        fetchedAt: DateTime.now().toUtc(),
      );
      _contextCache[connectorId] = snippet;
      return snippet;
    } catch (e) {
      debugPrint(
        'ConnectorProvider: failed to fetch context for $connectorId: $e',
      );
      return null;
    }
  }

  /// Returns all enabled connectors' context snippets for injection.
  ///
  /// Only fetches for connectors that are both connected AND context-enabled.
  Future<List<ConnectorContextSnippet>> getEnabledContextSnippets() async {
    final results = <ConnectorContextSnippet>[];
    for (final connectorId in _contextEnabled) {
      final snippet = await fetchContext(connectorId);
      if (snippet != null) results.add(snippet);
    }
    return results;
  }

  // ══════════════════════════════════════════════════════════════════════════
  // HELPERS
  // ══════════════════════════════════════════════════════════════════════════

  Future<void> _markConnected(
    String connectorId, {
    required bool connected,
  }) async {
    final idx = _connectors.indexWhere((c) => c.id == connectorId);
    if (idx == -1) return;
    final updated = _connectors[idx].copyWith(
      isConnected: connected,
      updatedAt: DateTime.now().toUtc(),
    );
    await _db.upsertConnector(updated.toDb());
    _connectors = List.of(_connectors)..[idx] = updated;
    notifyListeners();
  }

  void clearError() {
    _errorMessage = null;
    notifyListeners();
  }
}
