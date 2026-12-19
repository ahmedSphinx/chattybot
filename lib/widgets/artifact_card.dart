import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/artifact.dart';
import '../models/content_part.dart';
import '../providers/artifact_provider.dart';
import '../theme/app_theme.dart';
import '../screens/artifact_screen.dart';

// ═══════════════════════════════════════════════════════════════════════════
// ARTIFACT CARD
// ═══════════════════════════════════════════════════════════════════════════
//
// Renders a compact artifact reference inside a message bubble.
// Appears below normal message text when the message has ArtifactPart(s).
//
// Shows:
//   - Type icon + colored accent
//   - Artifact title
//   - Type / language badge
//   - Version indicator
//   - Action buttons: Open, Edit (disabled while generating)
//
// Tapping Open navigates to ArtifactScreen.

class ArtifactCard extends StatefulWidget {
  final ArtifactPart part;

  const ArtifactCard({super.key, required this.part});

  @override
  State<ArtifactCard> createState() => _ArtifactCardState();
}

class _ArtifactCardState extends State<ArtifactCard> {
  /// Owned once in initState so parent rebuilds (e.g. streaming messages)
  /// don't re-fetch metadata and flash the loading shell on every frame.
  late final Future<Artifact?> _metaFuture;

  @override
  void initState() {
    super.initState();
    _metaFuture = context
        .read<ArtifactProvider>()
        .loadArtifactMeta(widget.part.artifactId);
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Artifact?>(
      future: _metaFuture,
      builder: (context, snap) {
        if (snap.connectionState == ConnectionState.waiting) {
          return _ArtifactCardShell(
            artifactId: widget.part.artifactId,
            title: widget.part.title,
            type: widget.part.type,
            language: null,
            version: widget.part.initialVersion,
            isLoading: true,
            isDeleted: false,
          );
        }

        final artifact = snap.data;
        if (artifact == null) {
          return _ArtifactCardShell(
            artifactId: widget.part.artifactId,
            title: widget.part.title,
            type: widget.part.type,
            language: null,
            version: widget.part.initialVersion,
            isLoading: false,
            isDeleted: true,
          );
        }

        return _ArtifactCardShell(
          artifactId: artifact.id,
          title: artifact.title,
          type: artifact.type.name,
          language: artifact.language,
          version: artifact.currentVersion,
          isLoading: false,
          isDeleted: artifact.isDeleted,
          status: artifact.status,
        );
      },
    );
  }
}

class _ArtifactCardShell extends StatelessWidget {
  final String artifactId;
  final String title;
  final String type;
  final String? language;
  final int version;
  final bool isLoading;
  final bool isDeleted;
  final ArtifactStatus? status;

  const _ArtifactCardShell({
    required this.artifactId,
    required this.title,
    required this.type,
    required this.language,
    required this.version,
    required this.isLoading,
    required this.isDeleted,
    this.status,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final theme = Theme.of(context);
    final color = _colorForType(type, cs);

    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.sm),
      child: Container(
        decoration: BoxDecoration(
          color: cs.surface,
          borderRadius: BorderRadius.circular(AppRadius.card),
          border: Border.all(color: color.withAlpha(80), width: 1.5),
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // ── Header ────────────────────────────────────────────────────
            Container(
              color: color.withAlpha(20),
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.md,
                vertical: AppSpacing.sm,
              ),
              child: Row(
                children: [
                  Icon(_iconForType(type), size: 16, color: color),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: Text(
                      title,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                        color: cs.onSurface,
                      ),
                      overflow: TextOverflow.ellipsis,
                      maxLines: 1,
                    ),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  _TypeBadge(type: type, language: language, color: color),
                ],
              ),
            ),

            // ── Body / footer ─────────────────────────────────────────────
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.md,
                AppSpacing.sm,
                AppSpacing.md,
                AppSpacing.sm,
              ),
              child: Row(
                children: [
                  // Version + status info
                  if (isLoading)
                    SizedBox(
                      height: 12,
                      width: 12,
                      child: CircularProgressIndicator(
                        strokeWidth: 1.5,
                        color: color,
                      ),
                    )
                  else if (isDeleted)
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.delete_outline_rounded,
                          size: 12,
                          color: cs.outline,
                        ),
                        const SizedBox(width: 3),
                        Text(
                          'Deleted',
                          style: TextStyle(fontSize: 11, color: cs.outline),
                        ),
                      ],
                    )
                  else if (status == ArtifactStatus.generating)
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        SizedBox(
                          height: 12,
                          width: 12,
                          child: CircularProgressIndicator(
                            strokeWidth: 1.5,
                            color: color,
                          ),
                        ),
                        const SizedBox(width: 4),
                        Text(
                          'Generating…',
                          style: TextStyle(fontSize: 11, color: cs.outline),
                        ),
                      ],
                    )
                  else
                    Text(
                      'v$version',
                      style: TextStyle(
                        fontSize: 11,
                        color: cs.outline,
                        fontWeight: FontWeight.w500,
                      ),
                    ),

                  const Spacer(),

                  // Action buttons (hidden while generating — Open/Edit
                  // would land on an empty "Generating…" screen).
                  if (!isDeleted && !isLoading)
                    _CardActions(
                      artifactId: artifactId,
                      type: type,
                      color: color,
                      enabled: status != ArtifactStatus.generating,
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  static Color _colorForType(String type, ColorScheme cs) =>
      ArtifactTypeColors.forType(type, cs);

  static IconData _iconForType(String type) =>
      ArtifactTypeColors.iconForType(type);
}

class _TypeBadge extends StatelessWidget {
  final String type;
  final String? language;
  final Color color;

  const _TypeBadge({
    required this.type,
    required this.language,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    final label = (type == 'code' && language != null && language!.isNotEmpty)
        ? language!.toUpperCase()
        : type.toUpperCase();

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: color.withAlpha(25),
        borderRadius: BorderRadius.circular(AppRadius.xs),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 10,
          fontWeight: FontWeight.w700,
          color: color,
          letterSpacing: 0.4,
        ),
      ),
    );
  }
}

class _CardActions extends StatelessWidget {
  final String artifactId;
  final String type;
  final Color color;
  final bool enabled;

  const _CardActions({
    required this.artifactId,
    required this.type,
    required this.color,
    required this.enabled,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        _ActionButton(
          icon: Icons.open_in_new_rounded,
          label: 'Open',
          color: color,
          enabled: enabled,
          onTap: () => _openArtifact(context),
        ),
        const SizedBox(width: AppSpacing.xs),
        _ActionButton(
          icon: Icons.edit_outlined,
          label: 'Edit',
          color: color,
          enabled: enabled,
          onTap: () => _openArtifact(context, startEditing: true),
        ),
      ],
    );
  }

  void _openArtifact(BuildContext context, {bool startEditing = false}) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ArtifactScreen(
          artifactId: artifactId,
          startEditing: startEditing,
        ),
      ),
    );
  }
}

class _ActionButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color color;
  final bool enabled;
  final VoidCallback onTap;

  const _ActionButton({
    required this.icon,
    required this.label,
    required this.color,
    required this.enabled,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: label,
      button: true,
      enabled: enabled,
      child: InkWell(
        onTap: enabled ? onTap : null,
        borderRadius: BorderRadius.circular(AppRadius.sm),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.sm,
            vertical: AppSpacing.sm,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                icon,
                size: 15,
                color: enabled ? color : color.withAlpha(90),
              ),
              const SizedBox(width: AppSpacing.xs),
              Text(
                label,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: enabled ? color : color.withAlpha(90),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
