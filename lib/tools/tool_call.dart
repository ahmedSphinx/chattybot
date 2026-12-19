/// Runtime representation of a tool call requested by the model.
///
/// Security contract:
///   - A [ToolCall] is UNTRUSTED input — it came from model output.
///   - Arguments must be validated before execution.
///   - The [toolName] must resolve through [ToolRegistry] to an explicitly
///     registered implementation. It must never be used to dispatch
///     dynamically to arbitrary code.
///   - [ToolCall] objects are never executed directly; they are passed to
///     [ToolExecutor.execute] which performs all validation and policy checks.
library;

/// A single tool call requested by the model in a response.
///
/// May arrive as:
///   a) A complete JSON object in a non-streaming response.
///   b) Incrementally as [toolCallDelta] chunks, assembled by
///      [ToolCallAssembler] into a complete [ToolCall].
///
/// A [ToolCall] is considered INCOMPLETE until [argumentsJson] is fully
/// received and [isComplete] is true. NEVER execute an incomplete call.
class ToolCall {
  /// Provider-assigned unique ID for this call within a response.
  /// Used to match results back to the originating call.
  final String callId;

  /// The name of the tool the model wants to invoke.
  /// Resolved through [ToolRegistry] — never used as a raw dispatch key.
  final String toolName;

  /// Raw JSON string of the arguments as emitted by the model.
  /// May be empty or incomplete during streaming assembly.
  final String argumentsJson;

  /// Parsed arguments. Null until [argumentsJson] has been successfully
  /// parsed. Populated by [ToolCallAssembler.complete].
  final Map<String, dynamic>? parsedArguments;

  /// Position of this call in a multi-call response.
  /// Ordering starts at 0. Used to preserve call sequence when a model
  /// emits multiple tool calls in one response.
  final int index;

  const ToolCall({
    required this.callId,
    required this.toolName,
    required this.argumentsJson,
    this.parsedArguments,
    this.index = 0,
  });

  /// True when this call has parsed arguments and is ready for validation
  /// and execution. False for incomplete streaming calls.
  bool get isComplete => parsedArguments != null;

  /// Returns a copy with parsed arguments attached.
  ToolCall withParsedArguments(Map<String, dynamic> args) => ToolCall(
        callId: callId,
        toolName: toolName,
        argumentsJson: argumentsJson,
        parsedArguments: args,
        index: index,
      );

  @override
  String toString() =>
      'ToolCall(id=$callId, tool=$toolName, index=$index, '
      'complete=$isComplete)';
}
