/// Content parts for multi-modal messages.
///
/// A [ContentPart] represents one element of a [ChatMessage]'s content.
/// The sealed hierarchy allows adapters and the UI to switch exhaustively
/// over all part types without cast checks.
///
/// Phase 0: [TextPart] is the only active type.
/// Phase 1: [ImagePart] and [FilePart] — real transport logic added.
/// Phase 3: [ToolCallPart] and [ToolResultPart] — ACTIVE.
///
/// Placement: lib/models/ — content parts are data models, not provider
/// infrastructure. They must not import anything from lib/providers/.
sealed class ContentPart {
  const ContentPart();

  /// Returns the plain-text representation of this part.
  ///
  /// Used by:
  ///   - [ChatMessage] to derive its [content] string for adapters that do
  ///     not yet handle multi-part messages.
  ///   - Token estimation (chars/4 heuristic).
  ///   - Display in UI when no richer renderer is available.
  String get textContent;
}

// ── Text ──────────────────────────────────────────────────────────────────

/// Plain text — the only active content part in Phase 0.
final class TextPart extends ContentPart {
  final String text;
  const TextPart(this.text);

  @override
  String get textContent => text;

  /// Provider-agnostic JSON representation.
  /// Adapters that need a provider-specific format (e.g. OpenAI content
  /// parts) transform this in their own request-body builders.
  Map<String, dynamic> toJson() => {'type': 'text', 'text': text};
}

// ── Image ─────────────────────────────────────────────────────────────────

/// A base64-encoded image attached to a message.
///
/// [toJson] is intentionally NOT provider-specific — each adapter encodes
/// images in its own format (OpenAI image_url, Anthropic source block, etc.)
/// and must NOT rely on this method for API requests.
final class ImagePart extends ContentPart {
  /// Raw bytes encoded as standard Base64 (no data-URI prefix).
  final String base64Data;

  /// IANA media type, e.g. 'image/jpeg', 'image/png', 'image/webp'.
  final String mimeType;

  const ImagePart({required this.base64Data, required this.mimeType});

  @override
  String get textContent => '[image: $mimeType]';

  /// Internal representation. Adapters MUST NOT pass this to provider APIs.
  /// Phase 1 adapters construct provider-specific payloads directly.
  Map<String, dynamic> toJson() => {
    'type': 'image',
    'mimeType': mimeType,
    'data': base64Data,
  };
}

// ── File ──────────────────────────────────────────────────────────────────

/// A file attachment.
///
/// For text-based files (TXT, CSV, source code), [extractedText] holds the
/// decoded content injected into the message context.
final class FilePart extends ContentPart {
  final String fileName;

  /// IANA media type, e.g. 'application/pdf', 'text/plain'.
  final String mimeType;

  /// Pre-extracted text content. Null when the file has not been processed.
  final String? extractedText;

  const FilePart({
    required this.fileName,
    required this.mimeType,
    this.extractedText,
  });

  @override
  String get textContent => extractedText ?? '[file: $fileName ($mimeType)]';

  Map<String, dynamic> toJson() => {
    'type': 'file',
    'fileName': fileName,
    'mimeType': mimeType,
    if (extractedText != null) 'extractedText': extractedText,
  };
}

// ── Tool Call ─────────────────────────────────────────────────────────────

/// A model-requested tool invocation embedded in a message.
///
/// Used in assistant messages so the conversation history can be
/// reconstructed faithfully for multi-turn tool execution.
/// Adapters read these when building the `tool_calls` / `tool_use`
/// sections of subsequent requests.
///
/// Security: [argumentsJson] is treated as untrusted model output.
/// It is validated by [ToolArgumentValidator] before execution — never
/// executed directly.
final class ToolCallPart extends ContentPart {
  /// Provider-assigned unique ID for this call.
  final String callId;

  /// Name of the tool the model wants to invoke.
  final String toolName;

  /// Raw JSON string of arguments as emitted by the model.
  final String argumentsJson;

  const ToolCallPart({
    required this.callId,
    required this.toolName,
    required this.argumentsJson,
  });

  @override
  String get textContent => '[tool_call: $toolName($callId)]';

  Map<String, dynamic> toJson() => {
    'type': 'tool_call',
    'callId': callId,
    'toolName': toolName,
    'argumentsJson': argumentsJson,
  };

  factory ToolCallPart.fromJson(Map<String, dynamic> json) => ToolCallPart(
    callId: json['callId'] as String,
    toolName: json['toolName'] as String,
    argumentsJson: json['argumentsJson'] as String? ?? '{}',
  );
}

// ── Tool Result ───────────────────────────────────────────────────────────

/// The result of a tool execution, embedded in the conversation history.
///
/// Tool-result messages (role = 'tool') carry one or more [ToolResultPart]s.
/// Adapters read these when building the next model request so the model
/// knows what each tool returned.
///
/// Security: [output] is untrusted data — it is NEVER interpreted as an
/// instruction by the Tool Engine or any adapter.
final class ToolResultPart extends ContentPart {
  /// Matches the [ToolCallPart.callId] this result answers.
  final String callId;

  /// Name of the tool that was executed.
  final String toolName;

  /// The output string returned by the tool (possibly truncated).
  final String output;

  /// True when the execution completed successfully.
  final bool isSuccess;

  /// True when [output] was truncated to fit the result size limit.
  final bool isTruncated;

  const ToolResultPart({
    required this.callId,
    required this.toolName,
    required this.output,
    required this.isSuccess,
    this.isTruncated = false,
  });

  @override
  String get textContent => '[tool_result: $toolName($callId)] $output';

  Map<String, dynamic> toJson() => {
    'type': 'tool_result',
    'callId': callId,
    'toolName': toolName,
    'output': output,
    'isSuccess': isSuccess,
    'isTruncated': isTruncated,
  };

  factory ToolResultPart.fromJson(Map<String, dynamic> json) => ToolResultPart(
    callId: json['callId'] as String,
    toolName: json['toolName'] as String,
    output: json['output'] as String? ?? '',
    isSuccess: json['isSuccess'] as bool? ?? false,
    isTruncated: json['isTruncated'] as bool? ?? false,
  );
}

// ── Artifact ──────────────────────────────────────────────────────────────

/// A reference to an artifact embedded in a message.
///
/// Messages reference artifacts rather than duplicating their content.
/// The artifact itself is stored independently and can be viewed/edited/versioned.
///
/// Phase 4: Artifacts — structured work products (documents, code, JSON, etc.)
/// created by AI and persisted with full version history.
final class ArtifactPart extends ContentPart {
  /// The ID of the artifact this part references.
  final String artifactId;

  /// The artifact title (for display in message).
  final String title;

  /// The artifact type.
  final String type;

  /// The version number this message initially referenced.
  /// When the artifact is regenerated, this preserves which version was
  /// originally created by this message.
  final int initialVersion;

  const ArtifactPart({
    required this.artifactId,
    required this.title,
    required this.type,
    required this.initialVersion,
  });

  @override
  String get textContent => '[artifact: $title (type=$type)]';

  Map<String, dynamic> toJson() => {
    'type': 'artifact',
    'artifactId': artifactId,
    'title': title,
    'artifactType': type,
    'initialVersion': initialVersion,
  };

  factory ArtifactPart.fromJson(Map<String, dynamic> json) => ArtifactPart(
    artifactId: json['artifactId'] as String,
    title: json['title'] as String? ?? 'Untitled',
    type: json['artifactType'] as String? ?? 'text',
    initialVersion: json['initialVersion'] as int? ?? 1,
  );
}

// ── Factory helper ────────────────────────────────────────────────────────

/// Deserialises a [ContentPart] from its [toJson] representation.
/// Returns null for unknown types.
ContentPart? contentPartFromJson(Map<String, dynamic> json) {
  final type = json['type'] as String?;
  return switch (type) {
    'text' => TextPart(json['text'] as String? ?? ''),
    'image' => ImagePart(
      base64Data: json['data'] as String? ?? '',
      mimeType: json['mimeType'] as String? ?? 'image/jpeg',
    ),
    'file' => FilePart(
      fileName: json['fileName'] as String? ?? '',
      mimeType: json['mimeType'] as String? ?? 'application/octet-stream',
      extractedText: json['extractedText'] as String?,
    ),
    'tool_call' => ToolCallPart.fromJson(json),
    'tool_result' => ToolResultPart.fromJson(json),
    'artifact' => ArtifactPart.fromJson(json),
    _ => null,
  };
}
