/// Result and error types for tool execution.
///
/// Both [ToolExecutionResult] and [ToolExecutionError] are provider-neutral.
/// They must never contain:
///   - UI-specific objects (BuildContext, widgets)
///   - Raw stack traces (kept in [ToolExecutionError.diagnostics])
///   - API credentials or secrets
///   - Untruncated tool output when it exceeds the size limit
library;

import 'tool_execution_status.dart';

// ═══════════════════════════════════════════════════════════════════════════
// RESULT
// ═══════════════════════════════════════════════════════════════════════════

/// The structured result of a completed tool execution.
///
/// Always carries a [status]. On [ToolExecutionStatus.success], [output]
/// contains the tool's result. On all other statuses, [error] is populated
/// and [output] may be null or partial.
///
/// The [isTruncated] flag indicates that [output] was cut to fit the
/// configured [ToolExecutionConfig.maxOutputChars] limit. The model should
/// treat truncated output as incomplete but not as a failure.
class ToolExecutionResult {
  /// ID of the originating [ToolCall]. Required for multi-call matching.
  final String callId;

  /// Name of the tool that was executed.
  final String toolName;

  /// Execution outcome.
  final ToolExecutionStatus status;

  /// Plain-text or JSON output produced by the tool.
  /// Non-null on [ToolExecutionStatus.success] and may be non-null on
  /// [ToolExecutionStatus.resultTooLarge] when partial output is preserved.
  final String? output;

  /// Structured output, for tools that return machine-readable data.
  /// The model can use this for further processing.
  final Map<String, dynamic>? structuredOutput;

  /// Error information when status is not success.
  final ToolExecutionError? error;

  /// True when [output] was truncated to fit the size limit.
  final bool isTruncated;

  /// Arbitrary metadata for diagnostic purposes.
  /// Not forwarded to the model.
  final Map<String, dynamic>? metadata;

  /// Wall-clock duration of the execution (null if not measured).
  final Duration? duration;

  const ToolExecutionResult({
    required this.callId,
    required this.toolName,
    required this.status,
    this.output,
    this.structuredOutput,
    this.error,
    this.isTruncated = false,
    this.metadata,
    this.duration,
  });

  /// True when the execution completed successfully.
  bool get isSuccess => status == ToolExecutionStatus.success;

  /// True when the output was produced but truncated.
  bool get isPartial => isTruncated && output != null;

  /// Convenience: the text that should be returned to the model.
  /// Appends a truncation notice when [isTruncated] is true.
  String get outputForModel {
    if (output == null) return error?.modelMessage ?? _statusFallback(status);
    if (isTruncated) {
      return '$output\n\n[Output was truncated to fit the size limit. '
          'Results may be incomplete.]';
    }
    return output!;
  }

  static String _statusFallback(ToolExecutionStatus s) => switch (s) {
        ToolExecutionStatus.success => '',
        ToolExecutionStatus.failure => 'Tool execution failed.',
        ToolExecutionStatus.cancelled => 'Tool execution was cancelled.',
        ToolExecutionStatus.timedOut => 'Tool execution timed out.',
        ToolExecutionStatus.unknownTool => 'Unknown tool.',
        ToolExecutionStatus.invalidArguments => 'Invalid arguments.',
        ToolExecutionStatus.permissionDenied => 'Permission denied.',
        ToolExecutionStatus.confirmationDenied =>
          'User denied the action.',
        ToolExecutionStatus.resultTooLarge => 'Tool output is too large.',
      };

  /// Builds a successful result.
  factory ToolExecutionResult.success({
    required String callId,
    required String toolName,
    required String output,
    Map<String, dynamic>? structuredOutput,
    bool isTruncated = false,
    Duration? duration,
    Map<String, dynamic>? metadata,
  }) => ToolExecutionResult(
        callId: callId,
        toolName: toolName,
        status: ToolExecutionStatus.success,
        output: output,
        structuredOutput: structuredOutput,
        isTruncated: isTruncated,
        duration: duration,
        metadata: metadata,
      );

  /// Builds a failed result.
  factory ToolExecutionResult.failed({
    required String callId,
    required String toolName,
    required ToolExecutionError error,
    Duration? duration,
  }) => ToolExecutionResult(
        callId: callId,
        toolName: toolName,
        status: error.status,
        error: error,
        duration: duration,
      );

  @override
  String toString() =>
      'ToolExecutionResult(callId=$callId, tool=$toolName, '
      'status=$status, truncated=$isTruncated)';
}

// ═══════════════════════════════════════════════════════════════════════════
// ERROR
// ═══════════════════════════════════════════════════════════════════════════

/// Structured error information from a failed tool execution.
///
/// Two message levels:
///   [userMessage]  — shown in the UI; must be safe for users to read.
///   [modelMessage] — returned to the model so it can decide what to do next;
///                    must never expose credentials or internal paths.
///   [diagnostics]  — internal details for logging; NEVER shown to users or
///                    forwarded to the model.
class ToolExecutionError {
  /// The status code that caused this error.
  final ToolExecutionStatus status;

  /// User-facing message. Plain language, no stack traces.
  final String userMessage;

  /// Message returned to the model. May be more technical than [userMessage]
  /// but must not include secrets, file paths, or stack traces.
  final String modelMessage;

  /// Internal diagnostic string (exception message, stack trace excerpt).
  /// NEVER forwarded to the model or shown in the UI.
  final String? diagnostics;

  const ToolExecutionError({
    required this.status,
    required this.userMessage,
    required this.modelMessage,
    this.diagnostics,
  });

  // ── Named constructors for each error category ───────────────────────────

  factory ToolExecutionError.unknownTool(String toolName) =>
      ToolExecutionError(
        status: ToolExecutionStatus.unknownTool,
        userMessage: 'The tool "$toolName" is not available.',
        modelMessage:
            'Tool "$toolName" is not registered. Available tools are '
            'listed in the tools field of the request.',
      );

  factory ToolExecutionError.invalidArguments(
    String toolName,
    String reason,
  ) => ToolExecutionError(
        status: ToolExecutionStatus.invalidArguments,
        userMessage:
            'The arguments provided to "$toolName" are invalid.',
        modelMessage:
            'Invalid arguments for "$toolName": $reason. '
            'Please check the tool\'s parameter schema and try again.',
      );

  factory ToolExecutionError.permissionDenied(String toolName) =>
      ToolExecutionError(
        status: ToolExecutionStatus.permissionDenied,
        userMessage:
            'Permission was not granted to run "$toolName".',
        modelMessage:
            'Execution of "$toolName" was blocked: permission denied.',
      );

  factory ToolExecutionError.confirmationDenied(String toolName) =>
      ToolExecutionError(
        status: ToolExecutionStatus.confirmationDenied,
        userMessage: 'You declined to run "$toolName".',
        modelMessage:
            'The user declined to execute "$toolName". '
            'Do not retry without explicit user instruction.',
      );

  factory ToolExecutionError.timedOut(
    String toolName,
    Duration timeout,
  ) => ToolExecutionError(
        status: ToolExecutionStatus.timedOut,
        userMessage: '"$toolName" did not finish in time.',
        modelMessage:
            'Tool "$toolName" timed out after '
            '${timeout.inSeconds}s. Try a more targeted request.',
      );

  factory ToolExecutionError.cancelled(String toolName) =>
      ToolExecutionError(
        status: ToolExecutionStatus.cancelled,
        userMessage: '"$toolName" was cancelled.',
        modelMessage:
            'Tool "$toolName" execution was cancelled by the user.',
      );

  factory ToolExecutionError.executionFailed(
    String toolName,
    String reason, {
    String? diagnostics,
  }) => ToolExecutionError(
        status: ToolExecutionStatus.failure,
        userMessage: '"$toolName" encountered an error.',
        modelMessage:
            'Tool "$toolName" failed: $reason. '
            'Try again or use a different approach.',
        diagnostics: diagnostics,
      );

  factory ToolExecutionError.resultTooLarge(
    String toolName,
    int limitChars,
  ) => ToolExecutionError(
        status: ToolExecutionStatus.resultTooLarge,
        userMessage:
            '"$toolName" produced too much output and was rejected.',
        modelMessage:
            'Tool "$toolName" output exceeded $limitChars characters '
            'and was rejected. Try a more specific query.',
      );

  factory ToolExecutionError.toolDisabled(String toolName) =>
      ToolExecutionError(
        status: ToolExecutionStatus.permissionDenied,
        userMessage: 'The tool "$toolName" is currently disabled.',
        modelMessage: 'Tool "$toolName" is disabled and cannot be executed.',
      );

  @override
  String toString() =>
      'ToolExecutionError(status=$status, msg="$userMessage")';
}
