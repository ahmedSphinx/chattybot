// ignore_for_file: use_build_context_synchronously
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../errors.dart';
import '../models/credential.dart';
import '../models/model_info.dart';
import '../models/provider_definition.dart';
import '../providers/chat_provider.dart';
import '../providers/credential_provider.dart';
import '../providers/model_catalog_provider.dart';
import '../providers/provider_registry.dart';
import '../services/custom_provider_service.dart';
import '../services/export_import_service.dart';
import '../services/fallback_service.dart';
import '../services/model_catalog_service.dart';
import '../services/search_credential_service.dart';
import '../theme/app_theme.dart';
import '../widgets/provider_guide_sheet.dart';

// ═══════════════════════════════════════════════════════════════════════════
// SETTINGS SCREEN
// ═══════════════════════════════════════════════════════════════════════════

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    return Scaffold(
      body: CustomScrollView(
        slivers: [
          SliverAppBar(
            pinned: true,
            expandedHeight: 100,
            backgroundColor: cs.surface,
            surfaceTintColor: cs.surfaceTint,
            flexibleSpace: FlexibleSpaceBar(
              titlePadding: const EdgeInsets.fromLTRB(
                AppSpacing.lg,
                0,
                AppSpacing.lg,
                AppSpacing.lg,
              ),
              title: Text(
                'Settings',
                style: theme.textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.w800,
                  color: cs.onSurface,
                  letterSpacing: -0.3,
                ),
              ),
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.lg,
              AppSpacing.sm,
              AppSpacing.lg,
              AppSpacing.xxxl,
            ),
            sliver: SliverList(
              delegate: SliverChildListDelegate([
                // ── Providers ──────────────────────────────────────────────
                _SettingsGroup(
                  icon: Icons.hub_outlined,
                  iconColor: cs.primary,
                  title: 'Providers',
                  subtitle: 'AI providers and credentials',
                  onTap: () => Navigator.push<void>(
                    context,
                    MaterialPageRoute(builder: (_) => const ProvidersScreen()),
                  ),
                ),
                const SizedBox(height: AppSpacing.sm),

                // ── Chat ───────────────────────────────────────────────────
                _SettingsGroup(
                  icon: Icons.chat_bubble_outline_rounded,
                  iconColor: cs.tertiary,
                  title: 'Chat',
                  subtitle: 'Fallback behavior when a model fails',
                  onTap: () => Navigator.push<void>(
                    context,
                    MaterialPageRoute(
                      builder: (_) => const ChatSettingsScreen(),
                    ),
                  ),
                ),
                const SizedBox(height: AppSpacing.sm),

                // ── Data ───────────────────────────────────────────────────
                _SettingsGroup(
                  icon: Icons.folder_open_outlined,
                  iconColor: cs.secondary,
                  title: 'Data',
                  subtitle: 'Export and import conversations',
                  onTap: () => Navigator.push<void>(
                    context,
                    MaterialPageRoute(builder: (_) => const DataScreen()),
                  ),
                ),
                const SizedBox(height: AppSpacing.sm),

                // ── Search ─────────────────────────────────────────────────
                _SettingsGroup(
                  icon: Icons.travel_explore_rounded,
                  iconColor: cs.tertiary,
                  title: 'Search',
                  subtitle: 'Brave Search API key for web grounding',
                  onTap: () => Navigator.push<void>(
                    context,
                    MaterialPageRoute(
                      builder: (_) => const SearchSettingsScreen(),
                    ),
                  ),
                ),
                const SizedBox(height: AppSpacing.sm),

                // ── Agents ─────────────────────────────────────────────────
                _SettingsGroup(
                  icon: Icons.smart_toy_outlined,
                  iconColor: cs.primary,
                  title: 'Agents',
                  subtitle: 'Multi-step AI task execution with tools',
                  onTap: () => Navigator.pushNamed(context, '/agents'),
                ),
                const SizedBox(height: AppSpacing.sm),

                // ── MCP ────────────────────────────────────────────────────
                _SettingsGroup(
                  icon: Icons.hub_outlined,
                  iconColor: cs.tertiary,
                  title: 'MCP Servers',
                  subtitle: 'Model Context Protocol tool servers',
                  onTap: () => Navigator.pushNamed(context, '/mcp'),
                ),
                const SizedBox(height: AppSpacing.sm),

                // ── Connectors ─────────────────────────────────────────────
                _SettingsGroup(
                  icon: Icons.cable_outlined,
                  iconColor: cs.secondary,
                  title: 'Connectors',
                  subtitle: 'GitHub and external data sources',
                  onTap: () => Navigator.pushNamed(context, '/connectors'),
                ),
                const SizedBox(height: AppSpacing.sm),

                // ── Memory ─────────────────────────────────────────────────
                _SettingsGroup(
                  icon: Icons.psychology_outlined,
                  iconColor: cs.primary,
                  title: 'Memory',
                  subtitle: 'Persistent context across conversations',
                  onTap: () => Navigator.pushNamed(context, '/memory'),
                ),
                const SizedBox(height: AppSpacing.sm),

                // ── Projects ───────────────────────────────────────────────
                _SettingsGroup(
                  icon: Icons.folder_outlined,
                  iconColor: cs.secondary,
                  title: 'Projects',
                  subtitle: 'Workspaces for conversations and files',
                  onTap: () => Navigator.pushNamed(context, '/projects'),
                ),
                const SizedBox(height: AppSpacing.sm),

                // ── About ──────────────────────────────────────────────────
                _SettingsGroup(
                  icon: Icons.info_outline_rounded,
                  iconColor: cs.onSurfaceVariant,
                  title: 'About',
                  subtitle: 'ChattyBot v2.0.0',
                  onTap: () => Navigator.push<void>(
                    context,
                    MaterialPageRoute(builder: (_) => const AboutScreen()),
                  ),
                ),
              ]),
            ),
          ),
        ],
      ),
    );
  }
}

/// A single settings row — navigates to a sub-screen.
class _SettingsGroup extends StatelessWidget {
  final IconData icon;
  final Color iconColor;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  const _SettingsGroup({
    required this.icon,
    required this.iconColor,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    return Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(AppRadius.card),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: Row(
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: iconColor.withAlpha(20),
                  borderRadius: BorderRadius.circular(AppRadius.md),
                ),
                alignment: Alignment.center,
                child: Icon(icon, size: 20, color: iconColor),
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: theme.textTheme.bodyLarge?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: cs.outline,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(Icons.chevron_right_rounded, color: cs.outline, size: 20),
            ],
          ),
        ),
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// PROVIDERS SCREEN
// ═══════════════════════════════════════════════════════════════════════════

class ProvidersScreen extends StatelessWidget {
  const ProvidersScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Providers'),
        actions: [
          FilledButton.tonalIcon(
            icon: const Icon(Icons.add_rounded, size: 18),
            label: const Text('Add'),
            style: FilledButton.styleFrom(
              visualDensity: VisualDensity.compact,
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.md,
                vertical: AppSpacing.xs,
              ),
            ),
            onPressed: () => _showAddProviderSheet(context),
          ),
          const SizedBox(width: AppSpacing.sm),
        ],
      ),
      body: Consumer<CredentialProvider>(
        builder: (context, credProv, _) {
          if (credProv.isLoading) {
            return const Center(child: CircularProgressIndicator());
          }

          final configured = credProv.configuredStates;

          if (configured.isEmpty) {
            return EmptyState(
              icon: Icons.hub_outlined,
              title: 'No providers connected',
              description: 'Connect a provider to start using AI models.',
              action: FilledButton.icon(
                icon: const Icon(Icons.add_rounded, size: 16),
                label: const Text('Add Provider'),
                onPressed: () => _showAddProviderSheet(context),
              ),
            );
          }

          return ListView.separated(
            padding: const EdgeInsets.all(AppSpacing.lg),
            itemCount: configured.length,
            separatorBuilder: (_, _) => const SizedBox(height: AppSpacing.sm),
            itemBuilder: (ctx, i) => _ProviderCard(state: configured[i]),
          );
        },
      ),
    );
  }

  void _showAddProviderSheet(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (_) => const _AddProviderSheet(),
    );
  }
}

// ── Provider card ─────────────────────────────────────────────────────────

class _ProviderCard extends StatelessWidget {
  final ProviderCredentialState state;
  const _ProviderCard({required this.state});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final def = state.definition;
    final connected = state.isConfigured && def.isEnabled;

    return Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(AppRadius.card),
        onTap: () => Navigator.push<void>(
          context,
          MaterialPageRoute(builder: (_) => ProviderDetailScreen(state: state)),
        ),
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: Row(
            children: [
              ProviderAvatar(
                providerId: def.id,
                providerName: def.displayName,
                size: 44,
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            def.displayName,
                            style: theme.textTheme.bodyLarge?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        if (def.isUserDefined) ...[
                          const SizedBox(width: AppSpacing.xs),
                          const StatusChip(
                            label: 'Custom',
                            kind: StatusChipKind.tertiary,
                          ),
                        ],
                        if (!def.isEnabled) ...[
                          const SizedBox(width: AppSpacing.xs),
                          const StatusChip(
                            label: 'Disabled',
                            kind: StatusChipKind.neutral,
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 3),
                    Row(
                      children: [
                        Semantics(
                          label: connected
                              ? 'Provider connected'
                              : 'Provider not connected',
                          child: Container(
                            width: 7,
                            height: 7,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: connected
                                  ? cs.primary
                                  : cs.outlineVariant,
                            ),
                          ),
                        ),
                        const SizedBox(width: AppSpacing.xs),
                        Flexible(
                          child: Text(
                            _statusText(state, def),
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: connected ? cs.onSurface : cs.outline,
                              fontWeight: connected
                                  ? FontWeight.w500
                                  : FontWeight.normal,
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              Icon(Icons.chevron_right_rounded, color: cs.outline, size: 20),
            ],
          ),
        ),
      ),
    );
  }

  String _statusText(ProviderCredentialState s, ProviderDefinition def) {
    if (!def.isEnabled) return 'Disabled';
    if (def.authType == AuthType.none && s.credentials.isEmpty) {
      return 'Connected (no auth required)';
    }
    final n = s.credentials.length;
    if (n == 0) return 'No credentials';
    return '$n credential${n == 1 ? '' : 's'}';
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// ADD PROVIDER SHEET
// ═══════════════════════════════════════════════════════════════════════════

class _AddProviderSheet extends StatelessWidget {
  const _AddProviderSheet();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    return Container(
      decoration: BoxDecoration(
        color: cs.surface,
        borderRadius: const BorderRadius.vertical(
          top: Radius.circular(AppRadius.sheet),
        ),
      ),
      padding: EdgeInsets.fromLTRB(
        AppSpacing.lg,
        0,
        AppSpacing.lg,
        AppSpacing.lg +
            MediaQuery.of(context).viewInsets.bottom +
            MediaQuery.of(context).viewPadding.bottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const DragHandle(),
          Text(
            'Add Provider',
            style: theme.textTheme.titleLarge?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            'Choose how you want to connect an AI provider.',
            style: theme.textTheme.bodySmall?.copyWith(color: cs.outline),
          ),
          const SizedBox(height: AppSpacing.lg),

          // Option 1 — built-in
          _AddProviderOption(
            icon: Icons.extension_outlined,
            color: cs.primary,
            title: 'Connect built-in provider',
            description:
                'OpenAI, Anthropic, Google Gemini, OpenRouter, '
                'Ollama, and 15+ more.',
            onTap: () {
              Navigator.pop(context);
              Navigator.push<void>(
                context,
                MaterialPageRoute(
                  builder: (_) => const ProviderDiscoveryScreen(),
                ),
              );
            },
          ),
          const SizedBox(height: AppSpacing.md),

          // Option 2 — custom
          _AddProviderOption(
            icon: Icons.settings_ethernet_rounded,
            color: cs.tertiary,
            title: 'Create custom provider',
            description:
                'Connect any OpenAI-compatible endpoint — '
                'self-hosted gateway, company API, or local server.',
            onTap: () {
              Navigator.pop(context);
              final credProvider = context.read<CredentialProvider>();
              showDialog<void>(
                context: context,
                builder: (_) =>
                    _CreateCustomProviderDialog(onCreated: credProvider.reload),
              );
            },
          ),
          const SizedBox(height: AppSpacing.sm),
        ],
      ),
    );
  }
}

class _AddProviderOption extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String title;
  final String description;
  final VoidCallback onTap;

  const _AddProviderOption({
    required this.icon,
    required this.color,
    required this.title,
    required this.description,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(AppRadius.card),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(AppSpacing.lg),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(AppRadius.card),
            border: Border.all(color: color.withAlpha(60)),
            color: color.withAlpha(8),
          ),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(AppSpacing.sm + 2),
                decoration: BoxDecoration(
                  color: color.withAlpha(24),
                  borderRadius: BorderRadius.circular(AppRadius.md),
                ),
                child: Icon(icon, size: 22, color: color),
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: theme.textTheme.bodyLarge?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      description,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: Theme.of(context).colorScheme.outline,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(
                Icons.chevron_right_rounded,
                color: Theme.of(context).colorScheme.outline,
                size: 20,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// PROVIDER DISCOVERY SCREEN
// ═══════════════════════════════════════════════════════════════════════════

enum _ProviderCat { all, direct, gateways, cloud, local }

extension _ProviderCatExt on _ProviderCat {
  String get label {
    switch (this) {
      case _ProviderCat.all:
        return 'All';
      case _ProviderCat.direct:
        return 'Direct';
      case _ProviderCat.gateways:
        return 'Gateways';
      case _ProviderCat.cloud:
        return 'Cloud';
      case _ProviderCat.local:
        return 'Local';
    }
  }
}

class ProviderDiscoveryScreen extends StatefulWidget {
  const ProviderDiscoveryScreen({super.key});

  @override
  State<ProviderDiscoveryScreen> createState() =>
      _ProviderDiscoveryScreenState();
}

class _ProviderDiscoveryScreenState extends State<ProviderDiscoveryScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabs;
  final _searchCtrl = TextEditingController();
  String _query = '';

  @override
  void initState() {
    super.initState();
    _tabs = TabController(length: _ProviderCat.values.length, vsync: this);
    _searchCtrl.addListener(
      () => setState(() => _query = _searchCtrl.text.trim().toLowerCase()),
    );
  }

  @override
  void dispose() {
    _tabs.dispose();
    _searchCtrl.dispose();
    super.dispose();
  }

  List<ProviderDefinition> _filtered(_ProviderCat cat) {
    var list = ProviderRegistry.builtInProviders;
    if (cat != _ProviderCat.all) {
      list = list.where((d) {
        switch (cat) {
          case _ProviderCat.direct:
            return d.type == ProviderType.direct &&
                d.id != 'azure_openai' &&
                d.id != 'bedrock' &&
                d.id != 'vertex_ai';
          case _ProviderCat.gateways:
            return d.type == ProviderType.gateway;
          case _ProviderCat.cloud:
            return d.id == 'azure_openai' ||
                d.id == 'bedrock' ||
                d.id == 'vertex_ai';
          case _ProviderCat.local:
            return d.type == ProviderType.local;
          default:
            return true;
        }
      }).toList();
    }
    if (_query.isNotEmpty) {
      list = list
          .where(
            (d) =>
                d.displayName.toLowerCase().contains(_query) ||
                d.id.toLowerCase().contains(_query),
          )
          .toList();
    }
    return list;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: CustomScrollView(
        slivers: [
          SliverAppBar(
            pinned: true,
            title: const Text('Connect Provider'),
            bottom: PreferredSize(
              preferredSize: const Size.fromHeight(100),
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(
                      AppSpacing.lg,
                      0,
                      AppSpacing.lg,
                      AppSpacing.sm,
                    ),
                    child: _SearchBar(
                      controller: _searchCtrl,
                      hint: 'Search providers…',
                      query: _query,
                      onClear: () {
                        _searchCtrl.clear();
                        setState(() => _query = '');
                      },
                    ),
                  ),
                  TabBar(
                    controller: _tabs,
                    isScrollable: true,
                    tabAlignment: TabAlignment.start,
                    tabs: _ProviderCat.values
                        .map((c) => Tab(text: c.label))
                        .toList(),
                  ),
                ],
              ),
            ),
          ),
          SliverFillRemaining(
            child: TabBarView(
              controller: _tabs,
              children: _ProviderCat.values
                  .map(
                    (cat) => _ProviderDiscoveryList(
                      providers: _filtered(cat),
                      query: _query,
                    ),
                  )
                  .toList(),
            ),
          ),
        ],
      ),
    );
  }
}

class _ProviderDiscoveryList extends StatelessWidget {
  final List<ProviderDefinition> providers;
  final String query;
  const _ProviderDiscoveryList({required this.providers, required this.query});

  @override
  Widget build(BuildContext context) {
    if (providers.isEmpty) {
      return EmptyState(
        icon: Icons.search_off_rounded,
        title: query.isNotEmpty
            ? 'No providers matching "$query"'
            : 'No providers in this category',
      );
    }

    return ListView.separated(
      padding: const EdgeInsets.all(AppSpacing.lg),
      itemCount: providers.length,
      separatorBuilder: (_, _) => const SizedBox(height: AppSpacing.sm),
      itemBuilder: (ctx, i) => _DiscoveryTile(definition: providers[i]),
    );
  }
}

class _DiscoveryTile extends StatelessWidget {
  final ProviderDefinition definition;
  const _DiscoveryTile({required this.definition});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final def = definition;
    final credProv = context.watch<CredentialProvider>();
    final isConfigured = credProv.stateFor(def.id)?.isConfigured ?? false;

    return Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(AppRadius.card),
        onTap: () async {
          await credProv.reload();
          if (!context.mounted) return;
          final freshState =
              credProv.stateFor(def.id) ??
              ProviderCredentialState(definition: def, credentials: const []);
          Navigator.push<void>(
            context,
            MaterialPageRoute(
              builder: (_) => ProviderDetailScreen(state: freshState),
            ),
          );
        },
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.md),
          child: Row(
            children: [
              ProviderAvatar(
                providerId: def.id,
                providerName: def.displayName,
                size: 42,
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      def.displayName,
                      style: theme.textTheme.bodyLarge?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Wrap(
                      spacing: AppSpacing.xs,
                      runSpacing: 2,
                      children: [
                        StatusChip(
                          label: _typeLabel(def),
                          kind: StatusChipKind.neutral,
                        ),
                        if (def.authType == AuthType.none)
                          const StatusChip(
                            label: 'No auth',
                            kind: StatusChipKind.success,
                          ),
                        if (isConfigured)
                          const StatusChip(
                            label: 'Configured',
                            kind: StatusChipKind.primary,
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              Icon(Icons.chevron_right_rounded, color: cs.outline, size: 20),
            ],
          ),
        ),
      ),
    );
  }

  String _typeLabel(ProviderDefinition d) {
    if (d.id == 'azure_openai' || d.id == 'bedrock' || d.id == 'vertex_ai') {
      return 'Cloud';
    }
    switch (d.type) {
      case ProviderType.direct:
        return 'Direct';
      case ProviderType.gateway:
        return 'Gateway';
      case ProviderType.local:
        return 'Local';
      case ProviderType.custom:
        return 'Custom';
    }
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// PROVIDER DETAIL SCREEN
// ═══════════════════════════════════════════════════════════════════════════

class ProviderDetailScreen extends StatelessWidget {
  final ProviderCredentialState state;
  const ProviderDetailScreen({super.key, required this.state});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final def = state.definition;
    final accent = ProviderColors.forId(def.id);

    return Scaffold(
      body: CustomScrollView(
        slivers: [
          SliverAppBar(
            expandedHeight: 120,
            pinned: true,
            actions: [
              // Provider Guide button
              IconButton(
                icon: const Icon(Icons.menu_book_rounded),
                tooltip: 'Provider guide',
                onPressed: () => _showProviderGuide(context, def),
              ),
              IconButton(
                icon: const Icon(Icons.refresh_rounded),
                tooltip: 'Refresh models',
                onPressed: () => _refreshModels(context, def),
              ),
              if (def.isUserDefined)
                IconButton(
                  icon: const Icon(Icons.delete_outline_rounded),
                  tooltip: 'Delete provider',
                  color: cs.error,
                  onPressed: () => _confirmDelete(context, def),
                ),
              const SizedBox(width: AppSpacing.xs),
            ],
            flexibleSpace: FlexibleSpaceBar(
              titlePadding: const EdgeInsets.fromLTRB(
                AppSpacing.lg,
                0,
                AppSpacing.lg,
                AppSpacing.lg,
              ),
              title: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ProviderAvatar(
                    providerId: def.id,
                    providerName: def.displayName,
                    size: 22,
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Flexible(
                    child: Text(
                      def.displayName,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: cs.onSurface,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
              background: Container(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [accent.withAlpha(24), cs.surface],
                  ),
                ),
              ),
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.lg,
              AppSpacing.sm,
              AppSpacing.lg,
              AppSpacing.xxxl,
            ),
            sliver: Consumer<CredentialProvider>(
              builder: (context, credProv, _) {
                final current = credProv.stateFor(def.id) ?? state;
                final cDef = current.definition;

                return SliverList(
                  delegate: SliverChildListDelegate([
                    // ── Info card ────────────────────────────────────────
                    _InfoCard(def: cDef),
                    const SizedBox(height: AppSpacing.md),

                    // ── Enable/disable (built-ins only) ──────────────────
                    if (!cDef.isUserDefined) ...[
                      _DetailCard(
                        title: 'Provider status',
                        child: SwitchListTile(
                          value: cDef.isEnabled,
                          title: Text(
                            cDef.isEnabled ? 'Enabled' : 'Disabled',
                            style: theme.textTheme.bodyMedium?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          subtitle: Text(
                            'Disabled providers are hidden from the model picker.',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: cs.outline,
                            ),
                          ),
                          contentPadding: EdgeInsets.zero,
                          onChanged: (v) =>
                              credProv.setProviderEnabled(cDef.id, v),
                        ),
                      ),
                      const SizedBox(height: AppSpacing.md),
                    ],

                    // ── Credentials ──────────────────────────────────────
                    _DetailCard(
                      title: 'Credentials',
                      trailing: cDef.authType != AuthType.none
                          ? TextButton.icon(
                              icon: const Icon(Icons.add_rounded, size: 16),
                              label: const Text('Add'),
                              onPressed: () =>
                                  _showAddCredential(context, cDef),
                            )
                          : null,
                      child: current.credentials.isEmpty
                          ? Padding(
                              padding: const EdgeInsets.symmetric(
                                vertical: AppSpacing.lg,
                              ),
                              child: EmptyState(
                                icon: cDef.authType == AuthType.none
                                    ? Icons.lock_open_rounded
                                    : Icons.key_off_rounded,
                                title: cDef.authType == AuthType.none
                                    ? 'No credentials required'
                                    : 'No credentials yet',
                                description: cDef.authType == AuthType.none
                                    ? 'This provider connects without an API key.'
                                    : 'Tap Add to create your first credential.',
                              ),
                            )
                          : Column(
                              children: current.credentials
                                  .map(
                                    (c) => _CredentialCard(
                                      credential: c,
                                      providerId: cDef.id,
                                    ),
                                  )
                                  .toList(),
                            ),
                    ),
                    const SizedBox(height: AppSpacing.md),

                    // ── Models ───────────────────────────────────────────
                    _DetailCard(
                      title: 'Models',
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (cDef.supportsModelDiscovery)
                            _DiscoverModelsButton(providerId: cDef.id),
                          if (cDef.supportsManualModels) ...[
                            if (cDef.supportsModelDiscovery)
                              const SizedBox(width: AppSpacing.xs),
                            TextButton.icon(
                              icon: const Icon(Icons.add_rounded, size: 16),
                              label: const Text('Add manually'),
                              onPressed: () =>
                                  _showAddManualModel(context, cDef),
                            ),
                          ],
                        ],
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Icon(
                                cDef.supportsModelDiscovery
                                    ? Icons.sync_rounded
                                    : Icons.edit_note_rounded,
                                size: 14,
                                color: cs.outline,
                              ),
                              const SizedBox(width: 6),
                              Flexible(
                                child: Text(
                                  cDef.supportsModelDiscovery
                                      ? 'Automatic model discovery enabled. Use refresh to update.'
                                      : 'No automatic discovery. Add models manually.',
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: cs.outline,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: AppSpacing.md),
                          _ProviderModelsSection(providerId: cDef.id),
                        ],
                      ),
                    ),
                  ]),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _refreshModels(
    BuildContext context,
    ProviderDefinition def,
  ) async {
    final catalog = context.read<ModelCatalogProvider>();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Refreshing models for ${def.displayName}…')),
    );
    await catalog.refreshProvider(def.id);
    if (!context.mounted) return;

    // Report the real outcome — refreshProvider stores failures on the
    // provider group instead of throwing.
    final groupError = catalog.groupErrorMessage(def.id);
    if (groupError != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Refresh failed for ${def.displayName}: $groupError'),
        ),
      );
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Models refreshed for ${def.displayName}')),
      );
    }
  }

  void _showAddCredential(BuildContext context, ProviderDefinition def) {
    showDialog<void>(
      context: context,
      builder: (_) =>
          _AddCredentialDialog(providerId: def.id, authType: def.authType),
    );
  }

  void _showAddManualModel(BuildContext context, ProviderDefinition def) {
    showDialog<void>(
      context: context,
      builder: (_) => _AddManualModelDialog(providerId: def.id),
    );
  }

  void _showProviderGuide(BuildContext context, ProviderDefinition def) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (_) => ProviderGuideSheet(definition: def),
    );
  }

  Future<void> _confirmDelete(
    BuildContext context,
    ProviderDefinition def,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: Text('Delete ${def.displayName}?'),
        content: const Text(
          'This removes the provider, its credentials, and its models. '
          'Historical messages remain intact.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.error,
            ),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed == true && context.mounted) {
      await CustomProviderService.instance.deleteProvider(def.id);
      await context.read<CredentialProvider>().reload();
      if (context.mounted) Navigator.pop(context);
    }
  }
}

// ── Provider info card ─────────────────────────────────────────────────────

class _InfoCard extends StatelessWidget {
  final ProviderDefinition def;
  const _InfoCard({required this.def});

  /// Providers that allow base URL editing from the UI.
  static bool _isUrlEditable(ProviderDefinition d) =>
      d.isUserDefined || d.id == 'litellm' || d.id == 'azure_openai';

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    return Container(
      decoration: BoxDecoration(
        color: cs.surfaceContainerHighest.withAlpha(60),
        borderRadius: BorderRadius.circular(AppRadius.card),
        border: Border.all(color: cs.outlineVariant.withAlpha(80)),
      ),
      padding: const EdgeInsets.all(AppSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: _InfoRowItem(label: 'Base URL', value: def.baseUrl),
              ),
              if (_isUrlEditable(def))
                Tooltip(
                  message: 'Edit base URL',
                  child: InkWell(
                    borderRadius: BorderRadius.circular(AppRadius.sm),
                    onTap: () => _showEditBaseUrlDialog(context, def),
                    child: Padding(
                      padding: const EdgeInsets.all(AppSpacing.xs),
                      child: Icon(
                        Icons.edit_outlined,
                        size: 16,
                        color: cs.primary,
                      ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          Row(
            children: [
              Expanded(
                child: _InfoRowItem(
                  label: 'Type',
                  value: def.isUserDefined ? 'Custom' : def.type.name,
                ),
              ),
              Expanded(
                child: _InfoRowItem(
                  label: 'Authentication',
                  value: def.authType.name,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  void _showEditBaseUrlDialog(BuildContext context, ProviderDefinition def) {
    showDialog<void>(
      context: context,
      builder: (_) => _EditBaseUrlDialog(def: def),
    );
  }
}

// ── Edit base URL dialog ───────────────────────────────────────────────────

class _EditBaseUrlDialog extends StatefulWidget {
  final ProviderDefinition def;
  const _EditBaseUrlDialog({required this.def});

  @override
  State<_EditBaseUrlDialog> createState() => _EditBaseUrlDialogState();
}

class _EditBaseUrlDialogState extends State<_EditBaseUrlDialog> {
  late final TextEditingController _ctrl;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _ctrl = TextEditingController(text: widget.def.baseUrl);
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final isBuiltIn = !widget.def.isUserDefined;

    return Dialog(
      insetPadding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.xxl,
        vertical: AppSpacing.xxxl,
      ),
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.xxl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(AppSpacing.sm),
                  decoration: BoxDecoration(
                    color: cs.primaryContainer,
                    borderRadius: BorderRadius.circular(AppRadius.sm),
                  ),
                  child: Icon(
                    Icons.link_rounded,
                    size: 18,
                    color: cs.onPrimaryContainer,
                  ),
                ),
                const SizedBox(width: AppSpacing.md),
                Expanded(
                  child: Text(
                    'Edit Base URL',
                    style: theme.textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.sm),
            Text(
              isBuiltIn
                  ? 'Override the default base URL for ${widget.def.displayName}. '
                        'The change takes effect on the next app restart.'
                  : 'Update the base URL for ${widget.def.displayName}. '
                        'The change takes effect immediately.',
              style: theme.textTheme.bodySmall?.copyWith(color: cs.outline),
            ),
            const SizedBox(height: AppSpacing.xl),
            AppTextField(
              controller: _ctrl,
              label: 'Base URL',
              hint: 'https://api.example.com/v1',
              prefixIcon: Icons.link_rounded,
              keyboardType: TextInputType.url,
              textInputAction: TextInputAction.done,
            ),
            if (_error != null) ...[
              const SizedBox(height: AppSpacing.md),
              InlineError(_error!),
            ],
            const SizedBox(height: AppSpacing.xl),
            DialogActions(
              confirmLabel: 'Save',
              loading: _saving,
              onCancel: () => Navigator.pop(context),
              onConfirm: () => _save(context),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _save(BuildContext context) async {
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await CustomProviderService.instance.updateProviderBaseUrl(
        widget.def.id,
        _ctrl.text,
      );
      await context.read<CredentialProvider>().reload();
      if (context.mounted) {
        Navigator.pop(context);
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('Base URL updated.')));
      }
    } catch (e) {
      setState(() {
        _saving = false;
        _error = e.toString().replaceFirst('Exception: ', '');
      });
    }
  }
}

// ── Provider info row item ─────────────────────────────────────────────────

class _InfoRowItem extends StatelessWidget {
  final String label;
  final String value;
  const _InfoRowItem({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label.toUpperCase(),
          style: TextStyle(
            fontSize: 10,
            fontWeight: FontWeight.w700,
            color: cs.outline,
            letterSpacing: 0.8,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          value,
          style: Theme.of(
            context,
          ).textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w500),
          overflow: TextOverflow.ellipsis,
        ),
      ],
    );
  }
}

// ── Detail card ────────────────────────────────────────────────────────────

class _DetailCard extends StatelessWidget {
  final String title;
  final Widget? trailing;
  final Widget child;
  const _DetailCard({required this.title, this.trailing, required this.child});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text(
                  title,
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const Spacer(),
                ?trailing,
              ],
            ),
            const SizedBox(height: AppSpacing.md),
            child,
          ],
        ),
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// CREDENTIAL CARD
// ═══════════════════════════════════════════════════════════════════════════

class _CredentialCard extends StatefulWidget {
  final CredentialMetadata credential;
  final String providerId;
  const _CredentialCard({required this.credential, required this.providerId});

  @override
  State<_CredentialCard> createState() => _CredentialCardState();
}

class _CredentialCardState extends State<_CredentialCard> {
  bool _testing = false;
  String? _testResult;
  bool _testSuccess = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final cred = widget.credential;

    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.md),
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(AppRadius.card),
          border: Border.all(
            color: cred.isEnabled
                ? cs.outlineVariant.withAlpha(100)
                : cs.outlineVariant.withAlpha(40),
          ),
          color: cred.isEnabled
              ? cs.surface
              : cs.surfaceContainerHighest.withAlpha(40),
        ),
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Header row
            Row(
              children: [
                Icon(
                  Icons.key_rounded,
                  size: 16,
                  color: cred.isEnabled ? cs.primary : cs.outline,
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Text(
                    cred.displayName,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: cred.isEnabled ? cs.onSurface : cs.outline,
                    ),
                  ),
                ),
                if (cred.isDefault) ...[
                  const StatusChip(
                    label: 'Default',
                    kind: StatusChipKind.primary,
                  ),
                  const SizedBox(width: AppSpacing.sm),
                ],
                Switch(
                  value: cred.isEnabled,
                  onChanged: (v) => context
                      .read<CredentialProvider>()
                      .setEnabled(cred.credentialId, v),
                ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.only(left: 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    cred.credentialType.name,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: cs.outline,
                    ),
                  ),
                  if (cred.lastUsedAt != null)
                    Text(
                      'Last used ${_fmt(cred.lastUsedAt!)}',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: cs.outline,
                        fontSize: 11,
                      ),
                    ),
                ],
              ),
            ),

            // Test result
            if (_testResult != null)
              AnimatedOpacity(
                opacity: 1,
                duration: const Duration(milliseconds: 200),
                child: Padding(
                  padding: const EdgeInsets.only(top: AppSpacing.sm),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.md,
                      vertical: AppSpacing.sm,
                    ),
                    decoration: BoxDecoration(
                      color: _testSuccess
                          ? Colors.green.withAlpha(18)
                          : cs.errorContainer.withAlpha(60),
                      borderRadius: BorderRadius.circular(AppRadius.sm),
                      border: Border.all(
                        color: _testSuccess
                            ? Colors.green.withAlpha(80)
                            : cs.error.withAlpha(80),
                      ),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          _testSuccess
                              ? Icons.check_circle_outline_rounded
                              : Icons.error_outline_rounded,
                          size: 14,
                          color: _testSuccess
                              ? Colors.green.shade700
                              : cs.error,
                        ),
                        const SizedBox(width: AppSpacing.sm),
                        Flexible(
                          child: Text(
                            _testResult!,
                            style: TextStyle(
                              fontSize: 12,
                              color: _testSuccess
                                  ? Colors.green.shade700
                                  : cs.error,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),

            // Actions
            const SizedBox(height: AppSpacing.sm),
            Row(
              children: [
                if (!cred.isDefault)
                  _ActionButton(
                    icon: Icons.star_outline_rounded,
                    label: 'Set default',
                    onPressed: () => context
                        .read<CredentialProvider>()
                        .setDefault(widget.providerId, cred.credentialId),
                  ),
                if (!cred.isDefault) const SizedBox(width: AppSpacing.sm),
                _ActionButton(
                  icon: Icons.wifi_tethering_rounded,
                  label: 'Test',
                  loading: _testing,
                  onPressed: _testing ? null : () => _test(context),
                ),
                const Spacer(),
                // Overflow: Rename + Update Key + Delete
                PopupMenuButton<String>(
                  icon: Icon(
                    Icons.more_vert_rounded,
                    size: 18,
                    color: cs.onSurfaceVariant,
                  ),
                  tooltip: 'More actions',
                  itemBuilder: (ctx) => [
                    const PopupMenuItem(
                      value: 'rename',
                      child: ListTile(
                        leading: Icon(Icons.edit_outlined, size: 16),
                        title: Text('Rename'),
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                      ),
                    ),
                    const PopupMenuItem(
                      value: 'update_key',
                      child: ListTile(
                        leading: Icon(Icons.lock_reset_rounded, size: 16),
                        title: Text('Update key'),
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                      ),
                    ),
                    const PopupMenuDivider(),
                    PopupMenuItem(
                      value: 'delete',
                      child: ListTile(
                        leading: Icon(
                          Icons.delete_outline_rounded,
                          size: 16,
                          color: cs.error,
                        ),
                        title: Text(
                          'Delete',
                          style: TextStyle(color: cs.error),
                        ),
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                      ),
                    ),
                  ],
                  onSelected: (action) {
                    switch (action) {
                      case 'rename':
                        _showRenameDialog(context);
                      case 'update_key':
                        _showUpdateKeyDialog(context);
                      case 'delete':
                        _confirmDelete(context);
                    }
                  },
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _test(BuildContext context) async {
    setState(() {
      _testing = true;
      _testResult = null;
    });
    final result = await context.read<CredentialProvider>().testCredential(
      widget.credential.credentialId,
    );
    if (mounted) {
      setState(() {
        _testing = false;
        _testResult = result.message;
        _testSuccess = result.success;
      });
    }
  }

  Future<void> _showRenameDialog(BuildContext context) async {
    final ctrl = TextEditingController(text: widget.credential.displayName);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Rename credential'),
        content: AppTextField(
          controller: ctrl,
          label: 'Display name',
          prefixIcon: Icons.label_outline_rounded,
          textInputAction: TextInputAction.done,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (confirmed == true && ctrl.text.trim().isNotEmpty && context.mounted) {
      await context.read<CredentialProvider>().updateDisplayName(
        widget.credential.credentialId,
        ctrl.text.trim(),
      );
    }
  }

  Future<void> _showUpdateKeyDialog(BuildContext context) async {
    final ctrl = TextEditingController();
    bool obscure = true;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx2, setDialogState) => AlertDialog(
          title: const Text('Update API key'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Enter the new secret for "${widget.credential.displayName}".',
                style: Theme.of(ctx2).textTheme.bodySmall?.copyWith(
                  color: Theme.of(ctx2).colorScheme.outline,
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              AppTextField(
                controller: ctrl,
                label: 'New API key / secret',
                prefixIcon: Icons.lock_outline_rounded,
                obscureText: obscure,
                textInputAction: TextInputAction.done,
                suffixIcon: IconButton(
                  icon: Icon(
                    obscure
                        ? Icons.visibility_outlined
                        : Icons.visibility_off_outlined,
                    size: 18,
                  ),
                  onPressed: () => setDialogState(() => obscure = !obscure),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Update'),
            ),
          ],
        ),
      ),
    );
    if (confirmed == true && ctrl.text.trim().isNotEmpty && context.mounted) {
      await context.read<CredentialProvider>().updateSecret(
        widget.credential.credentialId,
        ctrl.text.trim(),
      );
      if (context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('API key updated.')));
      }
    }
  }

  Future<void> _confirmDelete(BuildContext context) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Delete credential?'),
        content: Text(
          'Delete "${widget.credential.displayName}"? This cannot be undone.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.error,
            ),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok == true && context.mounted) {
      await context.read<CredentialProvider>().deleteCredential(
        widget.credential.credentialId,
      );
    }
  }

  String _fmt(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}'
      '-${d.day.toString().padLeft(2, '0')}';
}

// ── Manual models section ──────────────────────────────────────────────────

// ── Provider models section ────────────────────────────────────────────────
// Shows discovered (dynamic) models AND manually-added models for a provider.
// Listens to ModelCatalogProvider so it refreshes live after discovery.

class _ProviderModelsSection extends StatelessWidget {
  final String providerId;
  const _ProviderModelsSection({required this.providerId});

  @override
  Widget build(BuildContext context) {
    // Watch so the list rebuilds automatically after Discover completes.
    final catalog = context.watch<ModelCatalogProvider>();
    final group = catalog.groups
        .where((g) => g.definition.id == providerId)
        .firstOrNull;

    final allModels = (group?.models ?? [])
        .where((m) => m.availability != ModelAvailability.unavailable)
        .toList();

    final dynamic_ = allModels
        .where(
          (m) =>
              m.discoverySource == ModelDiscoverySource.dynamic ||
              m.discoverySource == ModelDiscoverySource.cached,
        )
        .toList();
    final manual = allModels
        .where((m) => m.discoverySource == ModelDiscoverySource.manual)
        .toList();

    if (dynamic_.isEmpty && manual.isEmpty) return const SizedBox.shrink();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (dynamic_.isNotEmpty) ...[
          _ModelSubSection(
            label: 'Discovered models',
            models: dynamic_,
            providerId: providerId,
            showDelete: false,
          ),
          if (manual.isNotEmpty) const SizedBox(height: AppSpacing.md),
        ],
        if (manual.isNotEmpty)
          _ModelSubSection(
            label: 'Manual models',
            models: manual,
            providerId: providerId,
            showDelete: true,
          ),
      ],
    );
  }
}

class _ModelSubSection extends StatelessWidget {
  final String label;
  final List<ModelInfo> models;
  final String providerId;
  final bool showDelete;

  const _ModelSubSection({
    required this.label,
    required this.models,
    required this.providerId,
    required this.showDelete,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionLabel(label),
        Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(AppRadius.item),
            border: Border.all(color: cs.outlineVariant.withAlpha(80)),
          ),
          child: Column(
            children: [
              for (int i = 0; i < models.length; i++) ...[
                if (i > 0)
                  Divider(
                    height: 1,
                    indent: AppSpacing.lg,
                    color: cs.outlineVariant.withAlpha(60),
                  ),
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.md,
                    vertical: AppSpacing.sm + 2,
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.smart_toy_outlined,
                        size: 16,
                        color: cs.outline,
                      ),
                      const SizedBox(width: AppSpacing.sm),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              models[i].displayName,
                              style: theme.textTheme.bodyMedium?.copyWith(
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                            Text(
                              models[i].modelId,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: cs.outline,
                                fontFamily: 'monospace',
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (models[i].contextWindow != null) ...[
                        const SizedBox(width: AppSpacing.xs),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: cs.secondaryContainer,
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            _fmtCtx(models[i].contextWindow!),
                            style: TextStyle(
                              fontSize: 10,
                              color: cs.onSecondaryContainer,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                      ],
                      if (showDelete) ...[
                        const SizedBox(width: AppSpacing.xs),
                        IconButton(
                          icon: const Icon(
                            Icons.delete_outline_rounded,
                            size: 20,
                          ),
                          color: cs.error,
                          tooltip: 'Remove model',
                          onPressed: () => _confirmRemoveModel(
                            context,
                            providerId,
                            models[i],
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  String _fmtCtx(int n) {
    if (n >= 1000000) return '${(n / 1000000).toStringAsFixed(1)}M ctx';
    if (n >= 1000) return '${(n / 1000).toStringAsFixed(0)}k ctx';
    return '$n ctx';
  }

  Future<void> _confirmRemoveModel(
    BuildContext context,
    String providerId,
    ModelInfo model,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Remove model?'),
        content: Text(
          '"${model.displayName}" will be removed from this provider. '
          'It can be re-added manually at any time.',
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
      await ModelCatalogService.instance.deleteManualModel(
        providerId,
        model.modelId,
      );
      if (context.mounted) {
        context.read<ModelCatalogProvider>().refreshProvider(providerId);
      }
    }
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// CHAT SETTINGS SCREEN (Fallback + generation defaults)
// ═══════════════════════════════════════════════════════════════════════════

class ChatSettingsScreen extends StatelessWidget {
  const ChatSettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Chat')),
      body: ListView(
        padding: const EdgeInsets.all(AppSpacing.lg),
        children: const [_FallbackSection()],
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// FALLBACK SECTION
// ═══════════════════════════════════════════════════════════════════════════

class _FallbackSection extends StatefulWidget {
  const _FallbackSection();

  @override
  State<_FallbackSection> createState() => _FallbackSectionState();
}

class _FallbackSectionState extends State<_FallbackSection> {
  FallbackConfig _config = const FallbackConfig();
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final c = await FallbackService.instance.load();
    if (mounted) {
      setState(() {
        _config = c;
        _loading = false;
      });
    }
  }

  Future<void> _save(FallbackConfig updated) async {
    await FallbackService.instance.save(updated);
    setState(() => _config = updated);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    if (_loading) return const LoadingRow('Loading fallback settings…');

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Automatic Fallback',
          style: theme.textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: AppSpacing.xs),
        Text(
          'When enabled, a failed request on the primary model is '
          'automatically retried on the fallback model.',
          style: theme.textTheme.bodySmall?.copyWith(color: cs.outline),
        ),
        const SizedBox(height: AppSpacing.lg),

        // Toggle
        Card(
          child: SwitchListTile(
            value: _config.enabled,
            title: Text(
              _config.enabled ? 'Fallback enabled' : 'Fallback disabled',
              style: theme.textTheme.bodyMedium?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
            contentPadding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.lg,
              vertical: AppSpacing.xs,
            ),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AppRadius.card),
            ),
            onChanged: (v) => _save(_config.copyWith(enabled: v)),
          ),
        ),

        // Pickers (only when enabled)
        AnimatedCrossFade(
          firstChild: const SizedBox.shrink(),
          secondChild: _FallbackPickers(config: _config, onSave: _save),
          crossFadeState: _config.enabled
              ? CrossFadeState.showSecond
              : CrossFadeState.showFirst,
          duration: const Duration(milliseconds: 240),
        ),
      ],
    );
  }
}

class _FallbackPickers extends StatelessWidget {
  final FallbackConfig config;
  final ValueChanged<FallbackConfig> onSave;
  const _FallbackPickers({required this.config, required this.onSave});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final allModels = context.watch<ModelCatalogProvider>().allModels;

    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Primary model
          Text(
            'Primary model',
            style: theme.textTheme.labelMedium?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: AppSpacing.xs),
          _FallbackModelDropdown(
            label: 'Primary model',
            value:
                config.primaryProviderId != null &&
                    config.primaryModelId != null
                ? '${config.primaryProviderId}::${config.primaryModelId}'
                : null,
            models: allModels,
            onChanged: (m) => onSave(
              config.copyWith(
                primaryProviderId: m?.providerId,
                primaryModelId: m?.modelId,
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.lg),

          // Fallback model
          Text(
            'Fallback model',
            style: theme.textTheme.labelMedium?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: AppSpacing.xs),
          _FallbackModelDropdown(
            label: 'Fallback model',
            value:
                config.fallbackProviderId != null &&
                    config.fallbackModelId != null
                ? '${config.fallbackProviderId}::${config.fallbackModelId}'
                : null,
            models: allModels,
            onChanged: (m) => onSave(
              config.copyWith(
                fallbackProviderId: m?.providerId,
                fallbackModelId: m?.modelId,
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.md),

          // Info note
          Container(
            padding: const EdgeInsets.all(AppSpacing.md),
            decoration: BoxDecoration(
              color: cs.primary.withAlpha(12),
              borderRadius: BorderRadius.circular(AppRadius.item),
              border: Border.all(color: cs.primary.withAlpha(40)),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.info_outline_rounded, size: 14, color: cs.primary),
                const SizedBox(width: AppSpacing.sm),
                Flexible(
                  child: Text(
                    'Cancellation and context-overflow errors do not trigger fallback.',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: cs.onSurface.withAlpha(200),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _FallbackModelDropdown extends StatelessWidget {
  final String label;
  final String? value;
  final List<ModelInfo> models;
  final ValueChanged<ModelInfo?> onChanged;

  const _FallbackModelDropdown({
    required this.label,
    required this.value,
    required this.models,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return DropdownButtonFormField<String>(
      value: value,
      decoration: InputDecoration(
        labelText: label,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppRadius.input),
        ),
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(
          vertical: AppSpacing.md,
          horizontal: AppSpacing.md,
        ),
      ),
      borderRadius: BorderRadius.circular(AppRadius.card),
      isExpanded: true,
      hint: const Text('Select a model'),
      items: models
          .map(
            (m) => DropdownMenuItem(
              value: m.compoundKey,
              child: Text(
                '${m.displayName}  ·  ${m.providerId}',
                overflow: TextOverflow.ellipsis,
              ),
            ),
          )
          .toList(),
      onChanged: (key) {
        if (key == null) {
          onChanged(null);
          return;
        }
        onChanged(models.where((m) => m.compoundKey == key).firstOrNull);
      },
    );
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// DATA SCREEN (export / import)
// ═══════════════════════════════════════════════════════════════════════════

class DataScreen extends StatelessWidget {
  const DataScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    return Scaffold(
      appBar: AppBar(title: const Text('Data')),
      body: ListView(
        padding: const EdgeInsets.all(AppSpacing.lg),
        children: [
          Text(
            'Export & Import',
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            'Conversations are exported as JSON files.',
            style: theme.textTheme.bodySmall?.copyWith(color: cs.outline),
          ),
          const SizedBox(height: AppSpacing.xl),

          // Security notice
          Container(
            padding: const EdgeInsets.all(AppSpacing.md),
            decoration: BoxDecoration(
              color: cs.primary.withAlpha(12),
              borderRadius: BorderRadius.circular(AppRadius.item),
              border: Border.all(color: cs.primary.withAlpha(40)),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.shield_outlined, size: 16, color: cs.primary),
                const SizedBox(width: AppSpacing.sm),
                Flexible(
                  child: Text(
                    'API keys are never included in exports. '
                    'Credential secrets are stored securely on-device only.',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: cs.onSurface.withAlpha(200),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.xl),

          // Export button
          Card(
            child: InkWell(
              borderRadius: BorderRadius.circular(AppRadius.card),
              onTap: () => _export(context),
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.lg),
                child: Row(
                  children: [
                    Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        color: cs.primaryContainer,
                        borderRadius: BorderRadius.circular(AppRadius.md),
                      ),
                      alignment: Alignment.center,
                      child: Icon(
                        Icons.upload_file_rounded,
                        color: cs.onPrimaryContainer,
                      ),
                    ),
                    const SizedBox(width: AppSpacing.md),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Export conversation',
                            style: theme.textTheme.bodyLarge?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          Text(
                            'Share the current conversation as JSON',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: cs.outline,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Icon(Icons.chevron_right_rounded, color: cs.outline),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.sm),

          // Import button
          Card(
            child: InkWell(
              borderRadius: BorderRadius.circular(AppRadius.card),
              onTap: () => _import(context),
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.lg),
                child: Row(
                  children: [
                    Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        color: cs.secondaryContainer,
                        borderRadius: BorderRadius.circular(AppRadius.md),
                      ),
                      alignment: Alignment.center,
                      child: Icon(
                        Icons.download_for_offline_rounded,
                        color: cs.onSecondaryContainer,
                      ),
                    ),
                    const SizedBox(width: AppSpacing.md),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Import conversations',
                            style: theme.textTheme.bodyLarge?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          Text(
                            'Load a previously exported JSON file',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: cs.outline,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Icon(Icons.chevron_right_rounded, color: cs.outline),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _export(BuildContext context) async {
    final chat = context.read<ChatProvider>();
    if (chat.messages.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Nothing to export — conversation is empty.'),
        ),
      );
      return;
    }
    try {
      await ExportImportService.instance.exportConversation(
        chat.conversation!,
        chat.messages.toList(),
      );
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Export failed: $e')));
    }
  }

  Future<void> _import(BuildContext context) async {
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['json'],
        withData: true,
      );
      if (result == null || result.files.isEmpty) return;
      final bytes = result.files.first.bytes;
      if (bytes == null) return;
      final json = String.fromCharCodes(bytes);
      if (!context.mounted) return;
      await ExportImportService.instance.importConversation(json);
      await context.read<ChatProvider>().reload();
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Conversation imported successfully.')),
      );
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Import failed: $e')));
    }
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// ABOUT SCREEN
// ═══════════════════════════════════════════════════════════════════════════

class AboutScreen extends StatelessWidget {
  const AboutScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    return Scaffold(
      appBar: AppBar(title: const Text('About')),
      body: ListView(
        padding: const EdgeInsets.all(AppSpacing.lg),
        children: [
          Center(
            child: Column(
              children: [
                const SizedBox(height: AppSpacing.xl),
                Container(
                  width: 80,
                  height: 80,
                  decoration: BoxDecoration(
                    color: cs.primaryContainer,
                    borderRadius: BorderRadius.circular(AppRadius.card + 4),
                  ),
                  alignment: Alignment.center,
                  child: Icon(
                    Icons.auto_awesome_rounded,
                    size: 40,
                    color: cs.primary,
                  ),
                ),
                const SizedBox(height: AppSpacing.lg),
                Text(
                  'ChattyBot',
                  style: theme.textTheme.headlineMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.5,
                  ),
                ),
                const SizedBox(height: AppSpacing.xs),
                Text(
                  'Version 2.0.0',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: cs.outline,
                  ),
                ),
                const SizedBox(height: AppSpacing.xs),
                Text(
                  'Personal multi-provider AI workspace',
                  style: theme.textTheme.bodySmall?.copyWith(color: cs.outline),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: AppSpacing.xxxl),
              ],
            ),
          ),

          // Features list
          Card(
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.lg),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Features',
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.md),
                  for (final f in [
                    '21+ AI providers supported',
                    'Custom OpenAI-compatible endpoints',
                    'Multiple credentials per provider',
                    'Model discovery and favorites',
                    'Streaming with cancellation',
                    'Automatic fallback routing',
                    'Per-message request snapshots',
                    'Export and import conversations',
                    'Local providers (Ollama, LM Studio, vLLM)',
                    'Dark and light themes',
                  ])
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 3),
                      child: Row(
                        children: [
                          Icon(
                            Icons.check_rounded,
                            size: 16,
                            color: cs.primary,
                          ),
                          const SizedBox(width: AppSpacing.sm),
                          Expanded(
                            child: Text(f, style: theme.textTheme.bodySmall),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// CREATE CUSTOM PROVIDER DIALOG
// ═══════════════════════════════════════════════════════════════════════════

class _CreateCustomProviderDialog extends StatefulWidget {
  final VoidCallback onCreated;
  const _CreateCustomProviderDialog({required this.onCreated});

  @override
  State<_CreateCustomProviderDialog> createState() =>
      _CreateCustomProviderDialogState();
}

class _CreateCustomProviderDialogState
    extends State<_CreateCustomProviderDialog> {
  final _nameCtrl = TextEditingController();
  final _urlCtrl = TextEditingController(text: 'http://localhost:8080/v1');
  AuthType _authType = AuthType.apiKey;
  bool _supportsDiscovery = true;
  bool _supportsManual = true;
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _nameCtrl.dispose();
    _urlCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    return Dialog(
      insetPadding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.xxl,
        vertical: AppSpacing.xxxl,
      ),
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(AppSpacing.xxl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Header
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(AppSpacing.sm),
                  decoration: BoxDecoration(
                    color: cs.tertiaryContainer,
                    borderRadius: BorderRadius.circular(AppRadius.sm),
                  ),
                  child: Icon(
                    Icons.settings_ethernet_rounded,
                    size: 18,
                    color: cs.onTertiaryContainer,
                  ),
                ),
                const SizedBox(width: AppSpacing.md),
                Text(
                  'Create Custom Provider',
                  style: theme.textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.xl),

            AppTextField(
              controller: _nameCtrl,
              label: 'Display name',
              hint: 'e.g. My Local Server',
              prefixIcon: Icons.label_outline_rounded,
            ),
            const SizedBox(height: AppSpacing.md),

            AppTextField(
              controller: _urlCtrl,
              label: 'Base URL',
              hint: 'https://api.example.com/v1',
              prefixIcon: Icons.link_rounded,
              keyboardType: TextInputType.url,
            ),
            const SizedBox(height: AppSpacing.md),

            Text(
              'Authentication',
              style: theme.textTheme.labelMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: AppSpacing.xs),
            DropdownButtonFormField<AuthType>(
              value: _authType,
              decoration: InputDecoration(
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(AppRadius.input),
                ),
                prefixIcon: const Icon(Icons.lock_outline_rounded, size: 18),
                contentPadding: const EdgeInsets.symmetric(
                  vertical: AppSpacing.md,
                  horizontal: AppSpacing.md,
                ),
                isDense: true,
              ),
              borderRadius: BorderRadius.circular(AppRadius.card),
              items: const [
                DropdownMenuItem(
                  value: AuthType.apiKey,
                  child: Text('API key'),
                ),
                DropdownMenuItem(
                  value: AuthType.bearerToken,
                  child: Text('Bearer token'),
                ),
                DropdownMenuItem(
                  value: AuthType.none,
                  child: Text('No authentication'),
                ),
              ],
              onChanged: (v) => setState(() => _authType = v!),
            ),
            const SizedBox(height: AppSpacing.md),

            ClipRRect(
              borderRadius: BorderRadius.circular(AppRadius.item),
              child: Material(
                color: cs.surfaceContainerHighest.withAlpha(80),
                child: Column(
                  children: [
                    CheckboxListTile(
                      value: _supportsDiscovery,
                      title: const Text('Model discovery'),
                      subtitle: const Text('GET /models endpoint'),
                      dense: true,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(AppRadius.item),
                      ),
                      onChanged: (v) => setState(() => _supportsDiscovery = v!),
                    ),
                    Divider(
                      height: 1,
                      indent: AppSpacing.lg,
                      color: cs.outlineVariant.withAlpha(80),
                    ),
                    CheckboxListTile(
                      value: _supportsManual,
                      title: const Text('Manual model entry'),
                      subtitle: const Text('Add model IDs by hand'),
                      dense: true,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(AppRadius.item),
                      ),
                      onChanged: (v) => setState(() => _supportsManual = v!),
                    ),
                  ],
                ),
              ),
            ),

            if (_error != null) ...[
              const SizedBox(height: AppSpacing.md),
              InlineError(_error!),
            ],

            const SizedBox(height: AppSpacing.xl),
            DialogActions(
              confirmLabel: 'Create',
              loading: _saving,
              onCancel: () => Navigator.pop(context),
              onConfirm: _save,
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _save() async {
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await CustomProviderService.instance.createProvider(
        displayName: _nameCtrl.text,
        baseUrl: _urlCtrl.text,
        authType: _authType,
        supportsModelDiscovery: _supportsDiscovery,
        supportsManualModels: _supportsManual,
      );
      if (!mounted) return;
      widget.onCreated();
      Navigator.pop(context);
    } catch (e) {
      if (e is FlutterError || e is AssertionError) rethrow;
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = e.toString().replaceFirst('Exception: ', '');
      });
    }
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// ADD CREDENTIAL DIALOG
// ═══════════════════════════════════════════════════════════════════════════

class _AddCredentialDialog extends StatefulWidget {
  final String providerId;
  final AuthType authType;
  const _AddCredentialDialog({
    required this.providerId,
    required this.authType,
  });

  @override
  State<_AddCredentialDialog> createState() => _AddCredentialDialogState();
}

class _AddCredentialDialogState extends State<_AddCredentialDialog> {
  final _nameCtrl = TextEditingController(text: 'Default');
  final _secretCtrl = TextEditingController();
  bool _obscure = true;
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _nameCtrl.dispose();
    _secretCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final noAuth = widget.authType == AuthType.none;

    return Dialog(
      insetPadding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.xxl,
        vertical: AppSpacing.xxxl,
      ),
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.xxl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Header
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(AppSpacing.sm),
                  decoration: BoxDecoration(
                    color: cs.primaryContainer,
                    borderRadius: BorderRadius.circular(AppRadius.sm),
                  ),
                  child: Icon(
                    Icons.key_rounded,
                    size: 18,
                    color: cs.onPrimaryContainer,
                  ),
                ),
                const SizedBox(width: AppSpacing.md),
                Text(
                  'Add Credential',
                  style: theme.textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.xl),

            AppTextField(
              controller: _nameCtrl,
              label: 'Display name',
              prefixIcon: Icons.label_outline_rounded,
            ),

            if (!noAuth) ...[
              const SizedBox(height: AppSpacing.md),
              AppTextField(
                controller: _secretCtrl,
                label: 'API Key / Secret',
                prefixIcon: Icons.lock_outline_rounded,
                obscureText: _obscure,
                textInputAction: TextInputAction.done,
                suffixIcon: IconButton(
                  icon: Icon(
                    _obscure
                        ? Icons.visibility_outlined
                        : Icons.visibility_off_outlined,
                    size: 18,
                  ),
                  onPressed: () => setState(() => _obscure = !_obscure),
                ),
              ),
            ],

            if (_error != null) ...[
              const SizedBox(height: AppSpacing.md),
              InlineError(_error!),
            ],

            const SizedBox(height: AppSpacing.xl),
            DialogActions(
              confirmLabel: 'Save',
              loading: _saving,
              onCancel: () => Navigator.pop(context),
              onConfirm: () => _save(context),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _save(BuildContext context) async {
    final name = _nameCtrl.text.trim();
    final secret = _secretCtrl.text.trim();
    if (name.isEmpty) {
      setState(() => _error = 'Display name is required.');
      return;
    }
    if (widget.authType != AuthType.none && secret.isEmpty) {
      setState(() => _error = 'API key is required.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    await context.read<CredentialProvider>().addCredential(
      providerId: widget.providerId,
      displayName: name,
      secret: secret,
      credentialType: widget.authType,
    );
    if (context.mounted) Navigator.pop(context);
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// ADD MANUAL MODEL DIALOG
// ═══════════════════════════════════════════════════════════════════════════

class _AddManualModelDialog extends StatefulWidget {
  final String providerId;
  const _AddManualModelDialog({required this.providerId});

  @override
  State<_AddManualModelDialog> createState() => _AddManualModelDialogState();
}

class _AddManualModelDialogState extends State<_AddManualModelDialog> {
  final _idCtrl = TextEditingController();
  final _nameCtrl = TextEditingController();
  final _ctxCtrl = TextEditingController();
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _idCtrl.dispose();
    _nameCtrl.dispose();
    _ctxCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    return Dialog(
      insetPadding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.xxl,
        vertical: AppSpacing.xxxl,
      ),
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.xxl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(AppSpacing.sm),
                  decoration: BoxDecoration(
                    color: cs.primaryContainer,
                    borderRadius: BorderRadius.circular(AppRadius.sm),
                  ),
                  child: Icon(
                    Icons.smart_toy_outlined,
                    size: 18,
                    color: cs.onPrimaryContainer,
                  ),
                ),
                const SizedBox(width: AppSpacing.md),
                Text(
                  'Add Model',
                  style: theme.textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.xl),

            AppTextField(
              controller: _idCtrl,
              label: 'Model ID *',
              hint: 'e.g. my-model-v1',
              prefixIcon: Icons.fingerprint_rounded,
            ),
            const SizedBox(height: AppSpacing.md),
            AppTextField(
              controller: _nameCtrl,
              label: 'Display name',
              hint: 'Defaults to Model ID if empty',
              prefixIcon: Icons.label_outline_rounded,
            ),
            const SizedBox(height: AppSpacing.md),
            AppTextField(
              controller: _ctxCtrl,
              label: 'Context window (tokens, optional)',
              hint: 'e.g. 32768',
              prefixIcon: Icons.memory_rounded,
              keyboardType: TextInputType.number,
              textInputAction: TextInputAction.done,
            ),

            if (_error != null) ...[
              const SizedBox(height: AppSpacing.md),
              InlineError(_error!),
            ],

            const SizedBox(height: AppSpacing.xl),
            DialogActions(
              confirmLabel: 'Add',
              loading: _saving,
              onCancel: () => Navigator.pop(context),
              onConfirm: () => _save(context),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _save(BuildContext context) async {
    final id = _idCtrl.text.trim();
    if (id.isEmpty) {
      setState(() => _error = 'Model ID is required.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    final ctx = int.tryParse(_ctxCtrl.text.trim());
    await ModelCatalogService.instance.addManualModel(
      providerId: widget.providerId,
      modelId: id,
      displayName: _nameCtrl.text.trim().isEmpty ? id : _nameCtrl.text.trim(),
      contextWindow: ctx,
    );
    if (context.mounted) {
      context.read<ModelCatalogProvider>().refreshProvider(widget.providerId);
      Navigator.pop(context);
    }
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// DISCOVER MODELS BUTTON (settings)
// ═══════════════════════════════════════════════════════════════════════════

class _DiscoverModelsButton extends StatefulWidget {
  final String providerId;
  const _DiscoverModelsButton({required this.providerId});

  @override
  State<_DiscoverModelsButton> createState() => _DiscoverModelsButtonState();
}

class _DiscoverModelsButtonState extends State<_DiscoverModelsButton> {
  bool _loading = false;
  // null = idle, true = success, false = error
  bool? _result;

  Future<void> _run() async {
    if (_loading) return;

    // ── AgentRouter: open selection sheet directly ─────────────────────────
    // AgentRouter uses a non-standard catalog endpoint and the user must
    // cherry-pick models to add — skip the standard refreshProvider flow.
    final group = context
        .read<ModelCatalogProvider>()
        .groups
        .where((g) => g.definition.id == widget.providerId)
        .firstOrNull;
    final def = group?.definition;
    if (def != null && def.baseUrl.contains('agentrouter.org')) {
      showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        backgroundColor: Colors.transparent,
        builder: (_) => ChangeNotifierProvider<ModelCatalogProvider>.value(
          value: context.read<ModelCatalogProvider>(),
          child: _AgentRouterDiscoverSheet(providerId: widget.providerId),
        ),
      );
      return;
    }

    // ── Standard flow: call refreshProvider ───────────────────────────────
    setState(() {
      _loading = true;
      _result = null;
    });

    String? errorMsg;
    List<ModelInfo> discoveredModels = [];

    try {
      final catalog = context.read<ModelCatalogProvider>();
      await catalog.refreshProvider(widget.providerId);

      if (!mounted) return;

      final refreshedGroup = catalog.groups
          .where((g) => g.definition.id == widget.providerId)
          .firstOrNull;
      errorMsg = refreshedGroup?.errorMessage;
      discoveredModels = refreshedGroup?.models ?? [];
    } catch (e) {
      errorMsg = e.toString();
    } finally {
      if (mounted) {
        setState(() {
          _loading = false;
          _result = errorMsg == null;
        });
        _showResultSheet(error: errorMsg, models: discoveredModels);
        await Future<void>.delayed(const Duration(seconds: 4));
        if (mounted) setState(() => _result = null);
      }
    }
  }

  void _showResultSheet({
    required String? error,
    required List<ModelInfo> models,
  }) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _DiscoveryResultSheet(
        providerId: widget.providerId,
        error: error,
        models: models,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;

    IconData icon;
    Color color;
    if (_loading) {
      icon = Icons.sync_rounded;
      color = cs.primary;
    } else if (_result == true) {
      icon = Icons.check_circle_outline_rounded;
      color = Colors.green.shade600;
    } else if (_result == false) {
      icon = Icons.error_outline_rounded;
      color = cs.error;
    } else {
      icon = Icons.cloud_download_outlined;
      color = cs.primary;
    }

    return Tooltip(
      message: 'Discover models',
      child: TextButton.icon(
        style: TextButton.styleFrom(
          visualDensity: VisualDensity.compact,
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.sm,
            vertical: AppSpacing.xs,
          ),
        ),
        onPressed: _loading ? null : _run,
        icon: _loading
            ? SizedBox(
                width: 14,
                height: 14,
                child: CircularProgressIndicator(
                  strokeWidth: 1.5,
                  color: color,
                ),
              )
            : Icon(icon, size: 16, color: color),
        label: Text('Discover', style: TextStyle(color: color, fontSize: 13)),
      ),
    );
  }
}

// ── Discovery result bottom sheet ─────────────────────────────────────────

class _DiscoveryResultSheet extends StatelessWidget {
  final String providerId;
  final String? error;
  final List<ModelInfo> models;

  const _DiscoveryResultSheet({
    required this.providerId,
    required this.error,
    required this.models,
  });

  bool get _isError => error != null;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    final headerColor = _isError ? cs.error : Colors.green.shade600;
    final headerBg = _isError
        ? cs.errorContainer.withAlpha(60)
        : Colors.green.withAlpha(18);
    final headerIcon = _isError
        ? Icons.error_outline_rounded
        : Icons.check_circle_outline_rounded;

    return Container(
      decoration: BoxDecoration(
        color: cs.surface,
        borderRadius: const BorderRadius.vertical(
          top: Radius.circular(AppRadius.sheet),
        ),
      ),
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.75,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // ── Drag handle ───────────────────────────────────────────────
          const DragHandle(),

          // ── Result header ─────────────────────────────────────────────
          Container(
            margin: const EdgeInsets.fromLTRB(
              AppSpacing.lg,
              0,
              AppSpacing.lg,
              AppSpacing.md,
            ),
            padding: const EdgeInsets.all(AppSpacing.md),
            decoration: BoxDecoration(
              color: headerBg,
              borderRadius: BorderRadius.circular(AppRadius.item),
              border: Border.all(color: headerColor.withAlpha(60)),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(headerIcon, size: 18, color: headerColor),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _isError ? 'Discovery failed' : 'Discovery successful',
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                          color: headerColor,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        _isError
                            ? error!
                            : models.isEmpty
                            ? 'The endpoint returned no models.'
                            : 'Found ${models.length} model${models.length == 1 ? '' : 's'}.',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: _isError ? headerColor : cs.onSurface,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),

          // ── Model list (success only) ─────────────────────────────────
          if (!_isError && models.isNotEmpty) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.lg,
                0,
                AppSpacing.lg,
                AppSpacing.xs,
              ),
              child: Text(
                'Models',
                style: theme.textTheme.labelMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                  color: cs.outline,
                  letterSpacing: 0.5,
                ),
              ),
            ),
            Flexible(
              child: ListView.builder(
                padding: EdgeInsets.fromLTRB(
                  AppSpacing.lg,
                  0,
                  AppSpacing.lg,
                  AppSpacing.xxxl + MediaQuery.of(context).viewPadding.bottom,
                ),
                itemCount: models.length,
                itemBuilder: (_, i) {
                  final m = models[i];
                  return Padding(
                    padding: const EdgeInsets.symmetric(vertical: 3),
                    child: Row(
                      children: [
                        Icon(
                          Icons.smart_toy_outlined,
                          size: 14,
                          color: cs.outline,
                        ),
                        const SizedBox(width: AppSpacing.sm),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                m.displayName,
                                style: theme.textTheme.bodyMedium?.copyWith(
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                              if (m.modelId != m.displayName)
                                Text(
                                  m.modelId,
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: cs.outline,
                                    fontFamily: 'monospace',
                                    fontSize: 11,
                                  ),
                                ),
                            ],
                          ),
                        ),
                        if (m.contextWindow != null)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: cs.secondaryContainer,
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              _fmtCtx(m.contextWindow!),
                              style: TextStyle(
                                fontSize: 10,
                                color: cs.onSecondaryContainer,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ),
                      ],
                    ),
                  );
                },
              ),
            ),
          ],

          // ── Empty result hint ─────────────────────────────────────────
          if (!_isError && models.isEmpty)
            Padding(
              padding: EdgeInsets.fromLTRB(
                AppSpacing.lg,
                0,
                AppSpacing.lg,
                AppSpacing.xxxl + MediaQuery.of(context).viewPadding.bottom,
              ),
              child: Text(
                'Check that the base URL is correct and the /models endpoint is '
                'reachable. You can add models manually using "Add manually".',
                style: theme.textTheme.bodySmall?.copyWith(color: cs.outline),
              ),
            ),

          SizedBox(height: 300),
        ],
      ),
    );
  }

  String _fmtCtx(int n) {
    if (n >= 1000000) return '${(n / 1000000).toStringAsFixed(1)}M ctx';
    if (n >= 1000) return '${(n / 1000).toStringAsFixed(0)}k ctx';
    return '$n ctx';
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// SHARED SMALL WIDGETS
// ═══════════════════════════════════════════════════════════════════════════

class _ActionButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback? onPressed;
  final bool loading;

  const _ActionButton({
    required this.icon,
    required this.label,
    this.onPressed,
    this.loading = false,
  });

  @override
  Widget build(BuildContext context) {
    return OutlinedButton(
      style: OutlinedButton.styleFrom(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.md,
          vertical: AppSpacing.sm,
        ),
        visualDensity: VisualDensity.compact,
        textStyle: const TextStyle(fontSize: 12),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.sm),
        ),
      ),
      onPressed: onPressed,
      child: loading
          ? const SizedBox(
              height: 12,
              width: 12,
              child: CircularProgressIndicator(strokeWidth: 1.5),
            )
          : Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 13),
                const SizedBox(width: 4),
                Text(label),
              ],
            ),
    );
  }
}

class _SearchBar extends StatelessWidget {
  final TextEditingController controller;
  final String hint;
  final String query;
  final VoidCallback onClear;

  const _SearchBar({
    required this.controller,
    required this.hint,
    required this.query,
    required this.onClear,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return TextField(
      controller: controller,
      textInputAction: TextInputAction.search,
      decoration: InputDecoration(
        hintText: hint,
        prefixIcon: const Icon(Icons.search, size: 20),
        suffixIcon: query.isNotEmpty
            ? IconButton(
                icon: const Icon(Icons.close, size: 18),
                onPressed: onClear,
              )
            : null,
        filled: true,
        fillColor: cs.surfaceContainerHighest,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppRadius.item),
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppRadius.item),
          borderSide: BorderSide.none,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppRadius.item),
          borderSide: BorderSide.none,
        ),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.lg,
          vertical: AppSpacing.sm + 2,
        ),
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// SEARCH SETTINGS SCREEN
// ═══════════════════════════════════════════════════════════════════════════

/// Manages the Brave Search API key for web grounding.
///
/// Compact, single-purpose screen:
///   - Shows current configuration status
///   - Allows saving / clearing the key
///   - Never shows the stored key value (write-only display)
///   - Links to Brave Search API signup page
///
/// Security:
///   - Key is written directly to [SearchCredentialService] → FlutterSecureStorage
///   - Key value is never displayed after saving (only shows "Configured")
///   - Input field uses obscureText in confirm mode
class SearchSettingsScreen extends StatefulWidget {
  const SearchSettingsScreen({super.key});

  @override
  State<SearchSettingsScreen> createState() => _SearchSettingsScreenState();
}

class _SearchSettingsScreenState extends State<SearchSettingsScreen> {
  final _svc = SearchCredentialService.instance;
  final _keyController = TextEditingController();

  bool _isConfigured = false;
  bool _isSaving = false;
  bool _obscure = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadStatus();
  }

  @override
  void dispose() {
    _keyController.dispose();
    super.dispose();
  }

  Future<void> _loadStatus() async {
    final configured = await _svc.isConfigured;
    if (mounted) setState(() => _isConfigured = configured);
  }

  Future<void> _save() async {
    final key = _keyController.text.trim();
    if (key.isEmpty) {
      setState(() => _error = 'API key must not be empty.');
      return;
    }
    setState(() {
      _isSaving = true;
      _error = null;
    });
    try {
      await _svc.saveBraveApiKey(key);
      _keyController.clear();
      if (mounted) {
        setState(() {
          _isConfigured = true;
          _isSaving = false;
        });
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Brave Search API key saved.'),
            duration: Duration(seconds: 2),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = 'Failed to save key: $e';
          _isSaving = false;
        });
      }
    }
  }

  Future<void> _clear() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Remove Search Key'),
        content: const Text(
          'Remove the Brave Search API key? '
          'Web search will no longer work until a new key is added.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await _svc.clearBraveApiKey();
    if (mounted) {
      setState(() => _isConfigured = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Brave Search API key removed.'),
          duration: Duration(seconds: 2),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    return Scaffold(
      appBar: AppBar(title: const Text('Search'), centerTitle: false),
      body: ListView(
        padding: const EdgeInsets.all(AppSpacing.lg),
        children: [
          // ── Status card ───────────────────────────────────────────────
          Container(
            padding: const EdgeInsets.all(AppSpacing.md),
            decoration: BoxDecoration(
              color: _isConfigured
                  ? cs.primaryContainer.withAlpha(80)
                  : cs.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(AppRadius.item),
              border: Border.all(
                color: _isConfigured
                    ? cs.primary.withAlpha(60)
                    : cs.outlineVariant.withAlpha(60),
              ),
            ),
            child: Row(
              children: [
                Icon(
                  _isConfigured
                      ? Icons.check_circle_outline_rounded
                      : Icons.info_outline_rounded,
                  size: 20,
                  color: _isConfigured ? cs.primary : cs.onSurfaceVariant,
                ),
                const SizedBox(width: AppSpacing.md),
                Expanded(
                  child: Text(
                    _isConfigured
                        ? 'Brave Search API key is configured.'
                        : 'No search API key configured. '
                              'Web search will return an error until a key is added.',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: _isConfigured ? cs.primary : cs.onSurfaceVariant,
                    ),
                  ),
                ),
                if (_isConfigured)
                  TextButton(
                    onPressed: _clear,
                    child: Text('Remove', style: TextStyle(color: cs.error)),
                  ),
              ],
            ),
          ),

          const SizedBox(height: AppSpacing.xl),

          // ── Key entry ─────────────────────────────────────────────────
          Text(
            _isConfigured ? 'Replace API Key' : 'Add Brave Search API Key',
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: AppSpacing.sm),

          Text(
            'Get a free key at brave.com/search/api — 2,000 queries/month '
            'on the free tier.',
            style: theme.textTheme.bodySmall?.copyWith(
              color: cs.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: AppSpacing.md),

          TextField(
            controller: _keyController,
            obscureText: _obscure,
            decoration: InputDecoration(
              hintText: 'BSA...',
              labelText: 'API Key',
              errorText: _error,
              border: const OutlineInputBorder(),
              suffixIcon: IconButton(
                icon: Icon(
                  _obscure
                      ? Icons.visibility_off_outlined
                      : Icons.visibility_outlined,
                ),
                onPressed: () => setState(() => _obscure = !_obscure),
                tooltip: _obscure ? 'Show' : 'Hide',
              ),
            ),
            onSubmitted: (_) => _save(),
          ),

          const SizedBox(height: AppSpacing.lg),

          SizedBox(
            width: double.infinity,
            child: FilledButton(
              onPressed: _isSaving ? null : _save,
              child: _isSaving
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Text(_isConfigured ? 'Replace Key' : 'Save Key'),
            ),
          ),

          const SizedBox(height: AppSpacing.xl),

          // ── Info ──────────────────────────────────────────────────────
          Container(
            padding: const EdgeInsets.all(AppSpacing.md),
            decoration: BoxDecoration(
              color: cs.surfaceContainerHighest.withAlpha(60),
              borderRadius: BorderRadius.circular(AppRadius.item),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      Icons.shield_outlined,
                      size: 14,
                      color: cs.onSurfaceVariant,
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    Text(
                      'Security',
                      style: theme.textTheme.labelMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.sm),
                Text(
                  'Your API key is stored securely on this device and is never '
                  'sent to ChattyBot servers, included in conversations, or '
                  'forwarded to AI models.',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: cs.onSurfaceVariant,
                    height: 1.5,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// AGENT ROUTER — MODEL SELECTION SHEET
// Fetches the /v1/catalog/models endpoint, diffs against already-saved
// models, lets the user check which ones to add, and saves them as manual
// models (no duplicates).
// ═══════════════════════════════════════════════════════════════════════════

class _AgentRouterDiscoverSheet extends StatefulWidget {
  final String providerId;
  const _AgentRouterDiscoverSheet({required this.providerId});

  @override
  State<_AgentRouterDiscoverSheet> createState() =>
      _AgentRouterDiscoverSheetState();
}

class _AgentRouterDiscoverSheetState extends State<_AgentRouterDiscoverSheet> {
  // ── state ─────────────────────────────────────────────────────────────────
  _SheetPhase _phase = _SheetPhase.loading;
  String? _errorMsg;

  /// All models returned by the remote catalog.
  List<ModelInfo> _remote = [];

  /// Model IDs already in the local catalog (to dedup).
  Set<String> _existing = {};

  /// Which remote models the user has ticked (pre-checked = all new ones).
  final Set<String> _selected = {};

  bool _saving = false;

  // ── init ──────────────────────────────────────────────────────────────────
  @override
  void initState() {
    super.initState();
    _fetch();
  }

  Future<void> _fetch() async {
    setState(() {
      _phase = _SheetPhase.loading;
      _errorMsg = null;
    });

    try {
      final catalog = context.read<ModelCatalogProvider>();

      // Fetch from remote — no DB write.
      final remote = await catalog.fetchRemoteModels(widget.providerId);

      // Read what's already saved locally for this provider.
      final existingModels = catalog.groups
          .where((g) => g.definition.id == widget.providerId)
          .expand((g) => g.models)
          .where((m) => m.availability != ModelAvailability.unavailable)
          .map((m) => m.modelId)
          .toSet();

      if (!mounted) return;

      // Pre-select all models that are NOT yet in the local catalog.
      final newIds = remote
          .map((m) => m.modelId)
          .where((id) => !existingModels.contains(id))
          .toSet();

      setState(() {
        _remote = remote;
        _existing = existingModels;
        _selected.clear();
        _selected.addAll(newIds);
        _phase = remote.isEmpty ? _SheetPhase.empty : _SheetPhase.results;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _phase = _SheetPhase.error;
        _errorMsg = e is AppError ? e.userMessage : '$e';
      });
    }
  }

  // ── save selected ─────────────────────────────────────────────────────────
  Future<void> _addSelected() async {
    if (_selected.isEmpty || _saving) return;
    setState(() => _saving = true);

    final catalog = context.read<ModelCatalogProvider>();
    final toAdd = _remote.where((m) => _selected.contains(m.modelId));

    for (final m in toAdd) {
      await catalog.addManualModel(
        providerId: widget.providerId,
        modelId: m.modelId,
        displayName: m.displayName,
        contextWindow: m.contextWindow,
      );
    }

    if (!mounted) return;
    Navigator.of(context).pop();
  }

  // ── build ─────────────────────────────────────────────────────────────────
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final newCount = _remote
        .where((m) => !_existing.contains(m.modelId))
        .length;

    return Container(
      decoration: BoxDecoration(
        color: cs.surface,
        borderRadius: const BorderRadius.vertical(
          top: Radius.circular(AppRadius.sheet),
        ),
      ),
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.88,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // ── Drag handle ─────────────────────────────────────────────────
          const DragHandle(),

          // ── Header ──────────────────────────────────────────────────────
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.lg,
              0,
              AppSpacing.lg,
              AppSpacing.sm,
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Discover Models',
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      if (_phase == _SheetPhase.results)
                        Text(
                          '${_remote.length} available · '
                          '$newCount new · '
                          '${_selected.length} selected',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: cs.outline,
                          ),
                        ),
                    ],
                  ),
                ),
                // Retry button when in error state
                if (_phase == _SheetPhase.error)
                  IconButton(
                    icon: const Icon(Icons.refresh_rounded),
                    tooltip: 'Retry',
                    onPressed: _fetch,
                  ),
                // Select-all / deselect-all toggle
                if (_phase == _SheetPhase.results) ...[
                  TextButton(
                    onPressed: () {
                      setState(() {
                        if (_selected.length == _remote.length) {
                          _selected.clear();
                        } else {
                          _selected.addAll(_remote.map((m) => m.modelId));
                        }
                      });
                    },
                    child: Text(
                      _selected.length == _remote.length
                          ? 'Deselect all'
                          : 'Select all',
                      style: TextStyle(fontSize: 12, color: cs.primary),
                    ),
                  ),
                ],
              ],
            ),
          ),

          Divider(height: 1, color: cs.outlineVariant.withAlpha(80)),

          // ── Body ────────────────────────────────────────────────────────
          Expanded(child: _buildBody(theme, cs)),

          // ── Footer action bar ────────────────────────────────────────
          if (_phase == _SheetPhase.results)
            SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.lg,
                  AppSpacing.sm,
                  AppSpacing.lg,
                  AppSpacing.md,
                ),
                child: FilledButton(
                  onPressed: _selected.isEmpty || _saving ? null : _addSelected,
                  child: _saving
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Text(
                          _selected.isEmpty
                              ? 'No models selected'
                              : 'Add ${_selected.length} model${_selected.length == 1 ? '' : 's'}',
                        ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildBody(ThemeData theme, ColorScheme cs) {
    switch (_phase) {
      // ── Loading ───────────────────────────────────────────────────────────
      case _SheetPhase.loading:
        return const Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              CircularProgressIndicator(),
              SizedBox(height: AppSpacing.lg),
              Text('Fetching catalog…'),
            ],
          ),
        );

      // ── Error ─────────────────────────────────────────────────────────────
      case _SheetPhase.error:
        return Padding(
          padding: const EdgeInsets.all(AppSpacing.xl),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.error_outline_rounded, size: 40, color: cs.error),
              const SizedBox(height: AppSpacing.md),
              Text(
                'Discovery failed',
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                  color: cs.error,
                ),
              ),
              const SizedBox(height: AppSpacing.sm),
              Container(
                padding: const EdgeInsets.all(AppSpacing.md),
                decoration: BoxDecoration(
                  color: cs.errorContainer.withAlpha(60),
                  borderRadius: BorderRadius.circular(AppRadius.item),
                  border: Border.all(color: cs.error.withAlpha(60)),
                ),
                child: Text(
                  _errorMsg ?? 'Unknown error.',
                  style: theme.textTheme.bodySmall?.copyWith(color: cs.error),
                  textAlign: TextAlign.center,
                ),
              ),
              const SizedBox(height: AppSpacing.lg),
              OutlinedButton.icon(
                icon: const Icon(Icons.refresh_rounded, size: 16),
                label: const Text('Retry'),
                onPressed: _fetch,
              ),
            ],
          ),
        );

      // ── Empty ─────────────────────────────────────────────────────────────
      case _SheetPhase.empty:
        return Padding(
          padding: const EdgeInsets.all(AppSpacing.xl),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.inbox_outlined, size: 40, color: cs.outline),
              const SizedBox(height: AppSpacing.md),
              Text(
                'No models returned',
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: AppSpacing.xs),
              Text(
                'The AgentRouter catalog endpoint returned an empty list. '
                'Check your API key and provider configuration.',
                style: theme.textTheme.bodySmall?.copyWith(color: cs.outline),
                textAlign: TextAlign.center,
              ),
            ],
          ),
        );

      // ── Results ───────────────────────────────────────────────────────────
      case _SheetPhase.results:
        return ListView.builder(
          padding: const EdgeInsets.only(
            top: AppSpacing.xs,
            bottom: AppSpacing.xl,
          ),
          itemCount: _remote.length,
          itemBuilder: (_, i) {
            final m = _remote[i];
            final alreadyAdded = _existing.contains(m.modelId);
            final isChecked = _selected.contains(m.modelId);

            return CheckboxListTile(
              value: isChecked,
              onChanged: alreadyAdded
                  ? null // can't uncheck an already-saved model
                  : (v) {
                      setState(() {
                        if (v == true) {
                          _selected.add(m.modelId);
                        } else {
                          _selected.remove(m.modelId);
                        }
                      });
                    },
              title: Text(
                m.displayName,
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w500,
                  color: alreadyAdded ? cs.outline : null,
                ),
              ),
              subtitle: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (m.modelId != m.displayName)
                    Text(
                      m.modelId,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: cs.outline,
                        fontFamily: 'monospace',
                        fontSize: 11,
                      ),
                    ),
                  Wrap(
                    spacing: AppSpacing.xs,
                    children: [
                      if (alreadyAdded)
                        _SmallChip(
                          label: 'Already added',
                          bg: cs.secondaryContainer,
                          fg: cs.onSecondaryContainer,
                        ),
                      if (m.contextWindow != null)
                        _SmallChip(
                          label: _fmtCtx(m.contextWindow!),
                          bg: cs.surfaceContainerHighest,
                          fg: cs.onSurfaceVariant,
                        ),
                      if (m.inputPricePer1M != null)
                        _SmallChip(
                          label: '\$${_fmtPrice(m.inputPricePer1M!)} / 1M in',
                          bg: cs.surfaceContainerHighest,
                          fg: cs.onSurfaceVariant,
                        ),
                    ],
                  ),
                ],
              ),
              secondary: alreadyAdded
                  ? Icon(
                      Icons.check_circle_outline_rounded,
                      size: 18,
                      color: cs.outline,
                    )
                  : null,
              dense: true,
              controlAffinity: ListTileControlAffinity.leading,
            );
          },
        );
    }
  }

  String _fmtCtx(int n) {
    if (n >= 1000000) return '${(n / 1000000).toStringAsFixed(1)}M ctx';
    if (n >= 1000) return '${(n / 1000).toStringAsFixed(0)}k ctx';
    return '$n ctx';
  }

  String _fmtPrice(double p) {
    if (p >= 1) return p.toStringAsFixed(2);
    if (p >= 0.01) return p.toStringAsFixed(3);
    return p.toStringAsFixed(4);
  }
}

enum _SheetPhase { loading, error, empty, results }

// ── Tiny badge used inside the selection list ─────────────────────────────

class _SmallChip extends StatelessWidget {
  final String label;
  final Color bg;
  final Color fg;
  const _SmallChip({required this.label, required this.bg, required this.fg});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        label,
        style: TextStyle(fontSize: 10, fontWeight: FontWeight.w500, color: fg),
      ),
    );
  }
}
