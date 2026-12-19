import 'dart:convert';

import 'artifact.dart';

/// A structured representation of an artifact as produced by AI models.
///
/// This is the internal contract for artifact data exchanged between:
///   - AI provider adapters (parsing model output)
///   - Artifact extraction logic (identifying artifacts in responses)
///   - ArtifactService (creating/storing artifacts)
///
/// Security:
///   - All fields are treated as untrusted model output
///   - Type/language/mimeType are validated before use
///   - Content size is validated
///   - Title is sanitized
///
/// Design:
///   - Provider-independent: works with any model that produces artifacts
///   - Validation happens at the contract level, not in UI
///   - Invalid artifacts are rejected early with clear errors
class ArtifactContract {
  /// Artifact title (required).
  final String title;

  /// Artifact type string — validated against [ArtifactType] on [validate].
  final String type;

  /// Programming language for code artifacts (optional).
  final String? language;

  /// The artifact content (required).
  final String content;

  /// Optional metadata (free-form).
  final Map<String, dynamic>? metadata;

  const ArtifactContract({
    required this.title,
    required this.type,
    this.language,
    required this.content,
    this.metadata,
  });

  // ── Validation ────────────────────────────────────────────────────────────

  /// Validates this contract and returns a normalized [ArtifactContract].
  ///
  /// Throws [ArtifactValidationError] if:
  ///   - title is empty or too long
  ///   - type is invalid
  ///   - content is empty or too large
  ///   - language is missing for code artifacts
  ArtifactContract validate() {
    // Validate title — strip control characters first, then check emptiness
    final sanitizedTitle = title.trim().replaceAll(
      RegExp(r'[\x00-\x1F\x7F]'),
      '',
    );
    if (sanitizedTitle.isEmpty) {
      throw ArtifactValidationError('Artifact title cannot be empty');
    }
    if (sanitizedTitle.length > 200) {
      throw ArtifactValidationError('Artifact title exceeds 200 characters');
    }

    // Validate type
    final artifactType = _parseType(type);
    if (artifactType == null) {
      throw ArtifactValidationError(
        'Invalid artifact type: "$type". '
        'Valid types: markdown, text, code, json, csv, html, svg',
      );
    }

    // Validate content
    if (content.trim().isEmpty) {
      throw ArtifactValidationError('Artifact content cannot be empty');
    }
    if (_utf8ByteLength(content) > 10 * 1024 * 1024) {
      throw ArtifactValidationError('Artifact content exceeds 10 MB');
    }

    // Validate language for code artifacts
    String? validatedLanguage;
    if (artifactType == ArtifactType.code) {
      if (language == null || language!.trim().isEmpty) {
        // Default to 'text' rather than hard-fail — models don't always include
        // the language field even when producing code.
        validatedLanguage = 'text';
      } else {
        validatedLanguage = _normalizeLanguage(language!);
      }
    }

    // Validate metadata size
    if (metadata != null) {
      final metaStr = jsonEncode(metadata);
      if (metaStr.length > 10000) {
        throw ArtifactValidationError('Artifact metadata exceeds 10 KB');
      }
    }

    return ArtifactContract(
      title: sanitizedTitle,
      type: artifactType.name,
      language: validatedLanguage,
      content: content,
      metadata: metadata,
    );
  }

  /// Converts this contract's type string to an [ArtifactType] enum.
  /// Returns null when the type string is not recognised.
  ArtifactType? toArtifactType() => _parseType(type);

  // ── Parsing helpers ───────────────────────────────────────────────────────

  static ArtifactType? _parseType(String typeStr) {
    final normalized = typeStr.trim().toLowerCase();
    return switch (normalized) {
      'markdown' || 'md' => ArtifactType.markdown,
      'text' || 'txt' || 'plain' => ArtifactType.text,
      'code' => ArtifactType.code,
      'json' => ArtifactType.json,
      'csv' => ArtifactType.csv,
      'html' => ArtifactType.html,
      'svg' => ArtifactType.svg,
      _ => null,
    };
  }

  static String _normalizeLanguage(String lang) {
    final n = lang.trim().toLowerCase();
    return switch (n) {
      'js' => 'javascript',
      'ts' => 'typescript',
      'py' => 'python',
      'rb' => 'ruby',
      'kt' => 'kotlin',
      'cs' => 'csharp',
      'cpp' || 'c++' => 'cpp',
      'sh' => 'shell',
      'yml' => 'yaml',
      _ => n,
    };
  }

  static int _utf8ByteLength(String str) {
    int len = 0;
    for (final rune in str.runes) {
      if (rune <= 0x7F) {
        len += 1;
      } else if (rune <= 0x7FF) {
        len += 2;
      } else if (rune <= 0xFFFF) {
        len += 3;
      } else {
        len += 4;
      }
    }
    return len;
  }

  // ── JSON parsing ──────────────────────────────────────────────────────────

  /// Parses an [ArtifactContract] from a JSON map.
  ///
  /// Expected format:
  /// ```json
  /// {
  ///   "title": "My Document",
  ///   "type": "markdown",
  ///   "content": "# Hello\nWorld",
  ///   "language": "dart",  // optional, required for code
  ///   "metadata": {...}    // optional
  /// }
  /// ```
  factory ArtifactContract.fromJson(Map<String, dynamic> json) {
    return ArtifactContract(
      title: json['title'] as String? ?? '',
      type: json['type'] as String? ?? '',
      language: json['language'] as String?,
      content: json['content'] as String? ?? '',
      metadata: json['metadata'] != null
          ? Map<String, dynamic>.from(json['metadata'] as Map)
          : null,
    );
  }

  Map<String, dynamic> toJson() => {
    'title': title,
    'type': type,
    if (language != null) 'language': language,
    'content': content,
    if (metadata != null) 'metadata': metadata,
  };

  @override
  String toString() =>
      'ArtifactContract(title=$title, type=$type, ${content.length} chars)';
}

// ══════════════════════════════════════════════════════════════════════════
// ARTIFACT EXTRACTOR
// ══════════════════════════════════════════════════════════════════════════

/// Extracts artifact contracts from AI model response text.
///
/// Supported protocols (tried in order):
///
/// **Protocol 1 — JSON artifact fences:**
/// ```
/// ```artifact-json
/// { "title": "...", "type": "markdown", "content": "..." }
/// ```
/// ```
///
/// **Protocol 2 — XML-style artifact tags:**
/// ```
/// <artifact title="..." type="code" language="dart">
/// void main() { }
/// </artifact>
/// ```
///
/// Both protocols may appear in the same response. The surrounding text
/// (after markers are stripped) becomes the [ArtifactExtractionResult.cleanedText].
///
/// Security:
///   - All parsed data goes through [ArtifactContract.validate] before use.
///   - Malformed JSON is silently skipped.
///   - Oversized or invalid content is rejected by validation.
///   - The extractor never executes any parsed content.
class ArtifactExtractor {
  // Private constructor — static utility class.
  const ArtifactExtractor._();

  /// Extracts artifact contracts from [responseText].
  ///
  /// Returns an [ArtifactExtractionResult] with validated contracts and cleaned text.
  static ArtifactExtractionResult extract(String responseText) {
    final contracts = <ArtifactContract>[];
    String cleanedText = responseText;

    // ── Strategy 1: JSON artifact fences ─────────────────────────────────
    // Matches: ```artifact-json ... ``` or ```artifact_json ... ```
    final jsonFenceRe = RegExp(
      r'```artifact[-_]?json\s*\n([\s\S]*?)\n```',
      caseSensitive: false,
    );

    for (final match in jsonFenceRe.allMatches(responseText)) {
      final raw = match.group(1) ?? '';
      final contract = _tryParseJsonContract(raw);
      if (contract != null) {
        contracts.add(contract);
        cleanedText = cleanedText.replaceFirst(match.group(0)!, '');
      }
    }

    // ── Strategy 2: XML-style artifact tags ───────────────────────────────
    // Matches: <artifact title="..." type="..." [language="..."]>...</artifact>
    final xmlTagRe = RegExp(
      r'<artifact\b([^>]*)>([\s\S]*?)</artifact>',
      caseSensitive: false,
    );

    for (final match in xmlTagRe.allMatches(responseText)) {
      final attrStr = match.group(1) ?? '';
      final content = (match.group(2) ?? '').trim();
      final attrs = _parseXmlAttributes(attrStr);

      final contract = _tryValidate(
        ArtifactContract(
          title: attrs['title'] ?? 'Untitled',
          type: attrs['type'] ?? 'text',
          language: attrs['language'],
          content: content,
        ),
      );

      if (contract != null) {
        contracts.add(contract);
        cleanedText = cleanedText.replaceFirst(match.group(0)!, '');
      }
    }

    // Collapse excess blank lines left by removed markers.
    cleanedText = cleanedText.replaceAll(RegExp(r'\n{3,}'), '\n\n').trim();

    return ArtifactExtractionResult(
      contracts: contracts,
      cleanedText: cleanedText,
    );
  }

  // ── Private helpers ───────────────────────────────────────────────────────

  static ArtifactContract? _tryParseJsonContract(String raw) {
    try {
      final decoded = jsonDecode(raw.trim());
      if (decoded is! Map<String, dynamic>) return null;
      return _tryValidate(ArtifactContract.fromJson(decoded));
    } catch (_) {
      return null;
    }
  }

  static ArtifactContract? _tryValidate(ArtifactContract contract) {
    try {
      return contract.validate();
    } on ArtifactValidationError {
      return null;
    }
  }

  /// Parses `key="value"` and `key='value'` pairs from an attribute string.
  static Map<String, String> _parseXmlAttributes(String attrStr) {
    final attrs = <String, String>{};
    // Match key="value" or key='value'
    final re = RegExp(r'''(\w[\w-]*)=['"]([^'"]*)['"']''');
    for (final m in re.allMatches(attrStr)) {
      attrs[m.group(1)!] = m.group(2)!;
    }
    return attrs;
  }
}

// ══════════════════════════════════════════════════════════════════════════
// RESULT
// ══════════════════════════════════════════════════════════════════════════

/// The result of artifact extraction from a response.
class ArtifactExtractionResult {
  /// Validated artifact contracts found in the response.
  final List<ArtifactContract> contracts;

  /// Response text with artifact markers removed, ready for display.
  final String cleanedText;

  const ArtifactExtractionResult({
    required this.contracts,
    required this.cleanedText,
  });

  bool get hasArtifacts => contracts.isNotEmpty;
  int get artifactCount => contracts.length;
}

// ══════════════════════════════════════════════════════════════════════════
// ERRORS
// ══════════════════════════════════════════════════════════════════════════

/// Thrown when artifact data fails validation.
class ArtifactValidationError implements Exception {
  final String message;
  const ArtifactValidationError(this.message);

  @override
  String toString() => 'ArtifactValidationError: $message';
}
