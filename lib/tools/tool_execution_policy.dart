/// Execution policy layer for the Tool Engine.
///
/// The policy answers the question: "Is this tool call allowed to proceed?"
///
/// It is independent of provider adapters, UI state, and database access.
/// It evaluates:
///   1. Tool is registered.
///   2. Tool is enabled.
///   3. Required permission is granted.
///   4. Confirmation is obtained when required.
///
/// Design rules:
///   - The policy NEVER executes tool logic.
///   - The policy NEVER trusts model-provided arguments for permission
///     decisions — arguments affect what the tool DOES, not what it is
///     ALLOWED to do.
///   - A model-generated tool name cannot select a non-registered tool.
// ignore_for_file: prefer_initializing_formals
library;

import 'dart:async';

import 'package:chattybot/tools/tool_call.dart';
import 'package:chattybot/tools/tool_confirmation.dart';
import 'package:chattybot/tools/tool_definition_ext.dart';
import 'package:chattybot/tools/tool_execution_request.dart';
import 'package:chattybot/tools/tool_execution_result.dart';
import 'package:chattybot/tools/tool_permission.dart';
import 'package:chattybot/tools/tool_registry.dart';

// ═══════════════════════════════════════════════════════════════════════════
// POLICY CONFIGURATION
// ═══════════════════════════════════════════════════════════════════════════

/// Configures the execution limits enforced by [ToolExecutionPolicy] and
/// [ToolExecutor].
class ToolExecutionConfig {
  /// Maximum number of characters in a tool result.
  /// Results exceeding this limit are truncated (and [isTruncated] set true)
  /// before being returned to the model.
  ///
  /// Set to a value that prevents memory exhaustion while leaving enough
  /// room for the model to process the result (16 KB default).
  final int maxOutputChars;

  /// Default execution timeout per tool call.
  final Duration defaultTimeout;

  /// Maximum number of tool calls permitted per model response.
  /// Guards against runaway multi-tool responses.
  final int maxCallsPerResponse;

  const ToolExecutionConfig({
    this.maxOutputChars = 16384, // 16 KB
    this.defaultTimeout = const Duration(seconds: 30),
    this.maxCallsPerResponse = 8,
  });

  /// Conservative configuration for sensitive environments.
  static const ToolExecutionConfig conservative = ToolExecutionConfig(
    maxOutputChars: 8192,
    defaultTimeout: Duration(seconds: 15),
    maxCallsPerResponse: 4,
  );
}

// ═══════════════════════════════════════════════════════════════════════════
// PERMISSION GRANT STORE
// ═══════════════════════════════════════════════════════════════════════════

/// Tracks which permission levels the user has granted for the current
/// session.
///
/// Phase 3A: in-memory only. Cleared on app restart.
/// Future phases may persist grants to SharedPreferences.
class PermissionGrantStore {
  final Set<ToolPermission> _granted = {};

  /// True when [level] has been granted by the user.
  bool isGranted(ToolPermission level) {
    if (level == ToolPermission.readOnly) return true; // always allowed
    return _granted.contains(level);
  }

  /// Record that the user granted [level].
  void grant(ToolPermission level) => _granted.add(level);

  /// Revoke a previously granted permission level.
  void revoke(ToolPermission level) => _granted.remove(level);

  /// Clear all non-readOnly grants (e.g., on session end).
  void clearAll() => _granted.clear();
}

// ═══════════════════════════════════════════════════════════════════════════
// POLICY RESULT
// ═══════════════════════════════════════════════════════════════════════════

/// Internal result of a policy pre-flight check.
sealed class PolicyCheckResult {
  const PolicyCheckResult();
}

/// The call is approved — proceed to execution.
final class PolicyApproved extends PolicyCheckResult {
  final ToolExecutionRequest request;
  const PolicyApproved(this.request);
}

/// The call was blocked by the policy.
final class PolicyBlocked extends PolicyCheckResult {
  final ToolExecutionResult result;
  const PolicyBlocked(this.result);
}

// ═══════════════════════════════════════════════════════════════════════════
// POLICY
// ═══════════════════════════════════════════════════════════════════════════

/// Evaluates whether a [ToolCall] is allowed to proceed.
///
/// Returns a [PolicyCheckResult]:
///   - [PolicyApproved] — the call passed all checks and has a
///     [ToolExecutionRequest] ready for the executor.
///   - [PolicyBlocked] — the call was blocked, with a [ToolExecutionResult]
///     that explains why (status + error).
class ToolExecutionPolicy {
  final ToolRegistry _registry;
  final PermissionGrantStore _grants;
  final ToolConfirmationService _confirmationService;
  final ToolExecutionConfig config;

  ToolExecutionPolicy({
    required ToolRegistry registry,
    required PermissionGrantStore grants,
    required ToolConfirmationService confirmationService,
    this.config = const ToolExecutionConfig(),
  }) : _registry = registry,
       _grants = grants,
       _confirmationService = confirmationService;

  /// Runs all pre-flight checks and returns the policy decision.
  ///
  /// Called by [ToolExecutor] before handing the request to a [ToolHandler].
  Future<PolicyCheckResult> check(ToolCall call) async {
    // ── 1. Tool must be registered ────────────────────────────────────────
    final entry = _registry.lookup(call.toolName);
    if (entry == null) {
      return PolicyBlocked(
        ToolExecutionResult.failed(
          callId: call.callId,
          toolName: call.toolName,
          error: ToolExecutionError.unknownTool(call.toolName),
        ),
      );
    }

    // ── 2. Tool must be enabled ───────────────────────────────────────────
    if (!entry.isEnabled) {
      return PolicyBlocked(
        ToolExecutionResult.failed(
          callId: call.callId,
          toolName: call.toolName,
          error: ToolExecutionError.toolDisabled(call.toolName),
        ),
      );
    }

    // ── 3. Call must be complete (arguments parsed) ───────────────────────
    if (!call.isComplete) {
      return PolicyBlocked(
        ToolExecutionResult.failed(
          callId: call.callId,
          toolName: call.toolName,
          error: ToolExecutionError.invalidArguments(
            call.toolName,
            'Tool call is incomplete — arguments have not been fully received.',
          ),
        ),
      );
    }

    // ── 4. Permission check ───────────────────────────────────────────────
    // readOnly is always permitted. Others require a previous user grant.
    if (!_grants.isGranted(entry.permission)) {
      return PolicyBlocked(
        ToolExecutionResult.failed(
          callId: call.callId,
          toolName: call.toolName,
          error: ToolExecutionError.permissionDenied(call.toolName),
        ),
      );
    }

    // ── 5. Confirmation check ─────────────────────────────────────────────
    if (_confirmationService.requiresConfirmation(entry, call)) {
      final confReq = _buildConfirmationRequest(entry, call);
      final response = await _confirmationService.requestConfirmation(confReq);
      if (response == ConfirmationResponse.denied) {
        return PolicyBlocked(
          ToolExecutionResult.failed(
            callId: call.callId,
            toolName: call.toolName,
            error: ToolExecutionError.confirmationDenied(call.toolName),
          ),
        );
      }
    }

    // ── Approved ──────────────────────────────────────────────────────────
    return PolicyApproved(ToolExecutionRequest(call: call, entry: entry));
  }

  /// Builds a safe [ConfirmationRequest] for display.
  ///
  /// Does NOT include raw argument values — only structural information.
  ConfirmationRequest _buildConfirmationRequest(
    ToolEntry entry,
    ToolCall call,
  ) {
    final argKeys = call.parsedArguments?.keys.join(', ') ?? '';
    return ConfirmationRequest(
      toolName: entry.name,
      toolDescription: entry.definition.description,
      permissionLabel: entry.permission.label,
      actionSummary: argKeys.isNotEmpty
          ? 'Parameters: $argKeys'
          : 'No parameters',
    );
  }
}
