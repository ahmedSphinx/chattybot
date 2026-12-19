import 'package:flutter/material.dart';

import '../intelligence/intelligence_catalog.dart';
import '../intelligence/model_profile.dart';
import '../models/model_info.dart';
import '../theme/app_theme.dart';

// ignore helper — contextTierFromTokens is a top-level function in model_profile.dart

// ═══════════════════════════════════════════════════════════════════════════
// MODEL GUIDE SHEET
// ═══════════════════════════════════════════════════════════════════════════
//
// Shows human-friendly intelligence about a model.
// Opened by long-pressing a model tile in the picker, or from a dedicated
// info button.

class ModelGuideSheet extends StatelessWidget {
  final ModelInfo model;

  const ModelGuideSheet({super.key, required this.model});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final profile = IntelligenceCatalog.forModel(
      model.providerId,
      model.modelId,
    );
    final accent = ProviderColors.forId(model.providerId);

    return ClipRRect(
      borderRadius: const BorderRadius.vertical(
        top: Radius.circular(AppRadius.sheet),
      ),
      child: Container(
        color: cs.surface,
        child: DraggableScrollableSheet(
          initialChildSize: 0.60,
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

                    // ── Model header ────────────────────────────────────────
                    Padding(
                      padding: const EdgeInsets.fromLTRB(
                        AppSpacing.lg,
                        0,
                        AppSpacing.lg,
                        AppSpacing.md,
                      ),
                      child: Row(
                        children: [
                          Container(
                            width: 48,
                            height: 48,
                            decoration: BoxDecoration(
                              color: accent.withAlpha(24),
                              borderRadius: BorderRadius.circular(AppRadius.md),
                              border: Border.all(color: accent.withAlpha(60)),
                            ),
                            alignment: Alignment.center,
                            child: Icon(
                              Icons.smart_toy_outlined,
                              color: accent,
                              size: 24,
                            ),
                          ),
                          const SizedBox(width: AppSpacing.md),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  model.displayName,
                                  style: theme.textTheme.titleMedium?.copyWith(
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                Text(
                                  model.providerId,
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: cs.outline,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),

                    // ── Quick stats chips ────────────────────────────────────
                    Padding(
                      padding: const EdgeInsets.fromLTRB(
                        AppSpacing.lg,
                        0,
                        AppSpacing.lg,
                        AppSpacing.md,
                      ),
                      child: Wrap(
                        spacing: AppSpacing.xs,
                        runSpacing: AppSpacing.xs,
                        children: [
                          if (model.contextWindow != null)
                            StatusChip(
                              label:
                                  '${(model.contextWindow! / 1000).round()}k context',
                              kind: StatusChipKind.primary,
                            ),
                          if (model.inputPricePer1M != null)
                            StatusChip(
                              label:
                                  '\$${model.inputPricePer1M!.toStringAsFixed(2)}/1M in',
                              kind: StatusChipKind.neutral,
                            ),
                          if (model.capabilities.vision)
                            const StatusChip(
                              label: '👁 Vision',
                              kind: StatusChipKind.tertiary,
                            ),
                          if (model.capabilities.tools)
                            const StatusChip(
                              label: '🔧 Tools',
                              kind: StatusChipKind.tertiary,
                            ),
                          if (model.capabilities.reasoning)
                            const StatusChip(
                              label: '🧠 Reasoning',
                              kind: StatusChipKind.tertiary,
                            ),
                          if (profile?.quality.speed == SpeedTier.fast)
                            const StatusChip(
                              label: '⚡ Fast',
                              kind: StatusChipKind.success,
                            ),
                          if (profile?.quality.cost == CostTier.free)
                            const StatusChip(
                              label: '🆓 Free',
                              kind: StatusChipKind.success,
                            )
                          else if (profile?.quality.cost == CostTier.cheap)
                            const StatusChip(
                              label: '💰 Low cost',
                              kind: StatusChipKind.success,
                            ),
                          if (model.availability ==
                              ModelAvailability.unavailable)
                            const StatusChip(
                              label: 'Unavailable',
                              kind: StatusChipKind.error,
                            ),
                        ],
                      ),
                    ),

                    const Divider(height: 1),
                    const SizedBox(height: AppSpacing.md),

                    if (profile == null) ...[
                      // ── No profile — show raw metadata ───────────────────
                      _Section(
                        title: 'Model details',
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            _MetaRow(label: 'Model ID', value: model.modelId),
                            _MetaRow(
                              label: 'Provider',
                              value: model.providerId,
                            ),
                            if (model.contextWindow != null)
                              _MetaRow(
                                label: 'Context window',
                                value: '${model.contextWindow} tokens',
                              ),
                            if (model.inputPricePer1M != null)
                              _MetaRow(
                                label: 'Input price',
                                value:
                                    '\$${model.inputPricePer1M!.toStringAsFixed(4)} / 1M tokens',
                              ),
                            if (model.outputPricePer1M != null)
                              _MetaRow(
                                label: 'Output price',
                                value:
                                    '\$${model.outputPricePer1M!.toStringAsFixed(4)} / 1M tokens',
                              ),
                          ],
                        ),
                      ),
                    ] else ...[
                      // ── Description ────────────────────────────────────────
                      if (profile.description != null)
                        _Section(
                          title: 'About',
                          child: Text(
                            profile.description!,
                            style: theme.textTheme.bodyMedium,
                          ),
                        ),

                      // ── Best for ───────────────────────────────────────────
                      if (profile.primaryUseCases.isNotEmpty)
                        _Section(
                          title: 'Best for',
                          child: Wrap(
                            spacing: AppSpacing.xs,
                            runSpacing: AppSpacing.xs,
                            children: [
                              ...profile.primaryUseCases.map(
                                (uc) =>
                                    _UseCaseChip(useCase: uc, primary: true),
                              ),
                              ...profile.secondaryUseCases.map(
                                (uc) =>
                                    _UseCaseChip(useCase: uc, primary: false),
                              ),
                            ],
                          ),
                        ),

                      // ── Strengths ──────────────────────────────────────────
                      if (profile.strengths.isNotEmpty)
                        _Section(
                          title: 'Strengths',
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: profile.strengths
                                .map(
                                  (s) => _BulletRow(
                                    text: s,
                                    color: Colors.green.shade600,
                                    icon: Icons.check_circle_outline_rounded,
                                  ),
                                )
                                .toList(),
                          ),
                        ),

                      // ── Limitations ────────────────────────────────────────
                      if (profile.limitations.isNotEmpty)
                        _Section(
                          title: 'Limitations',
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: profile.limitations
                                .map(
                                  (l) => _BulletRow(
                                    text: l,
                                    color: Theme.of(
                                      context,
                                    ).colorScheme.outline,
                                    icon: Icons.remove_circle_outline_rounded,
                                  ),
                                )
                                .toList(),
                          ),
                        ),

                      // ── Quality indicators ────────────────────────────────
                      _Section(
                        title: 'Quality',
                        child: _QualityGrid(quality: profile.quality),
                      ),

                      // ── Context ────────────────────────────────────────────
                      _Section(
                        title: 'Context window',
                        child: Text(
                          model.contextWindow != null
                              ? '${model.contextWindow} tokens '
                                    '(${profile.contextTier.label})'
                              : profile.contextTier.label,
                          style: theme.textTheme.bodyMedium,
                        ),
                      ),

                      // ── Pricing ───────────────────────────────────────────
                      if (model.inputPricePer1M != null ||
                          model.outputPricePer1M != null)
                        _Section(
                          title: 'Pricing',
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              if (model.inputPricePer1M != null)
                                _MetaRow(
                                  label: 'Input',
                                  value:
                                      '\$${model.inputPricePer1M!.toStringAsFixed(4)} / 1M tokens',
                                ),
                              if (model.outputPricePer1M != null)
                                _MetaRow(
                                  label: 'Output',
                                  value:
                                      '\$${model.outputPricePer1M!.toStringAsFixed(4)} / 1M tokens',
                                ),
                            ],
                          ),
                        ),
                    ],

                    // ── Technical details ─────────────────────────────────────
                    _Section(
                      title: 'Technical details',
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _MetaRow(label: 'Model ID', value: model.modelId),
                          _MetaRow(
                            label: 'Source',
                            value: model.discoverySource.name,
                          ),
                        ],
                      ),
                    ),

                    SizedBox(
                      height:
                          AppSpacing.xxxl +
                          MediaQuery.of(context).viewPadding.bottom,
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
}

// ── Quality grid ─────────────────────────────────────────────────────────────

class _QualityGrid extends StatelessWidget {
  final ModelQuality quality;
  const _QualityGrid({required this.quality});

  @override
  Widget build(BuildContext context) {
    final rows = <_QualityRow>[
      _QualityRow('Coding', quality.coding),
      _QualityRow('Reasoning', quality.reasoning),
      _QualityRow('Writing', quality.writing),
      _QualityRow('Research', quality.research),
      _QualityRow('Math', quality.math),
      _QualityRow('Vision', quality.vision),
      _QualityRow('Tool use', quality.toolUse),
      _QualityRow('General chat', quality.generalChat),
    ].where((r) => r.qi.level != QualityLevel.unknown).toList();

    if (rows.isEmpty) {
      return Text(
        'Quality data not available for this model.',
        style: Theme.of(context).textTheme.bodySmall?.copyWith(
          color: Theme.of(context).colorScheme.outline,
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: rows
          .map((r) => _QualityTileRow(label: r.label, qi: r.qi))
          .toList(),
    );
  }
}

class _QualityRow {
  final String label;
  final QualityIndicator qi;
  const _QualityRow(this.label, this.qi);
}

class _QualityTileRow extends StatelessWidget {
  final String label;
  final QualityIndicator qi;
  const _QualityTileRow({required this.label, required this.qi});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final level = qi.level;

    Color color;
    switch (level) {
      case QualityLevel.excellent:
        color = Colors.green.shade600;
      case QualityLevel.good:
        color = cs.primary;
      case QualityLevel.adequate:
        color = cs.outline;
      case QualityLevel.unknown:
        color = cs.outlineVariant;
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.xs),
      child: Row(
        children: [
          SizedBox(
            width: 90,
            child: Text(label, style: Theme.of(context).textTheme.bodySmall),
          ),
          const SizedBox(width: AppSpacing.sm),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
            decoration: BoxDecoration(
              color: color.withAlpha(28),
              borderRadius: BorderRadius.circular(AppRadius.chip),
              border: Border.all(color: color.withAlpha(80)),
            ),
            child: Text(
              level.label,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: color,
              ),
            ),
          ),
          if (qi.note != null) ...[
            const SizedBox(width: AppSpacing.xs),
            Expanded(
              child: Text(
                qi.note!,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: cs.outline,
                  fontSize: 11,
                ),
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

// ── Use case chip ─────────────────────────────────────────────────────────────

class _UseCaseChip extends StatelessWidget {
  final UseCase useCase;
  final bool primary;
  const _UseCaseChip({required this.useCase, required this.primary});

  @override
  Widget build(BuildContext context) {
    return StatusChip(
      label: '${useCase.emoji} ${useCase.label}',
      kind: primary ? StatusChipKind.primary : StatusChipKind.neutral,
    );
  }
}

// ── Shared sub-widgets ────────────────────────────────────────────────────────

class _Section extends StatelessWidget {
  final String title;
  final Widget child;
  const _Section({required this.title, required this.child});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.lg,
        0,
        AppSpacing.lg,
        AppSpacing.md,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [SectionLabel(title), child],
      ),
    );
  }
}

class _MetaRow extends StatelessWidget {
  final String label;
  final String value;
  const _MetaRow({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.xs),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 100,
            child: Text(
              label,
              style: Theme.of(
                context,
              ).textTheme.bodySmall?.copyWith(color: cs.outline),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: Theme.of(
                context,
              ).textTheme.bodySmall?.copyWith(fontWeight: FontWeight.w500),
            ),
          ),
        ],
      ),
    );
  }
}

class _BulletRow extends StatelessWidget {
  final String text;
  final Color color;
  final IconData icon;
  const _BulletRow({
    required this.text,
    required this.color,
    this.icon = Icons.circle,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.xs),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Icon(icon, size: 14, color: color),
          ),
          const SizedBox(width: AppSpacing.xs),
          Expanded(
            child: Text(text, style: Theme.of(context).textTheme.bodyMedium),
          ),
        ],
      ),
    );
  }
}
