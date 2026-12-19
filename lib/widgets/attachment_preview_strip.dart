import 'dart:io';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/attachment.dart';
import '../providers/attachment_provider.dart';
import '../theme/app_theme.dart';

// ═══════════════════════════════════════════════════════════════════════════
// ATTACHMENT PREVIEW STRIP
// ═══════════════════════════════════════════════════════════════════════════
//
// Horizontally scrollable strip of attachment chips shown above the composer
// text field when the user has staged attachments.

class AttachmentPreviewStrip extends StatelessWidget {
  const AttachmentPreviewStrip({super.key});

  @override
  Widget build(BuildContext context) {
    final attProv = context.watch<AttachmentProvider>();
    if (!attProv.hasAttachments) return const SizedBox.shrink();

    final staged = attProv.stagedAttachments;
    final readyCount = staged.where((a) => a.isReady).length;
    final failedCount = staged.where((a) => !a.isReady && a.hasError).length;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs),
          child: Row(
            children: [
              Text(
                '$readyCount attached',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: Theme.of(context).colorScheme.outline,
                ),
              ),
              if (failedCount > 0) ...[
                const SizedBox(width: AppSpacing.xs),
                Text(
                  '$failedCount failed — will not be sent',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: Theme.of(context).colorScheme.error,
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.xs),
        SizedBox(
          height: 76,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.sm,
              vertical: AppSpacing.xs,
            ),
            itemCount: staged.length,
            separatorBuilder: (_, _) => const SizedBox(width: AppSpacing.xs),
            itemBuilder: (ctx, i) {
              final a = staged[i];
              return _AttachmentChip(
                attachment: a,
                onRemove: () => attProv.removeAttachment(a.id),
              );
            },
          ),
        ),
      ],
    );
  }
}

// ── Single attachment chip ────────────────────────────────────────────────

class _AttachmentChip extends StatelessWidget {
  final Attachment attachment;
  final VoidCallback onRemove;

  const _AttachmentChip({required this.attachment, required this.onRemove});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;

    return Container(
      width: 68,
      height: 68,
      decoration: BoxDecoration(
        color: cs.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(AppRadius.sm),
        border: Border.all(
          color: attachment.hasError
              ? cs.error.withAlpha(120)
              : cs.outlineVariant.withAlpha(80),
        ),
      ),
      child: Stack(
        children: [
          // ── Content ─────────────────────────────────────────────────────
          ClipRRect(
            borderRadius: BorderRadius.circular(AppRadius.sm - 1),
            child: _AttachmentThumbnail(attachment: attachment),
          ),

          // ── Remove button ────────────────────────────────────────────────
          Positioned(
            top: 0,
            right: 0,
            child: Semantics(
              label: 'Remove ${attachment.fileName}',
              button: true,
              child: Material(
                color: cs.surfaceContainerHighest,
                shape: const CircleBorder(),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: onRemove,
                  child: SizedBox(
                    width: 24,
                    height: 24,
                    child: Icon(
                      Icons.close_rounded,
                      size: 14,
                      color: cs.onSurfaceVariant,
                    ),
                  ),
                ),
              ),
            ),
          ),

          // ── Processing indicator ─────────────────────────────────────────
          if (attachment.isProcessing)
            Positioned.fill(
              child: Container(
                decoration: BoxDecoration(
                  color: cs.surface.withAlpha(160),
                  borderRadius: BorderRadius.circular(AppRadius.sm - 1),
                ),
                child: const Center(
                  child: SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                ),
              ),
            ),

          // ── Error indicator ──────────────────────────────────────────────
          if (attachment.hasError)
            Positioned(
              bottom: 2,
              left: 2,
              right: 2,
              child: Tooltip(
                message: attachment.errorMessage ?? 'Error',
                child: Icon(
                  Icons.error_outline_rounded,
                  size: 14,
                  color: cs.error,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

// ── Thumbnail content ─────────────────────────────────────────────────────

class _AttachmentThumbnail extends StatelessWidget {
  final Attachment attachment;
  const _AttachmentThumbnail({required this.attachment});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;

    // Image thumbnail from stable path.
    if (attachment.isImage && attachment.stablePath != null) {
      return Image.file(
        File(attachment.stablePath!),
        width: 68,
        height: 68,
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => _FileIconContent(
          attachment: attachment,
          cs: cs,
        ),
      );
    }

    return _FileIconContent(attachment: attachment, cs: cs);
  }
}

class _FileIconContent extends StatelessWidget {
  final Attachment attachment;
  final ColorScheme cs;
  const _FileIconContent({required this.attachment, required this.cs});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 68,
      height: 68,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            _iconFor(attachment.type),
            size: 22,
            color: _colorFor(attachment.type, cs),
          ),
          const SizedBox(height: AppSpacing.xs),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs),
            child: Text(
              _shortName(attachment.fileName),
              style: TextStyle(
                fontSize: 10,
                color: cs.onSurfaceVariant,
                height: 1.2,
              ),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
            ),
          ),
        ],
      ),
    );
  }

  IconData _iconFor(AttachmentType type) {
    switch (type) {
      case AttachmentType.image:       return Icons.image_outlined;
      case AttachmentType.pdf:         return Icons.picture_as_pdf_outlined;
      case AttachmentType.textFile:    return Icons.description_outlined;
      case AttachmentType.unsupported: return Icons.insert_drive_file_outlined;
    }
  }

  Color _colorFor(AttachmentType type, ColorScheme cs) {
    switch (type) {
      case AttachmentType.image:       return cs.primary;
      case AttachmentType.pdf:         return cs.error;
      case AttachmentType.textFile:    return cs.tertiary;
      case AttachmentType.unsupported: return cs.outline;
    }
  }

  String _shortName(String name) {
    if (name.length <= 10) return name;
    final ext = name.contains('.') ? '.${name.split('.').last}' : '';
    final base = ext.isNotEmpty ? name.substring(0, name.length - ext.length) : name;
    return '${base.substring(0, (10 - ext.length).clamp(1, base.length))}…$ext';
  }
}
