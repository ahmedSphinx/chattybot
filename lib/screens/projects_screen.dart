// ignore_for_file: use_build_context_synchronously
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/project.dart';
import '../providers/project_provider.dart';
import '../theme/app_theme.dart';
import 'project_detail_screen.dart';

// ═══════════════════════════════════════════════════════════════════════════
// PROJECTS SCREEN — list of all active + archived projects
// ═══════════════════════════════════════════════════════════════════════════

class ProjectsScreen extends StatefulWidget {
  const ProjectsScreen({super.key});

  @override
  State<ProjectsScreen> createState() => _ProjectsScreenState();
}

class _ProjectsScreenState extends State<ProjectsScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      context.read<ProjectProvider>().loadProjects();
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Projects'),
        actions: [
          IconButton(
            icon: const Icon(Icons.add_rounded),
            tooltip: 'New project',
            onPressed: () => _showCreateDialog(context),
          ),
        ],
      ),
      body: Consumer<ProjectProvider>(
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
                      onPressed: () => provider.loadProjects(),
                      icon: const Icon(Icons.refresh_rounded, size: 16),
                      label: const Text('Retry'),
                    ),
                  ],
                ),
              ),
            );
          }

          final active = provider.activeProjects;
          final archived = provider.archivedProjects;

          if (active.isEmpty && archived.isEmpty) {
            return _EmptyProjectsState(
              onCreate: () => _showCreateDialog(context),
            );
          }

          return RefreshIndicator(
            onRefresh: provider.loadProjects,
            child: CustomScrollView(
              slivers: [
                // ── Active projects ──────────────────────────────────────
                if (active.isNotEmpty) ...[
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(
                      AppSpacing.lg,
                      AppSpacing.md,
                      AppSpacing.lg,
                      AppSpacing.xs,
                    ),
                    sliver: SliverToBoxAdapter(child: SectionLabel('Active')),
                  ),
                  SliverPadding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.md,
                    ),
                    sliver: SliverList(
                      delegate: SliverChildBuilderDelegate(
                        (ctx, i) => _ProjectCard(
                          project: active[i],
                          onTap: () => _openProject(ctx, active[i]),
                          onRename: () => _showRenameDialog(ctx, active[i]),
                          onArchive: () => _confirmArchive(ctx, active[i]),
                          onDelete: () => _confirmDelete(ctx, active[i]),
                        ),
                        childCount: active.length,
                      ),
                    ),
                  ),
                ],

                // ── Archived projects ────────────────────────────────────
                if (archived.isNotEmpty) ...[
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(
                      AppSpacing.lg,
                      AppSpacing.lg,
                      AppSpacing.lg,
                      AppSpacing.xs,
                    ),
                    sliver: SliverToBoxAdapter(child: SectionLabel('Archived')),
                  ),
                  SliverPadding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.md,
                    ),
                    sliver: SliverList(
                      delegate: SliverChildBuilderDelegate(
                        (ctx, i) => _ProjectCard(
                          project: archived[i],
                          onTap: () => _openProject(ctx, archived[i]),
                          onUnarchive: () => context
                              .read<ProjectProvider>()
                              .unarchiveProject(archived[i].id),
                          onDelete: () => _confirmDelete(ctx, archived[i]),
                        ),
                        childCount: archived.length,
                      ),
                    ),
                  ),
                ],

                const SliverPadding(
                  padding: EdgeInsets.only(bottom: AppSpacing.xxxl),
                ),
              ],
            ),
          );
        },
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _showCreateDialog(context),
        icon: const Icon(Icons.add_rounded),
        label: const Text('New project'),
      ),
    );
  }

  void _openProject(BuildContext context, Project project) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ProjectDetailScreen(projectId: project.id),
      ),
    );
  }

  Future<void> _showCreateDialog(BuildContext context) async {
    final nameCtrl = TextEditingController();
    final descCtrl = TextEditingController();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('New project'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              AppTextField(
                controller: nameCtrl,
                label: 'Name',
                hint: 'e.g. Marketing Campaign',
                textInputAction: TextInputAction.next,
              ),
              const SizedBox(height: AppSpacing.md),
              AppTextField(
                controller: descCtrl,
                label: 'Description (optional)',
                maxLines: 2,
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
              if (nameCtrl.text.trim().isEmpty) {
                ScaffoldMessenger.of(ctx).showSnackBar(
                  const SnackBar(content: Text('Give the project a name.')),
                );
                return;
              }
              Navigator.pop(ctx, true);
            },
            child: const Text('Create'),
          ),
        ],
      ),
    );
    final name = nameCtrl.text;
    final desc = descCtrl.text.trim();
    nameCtrl.dispose();
    descCtrl.dispose();
    if (confirmed == true && context.mounted) {
      final project = await context.read<ProjectProvider>().createProject(
        name: name,
        description: desc.isEmpty ? null : desc,
      );
      if (project != null && context.mounted) {
        _openProject(context, project);
      }
    }
  }

  Future<void> _showRenameDialog(BuildContext context, Project project) async {
    final ctrl = TextEditingController(text: project.name);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Rename project'),
        content: AppTextField(
          controller: ctrl,
          label: 'Name',
          textInputAction: TextInputAction.done,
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
                  const SnackBar(content: Text('Name cannot be empty.')),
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
    final name = ctrl.text;
    ctrl.dispose();
    if (confirmed == true && context.mounted) {
      await context.read<ProjectProvider>().updateProject(
        project.id,
        name: name,
      );
    }
  }

  Future<void> _confirmArchive(BuildContext context, Project project) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Archive project?'),
        content: Text(
          '"${project.name}" will be hidden from the active list. '
          'Conversations and data are preserved.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Archive'),
          ),
        ],
      ),
    );
    if (confirmed == true && context.mounted) {
      await context.read<ProjectProvider>().archiveProject(project.id);
    }
  }

  Future<void> _confirmDelete(BuildContext context, Project project) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete project?'),
        content: Text(
          '"${project.name}" will be deleted. Everything inside stays safe — '
          'conversations, files, and artifacts are kept and simply unlinked.',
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
      await context.read<ProjectProvider>().deleteProject(project.id);
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('"${project.name}" deleted.')),
        );
      }
    }
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// PROJECT CARD
// ═══════════════════════════════════════════════════════════════════════════

class _ProjectCard extends StatelessWidget {
  final Project project;
  final VoidCallback onTap;
  final VoidCallback? onRename;
  final VoidCallback? onArchive;
  final VoidCallback? onUnarchive;
  final VoidCallback? onDelete;

  const _ProjectCard({
    required this.project,
    required this.onTap,
    this.onRename,
    this.onArchive,
    this.onUnarchive,
    this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final theme = Theme.of(context);
    final color = _projectColor(project.id, cs);

    return Card(
      margin: const EdgeInsets.only(bottom: AppSpacing.sm),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppRadius.card),
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.md),
          child: Row(
            children: [
              // Icon
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: color.withAlpha(28),
                  borderRadius: BorderRadius.circular(AppRadius.sm),
                ),
                child: Icon(Icons.folder_rounded, color: color, size: 22),
              ),
              const SizedBox(width: AppSpacing.md),
              // Text
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            project.name,
                            style: theme.textTheme.bodyLarge?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        if (project.isArchived)
                          StatusChip(
                            label: 'Archived',
                            kind: StatusChipKind.neutral,
                          ),
                      ],
                    ),
                    if (project.description != null &&
                        project.description!.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        project.description!,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: cs.outline,
                        ),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ],
                ),
              ),
              // Menu
              PopupMenuButton<_ProjectAction>(
                icon: Icon(
                  Icons.more_vert_rounded,
                  size: 18,
                  color: cs.outline,
                ),
                onSelected: (action) {
                  switch (action) {
                    case _ProjectAction.rename:
                      onRename?.call();
                    case _ProjectAction.archive:
                      onArchive?.call();
                    case _ProjectAction.unarchive:
                      onUnarchive?.call();
                    case _ProjectAction.delete:
                      onDelete?.call();
                  }
                },
                itemBuilder: (_) => [
                  if (onRename != null)
                    const PopupMenuItem(
                      value: _ProjectAction.rename,
                      child: Row(
                        children: [
                          Icon(Icons.edit_outlined, size: 16),
                          SizedBox(width: AppSpacing.sm),
                          Text('Rename'),
                        ],
                      ),
                    ),
                  if (onArchive != null)
                    const PopupMenuItem(
                      value: _ProjectAction.archive,
                      child: Row(
                        children: [
                          Icon(Icons.archive_outlined, size: 16),
                          SizedBox(width: AppSpacing.sm),
                          Text('Archive'),
                        ],
                      ),
                    ),
                  if (onUnarchive != null)
                    const PopupMenuItem(
                      value: _ProjectAction.unarchive,
                      child: Row(
                        children: [
                          Icon(Icons.unarchive_outlined, size: 16),
                          SizedBox(width: AppSpacing.sm),
                          Text('Restore'),
                        ],
                      ),
                    ),
                  const PopupMenuDivider(),
                  if (onDelete != null)
                    PopupMenuItem(
                      value: _ProjectAction.delete,
                      child: Row(
                        children: [
                          Icon(
                            Icons.delete_outline_rounded,
                            size: 16,
                            color: Theme.of(context).colorScheme.error,
                          ),
                          const SizedBox(width: AppSpacing.sm),
                          Text(
                            'Delete',
                            style: TextStyle(
                              color: Theme.of(context).colorScheme.error,
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  static Color _projectColor(String id, ColorScheme cs) =>
      ArtifactTypeColors.forType(_typeKeyFor(id), cs);

  /// Maps a project id to one of the shared accent palette keys so project
  /// colors and artifact colors come from one central palette definition.
  static String _typeKeyFor(String id) {
    const keys = [
      'markdown', // indigo
      'code', // green
      'json', // amber
      'csv', // blue
      'html', // red
      'svg', // violet
    ];
    final idx = id.codeUnits.fold(0, (s, c) => s + c) % keys.length;
    return keys[idx];
  }
}

enum _ProjectAction { rename, archive, unarchive, delete }

// ═══════════════════════════════════════════════════════════════════════════
// EMPTY STATE
// ═══════════════════════════════════════════════════════════════════════════

class _EmptyProjectsState extends StatelessWidget {
  final VoidCallback onCreate;
  const _EmptyProjectsState({required this.onCreate});

  @override
  Widget build(BuildContext context) {
    return EmptyState(
      icon: Icons.folder_open_rounded,
      title: 'No projects yet',
      description:
          'Projects keep conversations, files, and artifacts together '
          'in one workspace.',
      action: FilledButton.icon(
        onPressed: onCreate,
        icon: const Icon(Icons.add_rounded, size: 18),
        label: const Text('New project'),
      ),
    );
  }
}
