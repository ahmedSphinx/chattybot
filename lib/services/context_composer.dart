import 'package:flutter/foundation.dart';

import '../models/attachment.dart';
import '../models/connector_definition.dart';
import '../models/conversation.dart';
import '../models/memory.dart';
import '../models/message.dart';
import '../providers/ai_provider.dart';
import '../utils/token_estimator.dart';
import 'memory_service.dart';
import 'project_service.dart';

// ═══════════════════════════════════════════════════════════════════════════
// CONTEXT SOURCE PRIORITY
// ═══════════════════════════════════════════════════════════════════════════
//
// When the context budget is tight, lower-priority sources are reduced first:
//
//   1. System / conversation prompt   (priority 10 — always included if non-empty)
//   2. Project instructions           (priority 20 — high)
//   2b. Connector context             (priority 25 — opt-in only, between project + memory)
//   3. Memory                         (priority 30 — excluded first when budget low)
//   4. Conversation history           (standard — trimmed oldest-first)
//   5. Current user request           (DOMINANT — never excluded)
//
// Connector context at priority 25 is ONLY injected when:
//   a) The connector is connected.
//   b) The user has explicitly enabled context injection for this connector.
//   c) [connectorSnippets] is non-empty (passed by the caller).
//
// The current user request is always dominant. Memory, project, and connector
// context are supporting context; they never silently override explicit
// current-turn instructions.

/// A single labelled context segment, before assembly into [ChatMessage]s.
///
/// Keeping sources labelled until the last moment allows:
///   - Budget enforcement per-source
///   - Diagnostic logging (source name only, never content in prod)
///   - Future retrieval/ranking without rewriting context assembly
class ContextSegment {
  /// Human-readable label for diagnostics (e.g. 'memory', 'project_instructions').
  final String label;

  /// The text content of this segment.
  final String content;

  /// Role used when this segment becomes a [ChatMessage].
  final String role;

  /// Priority: lower number = excluded last under budget pressure.
  final int priority;

  const ContextSegment({
    required this.label,
    required this.content,
    required this.role,
    required this.priority,
  });

  int get estimatedTokens => (content.length / 4).ceil();
}

/// Result of context composition for one request.
class ComposedContext {
  /// Ordered list of [ChatMessage]s ready to pass to the model adapter.
  final List<ChatMessage> messages;

  /// Estimated token count of all composed messages.
  final int estimatedTokens;

  /// Labels of segments that were included (for diagnostics).
  final List<String> includedSegments;

  /// Labels of segments that were dropped due to budget pressure.
  final List<String> droppedSegments;

  const ComposedContext({
    required this.messages,
    required this.estimatedTokens,
    required this.includedSegments,
    required this.droppedSegments,
  });

  bool get hadDrops => droppedSegments.isNotEmpty;
}

/// Centralized context composition layer for ChattyBot.
///
/// Composes all context sources in priority order and enforces the token
/// budget. This is the single place where project instructions, memory,
/// system prompts, conversation history, and request attachments come
/// together into the final [ChatRequest.messages] list.
///
/// Precedence (current request is always dominant):
/// ```
/// system/conversation prompt
/// ↓ project instructions
/// ↓ memory (enabled, global setting on)
/// ↓ conversation history
/// ↓ current user request (dominant)
/// ```
///
/// Privacy / isolation:
///   - Project context is only injected when the conversation's [projectId]
///     matches the project. Cross-project leakage is impossible by design.
///   - Memory is only injected when globally enabled AND individually enabled.
///   - No context source can grant Tool Engine permissions.
class ContextComposer {
  ContextComposer._();
  static final ContextComposer instance = ContextComposer._();

  final _projectSvc = ProjectService.instance;
  final _memorySvc = MemoryService.instance;

  // ══════════════════════════════════════════════════════════════════════════
  // COMPOSE
  // ══════════════════════════════════════════════════════════════════════════

  /// Composes the full context for a single request.
  ///
  /// Parameters:
  ///   [conversation]        — the active conversation (may have projectId).
  ///   [history]             — completed messages from this conversation.
  ///   [excludeMessageId]    — ID of the placeholder assistant message to skip.
  ///   [userText]            — current user turn text (dominant).
  ///   [pendingAttachments]  — attachments for the current request.
  ///   [tokenBudget]         — max tokens allowed (null = unlimited).
  ///   [connectorSnippets]   — opt-in connector context snippets (Phase 8).
  ///                           Only injected when explicitly passed by caller.
  ///                           Never injected automatically.
  ///
  /// Returns a [ComposedContext] with ordered messages and diagnostics.
  Future<ComposedContext> compose({
    required Conversation conversation,
    required List<Message> history,
    String? excludeMessageId,
    String? userText,
    List<Attachment> pendingAttachments = const [],
    int? tokenBudget,
    List<ConnectorContextSnippet> connectorSnippets = const [],
  }) async {
    final segments = <ContextSegment>[];
    final dropped = <String>[];

    // ── 1. System / conversation prompt (priority 10) ─────────────────────
    final prompt = conversation.systemPrompt;
    if (prompt != null && prompt.trim().isNotEmpty) {
      segments.add(
        ContextSegment(
          label: 'system_prompt',
          content: prompt.trim(),
          role: 'system',
          priority: 10,
        ),
      );
    }

    // ── 2. Project instructions (priority 20) ─────────────────────────────
    // Only injected when the conversation belongs to this project.
    // Cross-project leakage is prevented by checking conversation.projectId.
    if (conversation.projectId != null) {
      final project = await _projectSvc.getProject(conversation.projectId!);
      if (project != null && project.isActive && project.hasInstructions) {
        segments.add(
          ContextSegment(
            label: 'project_instructions',
            content:
                '--- Project instructions ---\n${project.instructions!.trim()}',
            role: 'system',
            priority: 20,
          ),
        );
      }
    }

    // ── 2b. Connector context (priority 25) ──────────────────────────────
    // ONLY injected when [connectorSnippets] is explicitly provided by the
    // caller. Never fetched automatically here. Context isolation is enforced
    // by ConnectorProvider before calling compose().
    for (final snippet in connectorSnippets) {
      segments.add(
        ContextSegment(
          label: 'connector_${snippet.connectorId}',
          content: snippet.content,
          role: 'system',
          priority: 25,
        ),
      );
    }

    // ── 3. Memory (priority 30) ───────────────────────────────────────────
    // Only injected when globally enabled AND individual entries are enabled.
    final memoryGlobalOn = await _memorySvc.isMemoryGloballyEnabled();
    if (memoryGlobalOn) {
      final enabledMemories = await _memorySvc.getEnabledMemories();
      if (enabledMemories.isNotEmpty) {
        final memoryText = _buildMemoryBlock(enabledMemories);
        if (memoryText.isNotEmpty) {
          segments.add(
            ContextSegment(
              label: 'memory',
              content: memoryText,
              role: 'system',
              priority: 30,
            ),
          );
        }
      }
    }

    // ── 4. Conversation history (priority 40) ─────────────────────────────
    // History is assembled as individual ChatMessages below.
    // We calculate their token cost and trim oldest-first under budget.
    final historyMessages = _buildHistoryMessages(
      history: history,
      excludeId: excludeMessageId,
    );

    // ── 5. Current user request (always included — dominant) ──────────────
    // Built separately so it is never excluded by budget trimming.

    // ── Budget enforcement ─────────────────────────────────────────────────
    // Priority segments (system, project, memory) are evaluated first.
    // If they don't fit, drop memory first, then project instructions.
    final List<ChatMessage> result = [];
    final List<String> included = [];

    if (tokenBudget != null) {
      // Estimate current request cost (always reserved).
      final requestCost = userText != null ? (userText.length / 4).ceil() : 0;
      // Estimate history cost.
      final historyCost = estimateChatTokenCount(historyMessages);

      int remainingBudget = tokenBudget - requestCost - historyCost;

      // Add segments in priority order, dropping if over budget.
      for (final seg in segments) {
        if (remainingBudget <= 0) {
          dropped.add(seg.label);
          continue;
        }
        if (seg.estimatedTokens > remainingBudget) {
          // Drop memory before project instructions, per priority.
          dropped.add(seg.label);
        } else {
          result.add(ChatMessage(role: seg.role, content: seg.content));
          included.add(seg.label);
          remainingBudget -= seg.estimatedTokens;
        }
      }

      // Trim oldest history messages if still over budget.
      int historyBudget =
          tokenBudget -
          requestCost -
          result.fold(0, (s, m) => s + (m.content.length / 4).ceil());
      final trimmedHistory = _trimHistoryToBudget(
        historyMessages,
        historyBudget,
      );
      result.addAll(trimmedHistory);
      included.add(
        'conversation_history(${trimmedHistory.length}/${historyMessages.length})',
      );
    } else {
      // No budget constraint — include everything.
      for (final seg in segments) {
        result.add(ChatMessage(role: seg.role, content: seg.content));
        included.add(seg.label);
      }
      result.addAll(historyMessages);
      included.add('conversation_history(${historyMessages.length})');
    }

    // ── Build current user message (with optional attachments) ─────────────
    if (userText != null) {
      final userMsg = _buildUserMessage(
        userText: userText,
        attachments: pendingAttachments,
      );
      result.add(userMsg);
      included.add('user_request');
    }

    final totalTokens = estimateChatTokenCount(result);

    if (dropped.isNotEmpty) {
      debugPrint('ContextComposer: dropped segments due to budget: $dropped');
    }

    return ComposedContext(
      messages: result,
      estimatedTokens: totalTokens,
      includedSegments: included,
      droppedSegments: dropped,
    );
  }

  // ══════════════════════════════════════════════════════════════════════════
  // HELPERS
  // ══════════════════════════════════════════════════════════════════════════

  /// Builds the memory block from enabled memories.
  ///
  /// Total content is capped at [MemoryLimits.maxTotalInjectedChars].
  String _buildMemoryBlock(List<Memory> memories) {
    final buffer = StringBuffer();
    buffer.writeln('--- Memory ---');
    int totalChars = 0;

    for (final m in memories) {
      if (totalChars + m.content.length > MemoryLimits.maxTotalInjectedChars) {
        break;
      }
      buffer.writeln('• ${m.content}');
      totalChars += m.content.length;
    }

    return buffer.toString().trimRight();
  }

  /// Builds [ChatMessage]s from history, excluding tool-result messages
  /// and the placeholder assistant message being filled.
  List<ChatMessage> _buildHistoryMessages({
    required List<Message> history,
    String? excludeId,
  }) {
    return history
        .where((m) => m.id != excludeId)
        .where(
          (m) =>
              m.status == 'completed' ||
              (m.role == 'user' && m.status != 'failed'),
        )
        .map(ChatMessage.fromMessage)
        .toList();
  }

  /// Trims history from the oldest end to fit within [budgetChars].
  List<ChatMessage> _trimHistoryToBudget(
    List<ChatMessage> messages,
    int budgetTokens,
  ) {
    if (budgetTokens <= 0) return const [];
    final result = <ChatMessage>[];
    int used = 0;
    // Walk backwards (newest first), include until budget exhausted.
    for (int i = messages.length - 1; i >= 0; i--) {
      final cost = (messages[i].content.length / 4).ceil();
      if (used + cost > budgetTokens) break;
      result.insert(0, messages[i]);
      used += cost;
    }
    return result;
  }

  /// Builds the user-turn [ChatMessage] with optional attachment content.
  ChatMessage _buildUserMessage({
    required String userText,
    required List<Attachment> attachments,
  }) {
    if (attachments.isEmpty) {
      return ChatMessage(role: 'user', content: userText);
    }

    final parts = <ContentPart>[TextPart(userText)];
    for (final a in attachments) {
      if (!a.isReady) continue;
      if (a.isImage && a.base64Data != null) {
        parts.add(ImagePart(base64Data: a.base64Data!, mimeType: a.mimeType));
      } else if ((a.isPdf || a.isTextFile) && a.extractedText != null) {
        parts.add(
          TextPart('--- Attached: ${a.fileName} ---\n${a.extractedText}'),
        );
      }
    }
    return ChatMessage.fromParts('user', parts);
  }
}
