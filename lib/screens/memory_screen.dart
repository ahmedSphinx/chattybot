// ignore_for_file: use_build_context_synchronously
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/memory.dart';
import '../providers/memory_provider.dart';
import '../theme/app_theme.dart';

// ═══════════════════════════════════════════════════════════════════════════
// MEMORY SCREEN
// ═══════════════════════════════════════════════════════════════════════════
//
// Shows all user memories, the global enable/disable toggle, and controls
// for add / edit / enable-disable / delete / clear-all.
//
// Design principles:
//   - Memory is always presented as transparent and user-controlled.
//   - No AI-generated content becomes memory without explicit user action.
//   - Disabled memories are clearly distinguished (greyed out).
//   - Destructive operations require confirmation.

class MemoryScreen extends StatefulWidget {
  const MemoryScreen({super.key});

  @override
  State<MemoryScreen> createState() => _MemoryScreenState();
}

class _MemoryScreenState extends State<MemoryScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      context.read<MemoryProvider>().load();
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Memory'),
        actions: [
          Consumer<MemoryProvider>(
            builder: (ctx, provider, _) {
              if (provider.memories.isEmpty) return const SizedBox.shrink();
              return TextButton.icon(
                icon: const Icon(Icons.delete_sweep_outlined, size: 18),
                label: const Text('Clear all'),
                style: TextButton.styleFrom(
                  foregroundColor: Theme.of(ctx).colorScheme.error,
                ),
                onPressed: () => _confirmClearAll(ctx, provider),
              );
            },
          ),
        ],
      ),
      body: Consumer<MemoryProvider>(
        builder: (context, provider, _) {
          if (provider.isLoading) {
            return const Center(child: CircularProgressIndicator());
          }

          return RefreshIndicator(
            onRefresh: () => provider.load(),
            child: CustomScrollView(
              physics: const AlwaysScrollableScrollPhysics(),
              slivers: [
              // ── Global toggle ───────────────────────────────────────────
              SliverToBoxAdapter(
                child: _GlobalMemoryToggle(provider: provider),
              ),

              // ── Info banner ─────────────────────────────────────────────
              SliverToBoxAdapter(
                child: _MemoryInfoBanner(
                  totalCount: provider.totalCount,
                  enabledCount: provider.enabledCount,
                  globalEnabled: provider.globalEnabled,
                ),
              ),

              // ── Error ───────────────────────────────────────────────────
              if (provider.errorMessage != null)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.lg,
                      vertical: AppSpacing.sm,
                    ),
                    child: InlineError(provider.errorMessage!),
                  ),
                ),

              // ── Memory list ─────────────────────────────────────────────
              if (provider.memories.isEmpty)
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: _EmptyMemoryState(
                    onAdd: () => _showAddDialog(context, provider),
                  ),
                )
              else
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(
                    AppSpacing.md, AppSpacing.sm, AppSpacing.md, AppSpacing.xxxl,
                  ),
                  sliver: SliverList(
                    delegate: SliverChildBuilderDelegate(
                      (ctx, i) => _MemoryTile(
                        memory: provider.memories[i],
                        onToggle: (v) => provider.setEnabled(
                          provider.memories[i].id,
                          enabled: v,
                        ),
                        onEdit: () => _showEditDialog(
                          ctx,
                          provider,
                          provider.memories[i],
                        ),
                        onDelete: () => _confirmDelete(
                          ctx,
                          provider,
                          provider.memories[i],
                        ),
                      ),
                      childCount: provider.memories.length,
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () =>
            _showAddDialog(context, context.read<MemoryProvider>()),
        icon: const Icon(Icons.add_rounded),
        label: const Text('Add memory'),
      ),
    );
  }

  Future<void> _showAddDialog(
    BuildContext context,
    MemoryProvider provider,
  ) async {
    final ctrl = TextEditingController();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Add memory'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Keep memories concise. Max '
                '${MemoryLimits.maxContentLength} characters.',
                style: TextStyle(
                  fontSize: AppFontSize.small,
                  color: Theme.of(ctx).colorScheme.outline,
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              AppTextField(
                controller: ctrl,
                label: 'Memory',
                hint: 'e.g. I prefer concise answers without preamble.',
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
              if (ctrl.text.trim().isEmpty) {
                ScaffoldMessenger.of(ctx).showSnackBar(
                  const SnackBar(content: Text('Write a memory first.')),
                );
                return;
              }
              Navigator.pop(ctx, true);
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
    final content = ctrl.text;
    ctrl.dispose();
    if (confirmed == true && context.mounted) {
      final created = await provider.createMemory(content: content);
      if (context.mounted && created != null) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Memory saved.')),
        );
      } else if (context.mounted && created == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              provider.errorMessage ?? 'Could not save the memory.',
            ),
          ),
        );
      }
    }
  }

  Future<void> _showEditDialog(
    BuildContext context,
    MemoryProvider provider,
    Memory memory,
  ) async {
    final ctrl = TextEditingController(text: memory.content);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Edit memory'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Max ${MemoryLimits.maxContentLength} characters.',
                style: TextStyle(
                  fontSize: AppFontSize.small,
                  color: Theme.of(ctx).colorScheme.outline,
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              AppTextField(
                controller: ctrl,
                label: 'Memory',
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
              if (ctrl.text.trim().isEmpty) {
                ScaffoldMessenger.of(ctx).showSnackBar(
                  const SnackBar(content: Text('Memory cannot be empty.')),
                );
                return;
              }
              Navigator.pop(ctx, true);
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
    final content = ctrl.text;
    ctrl.dispose();
    if (confirmed == true && context.mounted) {
      final ok = await provider.updateContent(memory.id, content);
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(ok ? 'Memory updated.' : 'Could not update memory.'),
          ),
        );
      }
    }
  }

  Future<void> _confirmDelete(
    BuildContext context,
    MemoryProvider provider,
    Memory memory,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete memory?'),
        content: Text(
          '"${_truncate(memory.content, 80)}" will be permanently deleted.',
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
      await provider.deleteMemory(memory.id);
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Memory deleted.')),
        );
      }
    }
  }

  Future<void> _confirmClearAll(
    BuildContext context,
    MemoryProvider provider,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Clear all memories?'),
        content: Text(
          'All ${provider.totalCount} '
          '${provider.totalCount == 1 ? 'memory' : 'memories'} will be '
          'permanently deleted. This cannot be undone.',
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
            child: const Text('Clear all'),
          ),
        ],
      ),
    );
    if (confirmed == true && context.mounted) {
      await provider.clearAllMemories();
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('All memories cleared.')),
        );
      }
    }
  }

  String _truncate(String s, int max) =>
      s.length > max ? '${s.substring(0, max)}…' : s;
}

// ═══════════════════════════════════════════════════════════════════════════
// GLOBAL MEMORY TOGGLE
// ═══════════════════════════════════════════════════════════════════════════

class _GlobalMemoryToggle extends StatelessWidget {
  final MemoryProvider provider;
  const _GlobalMemoryToggle({required this.provider});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;

    return Container(
      margin: const EdgeInsets.fromLTRB(
        AppSpacing.md, AppSpacing.md, AppSpacing.md, 0,
      ),
      decoration: BoxDecoration(
        color: cs.surfaceContainerHighest.withAlpha(60),
        borderRadius: BorderRadius.circular(AppRadius.card),
        border: Border.all(color: cs.outlineVariant.withAlpha(80)),
      ),
      child: SwitchListTile(
        title: const Text(
          'Memory',
          style: TextStyle(fontWeight: FontWeight.w600),
        ),
        subtitle: Text(
          provider.globalEnabled
              ? 'Memories are injected into conversations'
              : 'Memory is disabled — no memories are used',
          style: TextStyle(fontSize: 12, color: cs.outline),
        ),
        value: provider.globalEnabled,
        onChanged: provider.setGlobalEnabled,
        secondary: Icon(
          provider.globalEnabled
              ? Icons.psychology_rounded
              : Icons.psychology_alt_outlined,
          color: provider.globalEnabled ? cs.primary : cs.outline,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.card),
        ),
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// INFO BANNER
// ═══════════════════════════════════════════════════════════════════════════

class _MemoryInfoBanner extends StatelessWidget {
  final int totalCount;
  final int enabledCount;
  final bool globalEnabled;

  const _MemoryInfoBanner({
    required this.totalCount,
    required this.enabledCount,
    required this.globalEnabled,
  });

  @override
  Widget build(BuildContext context) {
    if (totalCount == 0) return const SizedBox.shrink();
    final cs = Theme.of(context).colorScheme;

    final summary = globalEnabled
        ? '$enabledCount of $totalCount active'
        : 'Memory disabled — $totalCount stored';

    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.lg, AppSpacing.sm, AppSpacing.lg, 0,
      ),
      child: Row(
        children: [
          Icon(Icons.info_outline_rounded, size: 13, color: cs.outline),
          const SizedBox(width: 4),
          Text(
            summary,
            style: TextStyle(fontSize: 12, color: cs.outline),
          ),
        ],
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// MEMORY TILE
// ═══════════════════════════════════════════════════════════════════════════

class _MemoryTile extends StatelessWidget {
  final Memory memory;
  final ValueChanged<bool> onToggle;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  const _MemoryTile({
    required this.memory,
    required this.onToggle,
    required this.onEdit,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final theme = Theme.of(context);
    final isEnabled = memory.isEnabled;

    return Card(
      margin: const EdgeInsets.only(bottom: AppSpacing.sm),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.md,
          vertical: AppSpacing.sm,
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Enable toggle — full-size switch with a semantics label tying
            // it to the memory content (screen readers hear "enable memory…").
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Semantics(
                label: 'Include this memory in chats',
                toggled: isEnabled,
                child: Switch(
                  value: isEnabled,
                  onChanged: onToggle,
                ),
              ),
            ),
            const SizedBox(width: AppSpacing.sm),

            // Content
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    memory.content,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: isEnabled ? cs.onSurface : cs.outline,
                      fontStyle: isEnabled ? FontStyle.normal : FontStyle.italic,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Row(
                    children: [
                      _SourceBadge(source: memory.source),
                      const SizedBox(width: AppSpacing.sm),
                      Flexible(
                        child: Text(
                          _formatDate(memory.updatedAt),
                          style: TextStyle(
                            fontSize: AppFontSize.micro,
                            color: cs.outline,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),

            // Actions
            PopupMenuButton<_MemoryAction>(
              icon: Icon(Icons.more_vert_rounded, size: 20, color: cs.outline),
              tooltip: 'Memory actions',
              onSelected: (action) {
                if (action == _MemoryAction.edit) onEdit();
                if (action == _MemoryAction.delete) onDelete();
              },
              itemBuilder: (_) => [
                const PopupMenuItem(
                  value: _MemoryAction.edit,
                  child: Row(children: [
                    Icon(Icons.edit_outlined, size: 16),
                    SizedBox(width: AppSpacing.sm),
                    Text('Edit'),
                  ]),
                ),
                PopupMenuItem(
                  value: _MemoryAction.delete,
                  child: Row(children: [
                    Icon(Icons.delete_outline_rounded,
                        size: 16,
                        color: Theme.of(context).colorScheme.error),
                    const SizedBox(width: AppSpacing.sm),
                    Text(
                      'Delete',
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ]),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  String _formatDate(DateTime dt) {
    final local = dt.toLocal();
    final now = DateTime.now();
    final diff = now.difference(local);
    if (diff.inMinutes < 1) return 'just now';
    if (diff.inHours < 1) return '${diff.inMinutes}m ago';
    if (diff.inDays < 1) return '${diff.inHours}h ago';
    if (diff.inDays < 7) return '${diff.inDays}d ago';
    return '${local.day}/${local.month}/${local.year}';
  }
}

class _SourceBadge extends StatelessWidget {
  final MemorySource source;
  const _SourceBadge({required this.source});

  @override
  Widget build(BuildContext context) {
    final label = switch (source) {
      MemorySource.explicit => 'Explicit',
      MemorySource.assistantSuggestion => 'Suggested',
      MemorySource.userSaved => 'Saved',
    };
    return StatusChip(label: label, kind: StatusChipKind.neutral);
  }
}

enum _MemoryAction { edit, delete }

// ═══════════════════════════════════════════════════════════════════════════
// EMPTY STATE
// ═══════════════════════════════════════════════════════════════════════════

class _EmptyMemoryState extends StatelessWidget {
  final VoidCallback onAdd;
  const _EmptyMemoryState({required this.onAdd});

  @override
  Widget build(BuildContext context) {
    return EmptyState(
      icon: Icons.psychology_outlined,
      title: 'No memories yet',
      description:
          'Add things you want the AI to remember across conversations — '
          'preferences, facts, or recurring instructions.',
      action: FilledButton.icon(
        onPressed: onAdd,
        icon: const Icon(Icons.add_rounded, size: 18),
        label: const Text('Add memory'),
      ),
    );
  }
}
