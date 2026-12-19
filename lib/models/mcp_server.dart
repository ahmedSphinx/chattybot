import 'dart:convert';

/// Phase 8 — MCP (Model Context Protocol) server definition.
///
/// Represents a configured MCP server that can be connected to discover
/// and invoke tools via the HTTP/SSE transport.
///
/// Security rules:
///   - [baseUrl] must use HTTPS in production.
///   - No secrets are stored here — authentication is handled externally.
///   - [metadata] must never carry tokens or credentials.
class McpServerDefinition {
  /// Stable UUID.
  final String id;

  /// User-visible name for this server.
  final String name;

  /// The base URL of the MCP server (HTTP/SSE transport).
  final String baseUrl;

  /// Whether this server is enabled for tool registration.
  final bool isEnabled;

  /// When this server definition was created.
  final DateTime createdAt;

  /// When this server definition was last updated.
  final DateTime updatedAt;

  /// Optional free-form metadata (display hints, tags, etc.).
  /// Never contains secrets.
  final Map<String, dynamic>? metadata;

  const McpServerDefinition({
    required this.id,
    required this.name,
    required this.baseUrl,
    this.isEnabled = true,
    required this.createdAt,
    required this.updatedAt,
    this.metadata,
  });

  McpServerDefinition copyWith({
    String? id,
    String? name,
    String? baseUrl,
    bool? isEnabled,
    DateTime? createdAt,
    DateTime? updatedAt,
    Map<String, dynamic>? metadata,
  }) {
    return McpServerDefinition(
      id: id ?? this.id,
      name: name ?? this.name,
      baseUrl: baseUrl ?? this.baseUrl,
      isEnabled: isEnabled ?? this.isEnabled,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      metadata: metadata ?? this.metadata,
    );
  }

  Map<String, dynamic> toDb() => {
        'id': id,
        'name': name,
        'baseUrl': baseUrl,
        'isEnabled': isEnabled ? 1 : 0,
        'createdAt': createdAt.toIso8601String(),
        'updatedAt': updatedAt.toIso8601String(),
        'metadata': metadata != null ? jsonEncode(metadata) : null,
      };

  factory McpServerDefinition.fromDb(Map<String, dynamic> row) {
    Map<String, dynamic>? meta;
    final raw = row['metadata'] as String?;
    if (raw != null && raw.isNotEmpty) {
      try {
        meta = Map<String, dynamic>.from(jsonDecode(raw) as Map);
      } catch (_) {}
    }
    return McpServerDefinition(
      id: row['id'] as String,
      name: row['name'] as String,
      baseUrl: row['baseUrl'] as String,
      isEnabled: (row['isEnabled'] as int?) == 1,
      createdAt: DateTime.parse(row['createdAt'] as String),
      updatedAt: DateTime.parse(row['updatedAt'] as String),
      metadata: meta,
    );
  }

  @override
  String toString() =>
      'McpServerDefinition(id=$id, name=$name, enabled=$isEnabled)';
}

/// A tool discovered from an MCP server during initialization.
class McpToolDefinition {
  /// Tool name as reported by the MCP server.
  final String name;

  /// Human-readable description.
  final String description;

  /// JSON Schema for the tool's input parameters.
  final Map<String, dynamic> inputSchema;

  /// The ID of the MCP server that owns this tool.
  final String serverId;

  const McpToolDefinition({
    required this.name,
    required this.description,
    required this.inputSchema,
    required this.serverId,
  });

  factory McpToolDefinition.fromJson(
    Map<String, dynamic> json,
    String serverId,
  ) =>
      McpToolDefinition(
        name: json['name'] as String,
        description: json['description'] as String? ?? '',
        inputSchema: json['inputSchema'] != null
            ? Map<String, dynamic>.from(json['inputSchema'] as Map)
            : {'type': 'object', 'properties': {}},
        serverId: serverId,
      );

  @override
  String toString() => 'McpToolDefinition(name=$name, server=$serverId)';
}

/// The result of invoking an MCP tool.
class McpToolResult {
  /// Whether the invocation succeeded.
  final bool isSuccess;

  /// Text content returned by the tool.
  final String output;

  /// Error message when [isSuccess] is false.
  final String? errorMessage;

  const McpToolResult({
    required this.isSuccess,
    required this.output,
    this.errorMessage,
  });

  factory McpToolResult.success(String output) =>
      McpToolResult(isSuccess: true, output: output);

  factory McpToolResult.failure(String error) =>
      McpToolResult(isSuccess: false, output: '', errorMessage: error);
}
