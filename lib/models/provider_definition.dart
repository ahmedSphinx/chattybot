/// Describes the type/category of a provider.
enum ProviderType {
  /// Direct API provider (OpenAI, Anthropic, Google, etc.)
  direct,

  /// Gateway/proxy (OpenRouter, LiteLLM, Portkey)
  gateway,

  /// Local / self-hosted (Ollama, LM Studio, vLLM)
  local,

  /// User-created custom OpenAI-compatible endpoint
  custom,
}

/// Authentication scheme required by a provider.
enum AuthType {
  apiKey,
  bearerToken,
  basicAuth,

  /// OAuth 2.0 — used by connectors (GitHub, Google Drive, etc.).
  /// Tokens are stored by [OAuthService], never in plain DB fields.
  oauth,
  none,
}

/// A registered provider definition — describes what the provider supports
/// but does not hold any credential or secret.
class ProviderDefinition {
  final String id;
  final String displayName;
  final ProviderType type;

  /// The base URL used for API calls. May be overridden by custom providers.
  final String baseUrl;

  /// Auth scheme this provider uses by default.
  final AuthType authType;

  /// Whether the provider exposes a model-list endpoint.
  final bool supportsModelDiscovery;

  /// Whether custom (user-added) model IDs are accepted.
  final bool supportsManualModels;

  /// Whether this provider record was created by the user (custom provider).
  final bool isUserDefined;

  /// Whether the provider is enabled for use.
  bool isEnabled;

  ProviderDefinition({
    required this.id,
    required this.displayName,
    required this.type,
    required this.baseUrl,
    required this.authType,
    this.supportsModelDiscovery = true,
    this.supportsManualModels = false,
    this.isUserDefined = false,
    this.isEnabled = true,
  });

  ProviderDefinition copyWith({
    String? id,
    String? displayName,
    ProviderType? type,
    String? baseUrl,
    AuthType? authType,
    bool? supportsModelDiscovery,
    bool? supportsManualModels,
    bool? isUserDefined,
    bool? isEnabled,
  }) {
    return ProviderDefinition(
      id: id ?? this.id,
      displayName: displayName ?? this.displayName,
      type: type ?? this.type,
      baseUrl: baseUrl ?? this.baseUrl,
      authType: authType ?? this.authType,
      supportsModelDiscovery:
          supportsModelDiscovery ?? this.supportsModelDiscovery,
      supportsManualModels: supportsManualModels ?? this.supportsManualModels,
      isUserDefined: isUserDefined ?? this.isUserDefined,
      isEnabled: isEnabled ?? this.isEnabled,
    );
  }

  Map<String, dynamic> toDb() => {
    'id': id,
    'displayName': displayName,
    'type': type.name,
    'baseUrl': baseUrl,
    'authType': authType.name,
    'supportsModelDiscovery': supportsModelDiscovery ? 1 : 0,
    'supportsManualModels': supportsManualModels ? 1 : 0,
    'isUserDefined': isUserDefined ? 1 : 0,
    'isEnabled': isEnabled ? 1 : 0,
  };

  factory ProviderDefinition.fromDb(Map<String, dynamic> row) {
    return ProviderDefinition(
      id: row['id'] as String,
      displayName: row['displayName'] as String,
      type: ProviderType.values.firstWhere(
        (e) => e.name == row['type'],
        orElse: () => ProviderType.custom,
      ),
      baseUrl: row['baseUrl'] as String,
      authType: AuthType.values.firstWhere(
        (e) => e.name == row['authType'],
        orElse: () => AuthType.apiKey,
      ),
      supportsModelDiscovery: (row['supportsModelDiscovery'] as int) == 1,
      supportsManualModels: (row['supportsManualModels'] as int) == 1,
      isUserDefined: (row['isUserDefined'] as int) == 1,
      isEnabled: (row['isEnabled'] as int) == 1,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'displayName': displayName,
    'type': type.name,
    'baseUrl': baseUrl,
    'authType': authType.name,
    'supportsModelDiscovery': supportsModelDiscovery,
    'supportsManualModels': supportsManualModels,
    'isUserDefined': isUserDefined,
    'isEnabled': isEnabled,
  };

  factory ProviderDefinition.fromJson(Map<String, dynamic> json) =>
      ProviderDefinition.fromDb({
        ...json,
        'supportsModelDiscovery': json['supportsModelDiscovery'] == true
            ? 1
            : 0,
        'supportsManualModels': json['supportsManualModels'] == true ? 1 : 0,
        'isUserDefined': json['isUserDefined'] == true ? 1 : 0,
        'isEnabled': json['isEnabled'] == true ? 1 : 0,
      });
}
