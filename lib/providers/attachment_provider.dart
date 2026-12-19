import 'package:flutter/foundation.dart';
import 'package:image_picker/image_picker.dart';
import 'package:file_picker/file_picker.dart';

import '../models/attachment.dart';
import '../services/attachment_service.dart';
import '../services/database_service.dart';

/// Manages the attachments currently staged in the composer.
///
/// Lifecycle:
///   1. User taps attach button → [pickImages] or [pickFiles].
///   2. Each picked file is processed by [AttachmentService] (copy + extract).
///   3. [_staged] list is updated; UI rebuilds.
///   4. On send: caller reads [stagedAttachments], passes IDs to ChatProvider.
///   5. [clear] resets staged list after send.
///
/// Security:
///   - base64Data and extractedText are never logged.
///   - Processed files live in app-controlled storage; original picker paths
///     are discarded immediately after processing.
///
/// This provider only manages STAGED (pre-send) attachments.
/// Persisted (sent) attachments are stored in the DB and loaded by message ID.
class AttachmentProvider extends ChangeNotifier {
  final _service = AttachmentService.instance;
  final _db = DatabaseService.instance;
  final _picker = ImagePicker();

  final List<Attachment> _staged = [];
  bool _isProcessing = false;
  String? _errorMessage;

  // ── Getters ───────────────────────────────────────────────────────────────

  List<Attachment> get stagedAttachments => List.unmodifiable(_staged);
  bool get hasAttachments => _staged.isNotEmpty;
  bool get isProcessing => _isProcessing;
  String? get errorMessage => _errorMessage;

  /// True when any staged attachment requires vision capability.
  bool get requiresVision =>
      _staged.any((a) => a.isReady && a.requiresVision);

  /// True when all staged attachments are ready (none still processing).
  bool get allReady =>
      _staged.every((a) => a.status == AttachmentStatus.ready);

  // ── Pick from gallery / camera ────────────────────────────────────────────

  /// Opens the image gallery and allows multi-image selection.
  Future<void> pickImages() async {
    _clearError();
    try {
      final images = await _picker.pickMultiImage(
        imageQuality: 90,
        requestFullMetadata: false,
      );
      if (images.isEmpty) return;
      await _processPickedFiles(
        images.map((x) => (path: x.path, name: x.name)).toList(),
        source: AttachmentSource.gallery,
      );
    } catch (e) {
      _setError('Could not open gallery: $e');
    }
  }

  /// Opens the camera for a single photo.
  Future<void> capturePhoto() async {
    _clearError();
    try {
      final image = await _picker.pickImage(
        source: ImageSource.camera,
        imageQuality: 90,
        requestFullMetadata: false,
      );
      if (image == null) return;
      await _processPickedFiles(
        [(path: image.path, name: image.name)],
        source: AttachmentSource.camera,
      );
    } catch (e) {
      _setError('Could not open camera: $e');
    }
  }

  /// Opens the file picker for documents (PDF, text files, etc.).
  Future<void> pickFiles() async {
    _clearError();
    try {
      final result = await FilePicker.platform.pickFiles(
        allowMultiple: true,
        type: FileType.custom,
        allowedExtensions: [
          'pdf', 'txt', 'md', 'markdown', 'json', 'csv', 'xml',
          'yaml', 'yml', 'toml', 'html', 'htm',
          'dart', 'py', 'js', 'ts', 'jsx', 'tsx',
          'java', 'kt', 'swift', 'go', 'rs', 'rb', 'php',
          'c', 'cpp', 'h', 'cs', 'sql', 'sh', 'bash',
        ],
      );
      if (result == null || result.files.isEmpty) return;
      await _processPickedFiles(
        result.files
            .where((f) => f.path != null)
            .map((f) => (path: f.path!, name: f.name))
            .toList(),
        source: AttachmentSource.filePicker,
      );
    } catch (e) {
      _setError('Could not open file picker: $e');
    }
  }

  // ── Remove ────────────────────────────────────────────────────────────────

  /// Removes a staged attachment by ID and deletes its stable file.
  Future<void> removeAttachment(String id) async {
    final index = _staged.indexWhere((a) => a.id == id);
    if (index < 0) return;
    final removed = _staged[index];
    _staged.removeAt(index);
    notifyListeners();
    // Delete stable file — only safe because it hasn't been sent yet.
    await _service.deleteAttachmentFile(removed);
  }

  // ── Clear ─────────────────────────────────────────────────────────────────

  /// Clears staged attachments WITHOUT deleting stable files.
  /// Call this after sending — the files are now owned by the message.
  void clear() {
    _staged.clear();
    _errorMessage = null;
    notifyListeners();
  }

  /// Clears staged attachments AND deletes their stable files.
  /// Call this when the composer is cancelled or conversation is cleared.
  Future<void> clearAndDelete() async {
    final toDelete = List<Attachment>.from(_staged);
    _staged.clear();
    _errorMessage = null;
    notifyListeners();
    for (final a in toDelete) {
      await _service.deleteAttachmentFile(a);
    }
  }

  // ── Persist sent attachments ──────────────────────────────────────────────

  /// Persists the current staged attachments to the database and returns
  /// their IDs. Call this just before passing IDs to the message.
  ///
  /// Only ready attachments are persisted. Error attachments are excluded.
  Future<List<String>> persistStagedAttachments() async {
    final ready = _staged.where((a) => a.isReady).toList();
    for (final a in ready) {
      await _db.upsertAttachment(a);
    }
    return ready.map((a) => a.id).toList();
  }

  // ── Load attachments for a message ────────────────────────────────────────

  /// Loads [Attachment] records for a list of IDs.
  /// Returns them in the same order as [ids].
  Future<List<Attachment>> loadAttachmentsForIds(List<String> ids) async {
    if (ids.isEmpty) return const [];
    final attachments = await _db.getAttachmentsByIds(ids);
    // Preserve order.
    final map = {for (final a in attachments) a.id: a};
    return ids.map((id) => map[id]).whereType<Attachment>().toList();
  }

  // ── Private ───────────────────────────────────────────────────────────────

  Future<void> _processPickedFiles(
    List<({String path, String name})> files, {
    required AttachmentSource source,
  }) async {
    if (files.isEmpty) return;

    _isProcessing = true;
    notifyListeners();

    for (final file in files) {
      // Add a pending placeholder immediately so UI shows a spinner.
      final placeholder = Attachment(
        id: 'pending_${DateTime.now().microsecondsSinceEpoch}',
        fileName: file.name,
        mimeType: 'application/octet-stream',
        type: AttachmentType.unsupported,
        source: source,
        createdAt: DateTime.now(),
        status: AttachmentStatus.processing,
      );
      _staged.add(placeholder);
      notifyListeners();

      // Process the file (runs in microtask to keep UI responsive).
      final processed = await Future.microtask(
        () => _service.processFile(file.path, source: source, overrideFileName: file.name),
      );

      // Replace the placeholder with the processed result.
      final idx = _staged.indexWhere((a) => a.id == placeholder.id);
      if (idx >= 0) {
        _staged[idx] = processed;
      } else {
        _staged.add(processed);
      }
      notifyListeners();
    }

    _isProcessing = false;
    notifyListeners();
  }

  void _setError(String msg) {
    _errorMessage = msg;
    _isProcessing = false;
    notifyListeners();
  }

  void _clearError() {
    _errorMessage = null;
  }
}
