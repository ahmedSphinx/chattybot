import 'dart:io';
import 'dart:typed_data';

import 'package:mime/mime.dart';

import '../models/attachment.dart';

/// Detects MIME type and [AttachmentType] from file content + extension.
///
/// Order of checks:
///   1. Magic bytes (file signature) — most reliable.
///   2. `package:mime` extension lookup — fast fallback.
///   3. 'application/octet-stream' — unknown binary default.
///
/// Does NOT network-call or upload anything.
abstract final class MimeDetector {
  MimeDetector._();

  // ── Magic-byte signatures ─────────────────────────────────────────────────

  static const _jpegMagic  = [0xFF, 0xD8, 0xFF];
  static const _pngMagic   = [0x89, 0x50, 0x4E, 0x47];
  static const _gifMagic   = [0x47, 0x49, 0x46];
  static const _webpMagic  = [0x52, 0x49, 0x46, 0x46]; // RIFF (need +8)
  static const _pdfMagic   = [0x25, 0x50, 0x44, 0x46]; // %PDF

  /// Returns a MIME type string detected from [bytes] (first 12 bytes sufficient).
  static String fromBytes(Uint8List bytes, {String? path}) {
    if (bytes.length >= 4) {
      if (_startsWith(bytes, _jpegMagic)) return 'image/jpeg';
      if (_startsWith(bytes, _pngMagic))  return 'image/png';
      if (_startsWith(bytes, _gifMagic))  return 'image/gif';
      if (_startsWith(bytes, _pdfMagic))  return 'application/pdf';

      // WebP: RIFF????WEBP
      if (_startsWith(bytes, _webpMagic) && bytes.length >= 12) {
        final webp = bytes.sublist(8, 12);
        if (_eq(webp, [0x57, 0x45, 0x42, 0x50])) return 'image/webp';
      }
    }

    // Fall back to extension-based lookup.
    if (path != null) {
      final ext = path.toLowerCase().split('.').last;
      final byExtension = _byExtension(ext);
      if (byExtension != null) return byExtension;
    }

    return 'application/octet-stream';
  }

  /// Reads the first 12 bytes of [file] and detects its MIME type.
  static Future<String> fromFile(File file, {String? path}) async {
    try {
      final raf = await file.open();
      final header = Uint8List(12);
      await raf.readInto(header);
      await raf.close();
      return fromBytes(header, path: path ?? file.path);
    } catch (_) {
      // Can't read file — fall back to extension.
      final p = path ?? file.path;
      final ext = p.toLowerCase().split('.').last;
      return _byExtension(ext) ?? 'application/octet-stream';
    }
  }

  /// Returns the [AttachmentType] for a MIME type string.
  static AttachmentType typeForMime(String mime) {
    final lower = mime.toLowerCase();
    if (lower.startsWith('image/')) return AttachmentType.image;
    if (lower == 'application/pdf') return AttachmentType.pdf;
    if (_isTextMime(lower)) return AttachmentType.textFile;
    return AttachmentType.unsupported;
  }

  // ── Supported types list ──────────────────────────────────────────────────

  /// Human-readable description of supported attachment types shown to users.
  static const String supportedTypesDescription =
      'Images (JPEG, PNG, WebP, GIF), PDFs, '
      'text files (TXT, MD, CSV, JSON, source code)';

  /// Returns true if [mime] is something ChattyBot can meaningfully process.
  static bool isSupportedMime(String mime) =>
      typeForMime(mime) != AttachmentType.unsupported;

  // ── Private helpers ───────────────────────────────────────────────────────

  static bool _startsWith(Uint8List bytes, List<int> prefix) {
    if (bytes.length < prefix.length) return false;
    for (var i = 0; i < prefix.length; i++) {
      if (bytes[i] != prefix[i]) return false;
    }
    return true;
  }

  static bool _eq(Uint8List a, List<int> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  static bool _isTextMime(String mime) {
    if (mime.startsWith('text/')) return true;
    const knownTextMimes = {
      'application/json',
      'application/xml',
      'application/javascript',
      'application/x-sh',
      'application/x-python',
      'application/x-httpd-php',
      'application/yaml',
      'application/x-yaml',
      'application/toml',
      'application/ld+json',
    };
    return knownTextMimes.contains(mime);
  }

  static String? _byExtension(String ext) {
    // mime package lookup.
    final mimeResult = lookupMimeType('.$ext');
    if (mimeResult != null) return mimeResult;

    // Manual fallbacks for common code extensions the mime package may miss.
    const extras = {
      'dart': 'text/x-dart',
      'kt': 'text/x-kotlin',
      'swift': 'text/x-swift',
      'rs': 'text/x-rust',
      'go': 'text/x-go',
      'rb': 'text/x-ruby',
      'php': 'text/x-php',
      'sh': 'text/x-sh',
      'bash': 'text/x-sh',
      'zsh': 'text/x-sh',
      'ps1': 'text/x-powershell',
      'sql': 'text/x-sql',
      'yaml': 'application/yaml',
      'yml': 'application/yaml',
      'toml': 'application/toml',
      'tf': 'text/x-terraform',
      'md': 'text/markdown',
      'markdown': 'text/markdown',
    };
    return extras[ext];
  }
}
