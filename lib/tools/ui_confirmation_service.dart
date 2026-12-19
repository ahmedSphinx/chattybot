/// Flutter UI-backed [ToolConfirmationService].
///
/// Shows a modal bottom sheet when a tool requires user confirmation.
/// Conforms to the security contract:
///   - Only [ConfirmationRequest.actionSummary] (key names, not values) is
///     displayed — never raw argument values.
///   - Returns [ConfirmationResponse.denied] on any error or if context is gone.
library;

import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import 'tool_call.dart';
import 'tool_confirmation.dart';
import 'tool_definition_ext.dart';

/// A [ToolConfirmationService] that presents a bottom sheet via a
/// [GlobalKey<NavigatorState>].
///
/// Usage — in main.dart or wherever the navigator key is held:
/// ```dart
/// final _navKey = GlobalKey<NavigatorState>();
/// final confirmationService = UiConfirmationService(navKey: _navKey);
/// final engine = ToolEngine.create(confirmationService: confirmationService);
/// ```
class UiConfirmationService implements ToolConfirmationService {
  final GlobalKey<NavigatorState> navKey;

  const UiConfirmationService({required this.navKey});

  @override
  bool requiresConfirmation(ToolEntry entry, ToolCall call) =>
      entry.effectivelyRequiresConfirmation;

  @override
  Future<ConfirmationResponse> requestConfirmation(
    ConfirmationRequest request,
  ) async {
    final context = navKey.currentContext;
    if (context == null) return ConfirmationResponse.denied;

    try {
      final result = await showModalBottomSheet<bool>(
        context: context,
        useSafeArea: true,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(
            top: Radius.circular(AppRadius.sheet),
          ),
        ),
        builder: (_) => _ConfirmationSheet(request: request),
      );
      return result == true
          ? ConfirmationResponse.approved
          : ConfirmationResponse.denied;
    } catch (_) {
      return ConfirmationResponse.denied;
    }
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// BOTTOM SHEET WIDGET
// ═══════════════════════════════════════════════════════════════════════════

class _ConfirmationSheet extends StatelessWidget {
  final ConfirmationRequest request;

  const _ConfirmationSheet({required this.request});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Padding(
      padding: EdgeInsets.fromLTRB(
        AppSpacing.xl,
        AppSpacing.md,
        AppSpacing.xl,
        AppSpacing.xxxl + MediaQuery.of(context).viewPadding.bottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Drag handle
          Center(child: const DragHandle()),
          const SizedBox(height: AppSpacing.lg),

          // Tool icon + name
          Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: colorScheme.primaryContainer,
                  borderRadius: BorderRadius.circular(AppRadius.md),
                ),
                child: Icon(
                  Icons.build_outlined,
                  size: 20,
                  color: colorScheme.onPrimaryContainer,
                ),
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      request.toolName.replaceAll('_', ' '),
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Text(
                      request.permissionLabel,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),

          const SizedBox(height: AppSpacing.lg),

          // Description
          Text(
            request.toolDescription,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: colorScheme.onSurface,
            ),
          ),

          const SizedBox(height: AppSpacing.md),

          // Parameters summary (key names only — no values)
          if (request.actionSummary.isNotEmpty) ...[
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(AppSpacing.md),
              decoration: BoxDecoration(
                color: colorScheme.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(AppRadius.item),
              ),
              child: Text(
                request.actionSummary,
                style: theme.textTheme.bodySmall?.copyWith(
                  fontFamily: 'monospace',
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.lg),
          ],

          // Security notice
          Row(
            children: [
              Icon(
                Icons.shield_outlined,
                size: 14,
                color: colorScheme.onSurfaceVariant,
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Text(
                  'This action will be executed on your behalf.',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ),

          const SizedBox(height: AppSpacing.xl),

          // Action buttons
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: () => Navigator.of(context).pop(false),
                  child: const Text('Deny'),
                ),
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: FilledButton(
                  onPressed: () => Navigator.of(context).pop(true),
                  child: const Text('Approve'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
