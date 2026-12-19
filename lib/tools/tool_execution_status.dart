/// The outcome status of a tool execution attempt.
///
/// Used in [ToolExecutionResult] and [ToolExecutionError] to allow consumers
/// to switch exhaustively over all possible outcomes without casting.
///
/// Design: cancellation and timeout are first-class statuses — they are
/// NOT generic errors. This matches the requirement that they be
/// distinguishable from each other and from normal execution failures.
enum ToolExecutionStatus {
  /// The tool executed successfully and produced a result.
  success,

  /// The tool failed during execution (internal error, exception, etc.).
  failure,

  /// The execution was cancelled before it completed.
  cancelled,

  /// The execution exceeded the allowed time limit.
  timedOut,

  /// The tool was not found in the registry.
  unknownTool,

  /// The arguments failed schema validation.
  invalidArguments,

  /// The required permission was not granted by the policy.
  permissionDenied,

  /// The user denied the confirmation prompt.
  confirmationDenied,

  /// The result exceeded the configured size limit and was truncated or
  /// rejected.
  resultTooLarge,
}
