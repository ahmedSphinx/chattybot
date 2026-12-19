import 'dart:convert';

/// The type of connector.
enum ConnectorType {
  /// GitHub read-only connector.
  github,

  /// Extension point for future connectors.
  custom,
}

/// A configured external connector (e.g. GitHub, Google Drive).
///
/// Security rules:
///   - No tokens or secrets are stored here.
///   - Authentication state is tracked by [isConnected] only.
///   - Actual tokens live in [OAuthService] / `flutter_secure_storage`.
///   - [metadata] must never contain secrets.
class ConnectorDefinition {
  /// Stable UUID.
  final String id;

  /// User-visible connector name.
  final String name;

  /// The type of connector.
  final ConnectorType type;

  /// Authentication type (typically [AuthType.oauth]).
  final String authType;

  /// Whether this connector is enabled for context injection.
  final bool isEnabled;

  /// Whether the user has completed authentication.
  final bool isConnected;

  /// Free-form metadata (OAuth scopes, base URL overrides, etc.).
  /// Never contains secrets.
  final Map<String, dynamic>? metadata;

  /// When this connector was added.
  final DateTime createdAt;

  /// When this connector was last updated.
  final DateTime updatedAt;

  const ConnectorDefinition({
    required this.id,
    required this.name,
    required this.type,
    required this.authType,
    this.isEnabled = true,
    this.isConnected = false,
    this.metadata,
    required this.createdAt,
    required this.updatedAt,
  });

  ConnectorDefinition copyWith({
    String? id,
    String? name,
    ConnectorType? type,
    String? authType,
    bool? isEnabled,
    bool? isConnected,
    Map<String, dynamic>? metadata,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return ConnectorDefinition(
      id: id ?? this.id,
      name: name ?? this.name,
      type: type ?? this.type,
      authType: authType ?? this.authType,
      isEnabled: isEnabled ?? this.isEnabled,
      isConnected: isConnected ?? this.isConnected,
      metadata: metadata ?? this.metadata,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Map<String, dynamic> toDb() => {
        'id': id,
        'name': name,
        'type': type.name,
        'authType': authType,
        'isEnabled': isEnabled ? 1 : 0,
        'isConnected': isConnected ? 1 : 0,
        'metadata': metadata != null ? jsonEncode(metadata) : null,
        'createdAt': createdAt.toIso8601String(),
        'updatedAt': updatedAt.toIso8601String(),
      };

  factory ConnectorDefinition.fromDb(Map<String, dynamic> row) {
    Map<String, dynamic>? meta;
    final raw = row['metadata'] as String?;
    if (raw != null && raw.isNotEmpty) {
      try {
        meta = Map<String, dynamic>.from(jsonDecode(raw) as Map);
      } catch (_) {}
    }
    return ConnectorDefinition(
      id: row['id'] as String,
      name: row['name'] as String,
      type: ConnectorType.values.firstWhere(
        (e) => e.name == row['type'],
        orElse: () => ConnectorType.custom,
      ),
      authType: row['authType'] as String,
      isEnabled: (row['isEnabled'] as int?) == 1,
      isConnected: (row['isConnected'] as int?) == 1,
      metadata: meta,
      createdAt: DateTime.parse(row['createdAt'] as String),
      updatedAt: DateTime.parse(row['updatedAt'] as String),
    );
  }

  @override
  String toString() =>
      'ConnectorDefinition(id=$id, name=$name, type=${type.name}, '
      'connected=$isConnected)';
}

/// Context snippet produced by a connector for injection into the model.
///
/// Only injected when the user has explicitly enabled the connector for
/// the active conversation/project. Never injected automatically.
class ConnectorContextSnippet {
  /// The connector that produced this snippet.
  final String connectorId;

  /// The connector's display name.
  final String connectorName;

  /// The context content to inject.
  final String content;

  /// When this snippet was fetched.
  final DateTime fetchedAt;

  const ConnectorContextSnippet({
    required this.connectorId,
    required this.connectorName,
    required this.content,
    required this.fetchedAt,
  });

  /// Whether this snippet is stale (older than [maxAge]).
  bool isStale(Duration maxAge) =>
      DateTime.now().toUtc().difference(fetchedAt) > maxAge;
}
