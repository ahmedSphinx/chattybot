import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../providers/attachment_provider.dart';
import '../theme/app_theme.dart';

/// Bottom sheet that offers attachment source choices:
///   Gallery, Camera, File.
///
/// Tapping any option starts processing and dismisses the sheet.
class AttachPickerSheet extends StatelessWidget {
  const AttachPickerSheet({super.key});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final theme = Theme.of(context);
    final attProv = context.read<AttachmentProvider>();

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
            'Add Attachment',
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            'Images, PDFs, and text files are supported.',
            style: theme.textTheme.bodySmall?.copyWith(color: cs.outline),
          ),
          const SizedBox(height: AppSpacing.lg),

          // ── Gallery ─────────────────────────────────────────────────────
          _SourceTile(
            icon: Icons.photo_library_outlined,
            color: cs.primary,
            label: 'Photo Library',
            description: 'Select images from your gallery',
            onTap: () async {
              Navigator.pop(context);
              await attProv.pickImages();
            },
          ),
          const SizedBox(height: AppSpacing.sm),

          // ── Camera ──────────────────────────────────────────────────────
          _SourceTile(
            icon: Icons.camera_alt_outlined,
            color: Colors.green.shade600,
            label: 'Camera',
            description: 'Take a new photo',
            onTap: () async {
              Navigator.pop(context);
              await attProv.capturePhoto();
            },
          ),
          const SizedBox(height: AppSpacing.sm),

          // ── File ────────────────────────────────────────────────────────
          _SourceTile(
            icon: Icons.attach_file_rounded,
            color: cs.tertiary,
            label: 'Files',
            description: 'PDF, text, code, and document files',
            onTap: () async {
              Navigator.pop(context);
              await attProv.pickFiles();
            },
          ),

          const SizedBox(height: AppSpacing.sm),
        ],
      ),
    );
  }
}

class _SourceTile extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String label;
  final String description;
  final VoidCallback onTap;

  const _SourceTile({
    required this.icon,
    required this.color,
    required this.label,
    required this.description,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(AppRadius.item),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(
            vertical: AppSpacing.sm,
            horizontal: AppSpacing.xs,
          ),
          child: Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: color.withAlpha(24),
                  borderRadius: BorderRadius.circular(AppRadius.md),
                ),
                child: Icon(icon, color: color, size: 20),
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      label,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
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
                size: 18,
                color: theme.colorScheme.outline,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
