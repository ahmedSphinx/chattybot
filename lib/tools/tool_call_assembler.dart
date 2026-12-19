/// Assembles complete [ToolCall] objects from streaming [toolCallDelta]
/// chunks emitted by [ChatStreamChunk].
///
/// Protocol:
///   - Each [toolCallDelta] chunk carries a partial tool call fragment.
///   - Fragments for the same call share a [callId].
///   - The [toolName] arrives (usually) in the first fragment.
///   - The [argumentFragment] is appended incrementally.
///   - Completion is detected when [complete] is called with the call's ID.
///
/// Security contract:
///   - Incomplete calls are NEVER executed.
///   - Malformed JSON in the final arguments produces a controlled
///     [ToolCallAssemblyError], not a crash.
///   - Argument JSON is only parsed when [complete] is called — not during
///     streaming.
///   - Multiple simultaneous calls (multiple IDs) are supported.
///   - Call ordering is preserved via the [index] field.
library;

import 'dart:convert';

import 'package:chattybot/tools/tool_call.dart';

// ═══════════════════════════════════════════════════════════════════════════
// ASSEMBLY ERROR
// ═══════════════════════════════════════════════════════════════════════════

/// Represents a tool call that could not be assembled due to malformed data.
///
/// This is returned instead of a [ToolCall] so that the chat stream can
/// continue. The error is reported as a [ToolExecutionResult] with
/// [ToolExecutionStatus.invalidArguments].
class ToolCallAssemblyError {
  final String callId;
  final String toolName;
  final String reason;

  const ToolCallAssemblyError({
    required this.callId,
    required this.toolName,
    required this.reason,
  });

  @override
  String toString() =>
      'ToolCallAssemblyError(callId=$callId, tool=$toolName, reason=$reason)';
}

// ═══════════════════════════════════════════════════════════════════════════
// DELTA FRAGMENT
// ═══════════════════════════════════════════════════════════════════════════

/// A single streaming delta for one tool call.
///
/// Produced by provider adapters when they receive a [toolCallDelta] chunk.
/// All fields except [argumentFragment] may be null if the fragment does
/// not carry that information (streaming APIs send name/id in the first
/// fragment only).
class ToolCallDelta {
  /// Unique ID for this call (assigned by the provider).
  final String callId;

  /// Tool name — present in the first fragment, null in subsequent ones.
  final String? toolName;

  /// Incremental argument JSON fragment.
  final String argumentFragment;

  /// Position of this call in a multi-call response.
  final int index;

  const ToolCallDelta({
    required this.callId,
    this.toolName,
    required this.argumentFragment,
    this.index = 0,
  });
}

// ═══════════════════════════════════════════════════════════════════════════
// IN-PROGRESS CALL
// ═══════════════════════════════════════════════════════════════════════════

/// Internal accumulator for one in-progress tool call.
class _InProgressCall {
  final String callId;
  String toolName;
  final StringBuffer argumentBuffer;
  final int index;

  _InProgressCall({
    required this.callId,
    required this.toolName,
    required this.index,
  }) : argumentBuffer = StringBuffer();

  void appendArguments(String fragment) {
    argumentBuffer.write(fragment);
  }

  String get accumulatedJson => argumentBuffer.toString();
}

// ═══════════════════════════════════════════════════════════════════════════
// ASSEMBLER
// ═══════════════════════════════════════════════════════════════════════════

/// Accumulates streaming [ToolCallDelta] fragments into complete [ToolCall]s.
///
/// Usage:
/// ```dart
/// final assembler = ToolCallAssembler();
///
/// // Feed deltas as they arrive:
/// assembler.addDelta(ToolCallDelta(callId: 'c1', toolName: 'search',
///     argumentFragment: '{"q":'));
/// assembler.addDelta(ToolCallDelta(callId: 'c1',
///     argumentFragment: '"hello"}'));
///
/// // When the stream signals completion:
/// final results = assembler.completeAll();
/// // results contains a ToolCall or ToolCallAssemblyError per call
/// ```
class ToolCallAssembler {
  // Insertion-order map: callId → accumulator
  final Map<String, _InProgressCall> _calls = {};

  // ── Delta feed ────────────────────────────────────────────────────────────

  /// Feeds a [ToolCallDelta] fragment into the assembler.
  ///
  /// Creates a new in-progress record if this is the first delta for
  /// [delta.callId]. Subsequent deltas append their [argumentFragment].
  ///
  /// The [toolName] in a delta must be non-null in the first fragment for
  /// a given [callId]. Later fragments may omit it.
  void addDelta(ToolCallDelta delta) {
    var call = _calls[delta.callId];

    if (call == null) {
      // First fragment for this call — toolName must be present.
      final name = delta.toolName ?? '';
      call = _InProgressCall(
        callId: delta.callId,
        toolName: name,
        index: delta.index,
      );
      _calls[delta.callId] = call;
    } else {
      // Subsequent fragment — update toolName if provided (some APIs split it).
      if (delta.toolName != null && delta.toolName!.isNotEmpty) {
        call.toolName = call.toolName.isEmpty
            ? delta.toolName!
            : call.toolName + delta.toolName!;
      }
    }

    call.appendArguments(delta.argumentFragment);
  }

  // ── Completion ────────────────────────────────────────────────────────────

  /// Completes a single call by ID, parsing its accumulated JSON.
  ///
  /// Returns a [ToolCall] on success, or a [ToolCallAssemblyError] if:
  ///   - The [callId] is not known.
  ///   - The accumulated JSON is empty.
  ///   - The accumulated JSON is malformed.
  ///   - The tool name is empty.
  ///
  /// The completed call is removed from the in-progress map.
  ///
  /// INVARIANT: this must be called before using the result for execution.
  /// Never execute a ToolCall that was not produced by this method.
  Object completeOne(String callId) {
    final call = _calls.remove(callId);
    if (call == null) {
      return ToolCallAssemblyError(
        callId: callId,
        toolName: '',
        reason: 'No in-progress call with ID "$callId".',
      );
    }
    return _finalise(call);
  }

  /// Completes ALL in-progress calls in insertion order.
  ///
  /// Returns a list of [ToolCall] and/or [ToolCallAssemblyError] in the
  /// order the calls were first seen (index-sorted on ties).
  ///
  /// After this call, the assembler is empty.
  List<Object> completeAll() {
    // Sort by index for deterministic ordering.
    final sorted = _calls.values.toList()
      ..sort((a, b) => a.index.compareTo(b.index));
    _calls.clear();
    return sorted.map(_finalise).toList();
  }

  // ── State queries ─────────────────────────────────────────────────────────

  /// Number of calls currently being assembled.
  int get inProgressCount => _calls.length;

  /// IDs of calls currently being assembled.
  List<String> get inProgressIds => List.unmodifiable(_calls.keys);

  /// True when there are no in-progress calls.
  bool get isEmpty => _calls.isEmpty;

  /// Returns the accumulated argument JSON for a call (for diagnostics).
  /// Returns null if [callId] is not found.
  String? peekArguments(String callId) =>
      _calls[callId]?.accumulatedJson;

  // ── Private helpers ───────────────────────────────────────────────────────

  /// Parses the accumulator and produces a [ToolCall] or
  /// [ToolCallAssemblyError].
  Object _finalise(_InProgressCall call) {
    // Empty tool name — assembly error.
    if (call.toolName.isEmpty) {
      return ToolCallAssemblyError(
        callId: call.callId,
        toolName: '',
        reason: 'Tool name was never provided in streaming fragments.',
      );
    }

    final json = call.accumulatedJson;

    // Empty arguments — treat as empty object ({}), which is valid for
    // parameter-free tools.
    if (json.isEmpty) {
      return ToolCall(
        callId: call.callId,
        toolName: call.toolName,
        argumentsJson: '{}',
        parsedArguments: const {},
        index: call.index,
      );
    }

    // Parse JSON.
    try {
      final decoded = jsonDecode(json);
      if (decoded is! Map<String, dynamic>) {
        return ToolCallAssemblyError(
          callId: call.callId,
          toolName: call.toolName,
          reason:
              'Arguments JSON is not an object (got ${decoded.runtimeType}).',
        );
      }
      return ToolCall(
        callId: call.callId,
        toolName: call.toolName,
        argumentsJson: json,
        parsedArguments: decoded,
        index: call.index,
      );
    } catch (e) {
      return ToolCallAssemblyError(
        callId: call.callId,
        toolName: call.toolName,
        reason: 'Malformed argument JSON: $e',
      );
    }
  }
}
