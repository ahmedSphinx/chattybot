import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../intelligence/intelligence_catalog.dart';
import '../intelligence/provider_intelligence.dart';
import '../models/provider_definition.dart';
import '../theme/app_theme.dart';

// ═══════════════════════════════════════════════════════════════════════════
// PROVIDER GUIDE SHEET
// ═══════════════════════════════════════════════════════════════════════════
//
// Shows the complete intelligence guide for a provider.
// Opened from ProviderDetailScreen via the Guide button.

class ProviderGuideSheet extends StatelessWidget {
  final ProviderDefinition definition;

  const ProviderGuideSheet({super.key, required this.definition});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final intel = IntelligenceCatalog.forProvider(definition.id);

    if (intel == null) {
      // No guide for this provider (custom providers, etc.)
      return _NoGuideSheet(definition: definition);
    }

    final guide = intel.guide;
    final accent = ProviderColors.forId(definition.id);

    return ClipRRect(
      borderRadius: const BorderRadius.vertical(
        top: Radius.circular(AppRadius.sheet),
      ),
      child: Container(
        color: cs.surface,
        child: DraggableScrollableSheet(
          initialChildSize: 0.78,
          minChildSize: 0.45,
          maxChildSize: 0.96,
          expand: false,
          builder: (_, scrollCtrl) => CustomScrollView(
            controller: scrollCtrl,
            slivers: [
              SliverToBoxAdapter(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const DragHandle(),

                    // ── Provider header ─────────────────────────────────────
                    Container(
                      margin: const EdgeInsets.fromLTRB(
                        AppSpacing.lg,
                        0,
                        AppSpacing.lg,
                        AppSpacing.md,
                      ),
                      padding: const EdgeInsets.all(AppSpacing.md),
                      decoration: BoxDecoration(
                        color: accent.withAlpha(18),
                        borderRadius: BorderRadius.circular(AppRadius.card),
                        border: Border.all(color: accent.withAlpha(50)),
                      ),
                      child: Row(
                        children: [
                          ProviderAvatar(
                            providerId: definition.id,
                            providerName: definition.displayName,
                            size: 44,
                          ),
                          const SizedBox(width: AppSpacing.md),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  intel.displayName,
                                  style: theme.textTheme.titleMedium?.copyWith(
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  intel.tagline,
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

                    // ── Description ─────────────────────────────────────────
                    _Section(
                      title: 'About',
                      child: Text(
                        guide.description,
                        style: theme.textTheme.bodyMedium,
                      ),
                    ),

                    // ── Strengths / Limitations ─────────────────────────────
                    if (guide.strengths.isNotEmpty ||
                        guide.limitations.isNotEmpty)
                      _Section(
                        title: 'Strengths & Limitations',
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            ...guide.strengths.map(
                              (s) => _BulletRow(
                                text: s,
                                color: Colors.green.shade600,
                                icon: Icons.check_circle_outline_rounded,
                              ),
                            ),
                            if (guide.limitations.isNotEmpty &&
                                guide.strengths.isNotEmpty)
                              const SizedBox(height: AppSpacing.xs),
                            ...guide.limitations.map(
                              (l) => _BulletRow(
                                text: l,
                                color: cs.outline,
                                icon: Icons.remove_circle_outline_rounded,
                              ),
                            ),
                          ],
                        ),
                      ),

                    // ── Best for ────────────────────────────────────────────
                    if (guide.recommendedFor.isNotEmpty)
                      _Section(
                        title: 'Best for',
                        child: Wrap(
                          spacing: AppSpacing.xs,
                          runSpacing: AppSpacing.xs,
                          children: guide.recommendedFor
                              .map(
                                (r) => StatusChip(
                                  label: r,
                                  kind: StatusChipKind.primary,
                                ),
                              )
                              .toList(),
                        ),
                      ),

                    // ── Pricing ─────────────────────────────────────────────
                    if (guide.billingModel != null ||
                        guide.hasFreeTier != null ||
                        guide.freeTierDescription != null)
                      _Section(
                        title: 'Pricing',
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (guide.hasFreeTier == true)
                              _BulletRow(
                                text:
                                    guide.freeTierDescription ??
                                    'Free tier available.',
                                color: Colors.green.shade600,
                                icon: Icons.check_circle_outline_rounded,
                              ),
                            if (guide.hasFreeTier == false)
                              _BulletRow(
                                text: 'No free tier — pay-per-use.',
                                color: cs.outline,
                                icon: Icons.info_outline_rounded,
                              ),
                            if (guide.billingModel != null) ...[
                              const SizedBox(height: AppSpacing.xs),
                              Text(
                                guide.billingModel!,
                                style: theme.textTheme.bodyMedium,
                              ),
                            ],
                          ],
                        ),
                      ),

                    // ── Limits ──────────────────────────────────────────────
                    if (guide.limits.isNotEmpty)
                      _Section(
                        title: 'Limits',
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: guide.limits
                              .map(
                                (l) => _BulletRow(text: l, color: cs.outline),
                              )
                              .toList(),
                        ),
                      ),

                    // ── Setup steps ─────────────────────────────────────────
                    if (guide.setupSteps.isNotEmpty)
                      _Section(
                        title: 'How to set up',
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            ...guide.setupSteps.asMap().entries.map(
                              (e) => _NumberedRow(
                                number: e.key + 1,
                                text: e.value,
                              ),
                            ),
                            if (guide.testingTip != null) ...[
                              const SizedBox(height: AppSpacing.sm),
                              _TipBox(text: guide.testingTip!),
                            ],
                          ],
                        ),
                      ),

                    // ── Credential guide ────────────────────────────────────
                    if (guide.credentialGuide != null)
                      _CredentialGuideSection(cg: guide.credentialGuide!),

                    // ── Troubleshooting ─────────────────────────────────────
                    if (guide.troubleshooting.isNotEmpty)
                      _Section(
                        title: 'Troubleshooting',
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: guide.troubleshooting
                              .map(
                                (t) => _BulletRow(text: t, color: cs.outline),
                              )
                              .toList(),
                        ),
                      ),

                    // ── Official links ──────────────────────────────────────
                    if (guide.officialLinks.isNotEmpty)
                      _Section(
                        title: 'Official links',
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: guide.officialLinks
                              .map((l) => _LinkRow(link: l))
                              .toList(),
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

// ── Credential guide section ─────────────────────────────────────────────────

class _CredentialGuideSection extends StatelessWidget {
  final CredentialGuide cg;
  const _CredentialGuideSection({required this.cg});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    return _Section(
      title: 'Getting your credential',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            cg.credentialType,
            style: theme.textTheme.bodyMedium?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          ...cg.steps.asMap().entries.map(
            (e) => _NumberedRow(number: e.key + 1, text: e.value),
          ),
          if (cg.whereToFind != null) ...[
            const SizedBox(height: AppSpacing.sm),
            _TipBox(text: 'Where to find it: ${cg.whereToFind!}'),
          ],
          if (cg.permissionsNote != null) ...[
            const SizedBox(height: AppSpacing.xs),
            _TipBox(text: cg.permissionsNote!),
          ],
          if (cg.commonErrors.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.md),
            Text(
              'Common errors',
              style: theme.textTheme.bodySmall?.copyWith(
                fontWeight: FontWeight.w700,
                color: cs.outline,
              ),
            ),
            const SizedBox(height: AppSpacing.xs),
            ...cg.commonErrors.map(
              (e) => _BulletRow(
                text: e,
                color: cs.error.withAlpha(200),
                icon: Icons.warning_amber_rounded,
              ),
            ),
          ],
          if (cg.officialLink != null) ...[
            const SizedBox(height: AppSpacing.md),
            _LinkRow(link: cg.officialLink!),
          ],
        ],
      ),
    );
  }
}

// ── No guide placeholder ─────────────────────────────────────────────────────

class _NoGuideSheet extends StatelessWidget {
  final ProviderDefinition definition;
  const _NoGuideSheet({required this.definition});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;

    return Container(
      decoration: BoxDecoration(
        color: cs.surface,
        borderRadius: const BorderRadius.vertical(
          top: Radius.circular(AppRadius.sheet),
        ),
      ),
      padding: EdgeInsets.fromLTRB(
        AppSpacing.lg,
        AppSpacing.lg,
        AppSpacing.lg,
        AppSpacing.lg + MediaQuery.of(context).viewPadding.bottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const DragHandle(),
          const SizedBox(height: AppSpacing.lg),
          EmptyState(
            icon: Icons.menu_book_rounded,
            title: 'No guide available',
            description:
                'This is a custom provider. Configure it using the settings '
                'in the provider detail screen.',
          ),
          const SizedBox(height: AppSpacing.lg),
        ],
      ),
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
        AppSpacing.lg,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [SectionLabel(title), child],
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

class _NumberedRow extends StatelessWidget {
  final int number;
  final String text;
  const _NumberedRow({required this.number, required this.text});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.sm),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 20,
            height: 20,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: cs.primaryContainer,
              shape: BoxShape.circle,
            ),
            child: Text(
              '$number',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: cs.onPrimaryContainer,
              ),
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Text(text, style: Theme.of(context).textTheme.bodyMedium),
          ),
        ],
      ),
    );
  }
}

class _TipBox extends StatelessWidget {
  final String text;
  const _TipBox({required this.text});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(AppSpacing.sm),
      decoration: BoxDecoration(
        color: cs.secondaryContainer.withAlpha(80),
        borderRadius: BorderRadius.circular(AppRadius.sm),
        border: Border.all(color: cs.secondary.withAlpha(60)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.lightbulb_outline_rounded, size: 14, color: cs.secondary),
          const SizedBox(width: AppSpacing.xs),
          Expanded(
            child: Text(
              text,
              style: Theme.of(
                context,
              ).textTheme.bodySmall?.copyWith(color: cs.onSurface),
            ),
          ),
        ],
      ),
    );
  }
}

class _LinkRow extends StatelessWidget {
  final OfficialLink link;
  const _LinkRow({required this.link});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final hasUrl = link.url != null;

    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.xs),
      child: InkWell(
        borderRadius: BorderRadius.circular(AppRadius.sm),
        onTap: hasUrl
            ? () async {
                // Open in the system browser; copy as a fallback.
                final messenger = ScaffoldMessenger.maybeOf(context);
                final uri = Uri.parse(link.url!);
                final launched = await launchUrl(
                  uri,
                  mode: LaunchMode.externalApplication,
                );
                if (launched) return;
                await Clipboard.setData(ClipboardData(text: link.url!));
                messenger?.showSnackBar(
                  const SnackBar(
                    content: Text(
                      'Could not open browser — URL copied instead.',
                    ),
                    duration: Duration(seconds: 2),
                  ),
                );
              }
            : null,
        child: Container(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.sm,
            vertical: AppSpacing.sm,
          ),
          child: Row(
            children: [
              Icon(
                hasUrl ? Icons.open_in_new_rounded : Icons.link_off_rounded,
                size: 14,
                color: hasUrl ? cs.primary : cs.outline,
              ),
              const SizedBox(width: AppSpacing.xs),
              Expanded(
                child: Text(
                  link.label,
                  style: TextStyle(
                    fontSize: AppFontSize.body,
                    color: hasUrl ? cs.primary : cs.outline,
                    decoration: hasUrl ? TextDecoration.underline : null,
                    decorationColor: cs.primary,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
