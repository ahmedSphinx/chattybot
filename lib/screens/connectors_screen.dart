// ignore_for_file: use_build_context_synchronously
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/connector_definition.dart';
import '../providers/connector_provider.dart';
import '../theme/app_theme.dart';

// ═══════════════════════════════════════════════════════════════════════════
// CONNECTORS SCREEN — manage external connector authentication
// ═══════════════════════════════════════════════════════════════════════════

class ConnectorsScreen extends StatefulWidget {
  /// One-shot message banner shown when the screen opens after an OAuth
  /// callback (e.g. "GitHub connected…"). Set by the deep-link handler.
  final String? oauthResultMessage;

  const ConnectorsScreen({super.key, this.oauthResultMessage});

  @override
  State<ConnectorsScreen> createState() => _ConnectorsScreenState();
}

class _ConnectorsScreenState extends State<ConnectorsScreen> {
  String? _resultMessage;

  @override
  void initState() {
    super.initState();
    _resultMessage = widget.oauthResultMessage;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final provider = context.read<ConnectorProvider>();
      provider.init().then((_) {
        // If a pending auth from a previous session never resolved, surface it.
        final pendingId = provider.pendingAuthConnectorId;
        if (pendingId == null || !provider.isAuthPending(pendingId)) return;
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Still waiting for "$pendingId" authorization to return from '
              'your browser. If nothing happens, tap Connect to try again.',
            ),
            duration: const Duration(seconds: 4),
          ),
        );
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Connectors')),
      body: Consumer<ConnectorProvider>(
        builder: (context, provider, _) {
          if (provider.isLoading) {
            return const Center(child: CircularProgressIndicator());
          }

          return RefreshIndicator(
            onRefresh: () => provider.init(),
            child: Column(
              children: [
                // ── OAuth result banner (one-shot) ──────────────────────
                if (_resultMessage != null)
                  _ResultBanner(
                    message: _resultMessage!,
                    onDismiss: () => setState(() => _resultMessage = null),
                  ),
                // ── Provider-level error banner ──────────────────────────
                if (provider.errorMessage != null)
                  _ProviderErrorBanner(
                    message: provider.errorMessage!,
                    onDismiss: provider.clearError,
                  ),
                Expanded(
                  child: provider.connectors.isEmpty
                      ? ListView(
                          // Wrapped so RefreshIndicator still works.
                          children: const [
                            EmptyState(
                              icon: Icons.cable_outlined,
                              title: 'No connectors available',
                              description:
                                  'Connectors let the AI read context from '
                                  'external services like GitHub. Built-in '
                                  'connectors appear here automatically.',
                            ),
                          ],
                        )
                      : _buildList(context, provider),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _buildList(BuildContext context, ConnectorProvider provider) {
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.md,
        AppSpacing.sm,
        AppSpacing.md,
        AppSpacing.xxxl,
      ),
      itemCount: provider.connectors.length,
      separatorBuilder: (context, index) =>
          const SizedBox(height: AppSpacing.sm),
      itemBuilder: (context, i) {
        final connector = provider.connectors[i];
        final supportsOAuth = connector.type == ConnectorType.github;
        return _ConnectorCard(
          connector: connector,
          isAuthPending: provider.isAuthPending(connector.id),
          isContextEnabled: provider.isContextEnabled(connector.id),
          onConnect: !connector.isConnected && supportsOAuth
              ? () => _connectGitHub(context, provider, connector)
              : null,
          onDisconnect: connector.isConnected
              ? () => _confirmDisconnect(context, provider, connector)
              : null,
          onToggleContext: connector.isConnected
              ? (enabled) => provider.setContextEnabled(
                  connector.id,
                  enabled: enabled,
                )
              : null,
        );
      },
    );
  }

  Future<void> _connectGitHub(
    BuildContext context,
    ConnectorProvider provider,
    ConnectorDefinition connector,
  ) async {
    // The user is prompted to supply the OAuth App client ID — this matches
    // the existing credential entry pattern used throughout the app.
    final clientIdCtrl = TextEditingController();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Connect GitHub'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Step 1 — create an OAuth App at github.com/settings/developers '
                'with callback URL chattybot://oauth/github.\n\n'
                'Step 2 — paste its client ID below.',
                style: TextStyle(
                  fontSize: 12,
                  color: Theme.of(ctx).colorScheme.outline,
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              AppTextField(
                controller: clientIdCtrl,
                label: 'Client ID',
                hint: 'Iv1.xxxxxxxxxxxx',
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
              if (clientIdCtrl.text.trim().isEmpty) {
                ScaffoldMessenger.of(ctx).showSnackBar(
                  const SnackBar(
                    content: Text('Enter the client ID from your OAuth App.'),
                  ),
                );
                return;
              }
              Navigator.pop(ctx, true);
            },
            child: const Text('Authorize'),
          ),
        ],
      ),
    );

    final clientId = clientIdCtrl.text.trim();
    clientIdCtrl.dispose();
    if (confirmed != true || !context.mounted) return;
    if (clientId.isEmpty) return;

    // Generate a random state nonce for CSRF protection.
    final state = _generateState();

    final launched = await provider.startAuth(
      connectorId: connector.id,
      clientId: clientId,
      state: state,
    );

    if (!mounted) return;
    if (launched) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Browser opened — finish authorizing, and this screen will '
            'update when GitHub returns you to the app.',
          ),
          duration: Duration(seconds: 4),
        ),
      );
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Could not open browser for authorization.'),
        ),
      );
    }
  }

  Future<void> _confirmDisconnect(
    BuildContext context,
    ConnectorProvider provider,
    ConnectorDefinition connector,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Disconnect ${connector.name}?'),
        content: const Text(
          'Your access token will be deleted from this device. '
          'You can reconnect at any time.',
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
            child: const Text('Disconnect'),
          ),
        ],
      ),
    );
    if (confirmed == true && context.mounted) {
      await provider.disconnect(connector.id);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('${connector.name} disconnected.')),
        );
      }
    }
  }

  String _generateState() {
    final rng = Random.secure();
    final bytes = List<int>.generate(16, (_) => rng.nextInt(256));
    return bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  }
}

// ── Connector Card ────────────────────────────────────────────────────────

class _ConnectorCard extends StatelessWidget {
  final ConnectorDefinition connector;
  final bool isAuthPending;
  final bool isContextEnabled;
  final VoidCallback? onConnect;
  final VoidCallback? onDisconnect;
  final ValueChanged<bool>? onToggleContext;

  const _ConnectorCard({
    required this.connector,
    required this.isAuthPending,
    required this.isContextEnabled,
    this.onConnect,
    this.onDisconnect,
    this.onToggleContext,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final theme = Theme.of(context);
    final isConnected = connector.isConnected;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: cs.primary.withAlpha(25),
                    borderRadius: BorderRadius.circular(AppRadius.sm),
                  ),
                  alignment: Alignment.center,
                  child: Icon(
                    _connectorIcon,
                    color: isConnected ? cs.primary : cs.outline,
                    size: 20,
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        connector.name,
                        style: theme.textTheme.bodyLarge?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      Text(
                        connector.metadata?['description'] as String? ??
                            'No description',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: cs.outline,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.sm),

            // ── Status row ────────────────────────────────────────────
            if (isAuthPending) ...[
              Row(
                children: [
                  const SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: Text(
                      'Waiting for authorization… finish signing in in your '
                      'browser, then return here.',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.sm),
            ] else ...[
              Row(
                children: [
                  StatusChip(
                    label: isConnected ? 'Connected' : 'Not connected',
                    kind: isConnected
                        ? StatusChipKind.success
                        : StatusChipKind.neutral,
                  ),
                  if (isConnected &&
                      connector.metadata?['scopes'] is String) ...[
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(
                      child: Text(
                        'Scopes: ${connector.metadata!['scopes']}',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: cs.outline,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: AppSpacing.sm),
            ],

            // ── Actions row ───────────────────────────────────────────
            Row(
              children: [
                const Spacer(),
                if (onConnect != null)
                  FilledButton.icon(
                    onPressed: onConnect,
                    icon: const Icon(Icons.login_rounded, size: 16),
                    label: const Text('Connect'),
                  ),
                if (onConnect == null && !connector.isConnected && !isAuthPending)
                  Tooltip(
                    message:
                        'Sign-in for ${connector.name} is not configured yet.',
                    child: OutlinedButton(
                      onPressed: null,
                      style: OutlinedButton.styleFrom(
                        foregroundColor: cs.outline,
                      ),
                      child: const Text('Connect'),
                    ),
                  ),
                if (onDisconnect != null)
                  OutlinedButton.icon(
                    onPressed: onDisconnect,
                    icon: const Icon(Icons.logout_rounded, size: 16),
                    label: const Text('Disconnect'),
                    style: OutlinedButton.styleFrom(foregroundColor: cs.error),
                  ),
              ],
            ),

            // ── Context injection toggle (connected only) ──────────────
            if (isConnected && onToggleContext != null) ...[
              const Divider(height: AppSpacing.lg),
              Semantics(
                label:
                    'Inject ${connector.name} context into conversations',
                child: Row(
                  children: [
                    Icon(Icons.psychology_outlined, size: 16, color: cs.outline),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(
                      child: Text(
                        'Include ${connector.name} data in chats',
                        style: theme.textTheme.bodySmall,
                      ),
                    ),
                    Switch(
                      value: isContextEnabled,
                      onChanged: onToggleContext,
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  IconData get _connectorIcon => switch (connector.type) {
    ConnectorType.github => Icons.code_rounded,
    ConnectorType.custom => Icons.cable_outlined,
  };
}

// ── Banners ───────────────────────────────────────────────────────────────

class _ResultBanner extends StatelessWidget {
  final String message;
  final VoidCallback onDismiss;

  const _ResultBanner({required this.message, required this.onDismiss});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Material(
      color: cs.primaryContainer,
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.lg,
          vertical: AppSpacing.sm,
        ),
        child: Row(
          children: [
            Icon(Icons.check_circle_rounded, size: 16, color: cs.primary),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: Text(
                message,
                style: TextStyle(fontSize: 13, color: cs.onPrimaryContainer),
              ),
            ),
            IconButton(
              icon: const Icon(Icons.close_rounded, size: 16),
              tooltip: 'Dismiss',
              onPressed: onDismiss,
            ),
          ],
        ),
      ),
    );
  }
}

class _ProviderErrorBanner extends StatelessWidget {
  final String message;
  final VoidCallback onDismiss;

  const _ProviderErrorBanner({required this.message, required this.onDismiss});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Material(
      color: cs.errorContainer,
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.lg,
          vertical: AppSpacing.sm,
        ),
        child: Row(
          children: [
            Icon(Icons.warning_amber_rounded, size: 16, color: cs.error),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: Text(
                message,
                style: TextStyle(fontSize: 13, color: cs.onErrorContainer),
              ),
            ),
            IconButton(
              icon: const Icon(Icons.close_rounded, size: 16),
              tooltip: 'Dismiss',
              onPressed: onDismiss,
            ),
          ],
        ),
      ),
    );
  }
}
