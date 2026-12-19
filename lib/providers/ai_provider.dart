import '../errors.dart';
import '../models/content_part.dart';
import '../models/message.dart';
import '../models/model_info.dart';
import '../models/provider_capability.dart';
import '../models/usage_info.dart';
import '../tools/tool_call_assembler.dart';

// Re-export so callers that previously imported ContentPart from here
// continue to compile without changes during Phase 1 migration.
export '../models/content_part.dart';
export '../models/provider_capability.dart';

// ═══════════════════════════════════════════════════════════════════════════
// TOOL DEFINITIONS  (Phase 0 scaffolding — not yet functional)
// ═══════════════════════════════════════════════════════════════════════════

/// JSON-schema parameter definition for a tool.
typedef JsonSchema = Map<String, dynamic>;

/// Describes a tool that a model can call.
///
/// Phase 0: definition class only — no execution, no registry.
/// Phase 3 will add [ToolRegistry], [ToolExecutor], and the execution loop.
class ToolDefinition {
  final String name;
  final String description;
  final JsonSchema parameters;

  const ToolDefinition({
    required this.name,
    required this.description,
    required this.parameters,
  });

  /// Produces the OpenAI-compatible tool JSON format.
  /// Anthropic and Gemini adapters will transform this in Phase 3.
  Map<String, dynamic> toJson() => {
    'type': 'function',
    'function': {
      'name': name,
      'description': description,
      'parameters': parameters,
    },
  };
}

/// How the model should choose which tool to call.
enum ToolChoice {
  /// Model decides whether to call a tool.
  auto,

  /// Model must not call any tool.
  none,

  /// Model must call at least one tool.
  required,
}

// ═══════════════════════════════════════════════════════════════════════════
// CHAT MESSAGE
// ═══════════════════════════════════════════════════════════════════════════

/// A single message in the format expected by all provider adapters.
///
/// Backward-compatibility guarantee:
///   [content] is always populated and is the value every current adapter
///   reads. It equals the joined [textContent] of all [parts] when parts
///   are present, or the original text otherwise.
///
/// Forward-compatibility guarantee:
///   [parts] carries the full typed content. Phase 1 adapters will read
///   [parts] to encode images/files; Phase 0 adapters ignore it safely.
class ChatMessage {
  final String role; // 'user' | 'assistant' | 'system'
  final String content;

  /// Typed content parts. Empty for all Phase 0 text-only messages.
  final List<ContentPart> parts;

  const ChatMessage({
    required this.role,
    required this.content,
    this.parts = const [],
  });

  /// Builds a [ChatMessage] from typed [parts].
  /// [content] is derived so all existing adapters continue to work.
  factory ChatMessage.fromParts(String role, List<ContentPart> parts) {
    final content = parts.map((p) => p.textContent).join('\n');
    return ChatMessage(role: role, content: content, parts: parts);
  }

  /// Builds a [ChatMessage] from a persisted [Message] row.
  ///
  /// If the message carries tool parts (ToolCallPart / ToolResultPart),
  /// they are included so adapters can encode the correct wire format for
  /// multi-turn tool conversations.
  factory ChatMessage.fromMessage(Message m) {
    if (m.toolParts.isNotEmpty) {
      // Re-derive content from parts so adapters that read content still work.
      final content = m.toolParts.map((p) => p.textContent).join('\n');
      return ChatMessage(
        role: m.role,
        content: content.isNotEmpty ? content : m.content,
        parts: m.toolParts,
      );
    }
    return ChatMessage(role: m.role, content: m.content);
  }

  /// Serialises to the minimal format expected by all adapters.
  /// Part encoding is handled inside each adapter's request-body builder
  /// when the adapter supports multi-part content.
  Map<String, dynamic> toJson() => {'role': role, 'content': content};
}

// ═══════════════════════════════════════════════════════════════════════════
// CHAT REQUEST
// ═══════════════════════════════════════════════════════════════════════════

/// The request passed to every provider adapter.
///
/// Design rules:
///   1. Everything in this class is consumed by adapters.
///   2. If a field is not sent to the API, it must not live here.
///      (System prompt is prepended as a [ChatMessage] by [ChatProvider]
///       before the request is constructed — it does not travel on the
///       request object.)
///   3. New optional fields default to safe values so existing adapters
///      need no changes.
///
/// Phase 0 additions vs the original class:
///   - [tools] and [toolChoice] (scaffolding — no adapter sends them yet).
///   - [requiresVision] / [requiresAudio] (hints for [CapabilityValidator]).
class ChatRequest {
  final String modelId;
  final List<ChatMessage> messages;
  final Map<String, dynamic> params;

  // ── Tool scaffolding (Phase 3 activation) ────────────────────────────────

  /// Tools available to the model. Empty list = no tools.
  final List<ToolDefinition> tools;

  /// Controls how the model selects a tool.
  final ToolChoice toolChoice;

  // ── Capability hints (read by CapabilityValidator, not by adapters) ───────

  /// True when at least one message part contains an [ImagePart].
  /// Set by [ChatProvider] based on the attachment list; not set by adapters.
  final bool requiresVision;

  /// True when at least one message part contains an audio attachment.
  final bool requiresAudio;

  /// Derived: true when [tools] is non-empty.
  bool get requiresTools => tools.isNotEmpty;

  const ChatRequest({
    required this.modelId,
    required this.messages,
    this.params = const {},
    this.tools = const [],
    this.toolChoice = ToolChoice.auto,
    this.requiresVision = false,
    this.requiresAudio = false,
  });
}

// ═══════════════════════════════════════════════════════════════════════════
// CHAT RESPONSE / STREAM CHUNK
// ═══════════════════════════════════════════════════════════════════════════

/// The non-streaming response collected from a provider.
class ChatResponse {
  final String content;
  final UsageInfo? usage;
  const ChatResponse({required this.content, this.usage});
}

/// Discriminates the kind of event carried by a [ChatStreamChunk].
///
/// Phase 0: only [text] chunks are emitted.
/// Phase 3: [toolCallDelta] and [toolResult] chunks will be added.
/// Having the enum now means Phase 3 consumers can switch exhaustively
/// without a breaking change to the stream contract.
enum ChunkType {
  /// A piece of text content (the only type in Phase 0).
  text,

  /// A fragment of a tool-call request being streamed from the model.
  /// Added in Phase 3.
  toolCallDelta,

  /// The result of a completed tool execution.
  /// Added in Phase 3 (injected by [ChatProvider], not by adapters).
  toolResult,

  /// The final sentinel chunk indicating the stream is complete.
  done,
}

/// A single event emitted by [AIProvider.streamChat].
///
/// All Phase 0 adapters emit only [ChunkType.text] chunks plus one final
/// [ChunkType.done] chunk. The [type] field defaults to [ChunkType.text]
/// to keep all existing adapter code unchanged.
///
/// Phase 3B adds [ChunkType.toolCallDelta] chunks that carry a
/// [toolCallDelta] payload. Adapters that support tool calling yield these
/// alongside text chunks; the stream consumer feeds them to
/// [ToolCallAssembler].
class ChatStreamChunk {
  /// The type of event this chunk represents.
  final ChunkType type;

  /// Text content delta. Non-empty only for [ChunkType.text] chunks.
  final String delta;

  /// Usage statistics on the final chunk (when the provider supplies them).
  /// Non-null only on the chunk where [isDone] is true.
  final UsageInfo? finalUsage;

  /// True on the terminal chunk. Consumers must stop iterating after this.
  final bool isDone;

  /// Tool-call fragment. Non-null only for [ChunkType.toolCallDelta] chunks.
  final ToolCallDelta? toolCallDelta;

  const ChatStreamChunk({
    this.type = ChunkType.text,
    required this.delta,
    this.finalUsage,
    this.isDone = false,
    this.toolCallDelta,
  });

  /// Convenience constructor for the terminal sentinel.
  const ChatStreamChunk.done({this.finalUsage})
    : type = ChunkType.done,
      delta = '',
      isDone = true,
      toolCallDelta = null;

  /// Convenience constructor for a tool-call delta chunk.
  const ChatStreamChunk.toolDelta(ToolCallDelta delta)
    : type = ChunkType.toolCallDelta,
      delta = '',
      finalUsage = null,
      isDone = false,
      toolCallDelta = delta;
}

// ═══════════════════════════════════════════════════════════════════════════
// PROVIDER HEALTH
// ═══════════════════════════════════════════════════════════════════════════

/// Result of a credential / connection test.
class ProviderHealthResult {
  final bool success;
  final String message;
  final AppError? error;

  const ProviderHealthResult({
    required this.success,
    required this.message,
    this.error,
  });

  factory ProviderHealthResult.ok([String msg = 'Connection successful']) =>
      ProviderHealthResult(success: true, message: msg);

  factory ProviderHealthResult.fail(String msg, [AppError? err]) =>
      ProviderHealthResult(success: false, message: msg, error: err);
}

// ═══════════════════════════════════════════════════════════════════════════
// AI PROVIDER INTERFACE
// ═══════════════════════════════════════════════════════════════════════════

/// Abstract base for every provider adapter.
///
/// Required overrides:
///   [providerId]         — stable string matching [ProviderDefinition.id]
///   [fetchModels]        — live model discovery
///   [streamChat]         — streaming generation
///   [validateCredential] — connection / auth test
///   [providerCapabilities] — set of [ProviderCapability] constants
///   [normalizeError]     — map provider exceptions to [AppError]
///
/// [sendChat] has a default implementation that collects the stream.
abstract class AIProvider {
  String get providerId;

  // ── Model discovery ───────────────────────────────────────────────────────

  Future<List<ModelInfo>> fetchModels(String credentialSecret);

  // ── Chat generation ───────────────────────────────────────────────────────

  /// Stream chat chunks.
  ///
  /// Must yield at least one chunk with [isDone] = true as the final event.
  /// Throws [AppError] on non-recoverable failures before or during streaming.
  Stream<ChatStreamChunk> streamChat(
    ChatRequest request,
    String credentialSecret, {
    void Function()? onCancel,
  });

  /// Non-streaming fallback. Default implementation collects the stream.
  Future<ChatResponse> sendChat(
    ChatRequest request,
    String credentialSecret,
  ) async {
    final buffer = StringBuffer();
    UsageInfo? usage;
    await for (final chunk in streamChat(request, credentialSecret)) {
      buffer.write(chunk.delta);
      if (chunk.isDone) usage = chunk.finalUsage;
    }
    return ChatResponse(content: buffer.toString(), usage: usage);
  }

  // ── Health check ──────────────────────────────────────────────────────────

  /// Must not throw. Returns a [ProviderHealthResult] describing success or
  /// failure.
  Future<ProviderHealthResult> validateCredential(String credentialSecret);

  // ── Capability declaration ────────────────────────────────────────────────

  /// The set of capabilities this provider may offer across its models.
  ///
  /// All values MUST be [ProviderCapability] constants — never raw strings.
  /// Per-model capability flags live on [ModelInfo.capabilities].
  Set<String> get providerCapabilities;

  // ── Error normalisation ───────────────────────────────────────────────────

  AppError normalizeError(Object error, StackTrace stackTrace);
}
