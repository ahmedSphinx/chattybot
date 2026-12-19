import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';

import '../models/artifact.dart';
import '../providers/artifact_provider.dart';
import '../theme/app_theme.dart';

// ═══════════════════════════════════════════════════════════════════════════
// ARTIFACT SCREEN — Viewer + Editor + Version History
// ═══════════════════════════════════════════════════════════════════════════
//
// Presents a dedicated full-screen view for one artifact.
//
// Tabs:
//   View       — rendered content (type-specific rendering)
//   Edit       — plain-text editor (creates new version on save)
//   History    — version list with restore capability
//
// Adaptive layout:
//   Narrow (< 700px) — full-screen page with bottom action bar
//   Wide (>= 700px)  — same layout but content area widens

class ArtifactScreen extends StatefulWidget {
  final String artifactId;
  final bool startEditing;

  const ArtifactScreen({
    super.key,
    required this.artifactId,
    this.startEditing = false,
  });

  @override
  State<ArtifactScreen> createState() => _ArtifactScreenState();
}

class _ArtifactScreenState extends State<ArtifactScreen>
    with SingleTickerProviderStateMixin {
  late TabController _tabCtrl;

  static const _tabView = 0;
  static const _tabEdit = 1;

  @override
  void initState() {
    super.initState();
    _tabCtrl = TabController(
      length: 3,
      vsync: this,
      initialIndex: widget.startEditing ? _tabEdit : _tabView,
    );

    WidgetsBinding.instance.addPostFrameCallback((_) {
      final provider = context.read<ArtifactProvider>();
      provider.openArtifact(widget.artifactId).then((_) {
        if (widget.startEditing && mounted) {
          provider.startEditing();
        }
      });
    });
  }

  @override
  void dispose() {
    _tabCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Consumer<ArtifactProvider>(
      builder: (context, provider, _) {
        final artifact = provider.currentArtifact;
        final viewState = provider.viewState;

        // ── Not-found / failed-to-open state ─────────────────────────────
        // viewState stays null when openArtifact() fails; without this
        // branch the screen would spin forever.
        if (viewState == null) {
          return Scaffold(
            appBar: AppBar(title: const Text('Artifact')),
            body: provider.operationError != null
                ? EmptyState(
                    icon: Icons.search_off_rounded,
                    title: 'Could not open artifact',
                    description: provider.operationError!,
                    action: FilledButton(
                      onPressed: () => Navigator.of(context).pop(),
                      child: const Text('Go back'),
                    ),
                  )
                : const _LoadingBody(),
          );
        }

        return PopScope(
          // System/predictive back must respect the dirty-check too —
          // otherwise unsaved edits are silently lost.
          canPop: !provider.isDirty,
          onPopInvokedWithResult: (didPop, _) {
            if (didPop) return;
            _showDiscardDialog(context, provider);
          },
          child: Scaffold(
            appBar: _buildAppBar(context, provider, artifact),
            body: Column(
              children: [
                // Error banner
                if (provider.operationError != null)
                  _ErrorBanner(
                    message: provider.operationError!,
                    onDismiss: provider.clearOperationError,
                  ),

                // Tab bar
                _ArtifactTabBar(controller: _tabCtrl),

                // Tab content
                Expanded(
                  child: TabBarView(
                    controller: _tabCtrl,
                    physics: const NeverScrollableScrollPhysics(),
                    children: [
                      // ── View tab ──────────────────────────────────
                      _ViewTab(viewState: viewState),

                      // ── Edit tab ──────────────────────────────────
                      _EditTab(provider: provider, viewState: viewState),

                      // ── History tab ───────────────────────────────
                      _HistoryTab(
                        provider: provider,
                        viewState: viewState,
                        onTabSwitch: (idx) => _tabCtrl.animateTo(idx),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  PreferredSizeWidget _buildAppBar(
    BuildContext context,
    ArtifactProvider provider,
    Artifact? artifact,
  ) {
    final cs = Theme.of(context).colorScheme;

    return AppBar(
      leading: BackButton(
        onPressed: () {
          if (provider.isDirty) {
            _showDiscardDialog(context, provider);
          } else {
            provider.closeArtifact();
            Navigator.of(context).pop();
          }
        },
      ),
      title: artifact == null
          ? const Text('Artifact')
          : _EditableTitle(artifact: artifact, provider: provider),
      actions: [
        if (artifact != null && !artifact.isDeleted) ...[
          // Export button
          if (provider.isExporting)
            const Padding(
              padding: EdgeInsets.all(12),
              child: SizedBox(
                height: 20,
                width: 20,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            )
          else
            IconButton(
              icon: const Icon(Icons.share_rounded),
              tooltip: 'Export / Share',
              onPressed: () => _export(context, provider),
            ),

          // Copy content
          IconButton(
            icon: const Icon(Icons.copy_rounded),
            tooltip: 'Copy content',
            onPressed: () => _copyContent(context, provider),
          ),

          // Overflow menu
          PopupMenuButton<_ArtifactAction>(
            onSelected: (action) => _handleAction(context, provider, action),
            itemBuilder: (_) => [
              const PopupMenuItem(
                value: _ArtifactAction.delete,
                child: Row(
                  children: [
                    Icon(Icons.delete_outline_rounded, size: 18),
                    SizedBox(width: AppSpacing.sm),
                    Text('Delete artifact'),
                  ],
                ),
              ),
            ],
          ),
        ],
      ],
      bottom: PreferredSize(
        preferredSize: const Size.fromHeight(1),
        child: Divider(
          height: 1,
          thickness: 1,
          color: cs.outlineVariant.withAlpha(60),
        ),
      ),
    );
  }

  Future<void> _export(BuildContext context, ArtifactProvider provider) async {
    final path = await provider.exportArtifact();
    if (path == null) return;
    if (!context.mounted) return;

    try {
      final result = await Share.shareXFiles([
        XFile(path),
      ], subject: provider.currentArtifact?.title ?? 'Artifact');
      if (result.status == ShareResultStatus.dismissed) {
        // User dismissed — nothing to do
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Export failed: $e')));
      }
    }
  }

  Future<void> _copyContent(
    BuildContext context,
    ArtifactProvider provider,
  ) async {
    final content = provider.viewState?.content ?? '';
    if (content.isEmpty) return;
    await Clipboard.setData(ClipboardData(text: content));
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Content copied'),
          duration: Duration(seconds: 1),
        ),
      );
    }
  }

  Future<void> _handleAction(
    BuildContext context,
    ArtifactProvider provider,
    _ArtifactAction action,
  ) async {
    if (action == _ArtifactAction.delete) {
      final confirmed = await _showDeleteDialog(context);
      if (confirmed == true && context.mounted) {
        await provider.deleteCurrentArtifact();
        if (context.mounted) Navigator.of(context).pop();
      }
    }
  }

  Future<bool?> _showDeleteDialog(BuildContext context) {
    return showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete artifact?'),
        content: const Text(
          'This artifact will be removed. '
          'All version history will be lost.',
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
  }

  Future<void> _showDiscardDialog(
    BuildContext context,
    ArtifactProvider provider,
  ) async {
    final discard = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Discard changes?'),
        content: const Text('You have unsaved edits. Discard them?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Keep editing'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Discard'),
          ),
        ],
      ),
    );
    if (discard == true && context.mounted) {
      provider.cancelEdit();
      provider.closeArtifact();
      Navigator.of(context).pop();
    }
  }
}

enum _ArtifactAction { delete }

// ═══════════════════════════════════════════════════════════════════════════
// EDITABLE TITLE
// ═══════════════════════════════════════════════════════════════════════════

class _EditableTitle extends StatefulWidget {
  final Artifact artifact;
  final ArtifactProvider provider;

  const _EditableTitle({required this.artifact, required this.provider});

  @override
  State<_EditableTitle> createState() => _EditableTitleState();
}

class _EditableTitleState extends State<_EditableTitle> {
  bool _editing = false;
  late final TextEditingController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = TextEditingController(text: widget.artifact.title);
  }

  @override
  void didUpdateWidget(_EditableTitle old) {
    super.didUpdateWidget(old);
    if (old.artifact.title != widget.artifact.title && !_editing) {
      _ctrl.text = widget.artifact.title;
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

    return GestureDetector(
      onTap: () => setState(() => _editing = true),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: Text(widget.artifact.title, overflow: TextOverflow.ellipsis),
          ),
          const SizedBox(width: 4),
          Icon(
            Icons.edit_outlined,
            size: 14,
            color: Theme.of(context).colorScheme.outline,
          ),
        ],
      ),
    );
  }

  void _save(String value) {
    setState(() => _editing = false);
    widget.provider.updateTitle(value);
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// TAB BAR
// ═══════════════════════════════════════════════════════════════════════════

class _ArtifactTabBar extends StatelessWidget {
  final TabController controller;
  const _ArtifactTabBar({required this.controller});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      color: cs.surface,
      child: TabBar(
        controller: controller,
        tabs: const [
          Tab(text: 'View'),
          Tab(text: 'Edit'),
          Tab(text: 'History'),
        ],
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// VIEW TAB
// ═══════════════════════════════════════════════════════════════════════════

class _ViewTab extends StatelessWidget {
  final ArtifactViewState viewState;
  const _ViewTab({required this.viewState});

  @override
  Widget build(BuildContext context) {
    final artifact = viewState.artifact;

    if (viewState.contentState == ArtifactLoadState.loading) {
      return const Center(child: CircularProgressIndicator());
    }

    if (viewState.contentState == ArtifactLoadState.error) {
      return Center(
        child: InlineError(viewState.errorMessage ?? 'Failed to load content'),
      );
    }

    if (artifact.isDeleted) {
      return const EmptyState(
        icon: Icons.delete_outline_rounded,
        title: 'Artifact deleted',
        description: 'This artifact has been removed.',
      );
    }

    if (artifact.isGenerating) {
      return const _LoadingBody(message: 'Generating…');
    }

    final content = viewState.content ?? '';

    return _ArtifactViewer(artifact: artifact, content: content);
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// ARTIFACT VIEWER — type-specific rendering
// ═══════════════════════════════════════════════════════════════════════════

class _ArtifactViewer extends StatelessWidget {
  final Artifact artifact;
  final String content;

  const _ArtifactViewer({required this.artifact, required this.content});

  @override
  Widget build(BuildContext context) {
    if (content.isEmpty) {
      return const EmptyState(
        icon: Icons.notes_rounded,
        title: 'No content',
        description: 'This artifact has no content yet.',
      );
    }

    return switch (artifact.type) {
      ArtifactType.markdown => _MarkdownViewer(content: content),
      ArtifactType.json => _JsonViewer(content: content),
      ArtifactType.html => _HtmlViewer(content: content),
      ArtifactType.svg => _SvgViewer(content: content),
      ArtifactType.csv => _CsvViewer(content: content),
      ArtifactType.code => _CodeViewer(
        content: content,
        language: artifact.language,
      ),
      ArtifactType.text => _PlainTextViewer(content: content),
    };
  }
}

// ── Markdown ──────────────────────────────────────────────────────────────

class _MarkdownViewer extends StatelessWidget {
  final String content;
  const _MarkdownViewer({required this.content});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    return Scrollbar(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: MarkdownBody(
          data: content,
          selectable: true,
          styleSheet: MarkdownStyleSheet.fromTheme(theme).copyWith(
            p: theme.textTheme.bodyMedium?.copyWith(
              color: cs.onSurface,
              height: 1.6,
            ),
            h1: theme.textTheme.headlineSmall?.copyWith(
              fontWeight: FontWeight.w700,
              color: cs.onSurface,
            ),
            h2: theme.textTheme.titleLarge?.copyWith(
              fontWeight: FontWeight.w700,
              color: cs.onSurface,
            ),
            h3: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w700,
              color: cs.onSurface,
            ),
            code: theme.textTheme.bodySmall?.copyWith(
              fontFamily: 'monospace',
              backgroundColor: cs.surfaceContainerHighest,
              color: cs.onSurface,
              fontSize: 12.5,
            ),
            codeblockDecoration: BoxDecoration(
              color: cs.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(AppRadius.sm),
              border: Border.all(color: cs.outlineVariant.withAlpha(80)),
            ),
            codeblockPadding: const EdgeInsets.all(AppSpacing.md),
          ),
        ),
      ),
    );
  }
}

// ── Plain text ────────────────────────────────────────────────────────────

class _PlainTextViewer extends StatelessWidget {
  final String content;
  const _PlainTextViewer({required this.content});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scrollbar(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: SelectableText(
          content,
          style: TextStyle(fontSize: 14, color: cs.onSurface, height: 1.55),
        ),
      ),
    );
  }
}

// ── Code ──────────────────────────────────────────────────────────────────

class _CodeViewer extends StatelessWidget {
  final String content;
  final String? language;

  const _CodeViewer({required this.content, this.language});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final lines = content.split('\n');

    return Scrollbar(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.all(AppSpacing.md),
          decoration: BoxDecoration(
            color: cs.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(AppRadius.sm),
            border: Border.all(color: cs.outlineVariant.withAlpha(80)),
          ),
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: IntrinsicWidth(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: lines.asMap().entries.map((entry) {
                  final lineNum = entry.key + 1;
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(
                        width: 36,
                        child: Text(
                          '$lineNum',
                          style: TextStyle(
                            fontFamily: 'monospace',
                            fontSize: 12,
                            color: cs.outline,
                          ),
                        ),
                      ),
                      Expanded(
                        child: SelectableText(
                          entry.value,
                          style: TextStyle(
                            fontFamily: 'monospace',
                            fontSize: 13,
                            color: cs.onSurface,
                            height: 1.5,
                          ),
                        ),
                      ),
                    ],
                  );
                }).toList(),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ── JSON ──────────────────────────────────────────────────────────────────

class _JsonViewer extends StatelessWidget {
  final String content;
  const _JsonViewer({required this.content});

  @override
  Widget build(BuildContext context) {
    // Attempt to pretty-print by re-encoding but keep original if malformed.
    final display = _prettyJson(content);
    final cs = Theme.of(context).colorScheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (display != content)
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.md,
              AppSpacing.sm,
              AppSpacing.md,
              0,
            ),
            child: StatusChip(
              label: 'Valid JSON',
              kind: StatusChipKind.success,
            ),
          ),
        Expanded(
          child: Scrollbar(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(AppSpacing.md),
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.all(AppSpacing.md),
                decoration: BoxDecoration(
                  color: cs.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(AppRadius.sm),
                  border: Border.all(color: cs.outlineVariant.withAlpha(80)),
                ),
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: SelectableText(
                    display,
                    style: TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 12.5,
                      color: cs.onSurface,
                      height: 1.5,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  String _prettyJson(String raw) {
    try {
      // Simple reformatter: detect if JSON is minified (no newlines)
      // and return with indentation.
      if (!raw.contains('\n')) {
        // Use a basic approach to add indentation
        final buffer = StringBuffer();
        int indent = 0;
        bool inString = false;
        for (int i = 0; i < raw.length; i++) {
          final ch = raw[i];
          if (ch == '"' && (i == 0 || raw[i - 1] != '\\')) {
            inString = !inString;
            buffer.write(ch);
          } else if (!inString) {
            if (ch == '{' || ch == '[') {
              buffer.write(ch);
              buffer.write('\n');
              indent++;
              buffer.write('  ' * indent);
            } else if (ch == '}' || ch == ']') {
              buffer.write('\n');
              indent--;
              buffer.write('  ' * indent);
              buffer.write(ch);
            } else if (ch == ',') {
              buffer.write(ch);
              buffer.write('\n');
              buffer.write('  ' * indent);
            } else if (ch == ':') {
              buffer.write(': ');
            } else if (ch != ' ' && ch != '\t') {
              buffer.write(ch);
            }
          } else {
            buffer.write(ch);
          }
        }
        return buffer.toString();
      }
      return raw;
    } catch (_) {
      return raw;
    }
  }
}

// ── CSV ───────────────────────────────────────────────────────────────────

class _CsvViewer extends StatelessWidget {
  final String content;
  const _CsvViewer({required this.content});

  @override
  Widget build(BuildContext context) {
    final lines = content.split('\n').where((l) => l.isNotEmpty).toList();
    if (lines.isEmpty) return const _PlainTextViewer(content: '');

    final cs = Theme.of(context).colorScheme;
    final theme = Theme.of(context);

    // Parse rows — basic CSV (no quoted commas) for display only.
    final rows = lines
        .map((l) => l.split(',').map((c) => c.trim()).toList())
        .toList();
    final header = rows.first;
    final body = rows.skip(1).toList();

    // Cap at 100 rows for display performance.
    final cappedBody = body.take(100).toList();
    final isCapped = body.length > 100;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (isCapped)
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.md,
              AppSpacing.sm,
              AppSpacing.md,
              0,
            ),
            child: StatusChip(
              label: 'Showing first 100 rows',
              kind: StatusChipKind.neutral,
            ),
          ),
        Expanded(
          child: Scrollbar(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(AppSpacing.md),
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: DataTable(
                  headingRowColor: WidgetStatePropertyAll(
                    cs.primaryContainer.withAlpha(60),
                  ),
                  columns: header
                      .map(
                        (h) => DataColumn(
                          label: Text(
                            h,
                            style: const TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 12,
                            ),
                          ),
                        ),
                      )
                      .toList(),
                  rows: cappedBody
                      .map(
                        (row) => DataRow(
                          cells: List.generate(
                            header.length,
                            (i) => DataCell(
                              Text(
                                i < row.length ? row[i] : '',
                                style: theme.textTheme.bodySmall,
                              ),
                            ),
                          ),
                        ),
                      )
                      .toList(),
                  dataTextStyle: theme.textTheme.bodySmall,
                  headingTextStyle: theme.textTheme.bodySmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

// ── HTML ──────────────────────────────────────────────────────────────────

/// Safe HTML viewer.
///
/// Security: HTML is NOT rendered in an embedded WebView.
/// JavaScript execution is NOT enabled.
/// Content is displayed as syntax-highlighted source code.
/// A warning badge clearly communicates this policy to the user.
class _HtmlViewer extends StatelessWidget {
  final String content;
  const _HtmlViewer({required this.content});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.md,
            AppSpacing.sm,
            AppSpacing.md,
            0,
          ),
          child: Row(
            children: [
              Icon(Icons.security_rounded, size: 14, color: cs.tertiary),
              const SizedBox(width: 4),
              Expanded(
                child: Text(
                  'HTML is displayed as source — JavaScript is not executed.',
                  style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant),
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: _CodeViewer(content: content, language: 'html'),
        ),
      ],
    );
  }
}

// ── SVG ───────────────────────────────────────────────────────────────────

/// Safe SVG viewer.
///
/// Security: SVG is NOT rendered as a live image due to potential
/// script injection risks. Source is shown as code.
/// A warning badge communicates this policy.
class _SvgViewer extends StatelessWidget {
  final String content;
  const _SvgViewer({required this.content});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.md,
            AppSpacing.sm,
            AppSpacing.md,
            0,
          ),
          child: Row(
            children: [
              Icon(Icons.security_rounded, size: 14, color: cs.tertiary),
              const SizedBox(width: 4),
              Expanded(
                child: Text(
                  'SVG displayed as source — untrusted content is not rendered.',
                  style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant),
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: _CodeViewer(content: content, language: 'xml'),
        ),
      ],
    );
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// EDIT TAB
// ═══════════════════════════════════════════════════════════════════════════

class _EditTab extends StatefulWidget {
  final ArtifactProvider provider;
  final ArtifactViewState viewState;

  const _EditTab({required this.provider, required this.viewState});

  @override
  State<_EditTab> createState() => _EditTabState();
}

class _EditTabState extends State<_EditTab> {
  late final TextEditingController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = TextEditingController(text: widget.viewState.content ?? '');
    _ctrl.addListener(_onChanged);

    // Enter editing mode immediately.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!widget.provider.isEditing) {
        widget.provider.startEditing();
      }
    });
  }

  @override
  void didUpdateWidget(_EditTab old) {
    super.didUpdateWidget(old);
    // Sync controller when content reloads from outside (e.g. restore).
    if (old.viewState.content != widget.viewState.content &&
        !widget.provider.isEditing) {
      _ctrl.text = widget.viewState.content ?? '';
    }
  }

  @override
  void dispose() {
    _ctrl.removeListener(_onChanged);
    _ctrl.dispose();
    super.dispose();
  }

  void _onChanged() {
    widget.provider.updateEditBuffer(_ctrl.text);
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final provider = widget.provider;

    return Column(
      children: [
        // Toolbar
        Container(
          color: cs.surfaceContainerLow,
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.md,
            vertical: AppSpacing.sm,
          ),
          child: Row(
            children: [
              if (provider.isDirty)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: cs.tertiaryContainer,
                    borderRadius: BorderRadius.circular(AppRadius.xs),
                  ),
                  child: Text(
                    'Modified',
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w600,
                      color: cs.onTertiaryContainer,
                    ),
                  ),
                ),
              const Spacer(),
              OutlinedButton(
                onPressed: provider.isDirty ? () => _cancel(context) : null,
                child: const Text('Cancel'),
              ),
              const SizedBox(width: AppSpacing.sm),
              FilledButton(
                onPressed: provider.isDirty && !provider.isSaving
                    ? () => _save(context)
                    : null,
                child: provider.isSaving
                    ? const SizedBox(
                        height: 14,
                        width: 14,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Text('Save as new version'),
              ),
            ],
          ),
        ),

        // Editor area
        Expanded(
          child: TextField(
            controller: _ctrl,
            expands: true,
            maxLines: null,
            minLines: null,
            keyboardType: TextInputType.multiline,
            textAlignVertical: TextAlignVertical.top,
            style: const TextStyle(
              fontFamily: 'monospace',
              fontSize: 13,
              height: 1.5,
            ),
            decoration: InputDecoration(
              border: InputBorder.none,
              contentPadding: const EdgeInsets.all(AppSpacing.md),
              hintText: 'Start editing…',
              hintStyle: TextStyle(color: cs.outline),
              filled: true,
              fillColor: cs.surfaceContainerLowest,
            ),
          ),
        ),
      ],
    );
  }

  Future<void> _save(BuildContext context) async {
    final updated = await widget.provider.saveEdit();
    if (updated != null && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Saved as version ${updated.currentVersion}'),
          duration: const Duration(seconds: 2),
        ),
      );
    }
  }

  void _cancel(BuildContext context) {
    widget.provider.cancelEdit();
    // Restore controller to current saved content.
    _ctrl.text = widget.viewState.content ?? '';
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// HISTORY TAB
// ═══════════════════════════════════════════════════════════════════════════

class _HistoryTab extends StatefulWidget {
  final ArtifactProvider provider;
  final ArtifactViewState viewState;
  final void Function(int) onTabSwitch;

  const _HistoryTab({
    required this.provider,
    required this.viewState,
    required this.onTabSwitch,
  });

  @override
  State<_HistoryTab> createState() => _HistoryTabState();
}

class _HistoryTabState extends State<_HistoryTab> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (widget.viewState.historyState == ArtifactLoadState.idle) {
        widget.provider.loadVersionHistory();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final viewState = widget.viewState;

    if (viewState.historyState == ArtifactLoadState.loading) {
      return const _LoadingBody(message: 'Loading history…');
    }

    if (viewState.historyState == ArtifactLoadState.error) {
      return Center(
        child: InlineError(viewState.errorMessage ?? 'Failed to load history'),
      );
    }

    final history = viewState.versionHistory;
    if (history.isEmpty) {
      return const EmptyState(
        icon: Icons.history_rounded,
        title: 'No history',
        description: 'Version history will appear here after the first edit.',
      );
    }

    final currentVersion = viewState.artifact.currentVersion;

    return ListView.separated(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
      itemCount: history.length,
      separatorBuilder: (context, index) => const Divider(height: 1),
      itemBuilder: (context, index) {
        final version = history[index];
        return _VersionTile(
          version: version,
          isCurrent: version.versionNumber == currentVersion,
          onRestore: () => _restore(context, version.versionNumber),
          onPreview: () => _previewVersion(context, version.versionNumber),
        );
      },
    );
  }

  Future<void> _restore(BuildContext context, int versionNumber) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Restore version $versionNumber?'),
        content: const Text(
          'The content of this version will be saved as a new version. '
          'Existing history is preserved.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Restore'),
          ),
        ],
      ),
    );

    if (confirmed == true && context.mounted) {
      final updated = await widget.provider.restoreVersion(versionNumber);
      if (updated != null && context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Restored v$versionNumber → saved as v${updated.currentVersion}',
            ),
          ),
        );
        // Switch to View tab.
        widget.onTabSwitch(0);
      }
    }
  }

  Future<void> _previewVersion(BuildContext context, int versionNumber) async {
    final content = await widget.provider.loadVersionContent(
      widget.viewState.artifact.id,
      versionNumber,
    );
    if (!context.mounted) return;

    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => _VersionPreviewSheet(
        version: versionNumber,
        artifact: widget.viewState.artifact,
        content: content ?? '(no content)',
      ),
    );
  }
}

class _VersionTile extends StatelessWidget {
  final ArtifactVersion version;
  final bool isCurrent;
  final VoidCallback onRestore;
  final VoidCallback onPreview;

  const _VersionTile({
    required this.version,
    required this.isCurrent,
    required this.onRestore,
    required this.onPreview,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final theme = Theme.of(context);

    final sourceName = switch (version.source) {
      ArtifactVersionSource.generated => 'Generated',
      ArtifactVersionSource.edited => 'Edited',
      ArtifactVersionSource.regenerated => 'Regenerated',
      ArtifactVersionSource.imported => 'Imported',
      ArtifactVersionSource.tool => 'Tool',
    };

    final timeStr = _formatTime(version.createdAt);

    return ListTile(
      leading: Container(
        width: 36,
        height: 36,
        decoration: BoxDecoration(
          color: isCurrent ? cs.primaryContainer : cs.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(AppRadius.sm),
        ),
        alignment: Alignment.center,
        child: Text(
          'v${version.versionNumber}',
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w700,
            color: isCurrent ? cs.primary : cs.onSurfaceVariant,
          ),
        ),
      ),
      title: Row(
        children: [
          Text(
            sourceName,
            style: theme.textTheme.bodyMedium?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
          if (isCurrent) ...[
            const SizedBox(width: AppSpacing.sm),
            StatusChip(label: 'Current', kind: StatusChipKind.primary),
          ],
        ],
      ),
      subtitle: Text(
        timeStr,
        style: theme.textTheme.bodySmall?.copyWith(color: cs.outline),
      ),
      trailing: PopupMenuButton<_VersionAction>(
        onSelected: (action) {
          if (action == _VersionAction.preview) onPreview();
          if (action == _VersionAction.restore) onRestore();
        },
        itemBuilder: (_) => [
          const PopupMenuItem(
            value: _VersionAction.preview,
            child: Row(
              children: [
                Icon(Icons.visibility_outlined, size: 16),
                SizedBox(width: AppSpacing.sm),
                Text('Preview'),
              ],
            ),
          ),
          if (!isCurrent)
            const PopupMenuItem(
              value: _VersionAction.restore,
              child: Row(
                children: [
                  Icon(Icons.restore_rounded, size: 16),
                  SizedBox(width: AppSpacing.sm),
                  Text('Restore'),
                ],
              ),
            ),
        ],
        icon: Icon(Icons.more_vert_rounded, size: 18, color: cs.outline),
      ),
      onTap: onPreview,
    );
  }

  String _formatTime(DateTime dt) {
    final local = dt.toLocal();
    final now = DateTime.now();
    final diff = now.difference(local);

    if (diff.inSeconds < 60) return 'just now';
    if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
    if (diff.inHours < 24) return '${diff.inHours}h ago';
    if (diff.inDays < 7) return '${diff.inDays}d ago';

    return '${local.year}-${local.month.toString().padLeft(2, '0')}-'
        '${local.day.toString().padLeft(2, '0')}';
  }
}

enum _VersionAction { preview, restore }

// ── Version preview sheet ─────────────────────────────────────────────────

class _VersionPreviewSheet extends StatelessWidget {
  final int version;
  final Artifact artifact;
  final String content;

  const _VersionPreviewSheet({
    required this.version,
    required this.artifact,
    required this.content,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final screenH = MediaQuery.of(context).size.height;
    final bottomInset = MediaQuery.of(context).viewPadding.bottom;

    return Container(
      height: screenH * 0.8,
      decoration: BoxDecoration(
        color: cs.surface,
        borderRadius: const BorderRadius.vertical(
          top: Radius.circular(AppRadius.sheet),
        ),
      ),
      child: Column(
        children: [
          const DragHandle(),
          Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.lg,
              vertical: AppSpacing.sm,
            ),
            child: Row(
              children: [
                Text(
                  'Version $version preview',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const Spacer(),
                IconButton(
                  icon: const Icon(Icons.close_rounded),
                  tooltip: 'Close preview',
                  onPressed: () => Navigator.pop(context),
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: _ArtifactViewer(artifact: artifact, content: content),
          ),
          SizedBox(height: bottomInset),
        ],
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// SHARED UTILITIES
// ═══════════════════════════════════════════════════════════════════════════

class _LoadingBody extends StatelessWidget {
  final String message;
  const _LoadingBody({this.message = 'Loading…'});

  @override
  Widget build(BuildContext context) {
    return Center(child: LoadingRow(message));
  }
}

class _ErrorBanner extends StatelessWidget {
  final String message;
  final VoidCallback onDismiss;

  const _ErrorBanner({required this.message, required this.onDismiss});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      color: cs.errorContainer.withAlpha(60),
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.lg,
        vertical: AppSpacing.sm,
      ),
      child: Row(
        children: [
          Icon(Icons.error_outline_rounded, size: 16, color: cs.error),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Text(
              message,
              style: TextStyle(fontSize: 13, color: cs.error),
            ),
          ),
          IconButton(
            icon: Icon(Icons.close_rounded, size: 16, color: cs.error),
            tooltip: 'Dismiss',
            onPressed: onDismiss,
          ),
        ],
      ),
    );
  }
}
