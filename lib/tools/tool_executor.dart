/// The Tool Executor.
///
/// Orchestrates the full execution pipeline for a single [ToolCall]:
///   1. Argument validation (against the tool's JSON schema).
///   2. Policy pre-flight (permission, confirmation, enabled check).
///   3. Handler invocation with a [ToolCancellationToken].
///   4. Timeout enforcement (no unbounded Futures).
///   5. Result size limit enforcement.
///   6. Diagnostic logging (safe — no secrets, no raw payloads).
///
/// The executor never executes arbitrary code from model arguments.
/// It only dispatches to handlers that are explicitly registered in
/// [ToolRegistry] by application code.
// ignore_for_file: prefer_initializing_formals
library;

import 'dart:async';

import 'package:chattybot/tools/tool_argument_validator.dart';
import 'package:chattybot/tools/tool_call.dart';
import 'package:chattybot/tools/tool_execution_policy.dart';
import 'package:chattybot/tools/tool_execution_result.dart';
import 'package:chattybot/tools/tool_execution_status.dart';
import 'package:chattybot/tools/tool_registry.dart';

/// The central tool execution engine.
///
/// One [ToolExecutor] should be created per session or per application
/// lifetime. In Phase 3A it is not wired into [ChatProvider] — integration
/// will happen in Phase 3B.
class ToolExecutor {
  final ToolRegistry _registry;
  final ToolExecutionPolicy _policy;
  final ToolExecutionConfig _config;

  ToolExecutor({
    required ToolRegistry registry,
    required ToolExecutionPolicy policy,
    ToolExecutionConfig? config,
  }) : _registry = registry,
       _policy = policy,
       _config = config ?? const ToolExecutionConfig();

  // ── Active cancellation tokens ────────────────────────────────────────────
  // Keyed by callId. Allows external cancellation of in-flight calls.
  final Map<String, ToolCancellationToken> _activeTokens = {};

  // ═══════════════════════════════════════════════════════════════════════
  // EXECUTE
  // ═══════════════════════════════════════════════════════════════════════

  /// Executes a single [ToolCall] through the full pipeline.
  ///
  /// Always returns a [ToolExecutionResult] — never throws.
  /// On any unexpected error, returns a failure result with the error
  /// classified as [ToolExecutionStatus.failure].
  Future<ToolExecutionResult> execute(ToolCall call) async {
    final start = DateTime.now();

    try {
      return await _executeInternal(call, start);
    } catch (e, st) {
      // Top-level safety net — should not be reached in normal operation.
      return ToolExecutionResult.failed(
        callId: call.callId,
        toolName: call.toolName,
        error: ToolExecutionError.executionFailed(
          call.toolName,
          'Unexpected executor error.',
          diagnostics: '$e\n$st',
        ),
        duration: DateTime.now().difference(start),
      );
    } finally {
      _activeTokens.remove(call.callId);
    }
  }

  Future<ToolExecutionResult> _executeInternal(
    ToolCall call,
    DateTime start,
  ) async {
    // ── 1. Argument validation ──────────────────────────────────────────
    final entry = _registry.lookup(call.toolName);
    if (entry != null && call.isComplete) {
      final validation = ToolArgumentValidator.validateParsed(
        entry.definition,
        call.parsedArguments!,
      );
      if (!validation.isValid) {
        return ToolExecutionResult.failed(
          callId: call.callId,
          toolName: call.toolName,
          error: ToolExecutionError.invalidArguments(
            call.toolName,
            validation.reason,
          ),
          duration: DateTime.now().difference(start),
        );
      }
    }

    // ── 2. Policy check (registration, enabled, permission, confirmation) ─
    final policyResult = await _policy.check(call);

    if (policyResult is PolicyBlocked) {
      return policyResult.result.copyWithDuration(
        DateTime.now().difference(start),
      );
    }

    final request = (policyResult as PolicyApproved).request;

    // ── 3. Resolve handler ─────────────────────────────────────────────
    final handler = _registry.handlerFor(call.toolName);
    if (handler == null) {
      // Should not happen if registry is consistent, but guard defensively.
      return ToolExecutionResult.failed(
        callId: call.callId,
        toolName: call.toolName,
        error: ToolExecutionError.unknownTool(call.toolName),
        duration: DateTime.now().difference(start),
      );
    }

    // ── 4. Set up cancellation token ───────────────────────────────────
    final token = ToolCancellationToken();
    _activeTokens[call.callId] = token;

    // ── 5. Execute with timeout ────────────────────────────────────────
    ToolExecutionResult result;
    try {
      result = await handler(request, token).timeout(
        _config.defaultTimeout,
        onTimeout: () {
          token.cancel();
          return ToolExecutionResult.failed(
            callId: call.callId,
            toolName: call.toolName,
            error: ToolExecutionError.timedOut(
              call.toolName,
              _config.defaultTimeout,
            ),
          );
        },
      );
    } on TimeoutException {
      token.cancel();
      result = ToolExecutionResult.failed(
        callId: call.callId,
        toolName: call.toolName,
        error: ToolExecutionError.timedOut(
          call.toolName,
          _config.defaultTimeout,
        ),
      );
    } catch (e, st) {
      result = ToolExecutionResult.failed(
        callId: call.callId,
        toolName: call.toolName,
        error: ToolExecutionError.executionFailed(
          call.toolName,
          'Handler raised an exception.',
          diagnostics: '$e\n$st',
        ),
      );
    }

    // ── 6. Cancellation check (handler returned but was cancelled) ─────
    if (token.isCancelled &&
        result.status != ToolExecutionStatus.timedOut &&
        result.status != ToolExecutionStatus.cancelled) {
      // If the handler completed anyway after cancellation was set,
      // still honour it — return cancelled.
      result = ToolExecutionResult.failed(
        callId: call.callId,
        toolName: call.toolName,
        error: ToolExecutionError.cancelled(call.toolName),
      );
    }

    // ── 7. Result size enforcement ────────────────────────────────────
    result = _enforceResultLimit(result);

    return result.copyWithDuration(DateTime.now().difference(start));
  }

  // ═══════════════════════════════════════════════════════════════════════
  // RESULT SIZE LIMIT
  // ═══════════════════════════════════════════════════════════════════════

  ToolExecutionResult _enforceResultLimit(ToolExecutionResult result) {
    if (result.output == null) return result;
    final output = result.output!;
    final limit = _config.maxOutputChars;
    if (output.length <= limit) return result;

    // Truncate at the limit, preserving a safe prefix.
    final truncated = output.substring(0, limit);
    return ToolExecutionResult(
      callId: result.callId,
      toolName: result.toolName,
      status: result.status,
      output: truncated,
      structuredOutput: result.structuredOutput,
      error: result.error,
      isTruncated: true,
      metadata: result.metadata,
      duration: result.duration,
    );
  }

  // ═══════════════════════════════════════════════════════════════════════
  // CANCELLATION
  // ═══════════════════════════════════════════════════════════════════════

  /// Cancels an in-flight execution by call ID.
  ///
  /// The handler must check [ToolCancellationToken.isCancelled] to honour
  /// this. No-op if [callId] is not active.
  void cancel(String callId) {
    _activeTokens[callId]?.cancel();
  }

  /// Whether a call with [callId] is currently executing.
  bool isActive(String callId) => _activeTokens.containsKey(callId);
}

// ═══════════════════════════════════════════════════════════════════════════
// RESULT COPY-WITH-DURATION EXTENSION
// ═══════════════════════════════════════════════════════════════════════════

extension _ToolExecutionResultDuration on ToolExecutionResult {
  ToolExecutionResult copyWithDuration(Duration duration) =>
      ToolExecutionResult(
        callId: callId,
        toolName: toolName,
        status: status,
        output: output,
        structuredOutput: structuredOutput,
        error: error,
        isTruncated: isTruncated,
        metadata: metadata,
        duration: duration,
      );
}
