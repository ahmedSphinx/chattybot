import 'dart:convert';

/// The processing state of an attachment.
///
/// Transitions:
///   pending → processing → ready
///   pending → processing → error
enum AttachmentStatus {
  /// File has been picked but not yet processed.
  pending,

  /// File is being read, compressed, or text-extracted.
  processing,

  /// File is ready to be included in a request.
  ready,

  /// Processing failed — see [Attachment.errorMessage].
  error,
}

/// The type of content represented by an attachment.
enum AttachmentType {
  /// JPEG, PNG, WebP, GIF.
  image,

  /// PDF document.
  pdf,

  /// Plain text, Markdown, source code, CSV, JSON, etc.
  textFile,

  /// A file type that ChattyBot cannot process meaningfully.
  unsupported,
}

/// Source from which an attachment was picked.
enum AttachmentSource {
  /// Selected from the device gallery / photo library.
  gallery,

  /// Captured with the device camera.
  camera,

  /// Picked from the device file system.
  filePicker,
}

/// A user attachment added to a chat message.
///
/// Design rules:
///   - [id] is stable and deterministic — derived from the stable file path
///     under app-controlled storage, not the temporary picker path.
///   - [stablePath] points to a file under the app's documents directory.
///     The original picker path (temporary) is discarded after copying.
///   - [base64Data] is populated on [AttachmentStatus.ready] for image
///     and extractable PDF attachments.
///   - [extractedText] is populated for text-based files and text-layer PDFs.
///   - Raw binary data is NOT stored in SQLite — only [stablePath] metadata.
///   - Never log [base64Data] or [extractedText] — they may contain private data.
class Attachment {
  /// Stable UUID — set once at creation, never changes.
  final String id;

  /// The original filename as the user knows it.
  final String fileName;

  /// IANA media type detected from the file content (not just extension).
  final String mimeType;

  /// Logical type derived from [mimeType].
  final AttachmentType type;

  /// Source from which this attachment was picked.
  final AttachmentSource source;

  /// File size in bytes (from the stable file).
  final int? fileSizeBytes;

  /// For images: pixel width after any resizing.
  final int? imageWidth;

  /// For images: pixel height after any resizing.
  final int? imageHeight;

  /// Path to the file under app-controlled storage.
  /// null while status == pending (before copy completes).
  final String? stablePath;

  /// Base64-encoded image data (without data-URI prefix).
  /// Populated when [type] == [AttachmentType.image] and status == ready.
  /// Never persisted to the database directly.
  final String? base64Data;

  /// Text extracted from the file.
  /// Populated for [AttachmentType.textFile] and text-layer PDFs.
  /// Truncated to [_maxExtractedTextChars] if the source is very large.
  final String? extractedText;

  /// True when a PDF was detected as image-only (no extractable text layer).
  final bool isScannedPdf;

  /// Current processing state.
  final AttachmentStatus status;

  /// Human-readable error description when [status] == [AttachmentStatus.error].
  final String? errorMessage;

  /// When this attachment was created.
  final DateTime createdAt;

  // ── Limits ────────────────────────────────────────────────────────────────

  /// Maximum extracted text chars to store (prevents context overflow).
  static const int maxExtractedTextChars = 100000;

  /// Maximum image dimension (width or height) before compression.
  static const int maxImageDimension = 2048;

  /// Maximum raw file size accepted (20 MB).
  static const int maxFileSizeBytes = 20 * 1024 * 1024;

  const Attachment({
    required this.id,
    required this.fileName,
    required this.mimeType,
    required this.type,
    required this.source,
    required this.createdAt,
    this.fileSizeBytes,
    this.imageWidth,
    this.imageHeight,
    this.stablePath,
    this.base64Data,
    this.extractedText,
    this.isScannedPdf = false,
    this.status = AttachmentStatus.pending,
    this.errorMessage,
  });

  Attachment copyWith({
    String? id,
    String? fileName,
    String? mimeType,
    AttachmentType? type,
    AttachmentSource? source,
    DateTime? createdAt,
    int? fileSizeBytes,
    int? imageWidth,
    int? imageHeight,
    String? stablePath,
    String? base64Data,
    String? extractedText,
    bool? isScannedPdf,
    AttachmentStatus? status,
    String? errorMessage,
  }) {
    return Attachment(
      id: id ?? this.id,
      fileName: fileName ?? this.fileName,
      mimeType: mimeType ?? this.mimeType,
      type: type ?? this.type,
      source: source ?? this.source,
      createdAt: createdAt ?? this.createdAt,
      fileSizeBytes: fileSizeBytes ?? this.fileSizeBytes,
      imageWidth: imageWidth ?? this.imageWidth,
      imageHeight: imageHeight ?? this.imageHeight,
      stablePath: stablePath ?? this.stablePath,
      base64Data: base64Data ?? this.base64Data,
      extractedText: extractedText ?? this.extractedText,
      isScannedPdf: isScannedPdf ?? this.isScannedPdf,
      status: status ?? this.status,
      errorMessage: errorMessage ?? this.errorMessage,
    );
  }

  // ── Convenience getters ───────────────────────────────────────────────────

  bool get isReady => status == AttachmentStatus.ready;
  bool get isProcessing => status == AttachmentStatus.processing;
  bool get hasError => status == AttachmentStatus.error;
  bool get isImage => type == AttachmentType.image;
  bool get isPdf => type == AttachmentType.pdf;
  bool get isTextFile => type == AttachmentType.textFile;

  /// True when this attachment requires vision capability to process.
  /// Images always require vision. Scanned PDFs require vision.
  /// Text-layer PDFs and text files are injected as text — no vision needed.
  bool get requiresVision =>
      type == AttachmentType.image ||
      (type == AttachmentType.pdf && isScannedPdf);

  // ── DB persistence (metadata only) ───────────────────────────────────────

  /// Serialises to a SQLite-compatible map.
  /// base64Data is NOT stored — it is re-read from stablePath on demand.
  /// extractedText IS stored so text context survives restarts without
  /// re-processing the file.
  Map<String, dynamic> toDb() => {
        'id': id,
        'fileName': fileName,
        'mimeType': mimeType,
        'type': type.name,
        'source': source.name,
        'createdAt': createdAt.toIso8601String(),
        'fileSizeBytes': fileSizeBytes,
        'imageWidth': imageWidth,
        'imageHeight': imageHeight,
        'stablePath': stablePath,
        'extractedText': extractedText,
        'isScannedPdf': isScannedPdf ? 1 : 0,
        'status': status.name,
        'errorMessage': errorMessage,
      };

  factory Attachment.fromDb(Map<String, dynamic> row) => Attachment(
        id: row['id'] as String,
        fileName: row['fileName'] as String,
        mimeType: row['mimeType'] as String,
        type: AttachmentType.values.firstWhere(
          (e) => e.name == row['type'],
          orElse: () => AttachmentType.unsupported,
        ),
        source: AttachmentSource.values.firstWhere(
          (e) => e.name == row['source'],
          orElse: () => AttachmentSource.filePicker,
        ),
        createdAt: DateTime.parse(row['createdAt'] as String),
        fileSizeBytes: row['fileSizeBytes'] as int?,
        imageWidth: row['imageWidth'] as int?,
        imageHeight: row['imageHeight'] as int?,
        stablePath: row['stablePath'] as String?,
        extractedText: row['extractedText'] as String?,
        isScannedPdf: (row['isScannedPdf'] as int?) == 1,
        status: AttachmentStatus.values.firstWhere(
          (e) => e.name == row['status'],
          orElse: () => AttachmentStatus.error,
        ),
        errorMessage: row['errorMessage'] as String?,
      );

  // ── JSON (export / import, snapshot references) ───────────────────────────

  /// Export-safe JSON — does NOT include base64Data or extractedText.
  /// Only attachment metadata needed to display the message in history.
  Map<String, dynamic> toJson() => {
        'id': id,
        'fileName': fileName,
        'mimeType': mimeType,
        'type': type.name,
        'source': source.name,
        'createdAt': createdAt.toIso8601String(),
        'fileSizeBytes': fileSizeBytes,
        'imageWidth': imageWidth,
        'imageHeight': imageHeight,
        'isScannedPdf': isScannedPdf,
        'status': status.name,
      };

  factory Attachment.fromJson(Map<String, dynamic> json) => Attachment(
        id: json['id'] as String,
        fileName: json['fileName'] as String,
        mimeType: json['mimeType'] as String,
        type: AttachmentType.values.firstWhere(
          (e) => e.name == json['type'],
          orElse: () => AttachmentType.unsupported,
        ),
        source: AttachmentSource.values.firstWhere(
          (e) => e.name == json['source'],
          orElse: () => AttachmentSource.filePicker,
        ),
        createdAt: DateTime.parse(json['createdAt'] as String),
        fileSizeBytes: json['fileSizeBytes'] as int?,
        imageWidth: json['imageWidth'] as int?,
        imageHeight: json['imageHeight'] as int?,
        isScannedPdf: json['isScannedPdf'] as bool? ?? false,
        status: AttachmentStatus.values.firstWhere(
          (e) => e.name == json['status'],
          orElse: () => AttachmentStatus.error,
        ),
        // stablePath and extractedText not included in export
      );
}

/// Serialises a list of [Attachment] IDs for storage in messages.attachmentIds.
String encodeAttachmentIds(List<String> ids) => jsonEncode(ids);

List<String> decodeAttachmentIds(String? raw) {
  if (raw == null || raw.isEmpty) return const [];
  try {
    final list = jsonDecode(raw) as List;
    return list.cast<String>();
  } catch (_) {
    return const [];
  }
}
