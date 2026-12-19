class Conversation {
  final String id;
  final String? title;
  final DateTime createdAt;
  final DateTime updatedAt;

  /// Optional system-level instruction applied to every message in this
  /// conversation. When non-null and non-empty, [ContextComposer] prepends a
  /// system [ChatMessage] before the conversation context on every request.
  ///
  /// Added in schema v3 (Phase 0).
  final String? systemPrompt;

  /// Optional project this conversation belongs to.
  ///
  /// Null means this is a global conversation, unaffected by any project
  /// context. When set, [ContextComposer] injects the project instructions.
  ///
  /// Added in schema v7 (Phase 5).
  final String? projectId;

  const Conversation({
    required this.id,
    this.title,
    required this.createdAt,
    required this.updatedAt,
    this.systemPrompt,
    this.projectId,
  });

  Conversation copyWith({
    String? id,
    String? title,
    DateTime? createdAt,
    DateTime? updatedAt,
    Object? systemPrompt = _unset,
    Object? projectId = _unset,
  }) {
    return Conversation(
      id: id ?? this.id,
      title: title ?? this.title,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      systemPrompt: systemPrompt == _unset
          ? this.systemPrompt
          : systemPrompt as String?,
      projectId: projectId == _unset ? this.projectId : projectId as String?,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'createdAt': createdAt.toIso8601String(),
    'updatedAt': updatedAt.toIso8601String(),
    if (systemPrompt != null) 'systemPrompt': systemPrompt,
    if (projectId != null) 'projectId': projectId,
  };

  factory Conversation.fromJson(Map<String, dynamic> json) => Conversation(
    id: json['id'] as String,
    title: json['title'] as String?,
    createdAt: DateTime.parse(json['createdAt'] as String),
    updatedAt: DateTime.parse(json['updatedAt'] as String),
    systemPrompt: json['systemPrompt'] as String?,
    projectId: json['projectId'] as String?,
  );

  /// Convert from a SQLite row map.
  factory Conversation.fromDb(Map<String, dynamic> row) =>
      Conversation.fromJson(row);

  /// Convert to a SQLite-compatible map.
  Map<String, dynamic> toDb() => {
    'id': id,
    'title': title,
    'createdAt': createdAt.toIso8601String(),
    'updatedAt': updatedAt.toIso8601String(),
    'systemPrompt': systemPrompt,
    'projectId': projectId,
  };
}

/// Sentinel object used by [Conversation.copyWith] to distinguish between
/// "caller passed null to clear a nullable field" and "caller omitted the field".
const Object _unset = Object();
