import 'package:flutter/foundation.dart';

import '../models/attachment.dart';
import '../models/artifact.dart';
import '../models/conversation.dart';
import '../models/project.dart';
import '../services/project_service.dart';

/// State management for the Projects feature.
///
/// Follows the existing ChangeNotifier pattern used by ChatProvider,
/// CredentialProvider, ModelCatalogProvider, and ArtifactProvider.
///
/// Responsibilities:
///   - Project list (active + archived)
///   - Currently open project detail (conversations, files, artifacts)
///   - Create / rename / archive / delete operations
///   - Conversation assignment
///   - File / artifact link management
///   - Loading and error states
class ProjectProvider extends ChangeNotifier {
  final _svc = ProjectService.instance;

  // ── Project list ──────────────────────────────────────────────────────────

  List<Project> _projects = [];
  bool _isLoading = false;
  String? _errorMessage;

  List<Project> get projects => List.unmodifiable(_projects);
  List<Project> get activeProjects =>
      _projects.where((p) => p.isActive).toList();
  List<Project> get archivedProjects =>
      _projects.where((p) => p.isArchived).toList();
  bool get isLoading => _isLoading;
  String? get errorMessage => _errorMessage;

  // ── Open project detail ───────────────────────────────────────────────────

  Project? _openProject;
  List<Conversation> _projectConversations = [];
  List<Attachment> _projectFiles = [];
  List<Artifact> _projectArtifacts = [];
  bool _isDetailLoading = false;

  Project? get openProject => _openProject;
  bool get hasOpenProject => _openProject != null;
  List<Conversation> get projectConversations =>
      List.unmodifiable(_projectConversations);
  List<Attachment> get projectFiles => List.unmodifiable(_projectFiles);
  List<Artifact> get projectArtifacts => List.unmodifiable(_projectArtifacts);
  bool get isDetailLoading => _isDetailLoading;

  // ══════════════════════════════════════════════════════════════════════════
  // LOAD
  // ══════════════════════════════════════════════════════════════════════════

  /// Loads all visible projects (active + archived).
  Future<void> loadProjects() async {
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    try {
      _projects = await _svc.getAllVisibleProjects();
    } catch (e) {
      _errorMessage = 'Failed to load projects: $e';
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  /// Opens a project and loads its conversations, files, and artifacts.
  Future<void> openProjectById(String projectId) async {
    _isDetailLoading = true;
    _errorMessage = null;
    notifyListeners();

    try {
      final project = await _svc.getProject(projectId);
      if (project == null) {
        _errorMessage = 'Project not found.';
        _isDetailLoading = false;
        notifyListeners();
        return;
      }

      _openProject = project;

      // Load all detail in parallel.
      final results = await Future.wait([
        _svc.getProjectConversations(projectId),
        _svc.getProjectFiles(projectId),
        _svc.getProjectArtifacts(projectId),
      ]);

      _projectConversations = results[0] as List<Conversation>;
      _projectFiles = results[1] as List<Attachment>;
      _projectArtifacts = results[2] as List<Artifact>;
    } catch (e) {
      _errorMessage = 'Failed to load project: $e';
    } finally {
      _isDetailLoading = false;
      notifyListeners();
    }
  }

  /// Closes the current project detail view.
  void closeProject() {
    _openProject = null;
    _projectConversations = [];
    _projectFiles = [];
    _projectArtifacts = [];
    notifyListeners();
  }

  /// Refreshes the open project's detail data.
  Future<void> refreshOpenProject() async {
    if (_openProject == null) return;
    await openProjectById(_openProject!.id);
  }

  // ══════════════════════════════════════════════════════════════════════════
  // CREATE / UPDATE / ARCHIVE / DELETE
  // ══════════════════════════════════════════════════════════════════════════

  /// Creates a new project and refreshes the list.
  ///
  /// Returns the created project, or null on validation failure.
  Future<Project?> createProject({
    required String name,
    String? description,
    String? instructions,
  }) async {
    try {
      final project = await _svc.createProject(
        name: name,
        description: description,
        instructions: instructions,
      );
      await loadProjects();
      return project;
    } on ArgumentError catch (e) {
      _errorMessage = e.message;
      notifyListeners();
      return null;
    } catch (e) {
      _errorMessage = 'Failed to create project: $e';
      notifyListeners();
      return null;
    }
  }

  /// Updates a project's name, description, or instructions.
  Future<bool> updateProject(
    String id, {
    String? name,
    String? description,
    String? instructions,
  }) async {
    try {
      final updated = await _svc.updateProject(
        id,
        name: name,
        description: description,
        instructions: instructions,
      );
      // Refresh open project if it is the one being updated.
      if (_openProject?.id == id) {
        _openProject = updated;
      }
      // Refresh list.
      final idx = _projects.indexWhere((p) => p.id == id);
      if (idx != -1) {
        _projects = List.of(_projects)..[idx] = updated;
      }
      notifyListeners();
      return true;
    } on ArgumentError catch (e) {
      _errorMessage = e.message;
      notifyListeners();
      return false;
    } catch (e) {
      _errorMessage = 'Failed to update project: $e';
      notifyListeners();
      return false;
    }
  }

  /// Archives a project (hidden from active list, data preserved).
  Future<void> archiveProject(String id) async {
    try {
      await _svc.archiveProject(id);
      await loadProjects();
    } catch (e) {
      _errorMessage = 'Failed to archive project: $e';
      notifyListeners();
    }
  }

  /// Reactivates an archived project.
  Future<void> unarchiveProject(String id) async {
    try {
      await _svc.unarchiveProject(id);
      await loadProjects();
    } catch (e) {
      _errorMessage = 'Failed to unarchive project: $e';
      notifyListeners();
    }
  }

  /// Soft-deletes a project. Conversations/files/artifacts are NOT deleted.
  Future<void> deleteProject(String id) async {
    try {
      await _svc.deleteProject(id);
      if (_openProject?.id == id) closeProject();
      await loadProjects();
    } catch (e) {
      _errorMessage = 'Failed to delete project: $e';
      notifyListeners();
    }
  }

  // ══════════════════════════════════════════════════════════════════════════
  // CONVERSATION ASSIGNMENT
  // ══════════════════════════════════════════════════════════════════════════

  /// Assigns a conversation to the current open project.
  Future<void> assignConversation(String conversationId) async {
    if (_openProject == null) return;
    try {
      await _svc.assignConversation(conversationId, _openProject!.id);
      await refreshOpenProject();
    } catch (e) {
      _errorMessage = 'Failed to assign conversation: $e';
      notifyListeners();
    }
  }

  /// Removes a conversation from the current open project.
  Future<void> unassignConversation(String conversationId) async {
    try {
      await _svc.assignConversation(conversationId, null);
      if (_openProject != null) await refreshOpenProject();
    } catch (e) {
      _errorMessage = 'Failed to unassign conversation: $e';
      notifyListeners();
    }
  }

  // ══════════════════════════════════════════════════════════════════════════
  // FILES (Attachments)
  // ══════════════════════════════════════════════════════════════════════════

  /// Links an attachment to the current open project.
  Future<void> addFile(String attachmentId, {String? label}) async {
    if (_openProject == null) return;
    try {
      await _svc.addProjectFile(_openProject!.id, attachmentId, label: label);
      await refreshOpenProject();
    } catch (e) {
      _errorMessage = 'Failed to add file: $e';
      notifyListeners();
    }
  }

  /// Unlinks an attachment from the current open project.
  /// Does NOT delete the attachment.
  Future<void> removeFile(String attachmentId) async {
    if (_openProject == null) return;
    try {
      await _svc.removeProjectFile(_openProject!.id, attachmentId);
      await refreshOpenProject();
    } catch (e) {
      _errorMessage = 'Failed to remove file: $e';
      notifyListeners();
    }
  }

  // ══════════════════════════════════════════════════════════════════════════
  // ARTIFACTS
  // ══════════════════════════════════════════════════════════════════════════

  /// Links an artifact to the current open project.
  Future<void> addArtifact(String artifactId) async {
    if (_openProject == null) return;
    try {
      await _svc.addProjectArtifact(_openProject!.id, artifactId);
      await refreshOpenProject();
    } catch (e) {
      _errorMessage = 'Failed to add artifact: $e';
      notifyListeners();
    }
  }

  /// Unlinks an artifact from the current open project.
  /// Does NOT delete the artifact or its versions.
  Future<void> removeArtifact(String artifactId) async {
    if (_openProject == null) return;
    try {
      await _svc.removeProjectArtifact(_openProject!.id, artifactId);
      await refreshOpenProject();
    } catch (e) {
      _errorMessage = 'Failed to remove artifact: $e';
      notifyListeners();
    }
  }

  // ══════════════════════════════════════════════════════════════════════════
  // HELPERS
  // ══════════════════════════════════════════════════════════════════════════

  void clearError() {
    _errorMessage = null;
    notifyListeners();
  }
}
