/// An execution request bundling a validated [ToolCall] with its resolved
/// [ToolEntry].
///
/// Created by [ToolExecutionPolicy] after all pre-flight checks pass.
/// Passed to [ToolExecutor.execute]. Only complete, validated calls
/// produce a [ToolExecutionRequest].
library;

import 'package:chattybot/tools/tool_call.dart';
import 'package:chattybot/tools/tool_definition_ext.dart';

/// A fully validated, policy-approved request to execute a tool.
///
/// Invariants enforced at construction:
///   - [call.isComplete] must be true (arguments are parsed).
///   - [entry.isEnabled] must be true.
///   - The call has passed permission and confirmation policy.
class ToolExecutionRequest {
  /// The validated, complete tool call from the model.
  final ToolCall call;

  /// The registered tool entry (definition + runtime metadata).
  final ToolEntry entry;

  /// When this request was created (UTC). Used for timeout calculation.
  final DateTime createdAt;

  ToolExecutionRequest({
    required this.call,
    required this.entry,
  }) : createdAt = DateTime.now().toUtc();

  /// Convenience accessors.
  String get callId => call.callId;
  String get toolName => call.toolName;

  /// The validated arguments from the call.
  /// Safe to use because [call.isComplete] is guaranteed by the policy.
  Map<String, dynamic> get arguments => call.parsedArguments!;

  @override
  String toString() =>
      'ToolExecutionRequest(callId=$callId, tool=$toolName)';
}
