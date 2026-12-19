import 'dart:convert';

/// The lifecycle state of a project.
///
/// Transitions:
///   active → archived
///   archived → active   (reactivate)
///   active → deleted    (soft delete — data retained)
enum ProjectStatus {
  /// Normal working state.
  active,

  /// Archived — hidden from main list but data preserved.
  archived,

  /// Soft-deleted — excluded from all queries.
  deleted,
}

/// A persistent AI workspace.
///
/// A Project groups related conversations, files (Attachments), and Artifacts
/// under a single persistent context. It carries optional instructions that
/// are injected into the context composition layer for every conversation
/// within the project.
///
/// Design rules:
///   - Projects reference Attachments and Artifacts via join tables.
///     They do NOT duplicate file or artifact storage.
///   - Deleting/archiving a project does NOT delete conversations,
///     attachments, or artifacts. Only relationships are removed.
///   - A Conversation belongs to at most ONE project (nullable projectId).
///   - Project instructions enter the model via ContextComposer, never
///     by direct string concatenation in widgets.
///   - Metadata is free-form JSON; never used for permission decisions.
class Project {
  /// Stable UUID — never changes.
  final String id;

  /// User-visible workspace name.
  final String name;

  /// Optional longer description shown in the project detail view.
  final String? description;

  /// Persistent instructions injected into the context composition layer
  /// for every request made within this project.
  /// Null or empty means no project-level instructions.
  final String? instructions;

  /// Current lifecycle state.
  final ProjectStatus status;

  /// When this project was created.
  final DateTime createdAt;

  /// When any project property was last modified.
  final DateTime updatedAt;

  /// Free-form metadata (icon colour, pinned state, etc.).
  /// Never used for security decisions or permission grants.
  final Map<String, dynamic>? metadata;

  const Project({
    required this.id,
    required this.name,
    this.description,
    this.instructions,
    required this.status,
    required this.createdAt,
    required this.updatedAt,
    this.metadata,
  });

  // ── Convenience getters ───────────────────────────────────────────────────

  bool get isActive => status == ProjectStatus.active;
  bool get isArchived => status == ProjectStatus.archived;
  bool get isDeleted => status == ProjectStatus.deleted;

  /// True when this project has non-empty instructions to inject.
  bool get hasInstructions =>
      instructions != null && instructions!.trim().isNotEmpty;

  // ── copyWith ──────────────────────────────────────────────────────────────

  Project copyWith({
    String? id,
    String? name,
    String? description,
    String? instructions,
    ProjectStatus? status,
    DateTime? createdAt,
    DateTime? updatedAt,
    Map<String, dynamic>? metadata,
  }) {
    return Project(
      id: id ?? this.id,
      name: name ?? this.name,
      description: description ?? this.description,
      instructions: instructions ?? this.instructions,
      status: status ?? this.status,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      metadata: metadata ?? this.metadata,
    );
  }

  // ── DB persistence ────────────────────────────────────────────────────────

  Map<String, dynamic> toDb() => {
        'id': id,
        'name': name,
        'description': description,
        'instructions': instructions,
        'status': status.name,
        'createdAt': createdAt.toIso8601String(),
        'updatedAt': updatedAt.toIso8601String(),
        'metadata': metadata != null ? jsonEncode(metadata) : null,
      };

  factory Project.fromDb(Map<String, dynamic> row) {
    Map<String, dynamic>? meta;
    final metaRaw = row['metadata'] as String?;
    if (metaRaw != null && metaRaw.isNotEmpty) {
      try {
        meta = Map<String, dynamic>.from(jsonDecode(metaRaw) as Map);
      } catch (_) {}
    }

    return Project(
      id: row['id'] as String,
      name: row['name'] as String,
      description: row['description'] as String?,
      instructions: row['instructions'] as String?,
      status: ProjectStatus.values.firstWhere(
        (e) => e.name == row['status'],
        orElse: () => ProjectStatus.active,
      ),
      createdAt: DateTime.parse(row['createdAt'] as String),
      updatedAt: DateTime.parse(row['updatedAt'] as String),
      metadata: meta,
    );
  }

  // ── JSON (export) ─────────────────────────────────────────────────────────

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        if (description != null) 'description': description,
        if (instructions != null) 'instructions': instructions,
        'status': status.name,
        'createdAt': createdAt.toIso8601String(),
        'updatedAt': updatedAt.toIso8601String(),
        if (metadata != null) 'metadata': metadata,
      };

  factory Project.fromJson(Map<String, dynamic> json) => Project(
        id: json['id'] as String,
        name: json['name'] as String,
        description: json['description'] as String?,
        instructions: json['instructions'] as String?,
        status: ProjectStatus.values.firstWhere(
          (e) => e.name == json['status'],
          orElse: () => ProjectStatus.active,
        ),
        createdAt: DateTime.parse(json['createdAt'] as String),
        updatedAt: DateTime.parse(json['updatedAt'] as String),
        metadata: json['metadata'] != null
            ? Map<String, dynamic>.from(json['metadata'] as Map)
            : null,
      );

  @override
  String toString() =>
      'Project(id=$id, name=$name, status=${status.name})';
}

// ══════════════════════════════════════════════════════════════════════════
// PROJECT FILE REFERENCE
// ══════════════════════════════════════════════════════════════════════════

/// A reference from a Project to an Attachment (project file).
///
/// This is a relationship record only — it does NOT own the attachment.
/// Removing a [ProjectFile] does NOT delete the underlying [Attachment].
class ProjectFile {
  /// The project that holds this file.
  final String projectId;

  /// The attachment ID referenced by this project.
  final String attachmentId;

  /// When this file was added to the project.
  final DateTime addedAt;

  /// Optional display label (overrides attachment fileName in project UI).
  final String? label;

  const ProjectFile({
    required this.projectId,
    required this.attachmentId,
    required this.addedAt,
    this.label,
  });

  Map<String, dynamic> toDb() => {
        'projectId': projectId,
        'attachmentId': attachmentId,
        'addedAt': addedAt.toIso8601String(),
        'label': label,
      };

  factory ProjectFile.fromDb(Map<String, dynamic> row) => ProjectFile(
        projectId: row['projectId'] as String,
        attachmentId: row['attachmentId'] as String,
        addedAt: DateTime.parse(row['addedAt'] as String),
        label: row['label'] as String?,
      );
}

// ══════════════════════════════════════════════════════════════════════════
// PROJECT ARTIFACT REFERENCE
// ══════════════════════════════════════════════════════════════════════════

/// A reference from a Project to an Artifact.
///
/// This is a relationship record only — it does NOT own the artifact.
/// Removing a [ProjectArtifact] does NOT delete the underlying [Artifact].
class ProjectArtifact {
  /// The project that holds this artifact reference.
  final String projectId;

  /// The artifact ID referenced by this project.
  final String artifactId;

  /// When this artifact was linked to the project.
  final DateTime addedAt;

  const ProjectArtifact({
    required this.projectId,
    required this.artifactId,
    required this.addedAt,
  });

  Map<String, dynamic> toDb() => {
        'projectId': projectId,
        'artifactId': artifactId,
        'addedAt': addedAt.toIso8601String(),
      };

  factory ProjectArtifact.fromDb(Map<String, dynamic> row) => ProjectArtifact(
        projectId: row['projectId'] as String,
        artifactId: row['artifactId'] as String,
        addedAt: DateTime.parse(row['addedAt'] as String),
      );
}

// ══════════════════════════════════════════════════════════════════════════
// VALIDATION
// ══════════════════════════════════════════════════════════════════════════

/// Content limits for Project fields.
class ProjectLimits {
  const ProjectLimits._();

  /// Maximum project name length in characters.
  static const int maxNameLength = 100;

  /// Maximum description length in characters.
  static const int maxDescriptionLength = 500;

  /// Maximum instructions length in characters.
  static const int maxInstructionsLength = 4000;

  /// Maximum metadata JSON size in characters.
  static const int maxMetadataLength = 2000;
}
