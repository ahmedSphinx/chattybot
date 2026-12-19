// ignore_for_file: use_build_context_synchronously
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/agent_task.dart';
import '../providers/agent_provider.dart';
import '../theme/app_theme.dart';

// ═══════════════════════════════════════════════════════════════════════════
// AGENT TASK DETAIL SCREEN
// ═══════════════════════════════════════════════════════════════════════════
//
// Shows step-by-step progress for a single agent task.
// Auto-refreshes while the task is running (via AgentProvider state).

class AgentTaskDetailScreen extends StatefulWidget {
  final String taskId;
  const AgentTaskDetailScreen({super.key, required this.taskId});

  @override
  State<AgentTaskDetailScreen> createState() => _AgentTaskDetailScreenState();
}

class _AgentTaskDetailScreenState extends State<AgentTaskDetailScreen> {
  bool _loadAttempted = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await context.read<AgentProvider>().loadTask(widget.taskId);
      if (mounted) setState(() => _loadAttempted = true);
    });
  }

  @override
  Widget build(BuildContext context) {
    return Consumer<AgentProvider>(
      builder: (context, provider, _) {
        // Find task in the list (live-updating as executor calls onProgress).
        final task = provider.tasks.where((t) => t.id == widget.taskId).firstOrNull;

        return Scaffold(
          appBar: AppBar(
            title: task == null
                ? const Text('Agent Task')
                : Text(
                    task.goal,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
            actions: [
              if (task != null && task.isRunning)
                TextButton.icon(
                  icon: const Icon(Icons.stop_rounded, size: 18),
                  label: const Text('Cancel'),
                  style: TextButton.styleFrom(
                    foregroundColor: Theme.of(context).colorScheme.error,
                  ),
                  onPressed: () => _confirmCancel(context, provider, task),
                ),
              if (task != null && task.isTerminal)
                IconButton(
                  icon: const Icon(Icons.delete_outline_rounded),
                  tooltip: 'Delete task',
                  onPressed: () => _confirmDelete(context, provider, task),
                ),
            ],
          ),
          body: task == null
              ? _loadAttempted
                  ? EmptyState(
                      icon: Icons.search_off_rounded,
                      title: 'Task not found',
                      description:
                          'This task may have been deleted. It might also '
                          'still be loading.',
                      action: FilledButton(
                        onPressed: () => Navigator.of(context).pop(),
                        child: const Text('Back to tasks'),
                      ),
                    )
                  : const Center(child: CircularProgressIndicator())
              : _TaskBody(task: task),
        );
      },
    );
  }

  Future<void> _confirmCancel(
    BuildContext context,
    AgentProvider provider,
    AgentTask task,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Cancel task?'),
        content: const Text(
          'The agent will stop after the current step completes.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Keep running'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(ctx).colorScheme.error,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Cancel task'),
          ),
        ],
      ),
    );
    if (confirmed == true && context.mounted) {
      provider.cancelTask(task.id);
    }
  }

  Future<void> _confirmDelete(
    BuildContext context,
    AgentProvider provider,
    AgentTask task,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete task?'),
        content: const Text('This task and all its steps will be deleted.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(ctx).colorScheme.error,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed == true && context.mounted) {
      await provider.deleteTask(task.id);
      Navigator.of(context).pop();
    }
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// TASK BODY
// ═══════════════════════════════════════════════════════════════════════════

class _TaskBody extends StatelessWidget {
  final AgentTask task;
  const _TaskBody({required this.task});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final theme = Theme.of(context);

    return CustomScrollView(
      slivers: [
        // ── Goal header ──────────────────────────────────────────────────
        SliverToBoxAdapter(
          child: Container(
            margin: const EdgeInsets.all(AppSpacing.md),
            padding: const EdgeInsets.all(AppSpacing.md),
            decoration: BoxDecoration(
              color: cs.primaryContainer.withAlpha(40),
              borderRadius: BorderRadius.circular(AppRadius.card),
              border: Border.all(color: cs.primary.withAlpha(40)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.flag_outlined, size: 14, color: cs.primary),
                    const SizedBox(width: 4),
                    Text(
                      'Goal',
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: cs.primary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.xs),
                Text(task.goal, style: theme.textTheme.bodyMedium),
              ],
            ),
          ),
        ),

        // ── Status summary ───────────────────────────────────────────────
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
            child: _StatusSummaryRow(task: task),
          ),
        ),

        // ── Error message ────────────────────────────────────────────────
        if (task.isFailed && task.errorMessage != null)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.md,
                AppSpacing.sm,
                AppSpacing.md,
                0,
              ),
              child: InlineError(task.errorMessage!),
            ),
          ),

        // ── Running indicator ────────────────────────────────────────────
        if (task.isRunning)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.md,
                AppSpacing.sm,
                AppSpacing.md,
                0,
              ),
              child: LinearProgressIndicator(
                value: task.maxSteps > 0
                    ? task.completedStepCount / task.maxSteps
                    : null,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),

        // ── Steps label ──────────────────────────────────────────────────
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.lg,
            AppSpacing.md,
            AppSpacing.lg,
            AppSpacing.xs,
          ),
          sliver: SliverToBoxAdapter(
            child: SectionLabel(
              'Steps (${task.completedStepCount}/${task.maxSteps})',
            ),
          ),
        ),

        // ── Step list ────────────────────────────────────────────────────
        if (task.steps.isEmpty)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.lg),
              child: Center(
                child: Text(
                  task.isPending ? 'Starting…' : 'No steps yet.',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: cs.outline,
                  ),
                ),
              ),
            ),
          )
        else
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.md,
              0,
              AppSpacing.md,
              AppSpacing.xxxl,
            ),
            sliver: SliverList(
              delegate: SliverChildBuilderDelegate(
                (ctx, i) => _StepTile(step: task.steps[i]),
                childCount: task.steps.length,
              ),
            ),
          ),
      ],
    );
  }
}

// ── Status summary row ────────────────────────────────────────────────────

class _StatusSummaryRow extends StatelessWidget {
  final AgentTask task;
  const _StatusSummaryRow({required this.task});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final theme = Theme.of(context);

    final statusLabel = switch (task.status) {
      AgentTaskStatus.pending => 'Pending',
      AgentTaskStatus.running => 'Running',
      AgentTaskStatus.completed => 'Completed',
      AgentTaskStatus.failed => 'Failed',
      AgentTaskStatus.cancelled => 'Cancelled',
    };

    final chipKind = switch (task.status) {
      AgentTaskStatus.running => StatusChipKind.primary,
      AgentTaskStatus.completed => StatusChipKind.success,
      AgentTaskStatus.failed => StatusChipKind.error,
      _ => StatusChipKind.neutral,
    };

    return Row(
      children: [
        StatusChip(label: statusLabel, kind: chipKind),
        const SizedBox(width: AppSpacing.sm),
        Text(
          task.modelId,
          style: theme.textTheme.bodySmall?.copyWith(color: cs.outline),
          overflow: TextOverflow.ellipsis,
        ),
      ],
    );
  }
}

// ── Step tile ─────────────────────────────────────────────────────────────

class _StepTile extends StatefulWidget {
  final AgentStep step;
  const _StepTile({required this.step});

  @override
  State<_StepTile> createState() => _StepTileState();
}

class _StepTileState extends State<_StepTile> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final theme = Theme.of(context);
    final step = widget.step;

    final color = switch (step.status) {
      AgentStepStatus.pending => cs.outline,
      AgentStepStatus.running => cs.primary,
      AgentStepStatus.completed => cs.primary,
      AgentStepStatus.failed => cs.error,
      AgentStepStatus.skipped => cs.outline,
    };

    final hasContent =
        step.response.isNotEmpty ||
        step.toolCallsJson != null ||
        step.errorMessage != null;

    return Card(
      margin: const EdgeInsets.only(bottom: AppSpacing.sm),
      child: Column(
        children: [
          ListTile(
            leading: Container(
              width: 32,
              height: 32,
              decoration: BoxDecoration(
                color: color.withAlpha(25),
                borderRadius: BorderRadius.circular(AppRadius.sm),
              ),
              alignment: Alignment.center,
              child: step.isRunning
                  ? SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: color,
                      ),
                    )
                  : Text(
                      '${step.stepNumber}',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: color,
                      ),
                    ),
            ),
            title: Text(
              step.instruction,
              style: theme.textTheme.bodyMedium?.copyWith(
                fontWeight: FontWeight.w500,
              ),
              maxLines: _expanded ? null : 2,
              overflow: _expanded ? null : TextOverflow.ellipsis,
            ),
            subtitle: step.isFailed && step.errorMessage != null
                ? Text(
                    step.errorMessage!,
                    style: TextStyle(fontSize: 12, color: cs.error),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  )
                : null,
            trailing: hasContent
                ? IconButton(
                    icon: Icon(
                      _expanded
                          ? Icons.expand_less_rounded
                          : Icons.expand_more_rounded,
                      size: 20,
                    ),
                    tooltip: _expanded
                        ? 'Collapse step details'
                        : 'Expand step details',
                    onPressed: () =>
                        setState(() => _expanded = !_expanded),
                  )
                : null,
            onTap: hasContent
                ? () => setState(() => _expanded = !_expanded)
                : null,
          ),

          // Expanded content.
          if (_expanded && hasContent) ...[
            const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.all(AppSpacing.md),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (step.toolCallsJson != null) ...[
                    _DetailLabel('Tools used'),
                    const SizedBox(height: AppSpacing.xs),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(AppSpacing.sm),
                      decoration: BoxDecoration(
                        color: cs.surfaceContainerHighest,
                        borderRadius: BorderRadius.circular(AppRadius.xs),
                      ),
                      child: Text(
                        _prettyTools(step.toolCallsJson!),
                        style: theme.textTheme.bodySmall?.copyWith(
                          fontFamily: 'monospace',
                          height: 1.4,
                        ),
                      ),
                    ),
                    const SizedBox(height: AppSpacing.sm),
                  ],
                  if (step.response.isNotEmpty) ...[
                    _DetailLabel('Response'),
                    const SizedBox(height: AppSpacing.xs),
                    Text(
                      step.response,
                      style: theme.textTheme.bodySmall,
                    ),
                  ],
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  /// Pretty-prints the raw tool-calls JSON so users see structure instead
  /// of a single-line blob. Falls back to the raw text on parse failure.
  String _prettyTools(String raw) {
    // The engine stores a JSON array of calls.
    try {
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        final names = decoded
            .map((c) {
              if (c is Map<String, dynamic>) {
                final name = c['name'] ?? c['toolName'] ?? c['tool_name'];
                if (name != null) return '• $name';
              }
              return null;
            })
            .whereType<String>()
            .toList();
        if (names.isNotEmpty) return names.join('\n');
      } else if (decoded is Map<String, dynamic>) {
        final name = decoded['name'] ?? decoded['toolName'];
        if (name != null) return '• $name';
      }
    } catch (_) {
      // fall through to indented raw
    }
    try {
      final decoded = jsonDecode(raw);
      return const JsonEncoder.withIndent('  ').convert(decoded);
    } catch (_) {
      return raw;
    }
  }
}

class _DetailLabel extends StatelessWidget {
  final String text;
  const _DetailLabel(this.text);

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: TextStyle(
        fontSize: 11,
        fontWeight: FontWeight.w700,
        color: Theme.of(context).colorScheme.outline,
        letterSpacing: 0.4,
      ),
    );
  }
}
