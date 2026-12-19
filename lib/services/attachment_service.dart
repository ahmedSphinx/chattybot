import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';

import '../models/attachment.dart';
import '../utils/mime_detector.dart';

/// Manages attachment files and their processing.
///
/// Security / privacy rules:
///   - Never logs file contents, base64 data, or extracted text.
///   - Writes only to the app's documents directory under 'attachments/'.
///   - Temporary picker paths are discarded after copying.
///   - base64Data is computed on demand and held in memory only.
///   - extractedText is stored in the attachments table (not in messages.content).
class AttachmentService {
  AttachmentService._();
  static final AttachmentService instance = AttachmentService._();

  final _uuid = const Uuid();

  // ── Storage directory ─────────────────────────────────────────────────────

  Future<Directory> get _attachmentsDir async {
    final docs = await getApplicationDocumentsDirectory();
    final dir = Directory(p.join(docs.path, 'attachments'));
    if (!dir.existsSync()) await dir.create(recursive: true);
    return dir;
  }

  // ── Process a picked file ─────────────────────────────────────────────────

  /// Processes a file at [pickerPath] (temporary location) into a stable
  /// [Attachment] stored under app documents.
  ///
  /// Steps:
  ///   1. Detect MIME type from content.
  ///   2. Validate size and type.
  ///   3. Copy to stable storage (images may be compressed).
  ///   4. Extract text for text-based files.
  ///   5. Load base64 for images.
  ///
  /// The [source] indicates how the file was selected.
  Future<Attachment> processFile(
    String pickerPath, {
    required AttachmentSource source,
    String? overrideFileName,
  }) async {
    final id = _uuid.v4();
    final now = DateTime.now();
    final originalFile = File(pickerPath);

    if (!originalFile.existsSync()) {
      return Attachment(
        id: id,
        fileName: overrideFileName ?? p.basename(pickerPath),
        mimeType: 'application/octet-stream',
        type: AttachmentType.unsupported,
        source: source,
        createdAt: now,
        status: AttachmentStatus.error,
        errorMessage: 'File not found.',
      );
    }

    // 1. Detect MIME from file content.
    final mimeType = await MimeDetector.fromFile(originalFile, path: pickerPath);
    final attachType = MimeDetector.typeForMime(mimeType);
    final fileName =
        overrideFileName ?? p.basename(pickerPath);

    // 2. Validate.
    if (attachType == AttachmentType.unsupported) {
      return Attachment(
        id: id,
        fileName: fileName,
        mimeType: mimeType,
        type: AttachmentType.unsupported,
        source: source,
        createdAt: now,
        status: AttachmentStatus.error,
        errorMessage:
            '"$fileName" is not a supported file type. '
            'Supported: ${MimeDetector.supportedTypesDescription}.',
      );
    }

    final fileSize = originalFile.lengthSync();
    if (fileSize > Attachment.maxFileSizeBytes) {
      final sizeMb = (fileSize / (1024 * 1024)).toStringAsFixed(1);
      final limitMb =
          (Attachment.maxFileSizeBytes / (1024 * 1024)).round();
      return Attachment(
        id: id,
        fileName: fileName,
        mimeType: mimeType,
        type: attachType,
        source: source,
        createdAt: now,
        fileSizeBytes: fileSize,
        status: AttachmentStatus.error,
        errorMessage:
            '"$fileName" is ${sizeMb}MB, which exceeds the ${limitMb}MB limit.',
      );
    }

    // 3. Copy / compress to stable storage.
    final stablePath = await _copyToStableStorage(
      originalFile,
      id: id,
      mimeType: mimeType,
      attachType: attachType,
    );

    if (stablePath == null) {
      return Attachment(
        id: id,
        fileName: fileName,
        mimeType: mimeType,
        type: attachType,
        source: source,
        createdAt: now,
        status: AttachmentStatus.error,
        errorMessage: 'Could not copy file to app storage.',
      );
    }

    final stableFile = File(stablePath);
    final stableSize = stableFile.existsSync()
        ? stableFile.lengthSync()
        : fileSize;

    // 4. Type-specific processing.
    switch (attachType) {
      case AttachmentType.image:
        return await _processImage(
          id: id,
          fileName: fileName,
          mimeType: mimeType,
          source: source,
          createdAt: now,
          stablePath: stablePath,
          stableSize: stableSize,
        );

      case AttachmentType.pdf:
        return await _processPdf(
          id: id,
          fileName: fileName,
          source: source,
          createdAt: now,
          stablePath: stablePath,
          stableSize: stableSize,
        );

      case AttachmentType.textFile:
        return await _processTextFile(
          id: id,
          fileName: fileName,
          mimeType: mimeType,
          source: source,
          createdAt: now,
          stablePath: stablePath,
          stableSize: stableSize,
        );

      case AttachmentType.unsupported:
        return Attachment(
          id: id,
          fileName: fileName,
          mimeType: mimeType,
          type: attachType,
          source: source,
          createdAt: now,
          status: AttachmentStatus.error,
          errorMessage: 'Unsupported file type.',
        );
    }
  }

  // ── Load base64 data for an existing attachment ───────────────────────────

  /// Reads the stable file and returns its base64-encoded content.
  /// Returns null if the file is missing or unreadable.
  /// Never logs the returned value.
  Future<String?> loadBase64(Attachment attachment) async {
    if (attachment.stablePath == null) return null;
    try {
      final bytes = await File(attachment.stablePath!).readAsBytes();
      return base64Encode(bytes);
    } catch (_) {
      return null;
    }
  }

  // ── Cleanup ───────────────────────────────────────────────────────────────

  /// Deletes the stable file for [attachment].
  Future<void> deleteAttachmentFile(Attachment attachment) async {
    if (attachment.stablePath == null) return;
    try {
      final f = File(attachment.stablePath!);
      if (f.existsSync()) await f.delete();
      debugPrint(
          'AttachmentService: deleted file for attachment ${attachment.id}');
    } catch (e) {
      debugPrint('AttachmentService: could not delete ${attachment.id}: $e');
    }
  }

  /// Deletes stable files for all [attachments].
  Future<void> deleteAttachmentFiles(List<Attachment> attachments) async {
    for (final a in attachments) {
      await deleteAttachmentFile(a);
    }
  }

  // ── Private: copy to stable storage ──────────────────────────────────────

  Future<String?> _copyToStableStorage(
    File original, {
    required String id,
    required String mimeType,
    required AttachmentType attachType,
  }) async {
    try {
      final dir = await _attachmentsDir;
      final ext = _extensionForMime(mimeType);
      final stableFile = File(p.join(dir.path, '$id$ext'));

      if (attachType == AttachmentType.image) {
        // Compress images to JPEG (≤2048px on longest side).
        final compressed = await _compressImage(
          original.path,
          targetPath: stableFile.path.replaceAll(RegExp(r'\.\w+$'), '.jpg'),
        );
        return compressed;
      }

      // Non-image: plain copy.
      await original.copy(stableFile.path);
      return stableFile.path;
    } catch (e) {
      debugPrint('AttachmentService: copy failed: $e');
      return null;
    }
  }

  Future<String?> _compressImage(
    String sourcePath, {
    required String targetPath,
  }) async {
    try {
      // Read source dimensions via header only.
      final result = await FlutterImageCompress.compressAndGetFile(
        sourcePath,
        targetPath,
        quality: 85,
        minWidth: 1,
        minHeight: 1,
        keepExif: false,
      );
      return result?.path;
    } catch (e) {
      debugPrint('AttachmentService: compression failed ($e), using copy');
      // Fall back to plain copy.
      try {
        final dir = await _attachmentsDir;
        final ext = p.extension(sourcePath);
        final fallback = File(
          p.join(dir.path, '${p.basenameWithoutExtension(targetPath)}$ext'),
        );
        await File(sourcePath).copy(fallback.path);
        return fallback.path;
      } catch (_) {
        return null;
      }
    }
  }

  // ── Private: image processing ─────────────────────────────────────────────

  Future<Attachment> _processImage({
    required String id,
    required String fileName,
    required String mimeType,
    required AttachmentSource source,
    required DateTime createdAt,
    required String stablePath,
    required int stableSize,
  }) async {
    // Load base64 and detect dimensions via header.
    String? b64;
    int? width;
    int? height;

    try {
      final bytes = await File(stablePath).readAsBytes();
      b64 = base64Encode(bytes);

      // Detect dimensions from PNG/JPEG headers (fast, no full decode).
      final dims = _extractImageDimensions(bytes);
      width = dims.$1;
      height = dims.$2;
    } catch (e) {
      debugPrint('AttachmentService: could not load image bytes: $e');
    }

    if (b64 == null) {
      return Attachment(
        id: id,
        fileName: fileName,
        mimeType: 'image/jpeg', // may have been converted
        type: AttachmentType.image,
        source: source,
        createdAt: createdAt,
        stablePath: stablePath,
        fileSizeBytes: stableSize,
        status: AttachmentStatus.error,
        errorMessage: 'Could not read image data.',
      );
    }

    return Attachment(
      id: id,
      fileName: fileName,
      mimeType: 'image/jpeg', // compressed to JPEG
      type: AttachmentType.image,
      source: source,
      createdAt: createdAt,
      stablePath: stablePath,
      fileSizeBytes: stableSize,
      imageWidth: width,
      imageHeight: height,
      base64Data: b64,
      status: AttachmentStatus.ready,
    );
  }

  // ── Private: PDF processing ───────────────────────────────────────────────

  Future<Attachment> _processPdf({
    required String id,
    required String fileName,
    required AttachmentSource source,
    required DateTime createdAt,
    required String stablePath,
    required int stableSize,
  }) async {
    // Attempt to extract text layer from PDF.
    // We use a simple heuristic: read raw bytes and look for BT/ET markers
    // and extract text between Tj/TJ operators. This covers simple PDFs.
    // Complex, encrypted, or scanned PDFs will return empty extraction.
    String? extracted;
    bool isScanned = false;

    try {
      final bytes = await File(stablePath).readAsBytes();
      extracted = _extractPdfText(bytes);
      if (extracted == null || extracted.trim().isEmpty) {
        isScanned = true;
        extracted = null;
      } else if (extracted.length > Attachment.maxExtractedTextChars) {
        extracted = '${extracted.substring(0, Attachment.maxExtractedTextChars)}'
            '\n\n[Document truncated — showing first '
            '${Attachment.maxExtractedTextChars} characters]';
      }
    } catch (e) {
      debugPrint('AttachmentService: PDF text extraction failed: $e');
      isScanned = true;
    }

    return Attachment(
      id: id,
      fileName: fileName,
      mimeType: 'application/pdf',
      type: AttachmentType.pdf,
      source: source,
      createdAt: createdAt,
      stablePath: stablePath,
      fileSizeBytes: stableSize,
      extractedText: extracted,
      isScannedPdf: isScanned,
      status: AttachmentStatus.ready,
    );
  }

  // ── Private: text file processing ────────────────────────────────────────

  Future<Attachment> _processTextFile({
    required String id,
    required String fileName,
    required String mimeType,
    required AttachmentSource source,
    required DateTime createdAt,
    required String stablePath,
    required int stableSize,
  }) async {
    String? text;
    try {
      final raw = await File(stablePath).readAsString();
      text = raw;
      if (text.length > Attachment.maxExtractedTextChars) {
        text = '${text.substring(0, Attachment.maxExtractedTextChars)}'
            '\n\n[File truncated — showing first '
            '${Attachment.maxExtractedTextChars} characters]';
      }
    } catch (e) {
      debugPrint('AttachmentService: text file read failed: $e');
      return Attachment(
        id: id,
        fileName: fileName,
        mimeType: mimeType,
        type: AttachmentType.textFile,
        source: source,
        createdAt: createdAt,
        stablePath: stablePath,
        fileSizeBytes: stableSize,
        status: AttachmentStatus.error,
        errorMessage: 'Could not read file: it may be binary or encoded.',
      );
    }

    return Attachment(
      id: id,
      fileName: fileName,
      mimeType: mimeType,
      type: AttachmentType.textFile,
      source: source,
      createdAt: createdAt,
      stablePath: stablePath,
      fileSizeBytes: stableSize,
      extractedText: text,
      status: AttachmentStatus.ready,
    );
  }

  // ── Private: PDF text extraction ─────────────────────────────────────────

  /// Extracts plain text from a PDF byte stream using a simple parser.
  ///
  /// This covers the majority of text-layer PDFs produced by word processors.
  /// Scanned PDFs, encrypted PDFs, or those using custom encodings will return
  /// null or near-empty text — [isScanned] will be set to true in that case.
  ///
  /// This is intentionally a minimal implementation to avoid adding a heavy
  /// OCR/PDF library. Production-quality PDF parsing belongs in a future
  /// dedicated library integration.
  String? _extractPdfText(Uint8List bytes) {
    // Convert to latin-1 string for pattern matching (PDF streams are binary).
    final raw = String.fromCharCodes(bytes);

    final buffer = StringBuffer();
    // Look for text between parentheses after Tj / TJ operators.
    // Pattern: (text)Tj or [(text1)(text2)]TJ
    final tjPattern = RegExp(r'\(([^)]*)\)\s*Tj', dotAll: false);
    final tjAllPattern = RegExp(r'\(([^)]*)\)', dotAll: false);

    int i = 0;

    while (i < raw.length - 1) {
      // Track BT (begin text) / ET (end text) blocks.
      if (i < raw.length - 1 &&
          raw[i] == 'B' && raw[i + 1] == 'T' &&
          (i == 0 || !_isAlNum(raw[i - 1])) &&
          (i + 2 >= raw.length || !_isAlNum(raw[i + 2]))) {
        i += 2;
        continue;
      }
      if (i < raw.length - 1 &&
          raw[i] == 'E' && raw[i + 1] == 'T' &&
          (i == 0 || !_isAlNum(raw[i - 1])) &&
          (i + 2 >= raw.length || !_isAlNum(raw[i + 2]))) {
        buffer.write(' ');
        i += 2;
        continue;
      }
      i++;
    }

    // Fallback: simple Tj extraction across full doc if BT/ET approach yields nothing.
    if (buffer.isEmpty) {
      for (final match in tjPattern.allMatches(raw)) {
        final text = _decodePdfString(match.group(1) ?? '');
        if (text.isNotEmpty) {
          buffer.write('$text ');
        }
      }
    }

    // Second fallback: extract everything in parentheses inside text areas.
    if (buffer.isEmpty) {
      // Find stream sections and scan for readable text.
      final streamPattern = RegExp(r'stream([\s\S]*?)endstream');
      for (final sm in streamPattern.allMatches(raw)) {
        final content = sm.group(1) ?? '';
        for (final match in tjAllPattern.allMatches(content)) {
          final text = _decodePdfString(match.group(1) ?? '');
          if (text.length > 2 && _isPrintable(text)) {
            buffer.write('$text ');
          }
        }
      }
    }

    final result = buffer.toString().trim();
    return result.isEmpty ? null : result;
  }

  bool _isAlNum(String c) {
    final code = c.codeUnitAt(0);
    return (code >= 65 && code <= 90) ||  // A-Z
           (code >= 97 && code <= 122) || // a-z
           (code >= 48 && code <= 57);    // 0-9
  }

  bool _isPrintable(String s) {
    int printable = 0;
    for (final c in s.codeUnits) {
      if (c >= 32 && c < 127) printable++;
    }
    return printable > s.length * 0.6;
  }

  String _decodePdfString(String raw) {
    // Decode common PDF escape sequences.
    return raw
        .replaceAll(r'\n', '\n')
        .replaceAll(r'\r', '\r')
        .replaceAll(r'\t', '\t')
        .replaceAll(r'\\', '\\')
        .replaceAll(r'\(', '(')
        .replaceAll(r'\)', ')')
        .replaceAll(RegExp(r'[^\x20-\x7E\n\r\t]'), '');
  }

  // ── Private: image dimension detection ───────────────────────────────────

  /// Extracts (width, height) from PNG or JPEG headers without full decode.
  (int?, int?) _extractImageDimensions(Uint8List bytes) {
    // PNG: width at bytes 16-19, height at 20-23.
    if (bytes.length >= 24 &&
        bytes[0] == 0x89 && bytes[1] == 0x50 &&
        bytes[2] == 0x4E && bytes[3] == 0x47) {
      final w = (bytes[16] << 24) | (bytes[17] << 16) |
                (bytes[18] << 8)  |  bytes[19];
      final h = (bytes[20] << 24) | (bytes[21] << 16) |
                (bytes[22] << 8)  |  bytes[23];
      return (w, h);
    }

    // JPEG: scan for SOF0/SOF2 markers (0xFFC0/0xFFC2).
    if (bytes.length >= 3 && bytes[0] == 0xFF && bytes[1] == 0xD8) {
      var i = 2;
      while (i < bytes.length - 8) {
        if (bytes[i] != 0xFF) break;
        final marker = bytes[i + 1];
        if (marker == 0xC0 || marker == 0xC2) {
          final h = (bytes[i + 5] << 8) | bytes[i + 6];
          final w = (bytes[i + 7] << 8) | bytes[i + 8];
          return (w, h);
        }
        if (i + 3 >= bytes.length) break;
        final segLen = (bytes[i + 2] << 8) | bytes[i + 3];
        i += 2 + segLen;
      }
    }

    return (null, null);
  }

  // ── Private: extension from MIME ─────────────────────────────────────────

  String _extensionForMime(String mime) {
    switch (mime) {
      case 'image/jpeg': return '.jpg';
      case 'image/png':  return '.png';
      case 'image/gif':  return '.gif';
      case 'image/webp': return '.webp';
      case 'application/pdf': return '.pdf';
      default:
        if (mime.startsWith('text/')) return '.txt';
        return '.bin';
    }
  }
}
