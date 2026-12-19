// ignore_for_file: use_build_context_synchronously
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/mcp_server.dart';
import '../providers/mcp_provider.dart';
import '../theme/app_theme.dart';

// ═══════════════════════════════════════════════════════════════════════════
// MCP SCREEN — manage MCP server connections
// ═══════════════════════════════════════════════════════════════════════════

class McpScreen extends StatefulWidget {
  const McpScreen({super.key});

  @override
  State<McpScreen> createState() => _McpScreenState();
}

class _McpScreenState extends State<McpScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      // McpProvider.init() (with the shared ToolRegistry) runs from main.
      // Reload here to refresh definitions + statuses on open.
      context.read<McpProvider>().reload();
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('MCP Servers'),
        actions: [
          IconButton(
            icon: const Icon(Icons.add_rounded),
            tooltip: 'Add server',
            onPressed: () => _showAddDialog(context),
          ),
        ],
      ),
      body: Consumer<McpProvider>(
        builder: (context, provider, _) {
          if (provider.isLoading) {
            return const Center(child: CircularProgressIndicator());
          }

          if (provider.servers.isEmpty) {
            return _EmptyMcpState(onAdd: () => _showAddDialog(context));
          }

          return RefreshIndicator(
            onRefresh: () => provider.reload(),
            child: Column(
              children: [
                if (provider.errorMessage != null)
                  _ErrorBanner(
                    message: provider.errorMessage!,
                    onDismiss: provider.clearError,
                  ),
                Expanded(child: _buildList(context, provider)),
              ],
            ),
          );
        },
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _showAddDialog(context),
        icon: const Icon(Icons.add_rounded),
        label: const Text('Add MCP server'),
      ),
    );
  }

  Widget _buildList(BuildContext context, McpProvider provider) {
    return ListView.separated(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.md,
        AppSpacing.sm,
        AppSpacing.md,
        AppSpacing.xxxl,
      ),
      itemCount: provider.servers.length,
      separatorBuilder: (context, index) =>
          const SizedBox(height: AppSpacing.sm),
      itemBuilder: (context, i) {
        final server = provider.servers[i];
        final state = provider.stateFor(server.id);
        final toolCount = provider.discoveredToolCount(server.id);
        return _McpServerCard(
          server: server,
          state: state,
          errorDetail: state == McpConnectionState.error
              ? provider.errorFor(server.id)
              : null,
          toolCount: toolCount,
          onConnect: state == McpConnectionState.disconnected ||
                  state == McpConnectionState.error
              ? () => provider.connect(server.id)
              : null,
          onDisconnect: state == McpConnectionState.connected
              ? () => provider.disconnect(server.id)
              : null,
          onToggleEnabled: (enabled) =>
              provider.setEnabled(server.id, enabled: enabled),
          onDelete: () => _confirmDelete(context, provider, server),
        );
      },
    );
  }

  Future<void> _showAddDialog(BuildContext context) async {
    final nameCtrl = TextEditingController();
    final urlCtrl = TextEditingController();
    String? nameError;
    String? urlError;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('Add MCP server'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                AppTextField(
                  controller: nameCtrl,
                  label: 'Display name',
                  hint: 'e.g. My MCP Server',
                  textInputAction: TextInputAction.next,
                  onChanged: (_) {
                    if (nameError != null) {
                      setDialogState(() => nameError = null);
                    }
                  },
                ),
                if (nameError != null)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Padding(
                      padding: const EdgeInsets.only(
                        left: AppSpacing.xs,
                        top: AppSpacing.xs,
                      ),
                      child: Text(
                        nameError!,
                        style: TextStyle(
                          fontSize: 12,
                          color: Theme.of(ctx).colorScheme.error,
                        ),
                      ),
                    ),
                  ),
                const SizedBox(height: AppSpacing.md),
                AppTextField(
                  controller: urlCtrl,
                  label: 'Base URL',
                  hint: 'https://my-mcp-server.example.com',
                  textInputAction: TextInputAction.done,
                  keyboardType: TextInputType.url,
                  onChanged: (_) {
                    if (urlError != null) {
                      setDialogState(() => urlError = null);
                    }
                  },
                ),
                if (urlError != null)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Padding(
                      padding: const EdgeInsets.only(
                        left: AppSpacing.xs,
                        top: AppSpacing.xs,
                      ),
                      child: Text(
                        urlError!,
                        style: TextStyle(
                          fontSize: 12,
                          color: Theme.of(ctx).colorScheme.error,
                        ),
                      ),
                    ),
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
                final name = nameCtrl.text.trim();
                final url = urlCtrl.text.trim();

                final nErr = name.isEmpty
                    ? 'Enter a display name.'
                    : null;
                String? uErr;
                if (url.isEmpty) {
                  uErr = 'Enter the server URL.';
                } else {
                  final uri = Uri.tryParse(url);
                  if (uri == null ||
                      !uri.hasScheme ||
                      (uri.scheme != 'http' && uri.scheme != 'https')) {
                    uErr = 'Enter a full http(s) URL, e.g. '
                        'https://server.example.com';
                  }
                }

                if (nErr != null || uErr != null) {
                  setDialogState(() {
                    nameError = nErr;
                    urlError = uErr;
                  });
                  return;
                }
                Navigator.pop(ctx, true);
              },
              child: const Text('Add'),
            ),
          ],
        ),
      ),
    );

    final name = nameCtrl.text;
    final url = urlCtrl.text;
    nameCtrl.dispose();
    urlCtrl.dispose();

    if (confirmed == true && context.mounted) {
      final added = await context.read<McpProvider>().addServer(
        name: name,
        baseUrl: url,
      );
      if (added != null && context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('"${added.name}" added — tap Connect to register '
                'its tools.'),
          ),
        );
      }
    }
  }

  Future<void> _confirmDelete(
    BuildContext context,
    McpProvider provider,
    McpServerDefinition server,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Remove server?'),
        content: Text(
          '"${server.name}" will be removed and its tools will no longer be '
          'available in chats.',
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
    if (confirmed == true && context.mounted) {
      await provider.removeServer(server.id);
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('"${server.name}" removed.')),
        );
      }
    }
  }
}

// ── MCP Server Card ───────────────────────────────────────────────────────

class _McpServerCard extends StatefulWidget {
  final McpServerDefinition server;
  final McpConnectionState state;
  final String? errorDetail;
  final int toolCount;
  final VoidCallback? onConnect;
  final VoidCallback? onDisconnect;
  final ValueChanged<bool> onToggleEnabled;
  final VoidCallback onDelete;

  const _McpServerCard({
    required this.server,
    required this.state,
    required this.errorDetail,
    required this.toolCount,
    this.onConnect,
    this.onDisconnect,
    required this.onToggleEnabled,
    required this.onDelete,
  });

  @override
  State<_McpServerCard> createState() => _McpServerCardState();
}

class _McpServerCardState extends State<_McpServerCard> {
  bool _errorExpanded = false;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final theme = Theme.of(context);
    final server = widget.server;
    final state = widget.state;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                _StateIndicator(state: state),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Text(
                    server.name,
                    style: theme.textTheme.bodyLarge?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                Semantics(
                  label: 'Enable ${server.name}',
                  child: Switch(
                    value: server.isEnabled,
                    onChanged: widget.onToggleEnabled,
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.delete_outline_rounded, size: 20),
                  tooltip: 'Remove ${server.name}',
                  color: cs.outline,
                  onPressed: widget.onDelete,
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.xs),
            Text(
              server.baseUrl,
              style: theme.textTheme.bodySmall?.copyWith(color: cs.outline),
              overflow: TextOverflow.ellipsis,
            ),
            const SizedBox(height: AppSpacing.sm),
            Row(
              children: [
                StatusChip(
                  label: _stateLabel(state),
                  kind: _stateChipKind(state),
                ),
                if (state == McpConnectionState.connected) ...[
                  const SizedBox(width: AppSpacing.sm),
                  Text(
                    '${widget.toolCount} ${widget.toolCount == 1 ? 'tool' : 'tools'} registered',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: cs.outline,
                    ),
                  ),
                ],
                const Spacer(),
                if (widget.onConnect != null)
                  OutlinedButton.icon(
                    onPressed: widget.onConnect,
                    icon: const Icon(Icons.link_rounded, size: 16),
                    label: Text(
                      state == McpConnectionState.error ? 'Retry' : 'Connect',
                    ),
                  ),
                if (widget.onDisconnect != null)
                  OutlinedButton.icon(
                    onPressed: widget.onDisconnect,
                    icon: const Icon(Icons.link_off_rounded, size: 16),
                    label: const Text('Disconnect'),
                  ),
              ],
            ),

            // ── Tap-to-expand error detail ─────────────────────────────
            if (state == McpConnectionState.error &&
                widget.errorDetail != null) ...[
              const SizedBox(height: AppSpacing.xs),
              InkWell(
                borderRadius: BorderRadius.circular(AppRadius.sm),
                onTap: () =>
                    setState(() => _errorExpanded = !_errorExpanded),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.xs,
                    vertical: AppSpacing.xs,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        _errorExpanded
                            ? Icons.expand_less_rounded
                            : Icons.expand_more_rounded,
                        size: 14,
                        color: cs.outline,
                      ),
                      const SizedBox(width: AppSpacing.xs),
                      Text(
                        _errorExpanded ? 'Hide details' : 'Why did it fail?',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: cs.outline,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              if (_errorExpanded)
                Container(
                  width: double.infinity,
                  margin: const EdgeInsets.only(top: AppSpacing.xs),
                  padding: const EdgeInsets.all(AppSpacing.sm),
                  decoration: BoxDecoration(
                    color: cs.errorContainer.withAlpha(50),
                    borderRadius: BorderRadius.circular(AppRadius.sm),
                    border: Border.all(color: cs.error.withAlpha(60)),
                  ),
                  child: Text(
                    widget.errorDetail!,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: cs.error,
                      fontFamily: 'monospace',
                    ),
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }

  static String _stateLabel(McpConnectionState s) => switch (s) {
    McpConnectionState.connected => 'Connected',
    McpConnectionState.connecting => 'Connecting…',
    McpConnectionState.error => 'Error',
    McpConnectionState.disconnected => 'Disconnected',
  };

  static StatusChipKind _stateChipKind(McpConnectionState s) => switch (s) {
    McpConnectionState.connected => StatusChipKind.success,
    McpConnectionState.connecting => StatusChipKind.primary,
    McpConnectionState.error => StatusChipKind.error,
    McpConnectionState.disconnected => StatusChipKind.neutral,
  };
}

class _StateIndicator extends StatelessWidget {
  final McpConnectionState state;
  const _StateIndicator({required this.state});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final color = switch (state) {
      McpConnectionState.connected => cs.primary,
      McpConnectionState.connecting => cs.primary,
      McpConnectionState.error => cs.error,
      McpConnectionState.disconnected => cs.outline,
    };

    return Semantics(
      label: _stateLabel(state),
      child: state == McpConnectionState.connecting
          ? SizedBox(
              width: 14,
              height: 14,
              child: CircularProgressIndicator(strokeWidth: 2, color: color),
            )
          : Container(
              width: 10,
              height: 10,
              decoration: BoxDecoration(color: color, shape: BoxShape.circle),
            ),
    );
  }

  static String _stateLabel(McpConnectionState s) => switch (s) {
    McpConnectionState.connected => 'Connected',
    McpConnectionState.connecting => 'Connecting',
    McpConnectionState.error => 'Connection error',
    McpConnectionState.disconnected => 'Disconnected',
  };
}

class _ErrorBanner extends StatelessWidget {
  final String message;
  final VoidCallback onDismiss;
  const _ErrorBanner({required this.message, required this.onDismiss});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Material(
      color: cs.errorContainer.withAlpha(60),
      child: Padding(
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
              icon: const Icon(Icons.close_rounded, size: 16),
              tooltip: 'Dismiss',
              color: cs.error,
              onPressed: onDismiss,
            ),
          ],
        ),
      ),
    );
  }
}

class _EmptyMcpState extends StatelessWidget {
  final VoidCallback onAdd;
  const _EmptyMcpState({required this.onAdd});

  @override
  Widget build(BuildContext context) {
    return EmptyState(
      icon: Icons.hub_outlined,
      title: 'No MCP servers',
      description:
          'MCP (Model Context Protocol) servers add extra tools the AI can '
          'use, like search or file access. Add a server to get started.',
      action: FilledButton.icon(
        onPressed: onAdd,
        icon: const Icon(Icons.add_rounded, size: 18),
        label: const Text('Add server'),
      ),
    );
  }
}
