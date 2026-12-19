import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../intelligence/model_profile.dart';
import '../models/model_info.dart';
import '../models/provider_definition.dart';
import '../providers/credential_provider.dart';
import '../providers/model_catalog_provider.dart';
import '../providers/recommendation_provider.dart';
import '../theme/app_theme.dart';
import 'model_guide_sheet.dart';

// ═══════════════════════════════════════════════════════════════════════════
// MODEL PICKER BUTTON — compact button in chat AppBar
// ═══════════════════════════════════════════════════════════════════════════

class ModelPickerButton extends StatelessWidget {
  const ModelPickerButton({super.key});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;

    return Consumer<ModelCatalogProvider>(
      builder: (context, catalog, _) {
        // Loading state — no models yet
        if (catalog.isLoading && catalog.allModels.isEmpty) {
          return Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
            child: SizedBox(
              height: 16,
              width: 16,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: cs.onSurface,
              ),
            ),
          );
        }

        final selected = catalog.selectedModel;
        final providerId = catalog.selectedProviderId ?? '';
        final providerName = _resolveProviderName(catalog);
        final modelName = selected?.displayName ?? 'Select model';
        final hasSelection = selected != null;

        return Tooltip(
          message: hasSelection
              ? '$modelName  ·  $providerName'
              : 'Select a model to start chatting',
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              borderRadius: BorderRadius.circular(AppRadius.item),
              onTap: () => _openPicker(context, catalog),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.sm,
                  vertical: AppSpacing.xs,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    ProviderAvatar(
                      providerId: providerId,
                      providerName: providerName,
                      size: 24,
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 200),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (providerName.isNotEmpty)
                            Text(
                              providerName,
                              style: TextStyle(
                                fontSize: AppFontSize.micro,
                                height: 1.1,
                                color: cs.onSurfaceVariant,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          Text(
                            modelName,
                            style: TextStyle(
                              fontSize: AppFontSize.body,
                              height: 1.2,
                              fontWeight: FontWeight.w600,
                              color: hasSelection ? cs.onSurface : cs.primary,
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 2),
                    Icon(
                      Icons.keyboard_arrow_down_rounded,
                      size: 18,
                      color: cs.onSurfaceVariant,
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  String _resolveProviderName(ModelCatalogProvider catalog) {
    final pid = catalog.selectedProviderId;
    if (pid == null || pid.isEmpty) return '';
    return catalog.groups
            .where((g) => g.definition.id == pid)
            .firstOrNull
            ?.definition
            .displayName ??
        pid;
  }

  void _openPicker(BuildContext context, ModelCatalogProvider catalog) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (_) => ChangeNotifierProvider<ModelCatalogProvider>.value(
        value: catalog,
        child: const _ModelPickerSheet(),
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// MODEL PICKER SHEET
// ═══════════════════════════════════════════════════════════════════════════

class _ModelPickerSheet extends StatefulWidget {
  const _ModelPickerSheet();

  @override
  State<_ModelPickerSheet> createState() => _ModelPickerSheetState();
}

class _ModelPickerSheetState extends State<_ModelPickerSheet>
    with SingleTickerProviderStateMixin {
  late final TabController _tabs;
  final _searchCtrl = TextEditingController();
  String _query = '';

  static const _tabRecent = 0;
  static const _tabSearch = 4;

  @override
  void initState() {
    super.initState();
    _tabs = TabController(length: 5, vsync: this);
    _searchCtrl.addListener(_onSearchChanged);
  }

  @override
  void dispose() {
    _tabs.dispose();
    _searchCtrl.dispose();
    super.dispose();
  }

  void _onSearchChanged() {
    final q = _searchCtrl.text.trim().toLowerCase();
    setState(() => _query = q);
    if (q.isNotEmpty && _tabs.index != _tabSearch) {
      _tabs.animateTo(_tabSearch);
    } else if (q.isEmpty && _tabs.index == _tabSearch) {
      _tabs.animateTo(_tabRecent);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final catalog = context.watch<ModelCatalogProvider>();
    final total = catalog.allModels.length;

    return ClipRRect(
      borderRadius: const BorderRadius.vertical(
        top: Radius.circular(AppRadius.sheet),
      ),
      child: Container(
        color: cs.surface,
        child: DraggableScrollableSheet(
          initialChildSize: 0.82,
          minChildSize: 0.45,
          maxChildSize: 0.96,
          expand: false,
          builder: (_, scrollCtrl) => Column(
            children: [
              // ── Drag handle ───────────────────────────────────────────────
              const DragHandle(),

              // ── Header row ────────────────────────────────────────────────
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.lg,
                  0,
                  AppSpacing.lg,
                  AppSpacing.sm,
                ),
                child: Row(
                  children: [
                    Text(
                      'Choose a Model',
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const Spacer(),
                    if (total > 0)
                      Text(
                        '$total available',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: cs.outline,
                        ),
                      ),
                  ],
                ),
              ),

              // ── Search bar ────────────────────────────────────────────────
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.lg,
                  0,
                  AppSpacing.lg,
                  AppSpacing.sm,
                ),
                child: _PickerSearchBar(
                  controller: _searchCtrl,
                  query: _query,
                  onClear: () {
                    _searchCtrl.clear();
                    setState(() => _query = '');
                  },
                ),
              ),

              // ── Tabs ──────────────────────────────────────────────────────
              TabBar(
                controller: _tabs,
                labelColor: cs.onSurface,
                labelPadding: const EdgeInsets.symmetric(horizontal: 2),
                indicatorColor: cs.primary,
                indicatorSize: TabBarIndicatorSize.label,
                unselectedLabelColor: cs.onSurfaceVariant,
                tabs: const [
                  Tab(text: 'Recent'),
                  Tab(text: 'Favorites'),
                  Tab(text: 'All'),
                  Tab(text: 'Recommended'),
                  Tab(text: 'Search'),
                ],
              ),
              Divider(height: 1, color: cs.outlineVariant.withAlpha(80)),

              // ── Tab content ───────────────────────────────────────────────
              Expanded(
                child: TabBarView(
                  controller: _tabs,
                  children: [
                    _RecentTab(catalog: catalog, onSelect: _select),
                    _FavoritesTab(catalog: catalog, onSelect: _select),
                    _AllTab(catalog: catalog, onSelect: _select),
                    _RecommendedTab(catalog: catalog, onSelect: _select),
                    _SearchTab(
                      query: _query,
                      catalog: catalog,
                      onSelect: _select,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _select(BuildContext context, String providerId, String modelId) {
    context.read<ModelCatalogProvider>().selectModel(providerId, modelId);
    Navigator.of(context).pop();
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// TAB: RECENT
// ═══════════════════════════════════════════════════════════════════════════

class _RecentTab extends StatelessWidget {
  final ModelCatalogProvider catalog;
  final void Function(BuildContext, String, String) onSelect;
  const _RecentTab({required this.catalog, required this.onSelect});

  @override
  Widget build(BuildContext context) {
    final recent = catalog.recent;
    if (recent.isEmpty) {
      return const EmptyState(
        icon: Icons.history_rounded,
        title: 'No recent models yet',
        description: 'Models you use will appear here for quick access.',
      );
    }
    return ListView.builder(
      padding: EdgeInsets.only(
        bottom: AppSpacing.xxl + MediaQuery.of(context).viewPadding.bottom,
      ),
      itemCount: recent.length,
      itemBuilder: (ctx, i) {
        final m = recent[i];
        return _ModelTile(
          model: m,
          isSelected:
              m.providerId == catalog.selectedProviderId &&
              m.modelId == catalog.selectedModelId,
          onTap: () => onSelect(ctx, m.providerId, m.modelId),
        );
      },
    );
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// TAB: FAVORITES
// ═══════════════════════════════════════════════════════════════════════════

class _FavoritesTab extends StatelessWidget {
  final ModelCatalogProvider catalog;
  final void Function(BuildContext, String, String) onSelect;
  const _FavoritesTab({required this.catalog, required this.onSelect});

  @override
  Widget build(BuildContext context) {
    final favs = catalog.favorites;
    if (favs.isEmpty) {
      return const EmptyState(
        icon: Icons.star_border_rounded,
        title: 'No favorites yet',
        description:
            'Open the All tab and tap the star next to any model to pin '
            'it here.',
      );
    }
    return ListView.builder(
      padding: EdgeInsets.only(
        bottom: AppSpacing.xxl + MediaQuery.of(context).viewPadding.bottom,
      ),
      itemCount: favs.length,
      itemBuilder: (ctx, i) {
        final m = favs[i];
        return _ModelTile(
          model: m,
          isSelected:
              m.providerId == catalog.selectedProviderId &&
              m.modelId == catalog.selectedModelId,
          onTap: () => onSelect(ctx, m.providerId, m.modelId),
          trailing: _StarButton(
            isFavorite: true,
            onTap: () => catalog.toggleFavorite(m.providerId, m.modelId),
          ),
        );
      },
    );
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// TAB: ALL (grouped by provider, collapsible)
// ═══════════════════════════════════════════════════════════════════════════

class _AllTab extends StatefulWidget {
  final ModelCatalogProvider catalog;
  final void Function(BuildContext, String, String) onSelect;
  const _AllTab({required this.catalog, required this.onSelect});

  @override
  State<_AllTab> createState() => _AllTabState();
}

class _AllTabState extends State<_AllTab> {
  final Set<String> _collapsed = {};
  bool _initialised = false;

  @override
  Widget build(BuildContext context) {
    final credProv = context.watch<CredentialProvider>();

    final groups = widget.catalog.groups.where((g) {
      // While credentials are still loading, show all groups that have models.
      if (credProv.isLoading) return g.models.isNotEmpty || g.isLoading;

      final state = credProv.stateFor(g.definition.id);

      // Provider not yet in credential state map — credential data not loaded
      // yet; show it rather than silently hiding it.
      if (state == null) return g.models.isNotEmpty || g.isLoading;

      // User-defined custom providers always appear (mirrors configuredStates).
      if (g.definition.isUserDefined) return g.models.isNotEmpty || g.isLoading;

      // No-auth providers (Ollama, LM Studio, vLLM) are connected as long
      // as they are enabled.
      if (g.definition.authType == AuthType.none) {
        return g.definition.isEnabled && (g.models.isNotEmpty || g.isLoading);
      }

      // Built-in auth-required providers: must have at least one enabled
      // credential to be considered connected.
      return state.isConfigured && (g.models.isNotEmpty || g.isLoading);
    }).toList();

    // On first render, start every group folded.
    if (!_initialised && groups.isNotEmpty) {
      _initialised = true;
      _collapsed.addAll(groups.map((g) => g.definition.id));
    }

    if (groups.isEmpty) {
      return EmptyState(
        icon: Icons.cloud_off_rounded,
        title: 'No models available',
        description: 'Go to Settings → Providers to add a credential.',
        action: TextButton.icon(
          icon: const Icon(Icons.settings_outlined, size: 16),
          label: const Text('Open Settings'),
          onPressed: () {
            Navigator.of(context).pop();
            Navigator.pushNamed(context, '/settings');
          },
        ),
      );
    }

    // Flatten into a list of header/item entries for efficient ListView.
    final items = <_ListEntry>[];
    for (final g in groups) {
      final isCollapsed = _collapsed.contains(g.definition.id);
      items.add(_HeaderEntry(group: g, collapsed: isCollapsed));
      if (!isCollapsed) {
        for (final m in g.models) {
          items.add(_ModelEntry(model: m));
        }
      }
    }

    return ListView.builder(
      padding: EdgeInsets.only(
        bottom: AppSpacing.xxxl + MediaQuery.of(context).viewPadding.bottom,
      ),
      itemCount: items.length,
      itemBuilder: (ctx, i) {
        final entry = items[i];
        if (entry is _HeaderEntry) {
          return _ProviderGroupHeader(
            group: entry.group,
            collapsed: entry.collapsed,
            onToggle: () {
              setState(() {
                final id = entry.group.definition.id;
                if (entry.collapsed) {
                  _collapsed.remove(id);
                } else {
                  _collapsed.add(id);
                }
              });
            },
          );
        }
        final m = (entry as _ModelEntry).model;
        return _ModelTile(
          model: m,
          isSelected:
              m.providerId == widget.catalog.selectedProviderId &&
              m.modelId == widget.catalog.selectedModelId,
          onTap: () => widget.onSelect(ctx, m.providerId, m.modelId),
          trailing: _StarButton(
            isFavorite: m.isFavorite,
            onTap: () => widget.catalog.toggleFavorite(m.providerId, m.modelId),
          ),
        );
      },
    );
  }
}

// Entry types for flat list
abstract class _ListEntry {}

class _HeaderEntry implements _ListEntry {
  final ProviderModelGroup group;
  final bool collapsed;
  const _HeaderEntry({required this.group, required this.collapsed});
}

class _ModelEntry implements _ListEntry {
  final ModelInfo model;
  const _ModelEntry({required this.model});
}

// ── Provider group header (collapsible) ───────────────────────────────────

class _ProviderGroupHeader extends StatelessWidget {
  final ProviderModelGroup group;
  final bool collapsed;
  final VoidCallback onToggle;

  const _ProviderGroupHeader({
    required this.group,
    required this.collapsed,
    required this.onToggle,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final def = group.definition;

    return InkWell(
      onTap: onToggle,
      child: Container(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.lg,
          AppSpacing.md,
          AppSpacing.md,
          AppSpacing.sm,
        ),
        child: Row(
          children: [
            ProviderAvatar(
              providerId: def.id,
              providerName: def.displayName,
              size: 30,
            ),
            const SizedBox(width: AppSpacing.sm + 2),
            Expanded(
              child: Text(
                def.displayName,
                style: theme.textTheme.labelLarge?.copyWith(
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.1,
                ),
              ),
            ),
            if (group.isLoading)
              Padding(
                padding: const EdgeInsets.only(right: AppSpacing.sm),
                child: SizedBox(
                  height: 12,
                  width: 12,
                  child: CircularProgressIndicator(
                    strokeWidth: 1.5,
                    color: cs.primary,
                  ),
                ),
              ),
            if (group.isStale && !group.isLoading)
              Padding(
                padding: const EdgeInsets.only(right: AppSpacing.sm),
                child: Tooltip(
                  message: 'Cached — tap refresh in Settings to update',
                  child: Icon(
                    Icons.cloud_off_rounded,
                    size: 13,
                    color: cs.outline,
                  ),
                ),
              ),
            // Count badge
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
              decoration: BoxDecoration(
                color: cs.secondaryContainer,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                '${group.models.length}',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: cs.onSecondaryContainer,
                ),
              ),
            ),
            // Discover models button — custom providers only.
            // Flutter's gesture arena ensures taps on this child InkWell
            // are not also forwarded to the parent header InkWell.
            if (def.isUserDefined && def.supportsModelDiscovery) ...[
              const SizedBox(width: AppSpacing.xs),
              _DiscoverModelsButton(providerId: def.id),
            ],
            const SizedBox(width: AppSpacing.xs),
            AnimatedRotation(
              turns: collapsed ? 0 : 0.25,
              duration: const Duration(milliseconds: 180),
              child: Icon(
                Icons.chevron_right_rounded,
                size: 20,
                color: cs.outline,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// TAB: SEARCH
// ═══════════════════════════════════════════════════════════════════════════

class _SearchTab extends StatelessWidget {
  final String query;
  final ModelCatalogProvider catalog;
  final void Function(BuildContext, String, String) onSelect;

  const _SearchTab({
    required this.query,
    required this.catalog,
    required this.onSelect,
  });

  @override
  Widget build(BuildContext context) {
    if (query.isEmpty) {
      return const EmptyState(
        icon: Icons.search_rounded,
        title: 'Start typing to search',
        description: 'Search by model name, ID, or provider.',
      );
    }

    final results = catalog.allModels.where((m) {
      return m.displayName.toLowerCase().contains(query) ||
          m.modelId.toLowerCase().contains(query) ||
          m.providerId.toLowerCase().contains(query);
    }).toList();

    if (results.isEmpty) {
      return EmptyState(
        icon: Icons.search_off_rounded,
        title: 'No results for "$query"',
        description: 'Try the provider name or part of the model ID.',
      );
    }

    return ListView.builder(
      padding: EdgeInsets.only(
        bottom: AppSpacing.xxl + MediaQuery.of(context).viewPadding.bottom,
      ),
      itemCount: results.length,
      itemBuilder: (ctx, i) {
        final m = results[i];
        return _ModelTile(
          model: m,
          isSelected:
              m.providerId == catalog.selectedProviderId &&
              m.modelId == catalog.selectedModelId,
          showProviderBadge: true,
          onTap: () => onSelect(ctx, m.providerId, m.modelId),
        );
      },
    );
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// TAB: RECOMMENDED
// ═══════════════════════════════════════════════════════════════════════════

class _RecommendedTab extends StatelessWidget {
  final ModelCatalogProvider catalog;
  final void Function(BuildContext, String, String) onSelect;
  const _RecommendedTab({required this.catalog, required this.onSelect});

  @override
  Widget build(BuildContext context) {
    final recProv = context.watch<RecommendationProvider>();
    final result = recProv.currentResult;

    if (recProv.isLoading) {
      return const Center(child: CircularProgressIndicator());
    }

    if (result == null) {
      return EmptyState(
        icon: Icons.auto_awesome_outlined,
        title: 'No recommendation yet',
        description:
            'Type a message in the chat and tap the Recommend button '
            'to get a model suggestion.',
        action: null,
      );
    }

    if (result.noSuitableModel) {
      return EmptyState(
        icon: Icons.search_off_rounded,
        title: 'No suitable model found',
        description:
            result.noSuitableModelReason ??
            'Configure more providers in Settings.',
      );
    }

    final candidates = <ModelInfo>[
      if (result.primary != null) result.primary!.model,
      ...result.alternatives.map((a) => a.model),
    ];

    return ListView(
      padding: EdgeInsets.only(
        bottom: AppSpacing.xxl + MediaQuery.of(context).viewPadding.bottom,
      ),
      children: [
        if (result.detectedUseCases.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.lg,
              AppSpacing.sm,
              AppSpacing.lg,
              AppSpacing.xs,
            ),
            child: Wrap(
              spacing: AppSpacing.xs,
              children: result.detectedUseCases
                  .map(
                    (uc) => StatusChip(
                      label: '${uc.emoji} ${uc.label}',
                      kind: StatusChipKind.primary,
                    ),
                  )
                  .toList(),
            ),
          ),
        ...candidates.asMap().entries.map((e) {
          final model = e.value;
          final isPrimary = e.key == 0;
          final rec = e.key == 0
              ? result.primary!
              : result.alternatives[e.key - 1];
          return _ModelTile(
            model: model,
            isSelected:
                model.providerId == catalog.selectedProviderId &&
                model.modelId == catalog.selectedModelId,
            onTap: () => onSelect(context, model.providerId, model.modelId),
            subtitle: rec.headline,
            badge: isPrimary ? 'Best match' : null,
          );
        }),
      ],
    );
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// MODEL TILE
// ═══════════════════════════════════════════════════════════════════════════

class _ModelTile extends StatelessWidget {
  final ModelInfo model;
  final bool isSelected;
  final VoidCallback onTap;
  final Widget? trailing;
  final bool showProviderBadge;
  final String? subtitle;
  final String? badge;

  const _ModelTile({
    required this.model,
    required this.isSelected,
    required this.onTap,
    this.trailing,
    this.showProviderBadge = false,
    this.subtitle,
    this.badge,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final isUnavailable = model.availability == ModelAvailability.unavailable;

    return InkWell(
      onTap: isUnavailable ? null : onTap,
      onLongPress: () => _showModelGuide(context),
      borderRadius: BorderRadius.circular(AppRadius.item),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 140),
        margin: const EdgeInsets.symmetric(
          horizontal: AppSpacing.sm,
          vertical: 2,
        ),
        decoration: BoxDecoration(
          color: isSelected
              ? cs.primaryContainer.withAlpha(120)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(AppRadius.item),
          border: isSelected
              ? Border.all(color: cs.primary.withAlpha(80))
              : null,
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.md,
            vertical: AppSpacing.sm + 2,
          ),
          child: Row(
            children: [
              // Left: name + meta chips
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      model.displayName,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: isSelected
                            ? FontWeight.w600
                            : FontWeight.w500,
                        color: isUnavailable
                            ? cs.outline
                            : (isSelected ? cs.primary : cs.onSurface),
                        decoration: isUnavailable
                            ? TextDecoration.lineThrough
                            : null,
                      ),
                    ),
                    if (subtitle != null) ...[
                      const SizedBox(height: 2),
                      Text(
                        subtitle!,
                        style: TextStyle(fontSize: 11, color: cs.outline),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                    const SizedBox(height: 4),
                    Wrap(
                      spacing: AppSpacing.xs,
                      runSpacing: 2,
                      children: [
                        if (badge != null)
                          _PickerBadge(
                            label: badge!,
                            bg: cs.primaryContainer,
                            fg: cs.primary,
                          ),
                        if (showProviderBadge)
                          _PickerBadge(
                            label: model.providerId,
                            bg: ProviderColors.forId(
                              model.providerId,
                            ).withAlpha(24),
                            fg: ProviderColors.forId(model.providerId),
                          ),
                        if (model.contextWindow != null)
                          _PickerBadge(
                            label: _fmtCtx(model.contextWindow!),
                            bg: cs.secondaryContainer,
                            fg: cs.onSecondaryContainer,
                          ),
                        if (model.inputPricePer1M != null)
                          _PickerBadge(
                            label: '\$${_fmtPrice(model.inputPricePer1M!)} in',
                            bg: cs.surfaceContainerHighest,
                            fg: cs.outline,
                          ),
                        if (isUnavailable)
                          _PickerBadge(
                            label: 'unavailable',
                            bg: cs.errorContainer,
                            fg: cs.error,
                          ),
                      ],
                    ),
                  ],
                ),
              ),

              // Right: guide + selected checkmark + star/trailing
              if (!isUnavailable) ...[
                const SizedBox(width: AppSpacing.xs),
                _GuideButton(onTap: () => _showModelGuide(context)),
              ],
              if (isSelected) ...[
                const SizedBox(width: AppSpacing.sm),
                Icon(Icons.check_circle_rounded, size: 16, color: cs.primary),
              ],
              if (trailing != null) ...[
                const SizedBox(width: AppSpacing.xs),
                trailing!,
              ],
            ],
          ),
        ),
      ),
    );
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

  void _showModelGuide(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (_) => ModelGuideSheet(model: model),
    );
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// SHARED SMALL WIDGETS
// ═══════════════════════════════════════════════════════════════════════════

class _PickerBadge extends StatelessWidget {
  final String label;
  final Color bg;
  final Color fg;
  const _PickerBadge({required this.label, required this.bg, required this.fg});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(AppRadius.xs),
      ),
      child: Text(
        label,
        style: TextStyle(fontSize: 10, fontWeight: FontWeight.w500, color: fg),
      ),
    );
  }
}

class _GuideButton extends StatelessWidget {
  final VoidCallback onTap;
  const _GuideButton({required this.onTap});

  @override
  Widget build(BuildContext context) {
    return IconButton(
      icon: const Icon(Icons.info_outline_rounded, size: 18),
      tooltip: 'Model guide — capabilities, pricing, tips',
      visualDensity: VisualDensity.compact,
      onPressed: onTap,
    );
  }
}

class _StarButton extends StatelessWidget {
  final bool isFavorite;
  final VoidCallback onTap;
  const _StarButton({required this.isFavorite, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return IconButton(
      icon: Icon(
        isFavorite ? Icons.star_rounded : Icons.star_border_rounded,
        size: 20,
      ),
      color: isFavorite ? Colors.amber.shade600 : null,
      onPressed: onTap,
      tooltip: isFavorite ? 'Remove from favorites' : 'Add to favorites',
    );
  }
}

class _PickerSearchBar extends StatelessWidget {
  final TextEditingController controller;
  final String query;
  final VoidCallback onClear;

  const _PickerSearchBar({
    required this.controller,
    required this.query,
    required this.onClear,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return TextField(
      controller: controller,
      autofocus: false,
      textInputAction: TextInputAction.search,
      decoration: InputDecoration(
        hintText: 'Search models or providers…',
        prefixIcon: const Icon(Icons.search, size: 20),
        suffixIcon: query.isNotEmpty
            ? IconButton(
                icon: const Icon(Icons.close, size: 18),
                tooltip: 'Clear search',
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
// DISCOVER MODELS BUTTON — fires model discovery for a custom provider
// ═══════════════════════════════════════════════════════════════════════════

class _DiscoverModelsButton extends StatefulWidget {
  final String providerId;
  const _DiscoverModelsButton({required this.providerId});

  @override
  State<_DiscoverModelsButton> createState() => _DiscoverModelsButtonState();
}

class _DiscoverModelsButtonState extends State<_DiscoverModelsButton> {
  bool _loading = false;
  // null = idle, true = succeeded, false = failed
  bool? _lastResult;

  Future<void> _discover() async {
    if (_loading) return;
    setState(() {
      _loading = true;
      _lastResult = null;
    });

    try {
      final catalog = context.read<ModelCatalogProvider>();
      await catalog.refreshProvider(widget.providerId);

      if (!mounted) return;

      // refreshProvider swallows errors internally and stores them on the
      // group's errorMessage field — check that to determine real outcome.
      final group = catalog.groups
          .where((g) => g.definition.id == widget.providerId)
          .firstOrNull;
      final failed = group?.errorMessage != null;
      setState(() => _lastResult = !failed);
    } catch (_) {
      if (mounted) setState(() => _lastResult = false);
    } finally {
      if (mounted) setState(() => _loading = false);
      await Future<void>.delayed(const Duration(seconds: 2));
      if (mounted) setState(() => _lastResult = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;

    final Color iconColor;
    final IconData iconData;

    if (_loading) {
      iconColor = cs.primary;
      iconData = Icons.sync_rounded;
    } else if (_lastResult == true) {
      iconColor = cs.primary;
      iconData = Icons.check_circle_outline_rounded;
    } else if (_lastResult == false) {
      iconColor = cs.error;
      iconData = Icons.error_outline_rounded;
    } else {
      iconColor = cs.primary;
      iconData = Icons.cloud_download_outlined;
    }

    return Tooltip(
      message: 'Discover models from this provider',
      child: SizedBox(
        width: 40,
        height: 40,
        child: Material(
          color: cs.primaryContainer.withAlpha(100),
          shape: const CircleBorder(),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            // Absorb the tap so the header collapse toggle is not also fired.
            onTap: _discover,
            child: Center(
              child: _loading
                  ? SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(
                        strokeWidth: 1.5,
                        color: cs.primary,
                      ),
                    )
                  : Icon(iconData, size: 17, color: iconColor),
            ),
          ),
        ),
      ),
    );
  }
}
