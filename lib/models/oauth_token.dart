/// Phase 8 — OAuth 2.0 token record.
///
/// Security rules:
///   - This model is ONLY used for in-memory representation.
///   - Tokens are stored exclusively via [OAuthService] in
///     `flutter_secure_storage`. They NEVER appear in:
///       * SQLite database rows
///       * log output (debugPrint must never print token values)
///       * model context or chat messages
///       * UI text (only masked/redacted representations are shown)
///   - The [accessToken] is sent in HTTP `Authorization` headers only.
///   - The [refreshToken] is used only during token refresh calls.
library;

/// An OAuth 2.0 token set for a connector.
class OAuthTokenRecord {
  /// The connector ID that owns these tokens.
  final String connectorId;

  /// The bearer token used in API requests.
  /// Never logged or displayed in UI.
  final String accessToken;

  /// Used to obtain a new access token when expired.
  /// May be null for connectors that do not issue refresh tokens.
  final String? refreshToken;

  /// When the access token expires. Null if unknown.
  final DateTime? expiresAt;

  /// Space-separated OAuth scopes granted.
  final String? scopes;

  const OAuthTokenRecord({
    required this.connectorId,
    required this.accessToken,
    this.refreshToken,
    this.expiresAt,
    this.scopes,
  });

  // ── Expiry helpers ────────────────────────────────────────────────────────

  /// Whether the access token has expired (or expires within 60 seconds).
  bool get isExpired {
    if (expiresAt == null) return false;
    return DateTime.now().toUtc().isAfter(
      expiresAt!.subtract(const Duration(seconds: 60)),
    );
  }

  bool get hasRefreshToken => refreshToken != null && refreshToken!.isNotEmpty;

  // ── JSON (for secure storage — never for DB or logs) ─────────────────────

  Map<String, dynamic> toJson() => {
    'connectorId': connectorId,
    'accessToken': accessToken,
    if (refreshToken != null) 'refreshToken': refreshToken,
    if (expiresAt != null) 'expiresAt': expiresAt!.toIso8601String(),
    if (scopes != null) 'scopes': scopes,
  };

  factory OAuthTokenRecord.fromJson(Map<String, dynamic> json) =>
      OAuthTokenRecord(
        connectorId: json['connectorId'] as String,
        accessToken: json['accessToken'] as String,
        refreshToken: json['refreshToken'] as String?,
        expiresAt: json['expiresAt'] != null
            ? DateTime.parse(json['expiresAt'] as String)
            : null,
        scopes: json['scopes'] as String?,
      );

  /// Returns a safe summary for diagnostics — never includes token values.
  @override
  String toString() =>
      'OAuthTokenRecord(connector=$connectorId, '
      'expired=$isExpired, '
      'hasRefresh=$hasRefreshToken)';
}
