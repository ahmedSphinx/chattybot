import 'dart:convert';

/// Capability flags a model may support.
class ModelCapabilities {
  final bool text;
  final bool vision;
  final bool audio;
  final bool tools;
  final bool reasoning;
  final bool structuredOutput;
  final bool imageGeneration;
  final bool webSearch;
  final bool streaming;

  const ModelCapabilities({
    this.text = true,
    this.vision = false,
    this.audio = false,
    this.tools = false,
    this.reasoning = false,
    this.structuredOutput = false,
    this.imageGeneration = false,
    this.webSearch = false,
    this.streaming = true,
  });

  static const ModelCapabilities textOnly = ModelCapabilities();

  Map<String, dynamic> toJson() => {
    'text': text,
    'vision': vision,
    'audio': audio,
    'tools': tools,
    'reasoning': reasoning,
    'structuredOutput': structuredOutput,
    'imageGeneration': imageGeneration,
    'webSearch': webSearch,
    'streaming': streaming,
  };

  factory ModelCapabilities.fromJson(Map<String, dynamic> json) =>
      ModelCapabilities(
        text: (json['text'] as bool?) ?? true,
        vision: (json['vision'] as bool?) ?? false,
        audio: (json['audio'] as bool?) ?? false,
        tools: (json['tools'] as bool?) ?? false,
        reasoning: (json['reasoning'] as bool?) ?? false,
        structuredOutput: (json['structuredOutput'] as bool?) ?? false,
        imageGeneration: (json['imageGeneration'] as bool?) ?? false,
        webSearch: (json['webSearch'] as bool?) ?? false,
        streaming: (json['streaming'] as bool?) ?? true,
      );

  ModelCapabilities copyWith({
    bool? text,
    bool? vision,
    bool? audio,
    bool? tools,
    bool? reasoning,
    bool? structuredOutput,
    bool? imageGeneration,
    bool? webSearch,
    bool? streaming,
  }) => ModelCapabilities(
    text: text ?? this.text,
    vision: vision ?? this.vision,
    audio: audio ?? this.audio,
    tools: tools ?? this.tools,
    reasoning: reasoning ?? this.reasoning,
    structuredOutput: structuredOutput ?? this.structuredOutput,
    imageGeneration: imageGeneration ?? this.imageGeneration,
    webSearch: webSearch ?? this.webSearch,
    streaming: streaming ?? this.streaming,
  );
}

/// How the model record was discovered / added.
enum ModelDiscoverySource {
  /// Fetched live from provider API.
  dynamic,

  /// Loaded from a local cache.
  cached,

  /// Added manually by the user.
  manual,

  /// Bundled statically (e.g., for migration of legacy records).
  static_,
}

/// Availability state of a model.
enum ModelAvailability { available, unavailable, unknown }

/// A provider-scoped model record.
///
/// [providerId] + [modelId] together form a unique identity.
/// A model ID alone is NOT globally unique.
class ModelInfo {
  /// The provider this model belongs to.
  final String providerId;

  /// The model identifier as used in API calls (provider-specific).
  final String modelId;

  /// Human-readable name.
  final String displayName;

  /// Maximum context window in tokens, if known.
  final int? contextWindow;

  /// Price per 1 M input tokens in USD, if known.
  final double? inputPricePer1M;

  /// Price per 1 M output tokens in USD, if known.
  final double? outputPricePer1M;

  final ModelCapabilities capabilities;

  final ModelDiscoverySource discoverySource;

  final DateTime? lastDiscoveredAt;

  final DateTime? lastVerifiedAt;

  final ModelAvailability availability;

  /// True when the user has starred this model.
  bool isFavorite;

  /// Optional raw metadata from the provider response.
  final Map<String, dynamic>? rawMetadata;

  ModelInfo({
    required this.providerId,
    required this.modelId,
    required this.displayName,
    this.contextWindow,
    this.inputPricePer1M,
    this.outputPricePer1M,
    this.capabilities = const ModelCapabilities(),
    this.discoverySource = ModelDiscoverySource.dynamic,
    this.lastDiscoveredAt,
    this.lastVerifiedAt,
    this.availability = ModelAvailability.available,
    this.isFavorite = false,
    this.rawMetadata,
  });

  /// A compound key suitable for use in maps / caches.
  String get compoundKey => '$providerId::$modelId';

  ModelInfo copyWith({
    String? providerId,
    String? modelId,
    String? displayName,
    int? contextWindow,
    double? inputPricePer1M,
    double? outputPricePer1M,
    ModelCapabilities? capabilities,
    ModelDiscoverySource? discoverySource,
    DateTime? lastDiscoveredAt,
    DateTime? lastVerifiedAt,
    ModelAvailability? availability,
    bool? isFavorite,
    Map<String, dynamic>? rawMetadata,
  }) => ModelInfo(
    providerId: providerId ?? this.providerId,
    modelId: modelId ?? this.modelId,
    displayName: displayName ?? this.displayName,
    contextWindow: contextWindow ?? this.contextWindow,
    inputPricePer1M: inputPricePer1M ?? this.inputPricePer1M,
    outputPricePer1M: outputPricePer1M ?? this.outputPricePer1M,
    capabilities: capabilities ?? this.capabilities,
    discoverySource: discoverySource ?? this.discoverySource,
    lastDiscoveredAt: lastDiscoveredAt ?? this.lastDiscoveredAt,
    lastVerifiedAt: lastVerifiedAt ?? this.lastVerifiedAt,
    availability: availability ?? this.availability,
    isFavorite: isFavorite ?? this.isFavorite,
    rawMetadata: rawMetadata ?? this.rawMetadata,
  );

  // ── DB serialisation ──────────────────────────────────────────────────────

  Map<String, dynamic> toDb() => {
    'providerId': providerId,
    'modelId': modelId,
    'displayName': displayName,
    'contextWindow': contextWindow,
    'inputPricePer1M': inputPricePer1M,
    'outputPricePer1M': outputPricePer1M,
    'capabilities': jsonEncode(capabilities.toJson()),
    'discoverySource': discoverySource.name,
    'lastDiscoveredAt': lastDiscoveredAt?.toIso8601String(),
    'lastVerifiedAt': lastVerifiedAt?.toIso8601String(),
    'availability': availability.name,
    'isFavorite': isFavorite ? 1 : 0,
    'rawMetadata': rawMetadata != null ? jsonEncode(rawMetadata) : null,
  };

  factory ModelInfo.fromDb(Map<String, dynamic> row) {
    ModelCapabilities caps = const ModelCapabilities();
    final capsRaw = row['capabilities'] as String?;
    if (capsRaw != null && capsRaw.isNotEmpty) {
      try {
        caps = ModelCapabilities.fromJson(
          jsonDecode(capsRaw) as Map<String, dynamic>,
        );
      } catch (_) {}
    }

    Map<String, dynamic>? meta;
    final metaRaw = row['rawMetadata'] as String?;
    if (metaRaw != null && metaRaw.isNotEmpty) {
      try {
        meta = jsonDecode(metaRaw) as Map<String, dynamic>;
      } catch (_) {}
    }

    return ModelInfo(
      providerId: row['providerId'] as String,
      modelId: row['modelId'] as String,
      displayName: row['displayName'] as String,
      contextWindow: row['contextWindow'] as int?,
      inputPricePer1M: (row['inputPricePer1M'] as num?)?.toDouble(),
      outputPricePer1M: (row['outputPricePer1M'] as num?)?.toDouble(),
      capabilities: caps,
      discoverySource: ModelDiscoverySource.values.firstWhere(
        (e) => e.name == row['discoverySource'],
        orElse: () => ModelDiscoverySource.cached,
      ),
      lastDiscoveredAt: row['lastDiscoveredAt'] != null
          ? DateTime.tryParse(row['lastDiscoveredAt'] as String)
          : null,
      lastVerifiedAt: row['lastVerifiedAt'] != null
          ? DateTime.tryParse(row['lastVerifiedAt'] as String)
          : null,
      availability: ModelAvailability.values.firstWhere(
        (e) => e.name == row['availability'],
        orElse: () => ModelAvailability.unknown,
      ),
      isFavorite: (row['isFavorite'] as int?) == 1,
      rawMetadata: meta,
    );
  }

  // ── JSON serialisation (export/import) ────────────────────────────────────

  Map<String, dynamic> toJson() => {
    'providerId': providerId,
    'modelId': modelId,
    'displayName': displayName,
    'contextWindow': contextWindow,
    'inputPricePer1M': inputPricePer1M,
    'outputPricePer1M': outputPricePer1M,
    'capabilities': capabilities.toJson(),
    'discoverySource': discoverySource.name,
    'lastDiscoveredAt': lastDiscoveredAt?.toIso8601String(),
    'lastVerifiedAt': lastVerifiedAt?.toIso8601String(),
    'availability': availability.name,
    'isFavorite': isFavorite,
  };

  factory ModelInfo.fromJson(Map<String, dynamic> json) {
    ModelCapabilities caps = const ModelCapabilities();
    final capsRaw = json['capabilities'];
    if (capsRaw is Map<String, dynamic>) {
      try {
        caps = ModelCapabilities.fromJson(capsRaw);
      } catch (_) {}
    }

    return ModelInfo(
      providerId: json['providerId'] as String? ?? '',
      modelId: json['modelId'] as String? ?? json['id'] as String? ?? '',
      displayName:
          (json['displayName'] ??
                  json['name'] ??
                  json['modelId'] ??
                  json['id'] ??
                  '')
              as String,
      contextWindow:
          json['contextWindow'] as int? ?? json['context_length'] as int?,
      inputPricePer1M: (json['inputPricePer1M'] as num?)?.toDouble(),
      outputPricePer1M: (json['outputPricePer1M'] as num?)?.toDouble(),
      capabilities: caps,
      discoverySource: ModelDiscoverySource.values.firstWhere(
        (e) => e.name == json['discoverySource'],
        orElse: () => ModelDiscoverySource.dynamic,
      ),
      lastDiscoveredAt: json['lastDiscoveredAt'] != null
          ? DateTime.tryParse(json['lastDiscoveredAt'] as String)
          : null,
      lastVerifiedAt: json['lastVerifiedAt'] != null
          ? DateTime.tryParse(json['lastVerifiedAt'] as String)
          : null,
      availability: ModelAvailability.values.firstWhere(
        (e) => e.name == json['availability'],
        orElse: () => ModelAvailability.available,
      ),
      isFavorite: (json['isFavorite'] as bool?) ?? false,
    );
  }
}
