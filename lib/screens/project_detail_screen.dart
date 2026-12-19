// ignore_for_file: use_build_context_synchronously
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/artifact.dart';
import '../models/attachment.dart';
import '../models/conversation.dart';
import '../models/project.dart';
import '../providers/chat_provider.dart';
import '../providers/project_provider.dart';
import '../theme/app_theme.dart';
import 'artifact_screen.dart';

// ═══════════════════════════════════════════════════════════════════════════
// PROJECT DETAIL SCREEN
// ═══════════════════════════════════════════════════════════════════════════
//
// Tabs:
//   Conversations  — list of conversations in this project
//   Files          — linked attachments (project files)
//   Artifacts      — linked artifacts
//   Instructions   — project-level context instructions

class ProjectDetailScreen extends StatefulWidget {
  final String projectId;
  const ProjectDetailScreen({super.key, required this.projectId});

  @override
  State<ProjectDetailScreen> createState() => _ProjectDetailScreenState();
}

class _ProjectDetailScreenState extends State<ProjectDetailScreen>
    with SingleTickerProviderStateMixin {
  late TabController _tabCtrl;

  @override
  void initState() {
    super.initState();
    _tabCtrl = TabController(length: 4, vsync: this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      context.read<ProjectProvider>().openProjectById(widget.projectId);
    });
  }

  @override
  void dispose() {
    _tabCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Consumer<ProjectProvider>(
      builder: (context, provider, _) {
        final project = provider.openProject;

        return Scaffold(
          appBar: AppBar(
            title: project == null
                ? const Text('Project')
                : _EditableProjectTitle(
                    project: project,
                    provider: provider,
                  ),
            actions: [
              if (project != null)
                PopupMenuButton<_DetailAction>(
                  onSelected: (action) =>
                      _handleAction(context, provider, project, action),
                  itemBuilder: (_) => [
                    const PopupMenuItem(
                      value: _DetailAction.editInstructions,
                      child: Row(children: [
                        Icon(Icons.text_snippet_outlined, size: 16),
                        SizedBox(width: AppSpacing.sm),
                        Text('Edit instructions'),
                      ]),
                    ),
                    const PopupMenuDivider(),
                    PopupMenuItem(
                      value: _DetailAction.archive,
                      child: Row(children: [
                        const Icon(Icons.archive_outlined, size: 16),
                        const SizedBox(width: AppSpacing.sm),
                        Text(project.isArchived ? 'Restore' : 'Archive'),
                      ]),
                    ),
                    PopupMenuItem(
                      value: _DetailAction.delete,
                      child: Row(children: [
                        Icon(Icons.delete_outline_rounded,
                            size: 16,
                            color: Theme.of(context).colorScheme.error),
                        const SizedBox(width: AppSpacing.sm),
                        Text(
                          'Delete project',
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.error,
                          ),
                        ),
                      ]),
                    ),
                  ],
                ),
            ],
            bottom: TabBar(
              controller: _tabCtrl,
              tabs: const [
                Tab(text: 'Conversations'),
                Tab(text: 'Files'),
                Tab(text: 'Artifacts'),
                Tab(text: 'Instructions'),
              ],
            ),
          ),
          body: provider.isDetailLoading
              ? const Center(child: CircularProgressIndicator())
              : provider.errorMessage != null
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(AppSpacing.xl),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            InlineError(provider.errorMessage!),
                            const SizedBox(height: AppSpacing.md),
                            FilledButton.icon(
                              onPressed: () => provider
                                  .openProjectById(widget.projectId),
                              icon: const Icon(Icons.refresh_rounded, size: 16),
                              label: const Text('Retry'),
                            ),
                          ],
                        ),
                      ),
                    )
                  : TabBarView(
                      controller: _tabCtrl,
                      children: [
                        _ConversationsTab(provider: provider),
                        _FilesTab(provider: provider),
                        _ArtifactsTab(provider: provider),
                        _InstructionsTab(
                          project: project,
                          provider: provider,
                        ),
                      ],
                    ),
        );
      },
    );
  }

  Future<void> _handleAction(
    BuildContext context,
    ProjectProvider provider,
    Project project,
    _DetailAction action,
  ) async {
    switch (action) {
      case _DetailAction.editInstructions:
        _tabCtrl.animateTo(3);

      case _DetailAction.archive:
        final verb = project.isArchived ? 'Restore' : 'Archive';
        final confirmed = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: Text('$verb project?'),
            content: Text(
              project.isArchived
                  ? '"${project.name}" will be moved back to your active '
                      'projects.'
                  : '"${project.name}" will be moved to Archived. Nothing '
                      'inside it is deleted.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: Text(verb),
              ),
            ],
          ),
        );
        if (confirmed == true && context.mounted) {
          if (project.isArchived) {
            await provider.unarchiveProject(project.id);
          } else {
            await provider.archiveProject(project.id);
          }
        }

      case _DetailAction.delete:
        final confirmed = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('Delete project?'),
            content: Text(
              '"${project.name}" will be deleted. Everything inside stays '
              'safe — conversations, files, and artifacts are kept and simply '
              'unlinked.',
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
          await provider.deleteProject(project.id);
          if (context.mounted) Navigator.of(context).pop();
        }
    }
  }
}

enum _DetailAction { editInstructions, archive, delete }

// ── Editable project title in AppBar ─────────────────────────────────────

class _EditableProjectTitle extends StatefulWidget {
  final Project project;
  final ProjectProvider provider;

  const _EditableProjectTitle({
    required this.project,
    required this.provider,
  });

  @override
  State<_EditableProjectTitle> createState() => _EditableProjectTitleState();
}

class _EditableProjectTitleState extends State<_EditableProjectTitle> {
  bool _editing = false;
  late final TextEditingController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = TextEditingController(text: widget.project.name);
  }

  @override
  void didUpdateWidget(_EditableProjectTitle old) {
    super.didUpdateWidget(old);
    if (old.project.name != widget.project.name && !_editing) {
      _ctrl.text = widget.project.name;
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_editing) {
      return TextField(
        controller: _ctrl,
        autofocus: true,
        style: Theme.of(context).textTheme.titleMedium,
        decoration: const InputDecoration(
          border: InputBorder.none,
          contentPadding: EdgeInsets.zero,
          isDense: true,
        ),
        onSubmitted: _save,
        onTapOutside: (_) => _save(_ctrl.text),
      );
    }
    return Tooltip(
      message: 'Rename project',
      child: GestureDetector(
        onTap: () => setState(() => _editing = true),
        child: Semantics(
          label: 'Rename project',
          button: true,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: Text(
                  widget.project.name,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: 4),
              Icon(
                Icons.edit_outlined,
                size: 14,
                color: Theme.of(context).colorScheme.outline,
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _save(String value) {
    setState(() => _editing = false);
    if (value.trim().isNotEmpty && value.trim() != widget.project.name) {
      widget.provider.updateProject(widget.project.id, name: value.trim());
    }
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// CONVERSATIONS TAB
// ═══════════════════════════════════════════════════════════════════════════

class _ConversationsTab extends StatelessWidget {
  final ProjectProvider provider;
  const _ConversationsTab({required this.provider});

  @override
  Widget build(BuildContext context) {
    final convs = provider.projectConversations;

    if (convs.isEmpty) {
      return const EmptyState(
        icon: Icons.chat_bubble_outline_rounded,
        title: 'No conversations',
        description:
            'Start a new conversation and assign it to this project '
            'from the chat screen.',
      );
    }

    return ListView.separated(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
      itemCount: convs.length,
      separatorBuilder: (context, index) => const Divider(height: 1),
      itemBuilder: (context, i) => _ConversationTile(
        conversation: convs[i],
        onOpen: () => _openConversation(context, convs[i].id),
        onRemove: () =>
            _confirmRemove(context, 'conversation', convs[i].title, () {
          provider.unassignConversation(convs[i].id);
        }),
      ),
    );
  }

  void _openConversation(BuildContext context, String conversationId) async {
    final chat = context.read<ChatProvider>();
    await chat.loadConversation(conversationId);
    if (context.mounted) {
      // Chat is the home route — pop until we reach it.
      Navigator.of(context).popUntil((route) => route.isFirst);
    }
  }

  void _confirmRemove(
    BuildContext context,
    String kind,
    String? name,
    VoidCallback onConfirm,
  ) async {
    final label = (name != null && name.isNotEmpty) ? '"$name"' : 'this $kind';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Remove $kind?'),
        content: Text(
          '$label will be removed from this project. The $kind itself is '
          'kept and can be re-linked later.',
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
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (confirmed == true) onConfirm();
  }
}

class _ConversationTile extends StatelessWidget {
  final Conversation conversation;
  final VoidCallback onOpen;
  final VoidCallback onRemove;
  const _ConversationTile({
    required this.conversation,
    required this.onOpen,
    required this.onRemove,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    final title = (conversation.title != null && conversation.title!.isNotEmpty)
        ? conversation.title!
        : 'Untitled conversation';

    return ListTile(
      onTap: onOpen,
      leading: Container(
        width: 36,
        height: 36,
        decoration: BoxDecoration(
          color: cs.secondaryContainer,
          borderRadius: BorderRadius.circular(AppRadius.sm),
        ),
        alignment: Alignment.center,
        child: Icon(
          Icons.chat_bubble_outline_rounded,
          size: 18,
          color: cs.onSecondaryContainer,
        ),
      ),
      title: Text(
        title,
        style: theme.textTheme.bodyMedium?.copyWith(
          fontWeight: FontWeight.w500,
        ),
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: Text(
        _formatDate(conversation.updatedAt),
        style: theme.textTheme.bodySmall?.copyWith(color: cs.outline),
      ),
      trailing: IconButton(
        icon: Icon(Icons.remove_circle_outline_rounded,
            size: 18, color: cs.outline),
        tooltip: 'Remove from project',
        onPressed: onRemove,
      ),
    );
  }

  String _formatDate(DateTime dt) {
    final local = dt.toLocal();
    final now = DateTime.now();
    final diff = now.difference(local);
    if (diff.inDays == 0) return 'Today';
    if (diff.inDays == 1) return 'Yesterday';
    return '${local.day}/${local.month}/${local.year}';
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// FILES TAB
// ═══════════════════════════════════════════════════════════════════════════

class _FilesTab extends StatelessWidget {
  final ProjectProvider provider;
  const _FilesTab({required this.provider});

  @override
  Widget build(BuildContext context) {
    final files = provider.projectFiles;

    if (files.isEmpty) {
      return const EmptyState(
        icon: Icons.attach_file_rounded,
        title: 'No files',
        description:
            'Attach files in a chat that belongs to this project, and they '
            'will appear here as persistent reference files.',
      );
    }

    return ListView.separated(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
      itemCount: files.length,
      separatorBuilder: (context, index) => const Divider(height: 1),
      itemBuilder: (context, i) => _FileTile(
        attachment: files[i],
        onRemove: () => _confirmRemove(context, 'file', files[i].fileName, () {
          provider.removeFile(files[i].id);
        }),
      ),
    );
  }

  void _confirmRemove(
    BuildContext context,
    String kind,
    String name,
    VoidCallback onConfirm,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Remove $kind?'),
        content: Text(
          '"$name" will be removed from this project. The file itself is '
          'kept in your attachments.',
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
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (confirmed == true) onConfirm();
  }
}

class _FileTile extends StatelessWidget {
  final Attachment attachment;
  final VoidCallback onRemove;
  const _FileTile({required this.attachment, required this.onRemove});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final theme = Theme.of(context);

    IconData icon = Icons.insert_drive_file_outlined;
    if (attachment.isImage) icon = Icons.image_outlined;
    if (attachment.isPdf) icon = Icons.picture_as_pdf_outlined;

    return ListTile(
      leading: Container(
        width: 36,
        height: 36,
        decoration: BoxDecoration(
          color: cs.tertiaryContainer.withAlpha(80),
          borderRadius: BorderRadius.circular(AppRadius.sm),
        ),
        alignment: Alignment.center,
        child: Icon(icon, size: 18, color: cs.tertiary),
      ),
      title: Text(
        attachment.fileName,
        style: theme.textTheme.bodyMedium?.copyWith(
          fontWeight: FontWeight.w500,
        ),
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: Text(
        _formatSize(attachment.fileSizeBytes),
        style: theme.textTheme.bodySmall?.copyWith(color: cs.outline),
      ),
      trailing: IconButton(
        icon: Icon(Icons.remove_circle_outline_rounded,
            size: 18, color: cs.outline),
        tooltip: 'Remove from project',
        onPressed: onRemove,
      ),
    );
  }

  String _formatSize(int? bytes) {
    if (bytes == null) return '';
    if (bytes < 1024) return '${bytes}B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)}KB';
    if (bytes < 1024 * 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(1)}MB';
    }
    return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(1)}GB';
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// ARTIFACTS TAB
// ═══════════════════════════════════════════════════════════════════════════

class _ArtifactsTab extends StatelessWidget {
  final ProjectProvider provider;
  const _ArtifactsTab({required this.provider});

  @override
  Widget build(BuildContext context) {
    final artifacts = provider.projectArtifacts;

    if (artifacts.isEmpty) {
      return const EmptyState(
        icon: Icons.description_outlined,
        title: 'No artifacts',
        description: 'Link AI-generated documents and code to this project.',
      );
    }

    return ListView.separated(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
      itemCount: artifacts.length,
      separatorBuilder: (context, index) => const Divider(height: 1),
      itemBuilder: (context, i) => _ArtifactTile(
        artifact: artifacts[i],
        onOpen: () => _openArtifact(context, artifacts[i]),
        onRemove: () => _confirmRemove(context, 'artifact',
            artifacts[i].title, () {
          provider.removeArtifact(artifacts[i].id);
        }),
      ),
    );
  }

  void _openArtifact(BuildContext context, Artifact artifact) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ArtifactScreen(artifactId: artifact.id),
      ),
    );
  }

  void _confirmRemove(
    BuildContext context,
    String kind,
    String name,
    VoidCallback onConfirm,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Remove $kind?'),
        content: Text(
          '"$name" will be removed from this project. The artifact itself is '
          'kept and can be re-linked later.',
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
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (confirmed == true) onConfirm();
  }
}

class _ArtifactTile extends StatelessWidget {
  final Artifact artifact;
  final VoidCallback onOpen;
  final VoidCallback onRemove;
  const _ArtifactTile({
    required this.artifact,
    required this.onOpen,
    required this.onRemove,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final theme = Theme.of(context);

    return ListTile(
      onTap: onOpen,
      leading: Container(
        width: 36,
        height: 36,
        decoration: BoxDecoration(
          color: cs.primaryContainer,
          borderRadius: BorderRadius.circular(AppRadius.sm),
        ),
        alignment: Alignment.center,
        child: Icon(
          Icons.article_outlined,
          size: 18,
          color: cs.primary,
        ),
      ),
      title: Text(
        artifact.title,
        style: theme.textTheme.bodyMedium?.copyWith(
          fontWeight: FontWeight.w500,
        ),
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: Text(
        '${artifact.type.name.toUpperCase()} · v${artifact.currentVersion}',
        style: theme.textTheme.bodySmall?.copyWith(color: cs.outline),
      ),
      trailing: IconButton(
        icon: Icon(Icons.remove_circle_outline_rounded,
            size: 18, color: cs.outline),
        tooltip: 'Remove from project',
        onPressed: onRemove,
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// INSTRUCTIONS TAB
// ═══════════════════════════════════════════════════════════════════════════

class _InstructionsTab extends StatefulWidget {
  final Project? project;
  final ProjectProvider provider;

  const _InstructionsTab({
    required this.project,
    required this.provider,
  });

  @override
  State<_InstructionsTab> createState() => _InstructionsTabState();
}

class _InstructionsTabState extends State<_InstructionsTab> {
  late final TextEditingController _ctrl;
  bool _isDirty = false;
  bool _isSaving = false;

  @override
  void initState() {
    super.initState();
    _ctrl = TextEditingController(
      text: widget.project?.instructions ?? '',
    );
    _ctrl.addListener(_onChanged);
  }

  @override
  void didUpdateWidget(_InstructionsTab old) {
    super.didUpdateWidget(old);
    if (old.project?.instructions != widget.project?.instructions && !_isDirty) {
      _ctrl.text = widget.project?.instructions ?? '';
    }
  }

  @override
  void dispose() {
    _ctrl.removeListener(_onChanged);
    _ctrl.dispose();
    super.dispose();
  }

  void _onChanged() {
    final current = widget.project?.instructions ?? '';
    setState(() => _isDirty = _ctrl.text != current);
  }

  bool get _isOverLimit => _ctrl.text.length > 4000;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final theme = Theme.of(context);

    return Column(
      children: [
        // Info banner
        Container(
          margin: const EdgeInsets.all(AppSpacing.md),
          padding: const EdgeInsets.all(AppSpacing.md),
          decoration: BoxDecoration(
            color: cs.primaryContainer.withAlpha(40),
            borderRadius: BorderRadius.circular(AppRadius.sm),
            border: Border.all(color: cs.primary.withAlpha(40)),
          ),
          child: Row(
            children: [
              Icon(Icons.info_outline_rounded, size: 16, color: cs.primary),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Text(
                  'Instructions are injected into every conversation in this '
                  'project. Keep them concise and relevant.',
                  style: TextStyle(fontSize: 12, color: cs.onSurface),
                ),
              ),
            ],
          ),
        ),

        // Character counter + save toolbar
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
          child: Row(
            children: [
              Text(
                '${_ctrl.text.length} / 4000',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: _isOverLimit ? cs.error : cs.outline,
                ),
              ),
              const Spacer(),
              if (_isDirty) ...[
                OutlinedButton(
                  onPressed: _cancel,
                  child: const Text('Cancel'),
                ),
                const SizedBox(width: AppSpacing.sm),
                FilledButton(
                  onPressed: _isSaving || _isOverLimit ? null : _save,
                  child: _isSaving
                      ? const SizedBox(
                          height: 14,
                          width: 14,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Text('Save'),
                ),
              ],
            ],
          ),
        ),
        if (_isOverLimit)
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.md, AppSpacing.xs, AppSpacing.md, 0,
            ),
            child: Row(
              children: [
                Icon(Icons.error_outline_rounded, size: 13, color: cs.error),
                const SizedBox(width: AppSpacing.xs),
                Expanded(
                  child: Text(
                    'Instructions are limited to 4000 characters — shorten '
                    'the text to save.',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: cs.error,
                    ),
                  ),
                ),
              ],
            ),
          ),
        const SizedBox(height: AppSpacing.sm),

        // Editor
        Expanded(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.md, 0, AppSpacing.md, AppSpacing.md,
            ),
            child: TextField(
              controller: _ctrl,
              expands: true,
              maxLines: null,
              minLines: null,
              maxLength: 4000,
              keyboardType: TextInputType.multiline,
              textAlignVertical: TextAlignVertical.top,
              style: const TextStyle(fontSize: 14, height: 1.5),
              decoration: InputDecoration(
                counterText: '',
                hintText: 'e.g. Always respond in British English.\n'
                    'Focus on technical accuracy.\n'
                    'Use the project codebase conventions.',
                hintStyle: TextStyle(color: cs.outline),
                filled: true,
                fillColor: cs.surfaceContainerLowest,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(AppRadius.sm),
                  borderSide: BorderSide(color: cs.outlineVariant),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Future<void> _save() async {
    if (widget.project == null) return;
    setState(() => _isSaving = true);
    await widget.provider.updateProject(
      widget.project!.id,
      instructions: _ctrl.text.trim().isEmpty ? null : _ctrl.text.trim(),
    );
    if (mounted) setState(() {_isSaving = false; _isDirty = false;});
  }

  void _cancel() {
    _ctrl.text = widget.project?.instructions ?? '';
    setState(() => _isDirty = false);
  }
}
