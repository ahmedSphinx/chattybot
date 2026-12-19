/// Phase 4 — Tool → Artifact Integration Extension Point
///
/// This module defines the contract and helpers that allow a [ToolExecutionResult]
/// to carry an [ArtifactContract] payload so the chat pipeline can
/// automatically persist a tool-produced artifact.
///
/// Design goals:
///   - Zero breaking changes to the existing Tool Engine.
///   - Clean opt-in: a tool that does NOT produce an artifact is completely
///     unaffected — the field is nullable and defaults to null.
///   - Provider-independent: the artifact contract is the same regardless
///     of which tool produced it.
///   - Security: the contract passes through [ArtifactContract.validate]
///     before any persistence call. Tool output is never trusted blindly.
///
/// Future integration path (Phase 5+):
///   1. A tool handler that wants to emit an artifact includes
///      [ArtifactToolPayload] in [ToolExecutionResult.structuredOutput]
///      under the key [ArtifactToolBridge.structuredOutputKey].
///   2. [ChatProvider._runToolLoop] detects this payload via
///      [ArtifactToolBridge.extractFrom] and calls [ArtifactService]
///      directly — no UI involvement required.
///   3. The resulting [Artifact] is referenced by an [ArtifactPart] added
///      to the assistant message, just as AI-generated artifacts are.
///
/// Example tool handler:
/// ```dart
/// ToolExecutionResult myDocumentTool(
///   ToolExecutionRequest req,
///   ToolCancellationToken cancel,
/// ) async {
///   final content = await _generateDocument(req.arguments);
///   return ToolExecutionResult.success(
///     callId: req.callId,
///     toolName: req.toolName,
///     output: 'Document created.',
///     structuredOutput: {
///       ...ArtifactToolBridge.buildPayload(
///         title: 'Generated Report',
///         type: 'markdown',
///         content: content,
///       ),
///     },
///   );
/// }
/// ```
library;

import '../models/artifact.dart';
import '../models/artifact_contract.dart';
import 'tool_execution_result.dart';

// ═══════════════════════════════════════════════════════════════════════════
// CONSTANTS
// ═══════════════════════════════════════════════════════════════════════════

/// The [ToolExecutionResult.structuredOutput] key used to embed an artifact.
///
/// Presence of this key signals to the chat pipeline that the tool result
/// should produce a persistent artifact.
const String _kArtifactKey = 'artifact_payload';

// ═══════════════════════════════════════════════════════════════════════════
// PAYLOAD
// ═══════════════════════════════════════════════════════════════════════════

/// The artifact payload embedded in a [ToolExecutionResult.structuredOutput].
///
/// All fields are validated by [ArtifactContract.validate] before use.
/// No field is ever trusted without validation.
class ArtifactToolPayload {
  /// Human-readable artifact title.
  final String title;

  /// Artifact type string — must be a valid [ArtifactType] name.
  final String type;

  /// Programming language for code artifacts (optional).
  final String? language;

  /// The artifact content.
  final String content;

  /// Optional metadata forwarded to the artifact record.
  final Map<String, dynamic>? metadata;

  const ArtifactToolPayload({
    required this.title,
    required this.type,
    this.language,
    required this.content,
    this.metadata,
  });

  // ── Serialisation (stored inside structuredOutput map) ────────────────

  Map<String, dynamic> toMap() => {
        'title': title,
        'type': type,
        if (language != null) 'language': language,
        'content': content,
        if (metadata != null) 'metadata': metadata,
      };

  factory ArtifactToolPayload.fromMap(Map<String, dynamic> map) =>
      ArtifactToolPayload(
        title: map['title'] as String? ?? '',
        type: map['type'] as String? ?? '',
        language: map['language'] as String?,
        content: map['content'] as String? ?? '',
        metadata: map['metadata'] != null
            ? Map<String, dynamic>.from(map['metadata'] as Map)
            : null,
      );

  /// Converts this payload to a validated [ArtifactContract].
  ///
  /// Throws [ArtifactValidationError] if any field fails validation.
  ArtifactContract toContract() =>
      ArtifactContract(
        title: title,
        type: type,
        language: language,
        content: content,
        metadata: metadata,
      ).validate();

  @override
  String toString() =>
      'ArtifactToolPayload(title=$title, type=$type, ${content.length} chars)';
}

// ═══════════════════════════════════════════════════════════════════════════
// BRIDGE — static helpers
// ═══════════════════════════════════════════════════════════════════════════

/// Static helpers for embedding and extracting artifact payloads in tool results.
///
/// Usage by tools (write path):
/// ```dart
/// structuredOutput: {
///   ...ArtifactToolBridge.buildPayload(title: '...', type: 'markdown', content: '...'),
///   // other structured data the tool also returns
/// }
/// ```
///
/// Usage by [ChatProvider] (read path):
/// ```dart
/// final payload = ArtifactToolBridge.extractFrom(result);
/// if (payload != null) {
///   final contract = payload.toContract(); // throws ArtifactValidationError if invalid
///   await artifactService.createArtifact(..., type: contract.toArtifactType()!, ...);
/// }
/// ```
abstract final class ArtifactToolBridge {
  /// The structured output key under which payloads are stored.
  static const String structuredOutputKey = _kArtifactKey;

  /// Builds a [Map] fragment suitable for inclusion in
  /// [ToolExecutionResult.structuredOutput].
  ///
  /// The returned map has a single key: [structuredOutputKey].
  static Map<String, dynamic> buildPayload({
    required String title,
    required String type,
    String? language,
    required String content,
    Map<String, dynamic>? metadata,
  }) {
    return {
      structuredOutputKey: ArtifactToolPayload(
        title: title,
        type: type,
        language: language,
        content: content,
        metadata: metadata,
      ).toMap(),
    };
  }

  /// Extracts an [ArtifactToolPayload] from a [ToolExecutionResult].
  ///
  /// Returns null if:
  ///   - [result] has no [ToolExecutionResult.structuredOutput].
  ///   - The structured output does not contain [structuredOutputKey].
  ///   - The payload map is not a valid [Map<String, dynamic>].
  ///
  /// Does NOT validate — call [ArtifactToolPayload.toContract] for that.
  static ArtifactToolPayload? extractFrom(ToolExecutionResult result) {
    final structured = result.structuredOutput;
    if (structured == null) return null;

    final raw = structured[structuredOutputKey];
    if (raw == null) return null;

    try {
      final map = Map<String, dynamic>.from(raw as Map);
      return ArtifactToolPayload.fromMap(map);
    } catch (_) {
      return null;
    }
  }

  /// Returns true when [result] contains an artifact payload.
  static bool hasArtifact(ToolExecutionResult result) =>
      extractFrom(result) != null;
}

// ═══════════════════════════════════════════════════════════════════════════
// CHAT PROVIDER HELPER
// ═══════════════════════════════════════════════════════════════════════════

/// A resolved artifact intent produced by the tool pipeline.
///
/// Returned by [ArtifactToolBridge.resolveIntents] after all tool results
/// in a round are scanned and validated.
///
/// The [ChatProvider] uses this to create artifacts after the tool loop
/// completes, keeping artifact persistence out of the executor.
class ArtifactToolIntent {
  /// The tool result that produced this intent.
  final ToolExecutionResult sourceResult;

  /// The validated, ready-to-persist contract.
  final ArtifactContract contract;

  /// The resolved [ArtifactType].
  final ArtifactType artifactType;

  const ArtifactToolIntent({
    required this.sourceResult,
    required this.contract,
    required this.artifactType,
  });
}

extension ArtifactToolBridgeScanner on ArtifactToolBridge {
  /// Scans [results] for artifact payloads and returns validated intents.
  ///
  /// Payloads that fail validation are silently skipped (logged in debug).
  /// This keeps the tool loop stable even when a tool produces bad metadata.
  static List<ArtifactToolIntent> resolveIntents(
    List<ToolExecutionResult> results,
  ) {
    final intents = <ArtifactToolIntent>[];

    for (final result in results) {
      if (!result.isSuccess) continue;

      final payload = ArtifactToolBridge.extractFrom(result);
      if (payload == null) continue;

      try {
        final contract = payload.toContract();
        final type = contract.toArtifactType();
        if (type == null) continue;

        intents.add(ArtifactToolIntent(
          sourceResult: result,
          contract: contract,
          artifactType: type,
        ));
      } on ArtifactValidationError {
        // Skip invalid payload — do not crash the tool loop.
        continue;
      }
    }

    return intents;
  }
}
