// ignore_for_file: use_build_context_synchronously
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/agent_task.dart';
import '../providers/agent_provider.dart';
import '../providers/model_catalog_provider.dart';
import '../theme/app_theme.dart';
import 'agent_task_detail_screen.dart';

// ═══════════════════════════════════════════════════════════════════════════
// AGENTS SCREEN — list of all agent tasks
// ═══════════════════════════════════════════════════════════════════════════

class AgentsScreen extends StatefulWidget {
  const AgentsScreen({super.key});

  @override
  State<AgentsScreen> createState() => _AgentsScreenState();
}

class _AgentsScreenState extends State<AgentsScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      context.read<AgentProvider>().init();
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Agents'),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh_rounded),
            tooltip: 'Refresh',
            onPressed: () => context.read<AgentProvider>().refresh(),
          ),
        ],
      ),
      body: Consumer<AgentProvider>(
        builder: (context, provider, _) {
          if (provider.isLoading) {
            return const Center(child: CircularProgressIndicator());
          }

          if (provider.errorMessage != null) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.xl),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    InlineError(provider.errorMessage!),
                    const SizedBox(height: AppSpacing.md),
                    FilledButton.icon(
                      onPressed: () => provider.refresh(),
                      icon: const Icon(Icons.refresh_rounded, size: 16),
                      label: const Text('Retry'),
                    ),
                  ],
                ),
              ),
            );
          }

          if (provider.tasks.isEmpty) {
            return _EmptyAgentsState(
              onCreate: () => _showNewTaskDialog(context, provider),
            );
          }

          return RefreshIndicator(
            onRefresh: provider.refresh,
            child: ListView.separated(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.md,
                AppSpacing.sm,
                AppSpacing.md,
                AppSpacing.xxxl,
              ),
              itemCount: provider.tasks.length,
              separatorBuilder: (context, index) =>
                  const SizedBox(height: AppSpacing.sm),
              itemBuilder: (context, i) {
                final task = provider.tasks[i];
                return _AgentTaskCard(
                  task: task,
                  onTap: () => _openTask(context, task),
                  onCancel: task.isRunning
                      ? () => _confirmCancel(context, provider, task)
                      : null,
                  onDelete: task.isTerminal || task.isPending
                      ? () => _confirmDelete(context, provider, task)
                      : null,
                );
              },
            ),
          );
        },
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _showNewTaskDialog(
          context,
          context.read<AgentProvider>(),
        ),
        icon: const Icon(Icons.smart_toy_outlined),
        label: const Text('New agent task'),
      ),
    );
  }

  void _openTask(BuildContext context, AgentTask task) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => AgentTaskDetailScreen(taskId: task.id),
      ),
    );
  }

  Future<void> _showNewTaskDialog(
    BuildContext context,
    AgentProvider provider,
  ) async {
    final goalCtrl = TextEditingController();
    final catalog = context.read<ModelCatalogProvider>();
    final providerId = catalog.selectedProviderId;
    final modelId = catalog.selectedModelId;

    if (providerId == null || modelId == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Select a model first from the chat screen.'),
        ),
      );
      return;
    }

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('New agent task'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Using: $modelId',
                style: TextStyle(
                  fontSize: 12,
                  color: Theme.of(ctx).colorScheme.outline,
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              AppTextField(
                controller: goalCtrl,
                label: 'Goal',
                hint:
                    'e.g. Search for the latest Flutter release and summarise it.',
                maxLines: 4,
                textInputAction: TextInputAction.done,
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              if (goalCtrl.text.trim().isEmpty) {
                ScaffoldMessenger.of(ctx).showSnackBar(
                  const SnackBar(
                    content: Text('Describe what the agent should do.'),
                  ),
                );
                return;
              }
              Navigator.pop(ctx, true);
            },
            child: const Text('Run'),
          ),
        ],
      ),
    );

    final goal = goalCtrl.text;
    goalCtrl.dispose();

    if (confirmed == true && context.mounted) {
      final task = await provider.createAndRun(
        goal: goal,
        providerId: providerId,
        modelId: modelId,
      );
      if (!context.mounted) return;
      if (task != null) {
        _openTask(context, task);
      } else {
        final error = provider.errorMessage;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              error ?? 'Could not start the task — please try again.',
            ),
          ),
        );
      }
    }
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
        content: Text(
          '"${_truncate(task.goal, 80)}" will stop after the current step '
          'completes.',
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
        content: Text(
          '"${_truncate(task.goal, 80)}" will be permanently deleted.',
        ),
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
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Task deleted.')),
        );
      }
    }
  }

  String _truncate(String s, int max) =>
      s.length > max ? '${s.substring(0, max)}…' : s;
}

// ═══════════════════════════════════════════════════════════════════════════
// AGENT TASK CARD
// ═══════════════════════════════════════════════════════════════════════════

class _AgentTaskCard extends StatelessWidget {
  final AgentTask task;
  final VoidCallback onTap;
  final VoidCallback? onCancel;
  final VoidCallback? onDelete;

  const _AgentTaskCard({
    required this.task,
    required this.onTap,
    this.onCancel,
    this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final theme = Theme.of(context);
    final color = _statusColor(task.status, cs);

    return Card(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppRadius.card),
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.md),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  _StatusIcon(status: task.status, color: color),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: Text(
                      task.goal,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  if (onCancel != null)
                    IconButton(
                      icon: const Icon(Icons.stop_circle_outlined),
                      tooltip: 'Cancel task',
                      color: cs.error,
                      iconSize: 20,
                      onPressed: onCancel,
                    ),
                  if (onDelete != null)
                    IconButton(
                      icon: const Icon(Icons.delete_outline_rounded),
                      tooltip: 'Delete task',
                      color: cs.outline,
                      iconSize: 20,
                      onPressed: onDelete,
                    ),
                ],
              ),
              const SizedBox(height: AppSpacing.xs),
              Row(
                children: [
                  StatusChip(
                    label: _statusLabel(task.status),
                    kind: _statusChipKind(task.status),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Text(
                    '${task.completedStepCount}/${task.maxSteps} steps',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: cs.outline,
                    ),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Text(
                    task.modelId,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: cs.outline,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
              if (task.isRunning) ...[
                const SizedBox(height: AppSpacing.sm),
                LinearProgressIndicator(
                  value: task.maxSteps > 0
                      ? task.completedStepCount / task.maxSteps
                      : null,
                  backgroundColor: color.withAlpha(30),
                  color: color,
                  borderRadius: BorderRadius.circular(2),
                ),
              ],
              if (task.isFailed && task.errorMessage != null) ...[
                const SizedBox(height: AppSpacing.xs),
                Text(
                  task.errorMessage!,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: cs.error,
                  ),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  static Color _statusColor(AgentTaskStatus s, ColorScheme cs) =>
      switch (s) {
        AgentTaskStatus.pending => cs.outline,
        AgentTaskStatus.running => cs.primary,
        AgentTaskStatus.completed => cs.primary,
        AgentTaskStatus.failed => cs.error,
        AgentTaskStatus.cancelled => cs.outline,
      };

  static String _statusLabel(AgentTaskStatus s) => switch (s) {
        AgentTaskStatus.pending => 'Pending',
        AgentTaskStatus.running => 'Running',
        AgentTaskStatus.completed => 'Completed',
        AgentTaskStatus.failed => 'Failed',
        AgentTaskStatus.cancelled => 'Cancelled',
      };

  static StatusChipKind _statusChipKind(AgentTaskStatus s) => switch (s) {
        AgentTaskStatus.pending => StatusChipKind.neutral,
        AgentTaskStatus.running => StatusChipKind.primary,
        AgentTaskStatus.completed => StatusChipKind.success,
        AgentTaskStatus.failed => StatusChipKind.error,
        AgentTaskStatus.cancelled => StatusChipKind.neutral,
      };
}

class _StatusIcon extends StatelessWidget {
  final AgentTaskStatus status;
  final Color color;
  const _StatusIcon({required this.status, required this.color});

  @override
  Widget build(BuildContext context) {
    if (status == AgentTaskStatus.running) {
      return SizedBox(
        width: 16,
        height: 16,
        child: CircularProgressIndicator(strokeWidth: 2, color: color),
      );
    }
    final icon = switch (status) {
      AgentTaskStatus.pending => Icons.hourglass_empty_rounded,
      AgentTaskStatus.running => Icons.smart_toy_outlined,
      AgentTaskStatus.completed => Icons.check_circle_outline_rounded,
      AgentTaskStatus.failed => Icons.error_outline_rounded,
      AgentTaskStatus.cancelled => Icons.cancel_outlined,
    };
    return Icon(icon, size: 16, color: color);
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// EMPTY STATE
// ═══════════════════════════════════════════════════════════════════════════

class _EmptyAgentsState extends StatelessWidget {
  final VoidCallback onCreate;
  const _EmptyAgentsState({required this.onCreate});

  @override
  Widget build(BuildContext context) {
    return EmptyState(
      icon: Icons.smart_toy_outlined,
      title: 'No agent tasks yet',
      description:
          'Agents execute multi-step goals using tools. '
          'Create a task and let the AI work through it step by step.',
      action: FilledButton.icon(
        onPressed: onCreate,
        icon: const Icon(Icons.add_rounded, size: 18),
        label: const Text('New agent task'),
      ),
    );
  }
}
