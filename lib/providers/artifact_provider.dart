import 'package:flutter/foundation.dart';

import '../models/artifact.dart';
import '../models/artifact_contract.dart';
import '../services/artifact_service.dart';

/// Loading states for async artifact operations.
enum ArtifactLoadState { idle, loading, ready, error }

/// State for the currently open artifact (viewer/editor).
class ArtifactViewState {
  final Artifact artifact;
  final String? content;
  final ArtifactLoadState contentState;
  final List<ArtifactVersion> versionHistory;
  final ArtifactLoadState historyState;
  final String? errorMessage;

  const ArtifactViewState({
    required this.artifact,
    this.content,
    this.contentState = ArtifactLoadState.idle,
    this.versionHistory = const [],
    this.historyState = ArtifactLoadState.idle,
    this.errorMessage,
  });

  ArtifactViewState copyWith({
    Artifact? artifact,
    String? content,
    ArtifactLoadState? contentState,
    List<ArtifactVersion>? versionHistory,
    ArtifactLoadState? historyState,
    String? errorMessage,
  }) {
    return ArtifactViewState(
      artifact: artifact ?? this.artifact,
      content: content ?? this.content,
      contentState: contentState ?? this.contentState,
      versionHistory: versionHistory ?? this.versionHistory,
      historyState: historyState ?? this.historyState,
      errorMessage: errorMessage ?? this.errorMessage,
    );
  }
}

/// Manages the artifact viewing/editing lifecycle for the UI.
///
/// Responsibilities:
///   - Open / close an artifact for viewing
///   - Load content on demand (lazy)
///   - Load version history on demand (lazy)
///   - Save edits as new versions
///   - Restore old versions (creates new version)
///   - Track dirty state during editing
///   - Export artifacts
///   - Delete artifacts
///
/// Follows the existing ChangeNotifier pattern used by ChatProvider,
/// CredentialProvider, and ModelCatalogProvider.
///
/// The provider holds ONE open artifact at a time (the viewer is a detail
/// panel). Multiple artifacts per conversation are listed via the chat UI
/// and each opens this provider's current artifact.
class ArtifactProvider extends ChangeNotifier {
  final _svc = ArtifactService.instance;

  // ── Open artifact ─────────────────────────────────────────────────────────

  ArtifactViewState? _viewState;

  /// The currently open artifact's state. Null when no artifact is open.
  ArtifactViewState? get viewState => _viewState;
  Artifact? get currentArtifact => _viewState?.artifact;
  bool get hasOpenArtifact => _viewState != null;

  // ── Editor state ──────────────────────────────────────────────────────────

  bool _isEditing = false;
  String _editBuffer = '';
  bool _isDirty = false;

  bool get isEditing => _isEditing;
  String get editBuffer => _editBuffer;
  bool get isDirty => _isDirty;

  // ── Global loading / error ────────────────────────────────────────────────

  bool _isSaving = false;
  bool _isExporting = false;
  String? _operationError;

  bool get isSaving => _isSaving;
  bool get isExporting => _isExporting;
  String? get operationError => _operationError;

  // ══════════════════════════════════════════════════════════════════════════
  // OPEN / CLOSE
  // ══════════════════════════════════════════════════════════════════════════

  /// Opens [artifactId] for viewing. Loads content immediately.
  ///
  /// Cancels any pending edit without saving.
  Future<void> openArtifact(String artifactId) async {
    // Cancel any active edit
    _cancelEditState();

    final artifact = await _svc.getArtifact(artifactId);
    if (artifact == null) {
      _operationError = 'Artifact not found.';
      notifyListeners();
      return;
    }

    _viewState = ArtifactViewState(
      artifact: artifact,
      contentState: ArtifactLoadState.loading,
    );
    _operationError = null;
    notifyListeners();

    // Load content
    await _loadContent(artifactId);
  }

  /// Closes the currently open artifact, discarding any unsaved edits.
  void closeArtifact() {
    _cancelEditState();
    _viewState = null;
    _operationError = null;
    notifyListeners();
  }

  /// Refreshes the currently open artifact from the database.
  Future<void> refreshArtifact() async {
    final id = _viewState?.artifact.id;
    if (id == null) return;
    await openArtifact(id);
  }

  // ══════════════════════════════════════════════════════════════════════════
  // CONTENT
  // ══════════════════════════════════════════════════════════════════════════

  Future<void> _loadContent(String artifactId) async {
    try {
      final content = await _svc.getCurrentContent(artifactId);
      if (_viewState?.artifact.id != artifactId) return; // stale

      _viewState = _viewState!.copyWith(
        content: content ?? '',
        contentState: ArtifactLoadState.ready,
      );
    } catch (e) {
      if (_viewState?.artifact.id != artifactId) return;
      _viewState = _viewState!.copyWith(
        contentState: ArtifactLoadState.error,
        errorMessage: 'Failed to load content: $e',
      );
    }
    notifyListeners();
  }

  /// Loads a specific version's content for preview (does not change current).
  Future<String?> loadVersionContent(
    String artifactId,
    int versionNumber,
  ) async {
    try {
      return await _svc.getVersionContent(artifactId, versionNumber);
    } catch (e) {
      debugPrint('ArtifactProvider: failed to load version $versionNumber: $e');
      return null;
    }
  }

  // ══════════════════════════════════════════════════════════════════════════
  // VERSION HISTORY
  // ══════════════════════════════════════════════════════════════════════════

  /// Loads the full version history for the current artifact.
  Future<void> loadVersionHistory() async {
    final id = _viewState?.artifact.id;
    if (id == null) return;

    _viewState = _viewState!.copyWith(historyState: ArtifactLoadState.loading);
    notifyListeners();

    try {
      final history = await _svc.getVersionHistory(id);
      if (_viewState?.artifact.id != id) return;

      _viewState = _viewState!.copyWith(
        versionHistory: history,
        historyState: ArtifactLoadState.ready,
      );
    } catch (e) {
      if (_viewState?.artifact.id != id) return;
      _viewState = _viewState!.copyWith(
        historyState: ArtifactLoadState.error,
        errorMessage: 'Failed to load version history: $e',
      );
    }
    notifyListeners();
  }

  /// Restores [versionNumber] by creating a new version with its content.
  ///
  /// Does not delete history. Returns the updated artifact.
  Future<Artifact?> restoreVersion(int versionNumber) async {
    final id = _viewState?.artifact.id;
    if (id == null) return null;

    _isSaving = true;
    _operationError = null;
    notifyListeners();

    try {
      final updated = await _svc.restoreVersion(id, versionNumber);
      _isSaving = false;

      // Reload the content to reflect the restored version.
      _viewState = _viewState!.copyWith(
        artifact: updated,
        contentState: ArtifactLoadState.loading,
        versionHistory: const [],
        historyState: ArtifactLoadState.idle,
      );
      notifyListeners();

      await _loadContent(id);
      return updated;
    } catch (e) {
      _isSaving = false;
      _operationError = 'Failed to restore version: $e';
      notifyListeners();
      return null;
    }
  }

  // ══════════════════════════════════════════════════════════════════════════
  // EDITING
  // ══════════════════════════════════════════════════════════════════════════

  /// Enters edit mode with the current content in the edit buffer.
  void startEditing() {
    if (_viewState == null) return;
    if (_isEditing) return;

    _isEditing = true;
    _editBuffer = _viewState!.content ?? '';
    _isDirty = false;
    notifyListeners();
  }

  /// Updates the edit buffer as the user types.
  void updateEditBuffer(String value) {
    if (!_isEditing) return;
    _editBuffer = value;
    _isDirty = _editBuffer != (_viewState?.content ?? '');
    notifyListeners();
  }

  /// Saves the current edit buffer as a new artifact version.
  ///
  /// Returns the updated [Artifact] on success, null on failure.
  /// Exits editing mode after a successful save.
  Future<Artifact?> saveEdit() async {
    if (!_isEditing || !_isDirty) return null;
    final id = _viewState?.artifact.id;
    if (id == null) return null;

    _isSaving = true;
    _operationError = null;
    notifyListeners();

    try {
      final updated = await _svc.createVersion(
        artifactId: id,
        content: _editBuffer,
        source: ArtifactVersionSource.edited,
      );

      _isEditing = false;
      _isDirty = false;
      _isSaving = false;

      _viewState = _viewState!.copyWith(
        artifact: updated,
        content: _editBuffer,
        contentState: ArtifactLoadState.ready,
        versionHistory: const [],
        historyState: ArtifactLoadState.idle,
      );
      notifyListeners();
      return updated;
    } on ArtifactValidationError catch (e) {
      _isSaving = false;
      _operationError = e.message;
      notifyListeners();
      return null;
    } catch (e) {
      _isSaving = false;
      _operationError = 'Failed to save: $e';
      notifyListeners();
      return null;
    }
  }

  /// Cancels editing, discarding unsaved changes.
  void cancelEdit() {
    if (!_isEditing) return;
    _cancelEditState();
    notifyListeners();
  }

  /// Updates the artifact title (without creating a new content version).
  Future<void> updateTitle(String newTitle) async {
    final artifact = _viewState?.artifact;
    if (artifact == null) return;

    final trimmed = newTitle.trim();
    if (trimmed.isEmpty || trimmed == artifact.title) return;

    _isSaving = true;
    _operationError = null;
    notifyListeners();

    try {
      final updated = artifact.copyWith(
        title: trimmed,
        updatedAt: DateTime.now().toUtc(),
      );
      await _svc.updateArtifact(updated);

      _isSaving = false;
      _viewState = _viewState!.copyWith(artifact: updated);
    } catch (e) {
      _isSaving = false;
      _operationError = 'Failed to update title: $e';
    }
    notifyListeners();
  }

  // ══════════════════════════════════════════════════════════════════════════
  // EXPORT
  // ══════════════════════════════════════════════════════════════════════════

  /// Exports the current artifact to a file in the temp directory.
  ///
  /// Returns the exported file path on success, null on failure.
  Future<String?> exportArtifact() async {
    final id = _viewState?.artifact.id;
    if (id == null) return null;

    _isExporting = true;
    _operationError = null;
    notifyListeners();

    try {
      final file = await _svc.exportArtifact(id);
      _isExporting = false;
      notifyListeners();
      return file.path;
    } catch (e) {
      _isExporting = false;
      _operationError = 'Export failed: $e';
      notifyListeners();
      return null;
    }
  }

  // ══════════════════════════════════════════════════════════════════════════
  // DELETE
  // ══════════════════════════════════════════════════════════════════════════

  /// Soft-deletes the current artifact and closes the viewer.
  Future<void> deleteCurrentArtifact() async {
    final id = _viewState?.artifact.id;
    if (id == null) return;

    try {
      await _svc.deleteArtifact(id);
    } catch (e) {
      _operationError = 'Failed to delete artifact: $e';
      notifyListeners();
      return;
    }

    closeArtifact();
  }

  // ══════════════════════════════════════════════════════════════════════════
  // HELPERS
  // ══════════════════════════════════════════════════════════════════════════

  void clearOperationError() {
    _operationError = null;
    notifyListeners();
  }

  // ── One-shot lookup (for cards) ───────────────────────────────────────────

  /// Returns artifact metadata without opening it in the viewer.
  /// Used by [ArtifactCard] to display current title/version without
  /// taking ownership of the viewer state.
  Future<Artifact?> loadArtifactMeta(String artifactId) async {
    return _svc.getArtifact(artifactId);
  }

  void _cancelEditState() {
    _isEditing = false;
    _editBuffer = '';
    _isDirty = false;
  }
}
