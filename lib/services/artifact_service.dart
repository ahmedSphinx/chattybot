import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';

import '../models/artifact.dart';
import 'database_service.dart';

/// Service for managing artifacts and their versions.
///
/// Responsibilities:
///   - Create/read/update/delete artifacts
///   - Create and manage artifact versions
///   - Store content (inline in DB or on filesystem)
///   - Version history management
///   - Restore old versions (creates new version)
///   - Safe content handling (size limits, path sanitization)
///
/// Storage strategy:
///   - Small artifacts (<100KB): stored inline in artifact_versions.content
///   - Large artifacts (>=100KB): stored on filesystem, path in contentPath
///   - All filesystem operations use safe generated paths
///   - No user-provided paths ever touch filesystem directly
class ArtifactService {
  ArtifactService._();
  static final ArtifactService instance = ArtifactService._();

  final _uuid = const Uuid();
  final _db = DatabaseService.instance;

  /// Maximum content size for inline storage (100KB).
  /// Content larger than this is stored on filesystem.
  static const int maxInlineContentBytes = 100 * 1024;

  /// Maximum artifact content size (10MB).
  /// Prevents memory exhaustion and unreasonable artifact sizes.
  static const int maxArtifactContentBytes = 10 * 1024 * 1024;

  /// Maximum artifact title length.
  static const int maxTitleLength = 200;

  /// Directory for artifact content files.
  Directory? _artifactDir;

  // ══════════════════════════════════════════════════════════════════════════
  // INITIALIZATION
  // ══════════════════════════════════════════════════════════════════════════

  Future<void> init() async {
    final appDocDir = await getApplicationDocumentsDirectory();
    _artifactDir = Directory(p.join(appDocDir.path, 'artifacts'));

    if (!await _artifactDir!.exists()) {
      await _artifactDir!.create(recursive: true);
      debugPrint('ArtifactService: created artifacts directory');
    }
  }

  Directory get _ensureArtifactDir {
    assert(
      _artifactDir != null,
      'ArtifactService.init() must be called before use.',
    );
    return _artifactDir!;
  }

  // ══════════════════════════════════════════════════════════════════════════
  // ARTIFACT CRUD
  // ══════════════════════════════════════════════════════════════════════════

  /// Creates a new artifact with version 1 containing [initialContent].
  ///
  /// Returns the created [Artifact] with status=ready and currentVersion=1.
  ///
  /// Throws [ArgumentError] if:
  ///   - title is empty or exceeds [maxTitleLength]
  ///   - content exceeds [maxArtifactContentBytes]
  Future<Artifact> createArtifact({
    required String conversationId,
    String? sourceMessageId,
    required String title,
    required ArtifactType type,
    String? language,
    required String initialContent,
    ArtifactVersionSource source = ArtifactVersionSource.generated,
    Map<String, dynamic>? metadata,
  }) async {
    // Validate inputs
    final sanitizedTitle = _sanitizeTitle(title);
    if (sanitizedTitle.isEmpty) {
      throw ArgumentError('Artifact title cannot be empty');
    }
    if (sanitizedTitle.length > maxTitleLength) {
      throw ArgumentError('Artifact title exceeds $maxTitleLength characters');
    }

    final contentBytes = _utf8ByteLength(initialContent);
    if (contentBytes > maxArtifactContentBytes) {
      throw ArgumentError(
        'Artifact content exceeds $maxArtifactContentBytes bytes',
      );
    }

    final now = DateTime.now().toUtc();
    final artifactId = _uuid.v4();
    final versionId = _uuid.v4();

    // Create artifact metadata
    final artifact = Artifact(
      id: artifactId,
      conversationId: conversationId,
      sourceMessageId: sourceMessageId,
      title: sanitizedTitle,
      type: type,
      mimeType: Artifact.deriveMimeType(type, language),
      fileExtension: Artifact.deriveFileExtension(type, language),
      status: ArtifactStatus.ready,
      currentVersion: 1,
      language: language,
      metadata: metadata,
      createdAt: now,
      updatedAt: now,
    );

    // Store version content
    String? contentPath;
    String inlineContent = '';

    if (contentBytes >= maxInlineContentBytes) {
      // Store on filesystem
      contentPath = await _writeContentToFile(artifactId, initialContent);
    } else {
      // Store inline
      inlineContent = initialContent;
    }

    final version = ArtifactVersion(
      id: versionId,
      artifactId: artifactId,
      versionNumber: 1,
      content: inlineContent,
      contentPath: contentPath,
      source: source,
      createdAt: now,
      metadata: metadata,
    );

    // Persist to database
    await _db.transaction((txn) async {
      await txn.insert('artifacts', artifact.toDb());
      await txn.insert('artifact_versions', version.toDb());
    });

    debugPrint(
      'ArtifactService: created artifact $artifactId v1 ($contentBytes bytes)',
    );
    return artifact;
  }

  /// Retrieves an artifact by ID.
  ///
  /// Returns null if the artifact does not exist or is deleted.
  Future<Artifact?> getArtifact(String id) async {
    final row = await _db.getArtifact(id);
    if (row == null) return null;

    final artifact = Artifact.fromDb(row);
    if (artifact.isDeleted) return null;

    return artifact;
  }

  /// Retrieves all artifacts for a conversation (excluding deleted).
  Future<List<Artifact>> getArtifactsByConversation(
    String conversationId,
  ) async {
    final rows = await _db.getArtifactsByConversation(conversationId);
    return rows.map(Artifact.fromDb).toList();
  }

  /// Updates artifact metadata (title, status, error message).
  ///
  /// Does not change version or content.
  Future<void> updateArtifact(Artifact artifact) async {
    final updated = artifact.copyWith(updatedAt: DateTime.now().toUtc());
    await _db.updateArtifact(updated.toDb());
  }

  /// Marks an artifact as deleted (soft delete).
  ///
  /// The artifact and its versions remain in the database but are excluded
  /// from normal queries. Hard delete with [deleteArtifactPermanently].
  Future<void> deleteArtifact(String id) async {
    final artifact = await getArtifact(id);
    if (artifact == null) return;

    final deleted = artifact.copyWith(
      status: ArtifactStatus.deleted,
      updatedAt: DateTime.now().toUtc(),
    );
    await _db.updateArtifact(deleted.toDb());
    debugPrint('ArtifactService: soft-deleted artifact $id');
  }

  /// Permanently deletes an artifact and all its versions.
  ///
  /// Also deletes any content files on filesystem.
  /// This operation cannot be undone.
  Future<void> deleteArtifactPermanently(String id) async {
    // Get all versions to clean up filesystem
    final versions = await getVersionHistory(id);

    for (final version in versions) {
      if (version.isStoredOnDisk && version.contentPath != null) {
        await _deleteContentFile(version.contentPath!);
      }
    }

    // Delete from database (cascades to versions)
    await _db.deleteArtifact(id);
    debugPrint('ArtifactService: permanently deleted artifact $id');
  }

  // ══════════════════════════════════════════════════════════════════════════
  // VERSION MANAGEMENT
  // ══════════════════════════════════════════════════════════════════════════

  /// Creates a new version of an artifact with updated content.
  ///
  /// Increments the artifact's currentVersion and persists the new content.
  /// Returns the updated [Artifact].
  ///
  /// Throws [ArgumentError] if content exceeds size limits.
  Future<Artifact> createVersion({
    required String artifactId,
    required String content,
    required ArtifactVersionSource source,
    Map<String, dynamic>? metadata,
  }) async {
    final artifact = await getArtifact(artifactId);
    if (artifact == null) {
      throw ArgumentError('Artifact $artifactId not found');
    }

    final contentBytes = _utf8ByteLength(content);
    if (contentBytes > maxArtifactContentBytes) {
      throw ArgumentError('Content exceeds $maxArtifactContentBytes bytes');
    }

    final now = DateTime.now().toUtc();
    final versionId = _uuid.v4();
    final newVersionNumber = artifact.currentVersion + 1;

    // Store version content
    String? contentPath;
    String inlineContent = '';

    if (contentBytes >= maxInlineContentBytes) {
      contentPath = await _writeContentToFile(artifactId, content);
    } else {
      inlineContent = content;
    }

    final version = ArtifactVersion(
      id: versionId,
      artifactId: artifactId,
      versionNumber: newVersionNumber,
      content: inlineContent,
      contentPath: contentPath,
      source: source,
      createdAt: now,
      metadata: metadata,
    );

    final updatedArtifact = artifact.copyWith(
      currentVersion: newVersionNumber,
      status: ArtifactStatus.ready,
      updatedAt: now,
      errorMessage: null,
    );

    // Persist both changes atomically
    await _db.transaction((txn) async {
      await txn.insert('artifact_versions', version.toDb());
      await txn.update(
        'artifacts',
        updatedArtifact.toDb(),
        where: 'id = ?',
        whereArgs: [artifactId],
      );
    });

    debugPrint(
      'ArtifactService: created version $newVersionNumber for $artifactId',
    );
    return updatedArtifact;
  }

  /// Retrieves the content of a specific artifact version.
  ///
  /// Reads from inline storage or filesystem as appropriate.
  /// Returns null if the version does not exist.
  Future<String?> getVersionContent(
    String artifactId,
    int versionNumber,
  ) async {
    final row = await _db.getArtifactVersionByNumber(artifactId, versionNumber);
    if (row == null) return null;

    final version = ArtifactVersion.fromDb(row);
    return _readVersionContent(version);
  }

  /// Retrieves the content of the current artifact version.
  Future<String?> getCurrentContent(String artifactId) async {
    final artifact = await getArtifact(artifactId);
    if (artifact == null) return null;

    return getVersionContent(artifactId, artifact.currentVersion);
  }

  /// Retrieves the full version history for an artifact (newest first).
  Future<List<ArtifactVersion>> getVersionHistory(String artifactId) async {
    final rows = await _db.getArtifactVersionHistory(artifactId);
    return rows.map(ArtifactVersion.fromDb).toList();
  }

  /// Retrieves a specific version by its version number.
  Future<ArtifactVersion?> getVersion(
    String artifactId,
    int versionNumber,
  ) async {
    final row = await _db.getArtifactVersionByNumber(artifactId, versionNumber);
    if (row == null) return null;
    return ArtifactVersion.fromDb(row);
  }

  /// Restores an old version by creating a new version with that content.
  ///
  /// This preserves history — old versions are never deleted.
  /// Returns the updated [Artifact] with the new version.
  Future<Artifact> restoreVersion(String artifactId, int versionNumber) async {
    final content = await getVersionContent(artifactId, versionNumber);
    if (content == null) {
      throw ArgumentError(
        'Version $versionNumber of artifact $artifactId not found',
      );
    }

    return createVersion(
      artifactId: artifactId,
      content: content,
      source: ArtifactVersionSource.edited,
      metadata: {'restoredFrom': versionNumber},
    );
  }

  // ══════════════════════════════════════════════════════════════════════════
  // EXPORT
  // ══════════════════════════════════════════════════════════════════════════

  /// Exports an artifact's current content with safe filename and MIME type.
  ///
  /// Returns a [File] in the system's temporary directory ready for sharing.
  Future<File> exportArtifact(String artifactId) async {
    final artifact = await getArtifact(artifactId);
    if (artifact == null) {
      throw ArgumentError('Artifact $artifactId not found');
    }

    final content = await getCurrentContent(artifactId);
    if (content == null) {
      throw StateError('Artifact $artifactId has no content');
    }

    // Generate safe filename
    final safeTitle = _sanitizeFilename(artifact.title);
    final filename = '$safeTitle.${artifact.fileExtension}';

    // Write to temp directory
    final tempDir = await getTemporaryDirectory();
    final file = File(p.join(tempDir.path, filename));
    await file.writeAsString(content);

    debugPrint('ArtifactService: exported $artifactId to ${file.path}');
    return file;
  }

  // ══════════════════════════════════════════════════════════════════════════
  // CONTENT STORAGE
  // ══════════════════════════════════════════════════════════════════════════

  /// Writes content to a file on the filesystem.
  ///
  /// Returns the stable path relative to the artifact directory.
  /// Filename is a sanitized UUID, never user input.
  Future<String> _writeContentToFile(String artifactId, String content) async {
    final dir = _ensureArtifactDir;

    // Generate safe filename: artifactId + timestamp
    final timestamp = DateTime.now().millisecondsSinceEpoch;
    final filename = '${artifactId}_$timestamp.txt';
    final file = File(p.join(dir.path, filename));

    await file.writeAsString(content);

    // Return relative path for database storage
    return p.relative(file.path, from: dir.path);
  }

  /// Reads content from a version (inline or filesystem).
  Future<String> _readVersionContent(ArtifactVersion version) async {
    if (version.isStoredInline) {
      return version.content;
    }

    // Read from filesystem
    if (version.contentPath == null || version.contentPath!.isEmpty) {
      throw StateError('Version ${version.id} has no content or path');
    }

    final dir = _ensureArtifactDir;
    final file = File(p.join(dir.path, version.contentPath!));

    if (!await file.exists()) {
      throw StateError('Content file not found: ${version.contentPath}');
    }

    return file.readAsString();
  }

  /// Deletes a content file from the filesystem.
  Future<void> _deleteContentFile(String relativePath) async {
    try {
      final dir = _ensureArtifactDir;
      final file = File(p.join(dir.path, relativePath));

      if (await file.exists()) {
        await file.delete();
        debugPrint('ArtifactService: deleted content file $relativePath');
      }
    } catch (e) {
      debugPrint('ArtifactService: failed to delete file $relativePath: $e');
      // Don't rethrow — file deletion failure should not block artifact deletion
    }
  }

  // ══════════════════════════════════════════════════════════════════════════
  // SECURITY / SANITIZATION
  // ══════════════════════════════════════════════════════════════════════════

  /// Sanitizes a title for safe storage and display.
  String _sanitizeTitle(String title) {
    return title.trim().replaceAll(RegExp(r'[\x00-\x1F\x7F]'), '');
  }

  /// Sanitizes a filename for safe export.
  ///
  /// Removes:
  ///   - Path separators (/, \)
  ///   - Path traversal (..)
  ///   - Control characters
  ///   - Characters unsafe on Windows filesystems
  String _sanitizeFilename(String name) {
    final sanitized = name
        .trim()
        .replaceAll(RegExp(r'[/\\<>:"|?*\x00-\x1F\x7F]'), '_')
        .replaceAll('..', '_')
        .replaceAll(RegExp(r'_+'), '_');
    // Trim to 100 chars using the sanitized length, not the original.
    return sanitized.length > 100 ? sanitized.substring(0, 100) : sanitized;
  }

  /// Calculates UTF-8 byte length of a string.
  int _utf8ByteLength(String str) {
    int length = 0;
    for (int i = 0; i < str.length; i++) {
      final code = str.codeUnitAt(i);
      if (code <= 0x7F) {
        length += 1;
      } else if (code <= 0x7FF) {
        length += 2;
      } else if (code <= 0xFFFF) {
        length += 3;
      } else {
        length += 4;
      }
    }
    return length;
  }
}
