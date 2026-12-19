/// Phase 5 — Memory model
///
/// A Memory is a small, explicitly user-controlled piece of persistent context.
///
/// Design rules:
///   - Memory is NEVER created automatically from conversation history.
///   - Every memory must be explicitly created by the user or confirmed
///     by the user from an assistant suggestion.
///   - Disabled memory is excluded from context injection.
///   - Deleted memory is permanently excluded (soft-deleted in DB).
///   - Memory cannot grant Tool Engine permissions.
///   - Content is bounded; oversized content is rejected.
library;

/// How a memory entry was originally created.
enum MemorySource {
  /// User typed it explicitly ("remember that...").
  explicit,

  /// User confirmed a suggestion from the assistant.
  assistantSuggestion,

  /// User saved it from the memory management UI.
  userSaved,
}

/// A single persistent memory entry.
///
/// Memories are stored in the `memories` table and injected into the context
/// composition layer by [ContextComposer] when [isEnabled] is true and the
/// global memory setting is on.
class Memory {
  /// Stable UUID — never changes.
  final String id;

  /// The memory content — what the model will see.
  /// Bounded to [MemoryLimits.maxContentLength].
  final String content;

  /// How this memory was created.
  final MemorySource source;

  /// When this memory was created.
  final DateTime createdAt;

  /// When this memory was last edited.
  final DateTime updatedAt;

  /// Whether this memory is currently injected into context.
  /// Disabled memories remain stored but are excluded from requests.
  final bool isEnabled;

  const Memory({
    required this.id,
    required this.content,
    required this.source,
    required this.createdAt,
    required this.updatedAt,
    this.isEnabled = true,
  });

  // ── Convenience getters ───────────────────────────────────────────────────

  bool get isDisabled => !isEnabled;

  // ── copyWith ──────────────────────────────────────────────────────────────

  Memory copyWith({
    String? id,
    String? content,
    MemorySource? source,
    DateTime? createdAt,
    DateTime? updatedAt,
    bool? isEnabled,
  }) {
    return Memory(
      id: id ?? this.id,
      content: content ?? this.content,
      source: source ?? this.source,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      isEnabled: isEnabled ?? this.isEnabled,
    );
  }

  // ── DB persistence ────────────────────────────────────────────────────────

  Map<String, dynamic> toDb() => {
        'id': id,
        'content': content,
        'source': source.name,
        'createdAt': createdAt.toIso8601String(),
        'updatedAt': updatedAt.toIso8601String(),
        'isEnabled': isEnabled ? 1 : 0,
      };

  factory Memory.fromDb(Map<String, dynamic> row) => Memory(
        id: row['id'] as String,
        content: row['content'] as String,
        source: MemorySource.values.firstWhere(
          (e) => e.name == row['source'],
          orElse: () => MemorySource.userSaved,
        ),
        createdAt: DateTime.parse(row['createdAt'] as String),
        updatedAt: DateTime.parse(row['updatedAt'] as String),
        isEnabled: (row['isEnabled'] as int?) == 1,
      );

  // ── JSON ──────────────────────────────────────────────────────────────────

  Map<String, dynamic> toJson() => {
        'id': id,
        'content': content,
        'source': source.name,
        'createdAt': createdAt.toIso8601String(),
        'updatedAt': updatedAt.toIso8601String(),
        'isEnabled': isEnabled,
      };

  factory Memory.fromJson(Map<String, dynamic> json) => Memory(
        id: json['id'] as String,
        content: json['content'] as String,
        source: MemorySource.values.firstWhere(
          (e) => e.name == json['source'],
          orElse: () => MemorySource.userSaved,
        ),
        createdAt: DateTime.parse(json['createdAt'] as String),
        updatedAt: DateTime.parse(json['updatedAt'] as String),
        isEnabled: json['isEnabled'] as bool? ?? true,
      );

  @override
  String toString() =>
      'Memory(id=$id, enabled=$isEnabled, ${content.length} chars)';
}

// ══════════════════════════════════════════════════════════════════════════
// VALIDATION LIMITS
// ══════════════════════════════════════════════════════════════════════════

/// Content limits for Memory fields.
class MemoryLimits {
  const MemoryLimits._();

  /// Maximum content length in characters.
  /// Keeps memories concise; prevents context bloat.
  static const int maxContentLength = 500;

  /// Maximum total memory content injected per request in characters.
  /// Prevents memory from crowding out conversation history.
  static const int maxTotalInjectedChars = 4000;

  /// Maximum number of enabled memories per user.
  static const int maxEnabledMemories = 100;
}
