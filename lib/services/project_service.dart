import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';

import '../models/attachment.dart';
import '../models/artifact.dart';
import '../models/conversation.dart';
import '../models/project.dart';
import 'database_service.dart';

/// Service for managing Projects and their relationships.
///
/// Responsibilities:
///   - Create / read / update / archive / delete projects
///   - Manage project ↔ conversation assignment
///   - Manage project ↔ attachment (file) relationships
///   - Manage project ↔ artifact relationships
///
/// Safety guarantees:
///   - Deleting/archiving a project NEVER deletes conversations,
///     attachments, or artifacts — only relationships are removed.
///   - Removing a file/artifact link NEVER deletes the underlying record.
///   - Hard delete is transactional; partial failures leave DB consistent.
///
/// Validation:
///   - All user-supplied strings are trimmed and length-checked before
///     persistence.
class ProjectService {
  ProjectService._();
  static final ProjectService instance = ProjectService._();

  final _uuid = const Uuid();
  final _db = DatabaseService.instance;

  // ══════════════════════════════════════════════════════════════════════════
  // CREATE / READ / UPDATE
  // ══════════════════════════════════════════════════════════════════════════

  /// Creates a new active project.
  ///
  /// Throws [ArgumentError] on validation failure.
  Future<Project> createProject({
    required String name,
    String? description,
    String? instructions,
    Map<String, dynamic>? metadata,
  }) async {
    final sanitizedName = _validateName(name);
    final sanitizedDesc = _validateDescription(description);
    final sanitizedInstructions = _validateInstructions(instructions);

    final now = DateTime.now().toUtc();
    final project = Project(
      id: _uuid.v4(),
      name: sanitizedName,
      description: sanitizedDesc,
      instructions: sanitizedInstructions,
      status: ProjectStatus.active,
      createdAt: now,
      updatedAt: now,
      metadata: metadata,
    );

    await _db.insertProject(project.toDb());
    debugPrint('ProjectService: created project ${project.id} "${project.name}"');
    return project;
  }

  /// Retrieves a project by ID. Returns null if not found or deleted.
  Future<Project?> getProject(String id) async {
    final row = await _db.getProject(id);
    if (row == null) return null;
    final p = Project.fromDb(row);
    return p.isDeleted ? null : p;
  }

  /// Returns all active projects (status = active).
  Future<List<Project>> getActiveProjects() async {
    final rows = await _db.getActiveProjects();
    return rows
        .map(Project.fromDb)
        .where((p) => p.isActive)
        .toList();
  }

  /// Returns active + archived projects (excludes deleted).
  Future<List<Project>> getAllVisibleProjects() async {
    final rows = await _db.getAllVisibleProjects();
    return rows.map(Project.fromDb).toList();
  }

  /// Updates project name, description, and/or instructions.
  ///
  /// Throws [ArgumentError] on validation failure.
  Future<Project> updateProject(
    String id, {
    String? name,
    String? description,
    String? instructions,
    Map<String, dynamic>? metadata,
  }) async {
    final existing = await getProject(id);
    if (existing == null) throw ArgumentError('Project $id not found');

    final updated = existing.copyWith(
      name: name != null ? _validateName(name) : null,
      description: description != null ? _validateDescription(description) : null,
      instructions: instructions != null ? _validateInstructions(instructions) : null,
      metadata: metadata,
      updatedAt: DateTime.now().toUtc(),
    );

    await _db.updateProject(updated.toDb());
    return updated;
  }

  /// Archives a project (hidden from main list, data preserved).
  Future<Project> archiveProject(String id) async {
    final existing = await getProject(id);
    if (existing == null) throw ArgumentError('Project $id not found');

    final archived = existing.copyWith(
      status: ProjectStatus.archived,
      updatedAt: DateTime.now().toUtc(),
    );
    await _db.updateProject(archived.toDb());
    debugPrint('ProjectService: archived project $id');
    return archived;
  }

  /// Reactivates an archived project.
  Future<Project> unarchiveProject(String id) async {
    final row = await _db.getProject(id);
    if (row == null) throw ArgumentError('Project $id not found');
    final existing = Project.fromDb(row);

    final active = existing.copyWith(
      status: ProjectStatus.active,
      updatedAt: DateTime.now().toUtc(),
    );
    await _db.updateProject(active.toDb());
    return active;
  }

  /// Soft-deletes a project (marks as deleted, data preserved in DB).
  ///
  /// Conversations are un-assigned (projectId set to null) but NOT deleted.
  /// File and artifact relationships are removed but underlying records kept.
  Future<void> deleteProject(String id) async {
    final existing = await getProject(id);
    if (existing == null) return; // already deleted or not found

    final deleted = existing.copyWith(
      status: ProjectStatus.deleted,
      updatedAt: DateTime.now().toUtc(),
    );
    // Un-assign conversations first (within the update call the relationships
    // are handled by the permanent delete path below).
    await _db.transaction((txn) async {
      // Un-assign conversations.
      await txn.execute(
        'UPDATE conversations SET projectId = NULL WHERE projectId = ?',
        [id],
      );
      // Remove file relationships.
      await txn.delete('project_files', where: 'projectId = ?', whereArgs: [id]);
      // Remove artifact relationships.
      await txn.delete('project_artifacts', where: 'projectId = ?', whereArgs: [id]);
      // Mark as deleted.
      await txn.update(
        'projects',
        deleted.toDb(),
        where: 'id = ?',
        whereArgs: [id],
      );
    });
    debugPrint('ProjectService: soft-deleted project $id');
  }

  /// Permanently removes a project and all relationships from the DB.
  ///
  /// Conversations, attachments, and artifacts are NOT deleted.
  Future<void> deleteProjectPermanently(String id) async {
    await _db.deleteProjectPermanently(id);
    debugPrint('ProjectService: permanently deleted project $id');
  }

  // ══════════════════════════════════════════════════════════════════════════
  // PROJECT ↔ CONVERSATION
  // ══════════════════════════════════════════════════════════════════════════

  /// Assigns a conversation to a project.
  ///
  /// The conversation must already exist. Setting [projectId] to null
  /// removes it from any project (makes it a global conversation).
  Future<void> assignConversation(
    String conversationId,
    String? projectId,
  ) async {
    if (projectId != null) {
      // Verify the project exists and is not deleted.
      final project = await getProject(projectId);
      if (project == null) {
        throw ArgumentError('Project $projectId not found or deleted');
      }
    }
    await _db.setConversationProject(conversationId, projectId);
    debugPrint(
      'ProjectService: assigned conversation $conversationId → project $projectId',
    );
  }

  /// Returns all conversations belonging to a project.
  Future<List<Conversation>> getProjectConversations(
    String projectId,
  ) async {
    final rows = await _db.getConversationsForProject(projectId);
    return rows.map(Conversation.fromDb).toList();
  }

  // ══════════════════════════════════════════════════════════════════════════
  // PROJECT ↔ FILES (Attachments)
  // ══════════════════════════════════════════════════════════════════════════

  /// Adds an existing attachment as a project file.
  ///
  /// Does NOT create or copy the attachment — reuses the existing record.
  /// Does NOT automatically inject this file into every request.
  Future<void> addProjectFile(
    String projectId,
    String attachmentId, {
    String? label,
  }) async {
    final project = await getProject(projectId);
    if (project == null) throw ArgumentError('Project $projectId not found');

    final row = ProjectFile(
      projectId: projectId,
      attachmentId: attachmentId,
      addedAt: DateTime.now().toUtc(),
      label: label,
    ).toDb();

    await _db.addProjectFile(row);
  }

  /// Removes an attachment from a project.
  ///
  /// Does NOT delete the underlying attachment.
  Future<void> removeProjectFile(
    String projectId,
    String attachmentId,
  ) async {
    await _db.removeProjectFile(projectId, attachmentId);
  }

  /// Returns all attachments linked to a project.
  Future<List<Attachment>> getProjectFiles(String projectId) async {
    final rows = await _db.getProjectFiles(projectId);
    // The JOIN returns attachment columns plus _pf_addedAt/_pf_label —
    // Attachment.fromDb ignores unknown columns safely.
    return rows.map(Attachment.fromDb).toList();
  }

  /// Returns only the attachment IDs for a project (lightweight).
  Future<List<String>> getProjectFileIds(String projectId) async {
    return _db.getProjectFileIds(projectId);
  }

  // ══════════════════════════════════════════════════════════════════════════
  // PROJECT ↔ ARTIFACTS
  // ══════════════════════════════════════════════════════════════════════════

  /// Links an existing artifact to a project.
  ///
  /// Does NOT duplicate artifact storage. Does NOT change artifact ownership.
  Future<void> addProjectArtifact(
    String projectId,
    String artifactId,
  ) async {
    final project = await getProject(projectId);
    if (project == null) throw ArgumentError('Project $projectId not found');

    final row = ProjectArtifact(
      projectId: projectId,
      artifactId: artifactId,
      addedAt: DateTime.now().toUtc(),
    ).toDb();

    await _db.addProjectArtifact(row);
  }

  /// Unlinks an artifact from a project.
  ///
  /// Does NOT delete the underlying artifact or any of its versions.
  Future<void> removeProjectArtifact(
    String projectId,
    String artifactId,
  ) async {
    await _db.removeProjectArtifact(projectId, artifactId);
  }

  /// Returns all artifacts linked to a project (excluding deleted artifacts).
  Future<List<Artifact>> getProjectArtifacts(String projectId) async {
    final rows = await _db.getProjectArtifacts(projectId);
    return rows.map(Artifact.fromDb).toList();
  }

  // ══════════════════════════════════════════════════════════════════════════
  // VALIDATION
  // ══════════════════════════════════════════════════════════════════════════

  String _validateName(String name) {
    final s = name.trim();
    if (s.isEmpty) throw ArgumentError('Project name cannot be empty');
    if (s.length > ProjectLimits.maxNameLength) {
      throw ArgumentError(
        'Project name exceeds ${ProjectLimits.maxNameLength} characters',
      );
    }
    return s;
  }

  String? _validateDescription(String? desc) {
    if (desc == null) return null;
    final s = desc.trim();
    if (s.isEmpty) return null;
    if (s.length > ProjectLimits.maxDescriptionLength) {
      throw ArgumentError(
        'Project description exceeds ${ProjectLimits.maxDescriptionLength} characters',
      );
    }
    return s;
  }

  String? _validateInstructions(String? instructions) {
    if (instructions == null) return null;
    final s = instructions.trim();
    if (s.isEmpty) return null;
    if (s.length > ProjectLimits.maxInstructionsLength) {
      throw ArgumentError(
        'Project instructions exceed ${ProjectLimits.maxInstructionsLength} characters',
      );
    }
    return s;
  }
}
