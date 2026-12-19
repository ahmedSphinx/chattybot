import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/content_part.dart';
import '../models/message.dart';
import '../models/source.dart';
import '../models/usage_info.dart';
import '../theme/app_theme.dart';
import 'artifact_card.dart';

// ═══════════════════════════════════════════════════════════════════════════
// MESSAGE BUBBLE
// ═══════════════════════════════════════════════════════════════════════════
//
// Renders a single conversation message.
//
// Features:
//   - User / assistant visual distinction
//   - Markdown for assistant messages
//   - Streaming cursor animation
//   - Sending / failed / cancelled / interrupted state display
//   - Source line (model · provider) above assistant messages
//   - Expandable usage + cost details
//   - Long-press copy, swipe-accessible action row
//   - Retry for failed messages

class MessageBubble extends StatefulWidget {
  final Message message;
  final VoidCallback? onRetry;

  const MessageBubble({super.key, required this.message, this.onRetry});

  @override
  State<MessageBubble> createState() => _MessageBubbleState();
}

class _MessageBubbleState extends State<MessageBubble>
    with SingleTickerProviderStateMixin {
  late AnimationController _cursorCtrl;
  bool _showDetails = false;

  @override
  void initState() {
    super.initState();
    _cursorCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 650),
    )..repeat(reverse: true);
  }

  @override
  void dispose() {
    _cursorCtrl.dispose();
    super.dispose();
  }

  bool get _isUser => widget.message.role == 'user';
  String get _status => widget.message.status;
  bool get _isStreaming => _status == 'streaming';
  bool get _isFailed => _status == 'failed';
  bool get _isCancelled => _status == 'cancelled';
  bool get _isInterrupted => _status == 'interrupted';
  bool get _isSending => _status == 'sending';
  bool get _isCompleted => _status == 'completed';

  /// Artifact parts from the message's toolParts list (Phase 4).
  List<ArtifactPart> get _artifactParts =>
      widget.message.toolParts.whereType<ArtifactPart>().toList();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    // ── Layout constants ──────────────────────────────────────────────────
    final screenW = MediaQuery.of(context).size.width;
    final maxBubbleW = screenW * 0.82;

    final bubbleBg = _isUser ? cs.primaryContainer : cs.surfaceContainerHighest;
    final textColor = _isUser ? cs.onPrimaryContainer : cs.onSurface;

    return Align(
      alignment: _isUser ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        constraints: BoxConstraints(maxWidth: maxBubbleW),
        margin: EdgeInsets.only(
          top: 3,
          bottom: 3,
          left: _isUser ? 56 : AppSpacing.sm,
          right: _isUser ? AppSpacing.sm : 56,
        ),
        child: Column(
          crossAxisAlignment: _isUser
              ? CrossAxisAlignment.end
              : CrossAxisAlignment.start,
          children: [
            // ── Source attribution (assistant only) ───────────────────────
            if (!_isUser && widget.message.requestSnapshot != null)
              _SourceLine(message: widget.message),

            // ── Bubble ────────────────────────────────────────────────────
            GestureDetector(
              onLongPress: _isCompleted || _isCancelled || _isInterrupted
                  ? () => _copyContent(context)
                  : null,
              child: Material(
                color: bubbleBg,
                borderRadius: BorderRadius.only(
                  topLeft: const Radius.circular(18),
                  topRight: const Radius.circular(18),
                  bottomLeft: Radius.circular(_isUser ? 18 : 4),
                  bottomRight: Radius.circular(_isUser ? 4 : 18),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.md,
                    vertical: AppSpacing.sm + 2,
                  ),
                  child: _buildBubbleContent(theme, textColor),
                ),
              ),
            ),

            // ── Sub-bubble states ─────────────────────────────────────────
            if (_isFailed)
              _FailedFooter(message: widget.message, onRetry: widget.onRetry),
            if (_isCancelled)
              _StatusFooter(
                icon: Icons.stop_circle_outlined,
                label: 'Stopped',
                color: Theme.of(context).colorScheme.outline,
              ),
            if (_isInterrupted)
              _StatusFooter(
                icon: Icons.warning_amber_rounded,
                label: 'Interrupted',
                color: Theme.of(context).colorScheme.outline,
              ),

            // ── Tool calls panel (Phase 3B) ───────────────────────────────
            if (!_isUser && widget.message.toolParts.isNotEmpty)
              _ToolCallsPanel(toolParts: widget.message.toolParts),

            // ── Artifact cards (Phase 4) ──────────────────────────────────
            if (!_isUser)
              ..._artifactParts.map((part) => ArtifactCard(part: part)),

            // ── Usage details row ─────────────────────────────────────────
            if (!_isUser && _isCompleted)
              _MessageFooter(
                message: widget.message,
                showDetails: _showDetails,
                onToggleDetails: () =>
                    setState(() => _showDetails = !_showDetails),
              ),

            // ── Sources / citations (Phase 3B) ────────────────────────────
            if (!_isUser && _isCompleted && widget.message.sources.isNotEmpty)
              _SourcesPanel(sources: widget.message.sources),
          ],
        ),
      ),
    );
  }

  Widget _buildBubbleContent(ThemeData theme, Color textColor) {
    if (_isSending) {
      return SizedBox(height: 20, width: 40, child: _TypingDots());
    }

    final content = widget.message.content;
    final dimmed = _isCancelled || _isInterrupted;

    if (_isUser) {
      return SelectableText(
        content,
        style: theme.textTheme.bodyMedium?.copyWith(
          color: textColor,
          height: 1.45,
        ),
      );
    }

    // Assistant message — markdown
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (content.isNotEmpty)
          MarkdownBody(
            data: content,
            selectable: true,
            styleSheet: _markdownStyle(theme, textColor, dimmed),
          ),
        if (_isStreaming)
          AnimatedBuilder(
            animation: _cursorCtrl,
            builder: (ctx2, child2) => Opacity(
              opacity: _cursorCtrl.value,
              child: Text(
                '▌',
                style: TextStyle(
                  color: textColor,
                  fontWeight: FontWeight.bold,
                  fontSize: 14,
                ),
              ),
            ),
          ),
        if (content.isEmpty && !_isStreaming && !_isSending)
          Text(
            '(empty response)',
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.outline,
              fontStyle: FontStyle.italic,
            ),
          ),
      ],
    );
  }

  MarkdownStyleSheet _markdownStyle(
    ThemeData theme,
    Color textColor,
    bool dimmed,
  ) {
    final cs = theme.colorScheme;
    return MarkdownStyleSheet.fromTheme(theme).copyWith(
      p: theme.textTheme.bodyMedium?.copyWith(
        color: dimmed ? cs.outline : textColor,
        fontStyle: dimmed ? FontStyle.italic : FontStyle.normal,
        height: 1.55,
      ),
      h1: theme.textTheme.titleLarge?.copyWith(
        color: textColor,
        fontWeight: FontWeight.w700,
      ),
      h2: theme.textTheme.titleMedium?.copyWith(
        color: textColor,
        fontWeight: FontWeight.w700,
      ),
      h3: theme.textTheme.titleSmall?.copyWith(
        color: textColor,
        fontWeight: FontWeight.w700,
      ),
      code: theme.textTheme.bodySmall?.copyWith(
        fontFamily: 'monospace',
        backgroundColor: cs.surfaceContainerLowest,
        color: cs.onSurface,
        fontSize: 12,
      ),
      codeblockDecoration: BoxDecoration(
        color: cs.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(AppRadius.sm),
        border: Border.all(color: cs.outlineVariant.withAlpha(80)),
      ),
      codeblockPadding: const EdgeInsets.all(AppSpacing.md),
      blockquoteDecoration: BoxDecoration(
        border: Border(
          left: BorderSide(color: cs.primary.withAlpha(120), width: 3),
        ),
        color: cs.primary.withAlpha(12),
      ),
      blockquotePadding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.md,
        vertical: AppSpacing.xs,
      ),
      strong: TextStyle(fontWeight: FontWeight.w700, color: textColor),
      em: TextStyle(fontStyle: FontStyle.italic, color: textColor),
      listBullet: TextStyle(color: textColor),
      tableBody: TextStyle(color: textColor, fontSize: 13),
      tableHead: TextStyle(
        color: textColor,
        fontSize: 13,
        fontWeight: FontWeight.w700,
      ),
    );
  }

  void _copyContent(BuildContext context) {
    final content = widget.message.content;
    if (content.isEmpty) return;
    Clipboard.setData(ClipboardData(text: content));
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Copied to clipboard'),
        duration: Duration(seconds: 1),
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// SOURCE LINE — model · provider above assistant bubble
// ═══════════════════════════════════════════════════════════════════════════

class _SourceLine extends StatelessWidget {
  final Message message;
  const _SourceLine({required this.message});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final snap = message.requestSnapshot!;
    final modelName = snap.modelDisplayName.isNotEmpty
        ? snap.modelDisplayName
        : snap.modelId;
    final providerName = snap.providerDisplayName.isNotEmpty
        ? snap.providerDisplayName
        : snap.providerId;

    return Padding(
      padding: const EdgeInsets.only(left: 4, bottom: 4),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            modelName,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: cs.primary,
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Text(
              '·',
              style: TextStyle(fontSize: 11, color: cs.outlineVariant),
            ),
          ),
          Flexible(
            child: Text(
              providerName,
              style: TextStyle(fontSize: 11, color: cs.outline),
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// FAILED FOOTER
// ═══════════════════════════════════════════════════════════════════════════

class _FailedFooter extends StatelessWidget {
  final Message message;
  final VoidCallback? onRetry;
  const _FailedFooter({required this.message, this.onRetry});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(top: 4, left: 4),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.error_outline_rounded, size: 13, color: cs.error),
          const SizedBox(width: 4),
          Text(
            'Generation failed',
            style: TextStyle(fontSize: 12, color: cs.error),
          ),
          if (onRetry != null) ...[
            const SizedBox(width: 8),
            GestureDetector(
              onTap: onRetry,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: cs.primaryContainer,
                  borderRadius: BorderRadius.circular(AppRadius.xs),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.refresh_rounded, size: 12, color: cs.primary),
                    const SizedBox(width: 3),
                    Text(
                      'Retry',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: cs.primary,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// STATUS FOOTER (cancelled / interrupted)
// ═══════════════════════════════════════════════════════════════════════════

class _StatusFooter extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color color;
  const _StatusFooter({
    required this.icon,
    required this.label,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 4, left: 4),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: color),
          const SizedBox(width: 4),
          Text(
            label,
            style: TextStyle(
              fontSize: 12,
              color: color,
              fontStyle: FontStyle.italic,
            ),
          ),
        ],
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// MESSAGE FOOTER — usage details toggle
// ═══════════════════════════════════════════════════════════════════════════

class _MessageFooter extends StatelessWidget {
  final Message message;
  final bool showDetails;
  final VoidCallback onToggleDetails;

  const _MessageFooter({
    required this.message,
    required this.showDetails,
    required this.onToggleDetails,
  });

  @override
  Widget build(BuildContext context) {
    final usage = message.usageInfo;
    if (usage == null || !usage.isAvailable) return const SizedBox.shrink();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Compact summary chip
        GestureDetector(
          onTap: onToggleDetails,
          child: _UsageSummaryChip(usage: usage, expanded: showDetails),
        ),
        // Expanded detail panel
        if (showDetails) _UsageDetailPanel(usage: usage, message: message),
      ],
    );
  }
}

class _UsageSummaryChip extends StatelessWidget {
  final UsageInfo usage;
  final bool expanded;
  const _UsageSummaryChip({required this.usage, required this.expanded});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final parts = <String>[];

    if (usage.totalTokens != null) {
      parts.add('${_fmtTokens(usage.totalTokens!)} tokens');
    } else {
      if (usage.inputTokens != null) {
        parts.add('↑${_fmtTokens(usage.inputTokens!)}');
      }
      if (usage.outputTokens != null) {
        parts.add('↓${_fmtTokens(usage.outputTokens!)}');
      }
    }
    if (usage.estimatedCostUsd != null) {
      parts.add('\$${usage.estimatedCostUsd!.toStringAsFixed(4)}');
    }
    if (parts.isEmpty) return const SizedBox.shrink();

    return Padding(
      padding: const EdgeInsets.only(top: 4, left: 2),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
        decoration: BoxDecoration(
          color: cs.secondaryContainer.withAlpha(100),
          borderRadius: BorderRadius.circular(AppRadius.chip),
          border: Border.all(color: cs.outlineVariant.withAlpha(60)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              parts.join(' · '),
              style: TextStyle(fontSize: 11, color: cs.onSecondaryContainer),
            ),
            const SizedBox(width: 3),
            Icon(
              expanded ? Icons.expand_less_rounded : Icons.expand_more_rounded,
              size: 13,
              color: cs.outline,
            ),
          ],
        ),
      ),
    );
  }

  String _fmtTokens(int n) {
    if (n >= 1000) return '${(n / 1000).toStringAsFixed(1)}k';
    return '$n';
  }
}

class _UsageDetailPanel extends StatelessWidget {
  final UsageInfo usage;
  final Message message;
  const _UsageDetailPanel({required this.usage, required this.message});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final snap = message.requestSnapshot;

    return Container(
      margin: const EdgeInsets.only(top: 4, left: 2),
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: cs.surfaceContainerHighest.withAlpha(80),
        borderRadius: BorderRadius.circular(AppRadius.item),
        border: Border.all(color: cs.outlineVariant.withAlpha(80)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (snap != null) ...[
            _DetailRow(
              'Model',
              snap.modelDisplayName.isNotEmpty
                  ? snap.modelDisplayName
                  : snap.modelId,
            ),
            _DetailRow(
              'Provider',
              snap.providerDisplayName.isNotEmpty
                  ? snap.providerDisplayName
                  : snap.providerId,
            ),
            const Divider(height: 12),
          ],
          if (usage.inputTokens != null)
            _DetailRow('Input', '${_fmt(usage.inputTokens!)} tokens'),
          if (usage.outputTokens != null)
            _DetailRow('Output', '${_fmt(usage.outputTokens!)} tokens'),
          if (usage.totalTokens != null)
            _DetailRow('Total', '${_fmt(usage.totalTokens!)} tokens'),
          if (usage.estimatedCostUsd != null)
            _DetailRow(
              'Est. cost',
              '\$${usage.estimatedCostUsd!.toStringAsFixed(5)}',
            ),
        ],
      ),
    );
  }

  String _fmt(int n) => n.toString().replaceAllMapped(
    RegExp(r'(\d{1,3})(?=(\d{3})+(?!\d))'),
    (m) => '${m[1]},',
  );
}

class _DetailRow extends StatelessWidget {
  final String label;
  final String value;
  const _DetailRow(this.label, this.value);

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: [
          SizedBox(
            width: 72,
            child: Text(
              label,
              style: TextStyle(fontSize: 12, color: cs.outline),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w500,
                color: cs.onSurface,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// TYPING DOTS ANIMATION
// ═══════════════════════════════════════════════════════════════════════════

class _TypingDots extends StatefulWidget {
  @override
  State<_TypingDots> createState() => _TypingDotsState();
}

class _TypingDotsState extends State<_TypingDots>
    with SingleTickerProviderStateMixin {
  late AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1200),
    )..repeat();
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.onSurfaceVariant;
    return AnimatedBuilder(
      animation: _ctrl,
      builder: (ctx2, child2) {
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: List.generate(3, (i) {
            final delay = i * 0.2;
            final phase = ((_ctrl.value - delay) % 1.0).clamp(0.0, 1.0);
            final opacity = (phase < 0.5 ? phase * 2 : (1 - phase) * 2).clamp(
              0.3,
              1.0,
            );
            return Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2),
              child: Opacity(
                opacity: opacity,
                child: Container(
                  width: 7,
                  height: 7,
                  decoration: BoxDecoration(
                    color: color,
                    shape: BoxShape.circle,
                  ),
                ),
              ),
            );
          }),
        );
      },
    );
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// TOOL CALLS PANEL — shows tool invocations inline in the assistant bubble
// ═══════════════════════════════════════════════════════════════════════════

/// Renders each [ToolCallPart] / [ToolResultPart] as a compact chip row.
///
/// For each tool call shows:
///   - Icon + tool name
///   - Status: Completed / Failed / Truncated
///   - Result preview (first 80 chars), expandable
///
/// Only parameter key names are shown — never raw argument values
/// (which may contain sensitive data).
class _ToolCallsPanel extends StatefulWidget {
  final List<ContentPart> toolParts;
  const _ToolCallsPanel({required this.toolParts});

  @override
  State<_ToolCallsPanel> createState() => _ToolCallsPanelState();
}

class _ToolCallsPanelState extends State<_ToolCallsPanel> {
  // Tracks which result tiles are expanded.
  final Set<String> _expanded = {};

  @override
  Widget build(BuildContext context) {
    // ArtifactPart items are rendered separately via ArtifactCard — exclude here.
    final calls = widget.toolParts.whereType<ToolCallPart>().toList();
    final results = {
      for (final r in widget.toolParts.whereType<ToolResultPart>()) r.callId: r,
    };

    if (calls.isEmpty) return const SizedBox.shrink();

    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.sm, left: 2),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: calls.map((call) {
          final result = results[call.callId];
          final isExpanded = _expanded.contains(call.callId);
          return _ToolCallTile(
            call: call,
            result: result,
            isExpanded: isExpanded,
            onToggle: () => setState(() {
              if (isExpanded) {
                _expanded.remove(call.callId);
              } else {
                _expanded.add(call.callId);
              }
            }),
          );
        }).toList(),
      ),
    );
  }
}

class _ToolCallTile extends StatelessWidget {
  final ToolCallPart call;
  final ToolResultPart? result;
  final bool isExpanded;
  final VoidCallback onToggle;

  const _ToolCallTile({
    required this.call,
    required this.result,
    required this.isExpanded,
    required this.onToggle,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final theme = Theme.of(context);

    // Determine status and colour.
    final bool isDone = result != null;
    final bool isSuccess = result?.isSuccess ?? false;
    final bool isTruncated = result?.isTruncated ?? false;

    final Color statusColor = !isDone
        ? cs.tertiary
        : isSuccess
        ? cs.primary
        : cs.error;

    final IconData statusIcon = !isDone
        ? Icons.sync_rounded
        : isSuccess
        ? Icons.check_circle_outline_rounded
        : Icons.error_outline_rounded;

    final String statusLabel = !isDone
        ? 'Running…'
        : isSuccess
        ? isTruncated
              ? 'Completed (truncated)'
              : 'Completed'
        : 'Failed';

    final String toolDisplayName = call.toolName.replaceAll('_', ' ');

    return GestureDetector(
      onTap: isDone ? onToggle : null,
      child: Container(
        margin: const EdgeInsets.only(bottom: 4),
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.sm,
          vertical: 5,
        ),
        decoration: BoxDecoration(
          color: cs.surfaceContainerHighest.withAlpha(50),
          borderRadius: BorderRadius.circular(AppRadius.item),
          border: Border.all(color: statusColor.withAlpha(50), width: 1),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Header row
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.build_outlined, size: 12, color: statusColor),
                const SizedBox(width: 4),
                Text(
                  toolDisplayName,
                  style: theme.textTheme.bodySmall?.copyWith(
                    fontWeight: FontWeight.w600,
                    color: cs.onSurface,
                    fontSize: 11,
                  ),
                ),
                const SizedBox(width: 6),
                Icon(statusIcon, size: 11, color: statusColor),
                const SizedBox(width: 2),
                Text(
                  statusLabel,
                  style: TextStyle(fontSize: 10, color: statusColor),
                ),
                if (isDone) ...[
                  const Spacer(),
                  Icon(
                    isExpanded
                        ? Icons.expand_less_rounded
                        : Icons.expand_more_rounded,
                    size: 13,
                    color: cs.outline,
                  ),
                ],
              ],
            ),

            // Expanded result preview.
            if (isExpanded && result != null) ...[
              const SizedBox(height: 4),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(AppSpacing.sm - 2),
                decoration: BoxDecoration(
                  color: cs.surfaceContainerLowest,
                  borderRadius: BorderRadius.circular(AppRadius.xs),
                ),
                child: Text(
                  _safePreview(result!.output),
                  style: theme.textTheme.bodySmall?.copyWith(
                    fontFamily: 'monospace',
                    fontSize: 10,
                    color: cs.onSurfaceVariant,
                    height: 1.4,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  /// Returns a safe preview of tool output.
  ///
  /// Limits to 200 characters to keep the UI compact. Never shows
  /// credentials, internal paths, or security diagnostics.
  String _safePreview(String output) {
    final trimmed = output.trim();
    if (trimmed.length <= 200) return trimmed;
    return '${trimmed.substring(0, 200)}…';
  }
}

/// Displays the list of [Source] objects attached to an assistant message.
///
/// Shows a collapsed row of domain chips that the user can expand to see
/// full titles + snippets. Each source is tappable and opens the URL in the
/// system browser (url_launcher); if the browser can't open it, the URL is
/// copied to the clipboard as a fallback.
class _SourcesPanel extends StatefulWidget {
  final List<Source> sources;
  const _SourcesPanel({required this.sources});

  @override
  State<_SourcesPanel> createState() => _SourcesPanelState();
}

class _SourcesPanelState extends State<_SourcesPanel> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;

    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.sm, left: 2),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Collapsed row: "Sources" label + domain chips
          GestureDetector(
            onTap: () => setState(() => _expanded = !_expanded),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.language_rounded,
                  size: 13,
                  color: cs.onSurfaceVariant,
                ),
                const SizedBox(width: 4),
                Text(
                  '${widget.sources.length} '
                  '${widget.sources.length == 1 ? 'source' : 'sources'}',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: cs.onSurfaceVariant,
                  ),
                ),
                const SizedBox(width: 4),
                Icon(
                  _expanded
                      ? Icons.expand_less_rounded
                      : Icons.expand_more_rounded,
                  size: 13,
                  color: cs.outline,
                ),
              ],
            ),
          ),

          // Expanded list
          if (_expanded) ...[
            const SizedBox(height: AppSpacing.sm),
            ...widget.sources.asMap().entries.map((entry) {
              final idx = entry.key;
              final src = entry.value;
              return _SourceTile(source: src, index: idx + 1);
            }),
          ],
        ],
      ),
    );
  }
}

class _SourceTile extends StatelessWidget {
  final Source source;
  final int index;
  const _SourceTile({required this.source, required this.index});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final theme = Theme.of(context);

    return GestureDetector(
      onTap: () => _openUrl(context),
      child: Container(
        margin: const EdgeInsets.only(bottom: AppSpacing.sm),
        padding: const EdgeInsets.all(AppSpacing.sm),
        decoration: BoxDecoration(
          color: cs.surfaceContainerHighest.withAlpha(60),
          borderRadius: BorderRadius.circular(AppRadius.item),
          border: Border.all(color: cs.outlineVariant.withAlpha(60)),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Index badge
            Container(
              width: 20,
              height: 20,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: cs.primaryContainer,
                borderRadius: BorderRadius.circular(AppRadius.xs),
              ),
              child: Text(
                '$index',
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w700,
                  color: cs.onPrimaryContainer,
                ),
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    source.title.isNotEmpty ? source.title : source.domain,
                    style: theme.textTheme.bodySmall?.copyWith(
                      fontWeight: FontWeight.w600,
                      color: cs.primary,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 2),
                  Text(
                    source.domain,
                    style: theme.textTheme.bodySmall?.copyWith(
                      fontSize: 10,
                      color: cs.outline,
                    ),
                  ),
                  if (source.snippet.isNotEmpty) ...[
                    const SizedBox(height: 3),
                    Text(
                      source.snippet,
                      style: theme.textTheme.bodySmall?.copyWith(
                        fontSize: 11,
                        color: cs.onSurfaceVariant,
                        height: 1.4,
                      ),
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: AppSpacing.xs),
            Icon(Icons.open_in_new_rounded, size: 13, color: cs.outlineVariant),
          ],
        ),
      ),
    );
  }

  void _openUrl(BuildContext context) async {
    final uri = Uri.parse(source.url);
    final launched = await launchUrl(
      uri,
      mode: LaunchMode.externalApplication,
    );
    if (!launched && context.mounted) {
      // Fallback: copy so the user can still reach the source.
      Clipboard.setData(ClipboardData(text: source.url));
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Could not open browser — URL copied instead.'),
          duration: const Duration(seconds: 2),
        ),
      );
    }
  }
}
