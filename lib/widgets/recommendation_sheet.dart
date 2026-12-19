// ignore_for_file: use_build_context_synchronously
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../intelligence/model_profile.dart';
import '../intelligence/recommendation_engine.dart';
import '../models/model_info.dart';
import '../providers/attachment_provider.dart';
import '../providers/model_catalog_provider.dart';
import '../providers/recommendation_provider.dart';
import '../theme/app_theme.dart';

// ═══════════════════════════════════════════════════════════════════════════
// RECOMMENDATION SHEET
// ═══════════════════════════════════════════════════════════════════════════
//
// Shows the result of a model recommendation request.
// The user can:
//   - Accept the primary recommendation → model is switched.
//   - Pick an alternative → model is switched.
//   - Dismiss → current model is kept unchanged.
//
// The system NEVER silently changes the model. Every change is user-initiated.

class RecommendationSheet extends StatelessWidget {
  final RecommendationResult result;

  const RecommendationSheet({super.key, required this.result});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final catalog = context.read<ModelCatalogProvider>();

    return ClipRRect(
      borderRadius: const BorderRadius.vertical(
        top: Radius.circular(AppRadius.sheet),
      ),
      child: Container(
        color: cs.surface,
        child: DraggableScrollableSheet(
          initialChildSize: 0.65,
          minChildSize: 0.40,
          maxChildSize: 0.92,
          expand: false,
          builder: (_, scrollCtrl) => CustomScrollView(
            controller: scrollCtrl,
            slivers: [
              SliverToBoxAdapter(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const DragHandle(),
                    // ── Header ─────────────────────────────────────────────
                    Padding(
                      padding: const EdgeInsets.fromLTRB(
                        AppSpacing.lg,
                        0,
                        AppSpacing.lg,
                        AppSpacing.sm,
                      ),
                      child: Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(AppSpacing.sm),
                            decoration: BoxDecoration(
                              color: cs.primaryContainer,
                              borderRadius: BorderRadius.circular(AppRadius.sm),
                            ),
                            child: Icon(
                              Icons.auto_awesome_rounded,
                              size: 18,
                              color: cs.onPrimaryContainer,
                            ),
                          ),
                          const SizedBox(width: AppSpacing.md),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Model Recommendation',
                                  style: theme.textTheme.titleMedium?.copyWith(
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                if (result.detectedUseCases.isNotEmpty)
                                  Text(
                                    'For: ${result.detectedUseCases.map((u) => u.label).take(3).join(' · ')}',
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      color: cs.outline,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          IconButton(
                            icon: const Icon(Icons.close_rounded),
                            onPressed: () => Navigator.pop(context),
                            tooltip: 'Keep current model',
                          ),
                        ],
                      ),
                    ),

                    const Divider(height: 1),
                    const SizedBox(height: AppSpacing.md),

                    // ── No suitable model ──────────────────────────────────
                    if (result.noSuitableModel)
                      Padding(
                        padding: const EdgeInsets.all(AppSpacing.lg),
                        child: Column(
                          children: [
                            Icon(
                              Icons.search_off_rounded,
                              size: 48,
                              color: cs.outline,
                            ),
                            const SizedBox(height: AppSpacing.md),
                            Text(
                              'No suitable model found',
                              style: theme.textTheme.titleSmall?.copyWith(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: AppSpacing.xs),
                            Text(
                              result.noSuitableModelReason ??
                                  'Configure more providers in Settings.',
                              textAlign: TextAlign.center,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: cs.outline,
                              ),
                            ),
                            const SizedBox(height: AppSpacing.lg),
                            FilledButton.icon(
                              icon: const Icon(Icons.settings_outlined,
                                  size: 16),
                              label: const Text('Open provider settings'),
                              onPressed: () {
                                Navigator.of(context)
                                  ..pop()
                                  ..pushNamed('/settings');
                              },
                            ),
                          ],
                        ),
                      ),

                    // ── Primary recommendation ─────────────────────────────
                    if (result.primary != null) ...[
                      Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: AppSpacing.lg,
                        ),
                        child: SectionLabel('Recommended'),
                      ),
                      _RecommendationCard(
                        recommendation: result.primary!,
                        isPrimary: true,
                        onAccept: () {
                          _acceptModel(context, catalog, result.primary!.model);
                        },
                      ),
                    ],

                    // ── Alternatives ───────────────────────────────────────
                    if (result.alternatives.isNotEmpty) ...[
                      const SizedBox(height: AppSpacing.md),
                      Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: AppSpacing.lg,
                        ),
                        child: SectionLabel('Alternatives'),
                      ),
                      ...result.alternatives.map(
                        (alt) => _RecommendationCard(
                          recommendation: alt,
                          isPrimary: false,
                          onAccept: () =>
                              _acceptModel(context, catalog, alt.model),
                        ),
                      ),
                    ],

                    // ── Keep current ───────────────────────────────────────
                    Padding(
                      padding: EdgeInsets.fromLTRB(
                        AppSpacing.lg,
                        AppSpacing.lg,
                        AppSpacing.lg,
                        AppSpacing.xxxl +
                            MediaQuery.of(context).viewPadding.bottom,
                      ),
                      child: SizedBox(
                        width: double.infinity,
                        child: OutlinedButton(
                          onPressed: () => Navigator.pop(context),
                          child: const Text('Keep current model'),
                        ),
                      ),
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

  void _acceptModel(
    BuildContext context,
    ModelCatalogProvider catalog,
    ModelInfo model,
  ) {
    catalog.selectModel(model.providerId, model.modelId);
    // Clear the recommendation so the composer button doesn't keep showing
    // stale advice for the old prompt.
    context.read<RecommendationProvider>().clear();
    Navigator.pop(context);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Switched to ${model.displayName}'),
        duration: const Duration(seconds: 2),
      ),
    );
  }
}

// ── Recommendation card ─────────────────────────────────────────────────────

class _RecommendationCard extends StatelessWidget {
  final ModelRecommendation recommendation;
  final bool isPrimary;
  final VoidCallback onAccept;

  const _RecommendationCard({
    required this.recommendation,
    required this.isPrimary,
    required this.onAccept,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final model = recommendation.model;
    final profile = recommendation.profile;

    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.lg,
        0,
        AppSpacing.lg,
        AppSpacing.sm,
      ),
      child: Container(
        decoration: BoxDecoration(
          color: isPrimary
              ? cs.primaryContainer.withAlpha(60)
              : cs.surfaceContainerHighest.withAlpha(60),
          borderRadius: BorderRadius.circular(AppRadius.card),
          border: Border.all(
            color: isPrimary
                ? cs.primary.withAlpha(80)
                : cs.outlineVariant.withAlpha(80),
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.md),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // ── Model header ─────────────────────────────────────────────
              Row(
                children: [
                  ProviderAvatar(
                    providerId: model.providerId,
                    providerName: model.providerId,
                    size: 36,
                  ),
                  const SizedBox(width: AppSpacing.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          model.displayName,
                          style: theme.textTheme.bodyLarge?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          recommendation.headline,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: cs.outline,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                  if (isPrimary)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.sm,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: cs.primary,
                        borderRadius: BorderRadius.circular(AppRadius.chip),
                      ),
                      child: Text(
                        'Best match',
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                          color: cs.onPrimary,
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: AppSpacing.md),

              // ── Reason bullets ───────────────────────────────────────────
              ...recommendation.reasons.map(
                (r) => Padding(
                  padding: const EdgeInsets.only(bottom: AppSpacing.xs),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        Icons.check_circle_outline_rounded,
                        size: 14,
                        color: isPrimary ? cs.primary : cs.outline,
                      ),
                      const SizedBox(width: AppSpacing.xs),
                      Expanded(
                        child: Text(r, style: theme.textTheme.bodySmall),
                      ),
                    ],
                  ),
                ),
              ),

              // ── Metadata chips ────────────────────────────────────────────
              if (profile != null || model.contextWindow != null) ...[
                const SizedBox(height: AppSpacing.sm),
                Wrap(
                  spacing: AppSpacing.xs,
                  runSpacing: AppSpacing.xs,
                  children: [
                    if (profile?.quality.speed == SpeedTier.fast)
                      const _MetaChip(
                        label: '⚡ Fast',
                        kind: StatusChipKind.success,
                      ),
                    if (profile?.quality.cost == CostTier.free)
                      const _MetaChip(
                        label: '🆓 Free',
                        kind: StatusChipKind.success,
                      )
                    else if (profile?.quality.cost == CostTier.cheap)
                      const _MetaChip(
                        label: '💰 Low cost',
                        kind: StatusChipKind.success,
                      ),
                    if (model.contextWindow != null)
                      _MetaChip(
                        label: '${(model.contextWindow! / 1000).round()}k ctx',
                      ),
                    if (model.capabilities.vision)
                      const _MetaChip(label: '👁 Vision'),
                    if (model.capabilities.tools)
                      const _MetaChip(label: '🔧 Tools'),
                  ],
                ),
              ],

              const SizedBox(height: AppSpacing.md),

              // ── Accept button ─────────────────────────────────────────────
              SizedBox(
                width: double.infinity,
                child: isPrimary
                    ? FilledButton(
                        onPressed: onAccept,
                        child: const Text('Use this model'),
                      )
                    : OutlinedButton(
                        onPressed: onAccept,
                        child: const Text('Use this model'),
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MetaChip extends StatelessWidget {
  final String label;
  final StatusChipKind kind;
  const _MetaChip({required this.label, this.kind = StatusChipKind.neutral});

  @override
  Widget build(BuildContext context) =>
      StatusChip(label: label, kind: kind, fontSize: 10);
}

// ═══════════════════════════════════════════════════════════════════════════
// RECOMMEND BUTTON — shown in the composer controls row
// ═══════════════════════════════════════════════════════════════════════════

/// Tappable chip that triggers a recommendation for the current prompt text.
///
/// Shows a loading spinner while the engine runs and an "active" state when
/// a recommendation has been generated.
class RecommendButton extends StatelessWidget {
  /// Current text in the composer input field.
  final String promptText;

  const RecommendButton({super.key, required this.promptText});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final recProv = context.watch<RecommendationProvider>();
    final isLoading = recProv.isLoading;
    final hasResult = recProv.hasResult;

    return Tooltip(
      message: 'Recommend a model for this prompt',
      child: InkWell(
        borderRadius: BorderRadius.circular(AppRadius.chip),
        onTap: isLoading ? null : () => _onTap(context, recProv),
        child: Container(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.sm,
            vertical: AppSpacing.xs,
          ),
          decoration: BoxDecoration(
            color: hasResult
                ? cs.secondaryContainer
                : cs.surfaceContainerHighest.withAlpha(80),
            borderRadius: BorderRadius.circular(AppRadius.chip),
            border: Border.all(
              color: hasResult
                  ? cs.secondary.withAlpha(80)
                  : cs.outlineVariant.withAlpha(60),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (isLoading)
                SizedBox(
                  width: 12,
                  height: 12,
                  child: CircularProgressIndicator(
                    strokeWidth: 1.5,
                    color: cs.secondary,
                  ),
                )
              else
                Icon(
                  Icons.auto_awesome_rounded,
                  size: 13,
                  color: hasResult ? cs.secondary : cs.onSurfaceVariant,
                ),
              const SizedBox(width: 4),
              Text(
                hasResult ? 'See recommendation' : 'Recommend',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: hasResult
                      ? cs.onSecondaryContainer
                      : cs.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _onTap(
    BuildContext context,
    RecommendationProvider recProv,
  ) async {
    // If there is already a result, show the sheet directly.
    if (recProv.hasResult) {
      _showSheet(context, recProv.currentResult!);
      return;
    }

    // Run the engine.
    final result = await recProv.forceRecommend(
      promptText,
      requiresVision: context.read<AttachmentProvider>().requiresVision,
    );
    if (result == null) return;
    if (!context.mounted) return;
    _showSheet(context, result);
  }

  void _showSheet(BuildContext context, RecommendationResult result) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (_) => RecommendationSheet(result: result),
    );
  }
}
