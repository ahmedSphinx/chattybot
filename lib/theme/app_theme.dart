import 'package:flutter/material.dart';

// ═══════════════════════════════════════════════════════════════════════════
// CHATTYBOT DESIGN SYSTEM
// ═══════════════════════════════════════════════════════════════════════════
//
// Single source of truth for:
//   - Color palette (light + dark)
//   - Typography scale
//   - Spacing constants
//   - Corner radii
//   - Component themes (cards, buttons, inputs, chips, bottom sheets)
//
// All widgets must reference tokens from this file, never hardcode values.

class AppTheme {
  AppTheme._();

  // ── Seed color ─────────────────────────────────────────────────────────

  static const Color _seedColor = Color(0xFF6366F1); // indigo-500

  // ── Light theme ────────────────────────────────────────────────────────

  static ThemeData get light => _build(Brightness.light);

  // ── Dark theme ─────────────────────────────────────────────────────────

  static ThemeData get dark => _build(Brightness.dark);

  // ── Builder ────────────────────────────────────────────────────────────

  static ThemeData _build(Brightness brightness) {
    final colorScheme = ColorScheme.fromSeed(
      seedColor: _seedColor,
      brightness: brightness,
    );

    final base = brightness == Brightness.light
        ? ThemeData.light(useMaterial3: true)
        : ThemeData.dark(useMaterial3: true);

    return base.copyWith(
      colorScheme: colorScheme,

      // ── AppBar ──────────────────────────────────────────────────────────
      appBarTheme: AppBarTheme(
        backgroundColor: colorScheme.surface,
        surfaceTintColor: colorScheme.surfaceTint,
        foregroundColor: colorScheme.onSurface,
        elevation: 0,
        scrolledUnderElevation: 1,
        centerTitle: false,
        titleTextStyle: TextStyle(
          fontSize: 18,
          fontWeight: FontWeight.w700,
          color: colorScheme.onSurface,
          letterSpacing: -0.3,
        ),
        iconTheme: IconThemeData(color: colorScheme.onSurfaceVariant),
      ),

      // ── Bottom sheet ────────────────────────────────────────────────────
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: colorScheme.surface,
        surfaceTintColor: colorScheme.surfaceTint,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(AppRadius.sheet)),
        ),
        showDragHandle: false,
        clipBehavior: Clip.antiAlias,
      ),

      // ── Cards ───────────────────────────────────────────────────────────
      cardTheme: CardThemeData(
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.card),
          side: BorderSide(
            color: colorScheme.outlineVariant.withAlpha(100),
          ),
        ),
        color: colorScheme.surface,
        surfaceTintColor: Colors.transparent,
        margin: EdgeInsets.zero,
      ),

      // ── Input decoration ────────────────────────────────────────────────
      inputDecorationTheme: InputDecorationTheme(
        filled: false,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppRadius.input),
          borderSide: BorderSide(color: colorScheme.outline),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppRadius.input),
          borderSide: BorderSide(color: colorScheme.outlineVariant),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppRadius.input),
          borderSide: BorderSide(color: colorScheme.primary, width: 2),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppRadius.input),
          borderSide: BorderSide(color: colorScheme.error),
        ),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.md,
          vertical: AppSpacing.sm + 2,
        ),
        hintStyle: TextStyle(color: colorScheme.onSurfaceVariant.withAlpha(160)),
        labelStyle: TextStyle(color: colorScheme.onSurfaceVariant),
        isDense: true,
      ),

      // ── Filled button ───────────────────────────────────────────────────
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.lg,
            vertical: AppSpacing.md,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadius.button),
          ),
          textStyle: const TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w600,
            letterSpacing: 0.1,
          ),
        ),
      ),

      // ── Outlined button ─────────────────────────────────────────────────
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.lg,
            vertical: AppSpacing.md,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadius.button),
          ),
          textStyle: const TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w600,
            letterSpacing: 0.1,
          ),
        ),
      ),

      // ── Text button ─────────────────────────────────────────────────────
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.sm,
            vertical: AppSpacing.xs,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadius.button),
          ),
          textStyle: const TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),

      // ── Chip ────────────────────────────────────────────────────────────
      chipTheme: ChipThemeData(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.chip),
        ),
        labelStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w500),
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.sm,
          vertical: 2,
        ),
      ),

      // ── Divider ─────────────────────────────────────────────────────────
      dividerTheme: DividerThemeData(
        color: colorScheme.outlineVariant.withAlpha(80),
        thickness: 1,
        space: 1,
      ),

      // ── List tile ───────────────────────────────────────────────────────
      listTileTheme: ListTileThemeData(
        contentPadding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.md,
          vertical: AppSpacing.xs,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.item),
        ),
      ),

      // ── Icon ────────────────────────────────────────────────────────────
      iconTheme: IconThemeData(
        color: colorScheme.onSurfaceVariant,
        size: 20,
      ),

      // ── Drawer ──────────────────────────────────────────────────────────
      drawerTheme: DrawerThemeData(
        backgroundColor: colorScheme.surface,
        surfaceTintColor: colorScheme.surfaceTint,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.horizontal(right: Radius.circular(0)),
        ),
        width: 300,
      ),

      // ── Snackbar ────────────────────────────────────────────────────────
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.item),
        ),
        backgroundColor: brightness == Brightness.light
            ? const Color(0xFF1C1B1F)
            : colorScheme.surfaceContainerHigh,
        contentTextStyle: TextStyle(
          color: brightness == Brightness.light
              ? Colors.white
              : colorScheme.onSurface,
          fontSize: 13,
        ),
      ),

      // ── Dialog ──────────────────────────────────────────────────────────
      dialogTheme: DialogThemeData(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.dialog),
        ),
        backgroundColor: colorScheme.surface,
        surfaceTintColor: colorScheme.surfaceTint,
        titleTextStyle: TextStyle(
          fontSize: 18,
          fontWeight: FontWeight.w700,
          color: colorScheme.onSurface,
          letterSpacing: -0.2,
        ),
        contentTextStyle: TextStyle(
          fontSize: 14,
          color: colorScheme.onSurfaceVariant,
          height: 1.5,
        ),
      ),

      // ── Tab bar ─────────────────────────────────────────────────────────
      tabBarTheme: TabBarThemeData(
        labelStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
        unselectedLabelStyle: const TextStyle(fontSize: 13),
        indicatorSize: TabBarIndicatorSize.tab,
        dividerColor: colorScheme.outlineVariant.withAlpha(80),
        tabAlignment: TabAlignment.fill,
      ),

      // ── Scaffold background ─────────────────────────────────────────────
      scaffoldBackgroundColor: brightness == Brightness.light
          ? colorScheme.surfaceContainerLowest
          : colorScheme.surface,
    );
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// SPACING TOKENS
// ═══════════════════════════════════════════════════════════════════════════

class AppSpacing {
  AppSpacing._();

  static const double xs = 4;
  static const double sm = 8;
  static const double md = 12;
  static const double lg = 16;
  static const double xl = 20;
  static const double xxl = 24;
  static const double xxxl = 32;
}

// ═══════════════════════════════════════════════════════════════════════════
// TYPOGRAPHY TOKENS
// ═══════════════════════════════════════════════════════════════════════════
//
// The de-facto type scale extracted from the codebase (the ~86 raw
// fontSize values in screens/widgets collapsed to these steps). Use these
// instead of raw numbers so text scales consistently and stays auditable.
// 9px values were normalized up to micro; 12.5 outliers folded into 13.

class AppFontSize {
  AppFontSize._();

  /// Tiny badges / labels (was 9-10px). Never use for body copy.
  static const double micro = 10;

  /// Chips, timestamps, captions (was 11px).
  static const double caption = 11;

  /// Secondary text, subtitles, small body (was 12px).
  static const double small = 12;

  /// Dense body / error text (was 12.5-13px).
  static const double body = 13;

  /// Standard body copy (was 14px).
  static const double regular = 14;

  /// Composer input / emphasized body (was 15px).
  static const double large = 15;
}

// ═══════════════════════════════════════════════════════════════════════════
// CORNER RADIUS TOKENS
// ═══════════════════════════════════════════════════════════════════════════

class AppRadius {
  AppRadius._();

  static const double xs = 4;
  static const double sm = 8;
  static const double md = 10;
  static const double item = 12;
  static const double card = 16;
  static const double input = 12;
  static const double button = 12;
  static const double chip = 6;
  static const double dialog = 20;
  static const double sheet = 24;
  static const double avatar = 10;
}

// ═══════════════════════════════════════════════════════════════════════════
// ARTIFACT / FILE TYPE COLORS — centralised accent palette
// ═══════════════════════════════════════════════════════════════════════════

/// Accent colors for artifact/file types. Used by artifact cards, project
/// lists, and artifact screens so the mapping lives in exactly one place.
class ArtifactTypeColors {
  ArtifactTypeColors._();

  static Color forType(String type, ColorScheme cs) {
    return switch (type) {
      'markdown' => const Color(0xFF6366F1), // indigo
      'code' => const Color(0xFF059669), // green
      'json' => const Color(0xFFD97706), // amber
      'csv' => const Color(0xFF0284C7), // blue
      'html' => const Color(0xFFDC2626), // red
      'svg' => const Color(0xFF7C3AED), // violet
      _ => cs.primary,
    };
  }

  static IconData iconForType(String type) {
    return switch (type) {
      'markdown' => Icons.article_outlined,
      'code' => Icons.code_rounded,
      'json' => Icons.data_object_rounded,
      'csv' => Icons.table_chart_outlined,
      'html' => Icons.html_rounded,
      'svg' => Icons.image_outlined,
      _ => Icons.description_outlined,
    };
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// PROVIDER COLORS — centralised here for consistent branding
// ═══════════════════════════════════════════════════════════════════════════

class ProviderColors {
  ProviderColors._();

  static Color forId(String id) {
    switch (id.toLowerCase()) {
      case 'openai':       return const Color(0xFF10A37F);
      case 'anthropic':    return const Color(0xFFD4603A);
      case 'google':       return const Color(0xFF4285F4);
      case 'xai':          return const Color(0xFF1A1A1A);
      case 'mistral':      return const Color(0xFFFF7000);
      case 'deepseek':     return const Color(0xFF4D6BFE);
      case 'groq':         return const Color(0xFFF55036);
      case 'cohere':       return const Color(0xFF39594A);
      case 'perplexity':   return const Color(0xFF20808D);
      case 'cerebras':     return const Color(0xFF6C47FF);
      case 'together':     return const Color(0xFF0066FF);
      case 'fireworks':    return const Color(0xFFFF4500);
      case 'openrouter':   return const Color(0xFF6366F1);
      case 'litellm':      return const Color(0xFF0EA5E9);
      case 'portkey':      return const Color(0xFF7C3AED);
      case 'ollama':       return const Color(0xFF374151);
      case 'lmstudio':     return const Color(0xFF8B5CF6);
      case 'vllm':         return const Color(0xFF059669);
      case 'azure_openai': return const Color(0xFF0078D4);
      case 'bedrock':      return const Color(0xFFFF9900);
      case 'vertex_ai':    return const Color(0xFF34A853);
      default:
        final hash = id.codeUnits.fold(0, (h, c) => h * 31 + c);
        return HSLColor.fromAHSL(
          1.0,
          (hash.abs() % 360).toDouble(),
          0.55,
          0.40,
        ).toColor();
    }
  }

  static String? emojiFor(String id) {
    switch (id.toLowerCase()) {
      case 'openai':      return '🤖';
      case 'anthropic':   return '✦';
      case 'google':      return '✦';
      case 'xai':         return '𝕏';
      case 'mistral':     return '💨';
      case 'deepseek':    return '🔍';
      case 'groq':        return '⚡';
      case 'perplexity':  return '🔮';
      case 'ollama':      return '🦙';
      case 'openrouter':  return '🛣';
      case 'together':    return '🤝';
      case 'fireworks':   return '🎆';
      case 'cerebras':    return '🧠';
      case 'lmstudio':    return '🖥';
      case 'vllm':        return '⚙';
      case 'litellm':     return '🔗';
      default: return null;
    }
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// SHARED REUSABLE WIDGETS (Design system components)
// ═══════════════════════════════════════════════════════════════════════════

/// Provider avatar used everywhere (model picker, settings, etc.)
class ProviderAvatar extends StatelessWidget {
  final String providerId;
  final String providerName;
  final double size;

  const ProviderAvatar({
    super.key,
    required this.providerId,
    required this.providerName,
    this.size = 36,
  });

  @override
  Widget build(BuildContext context) {
    final color = ProviderColors.forId(providerId);
    final emoji = ProviderColors.emojiFor(providerId);
    final letter = providerName.isNotEmpty ? providerName[0].toUpperCase() : '?';

    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: color.withAlpha(28),
        borderRadius: BorderRadius.circular(size * 0.28),
        border: Border.all(color: color.withAlpha(70), width: 1),
      ),
      alignment: Alignment.center,
      child: emoji != null
          ? Text(
              emoji,
              style: TextStyle(fontSize: size * 0.48, height: 1),
            )
          : Text(
              letter,
              style: TextStyle(
                fontSize: size * 0.46,
                fontWeight: FontWeight.bold,
                color: color,
                height: 1,
              ),
            ),
    );
  }
}

/// Compact status chip with semantic color.
class StatusChip extends StatelessWidget {
  final String label;
  final StatusChipKind kind;
  final double? fontSize;

  const StatusChip({
    super.key,
    required this.label,
    this.kind = StatusChipKind.neutral,
    this.fontSize,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    Color bg;
    Color fg;

    switch (kind) {
      case StatusChipKind.success:
        bg = Colors.green.withAlpha(28);
        fg = Colors.green.shade700;
      case StatusChipKind.error:
        bg = cs.errorContainer.withAlpha(120);
        fg = cs.error;
      case StatusChipKind.warning:
        bg = Colors.orange.withAlpha(28);
        fg = Colors.orange.shade800;
      case StatusChipKind.primary:
        bg = cs.primaryContainer;
        fg = cs.primary;
      case StatusChipKind.tertiary:
        bg = cs.tertiaryContainer;
        fg = cs.onTertiaryContainer;
      case StatusChipKind.neutral:
        bg = cs.surfaceContainerHighest;
        fg = cs.onSurfaceVariant;
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(AppRadius.chip),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: fontSize ?? 11,
          fontWeight: FontWeight.w600,
          color: fg,
        ),
      ),
    );
  }
}

enum StatusChipKind { success, error, warning, primary, tertiary, neutral }

/// Section header used inside settings cards.
class SectionLabel extends StatelessWidget {
  final String text;
  const SectionLabel(this.text, {super.key});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.sm),
      child: Text(
        text.toUpperCase(),
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w700,
          color: cs.outline,
          letterSpacing: 0.8,
        ),
      ),
    );
  }
}

/// Inline error box.
class InlineError extends StatelessWidget {
  final String message;
  const InlineError(this.message, {super.key});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.md,
        vertical: AppSpacing.sm,
      ),
      decoration: BoxDecoration(
        color: cs.errorContainer.withAlpha(60),
        borderRadius: BorderRadius.circular(AppRadius.sm),
        border: Border.all(color: cs.error.withAlpha(80)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.error_outline_rounded, size: 15, color: cs.error),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Text(
              message,
              style: TextStyle(
                fontSize: 13,
                color: cs.error,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Standard sheet drag handle.
class DragHandle extends StatelessWidget {
  const DragHandle({super.key});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm + 2),
      child: Center(
        child: Container(
          width: 36,
          height: 4,
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.outlineVariant,
            borderRadius: BorderRadius.circular(2),
          ),
        ),
      ),
    );
  }
}

/// Loading overlay that replaces content while async ops run.
class LoadingRow extends StatelessWidget {
  final String message;
  const LoadingRow(this.message, {super.key});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.lg),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          SizedBox(
            height: 16,
            width: 16,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              color: cs.primary,
            ),
          ),
          const SizedBox(width: AppSpacing.md),
          Text(
            message,
            style: TextStyle(
              fontSize: 13,
              color: cs.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

/// Compact empty state used in lists.
class EmptyState extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? description;
  final Widget? action;

  const EmptyState({
    super.key,
    required this.icon,
    required this.title,
    this.description,
    this.action,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.xxxl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 48, color: cs.outlineVariant),
            const SizedBox(height: AppSpacing.md),
            Text(
              title,
              style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                    color: cs.onSurfaceVariant,
                    fontWeight: FontWeight.w600,
                  ),
              textAlign: TextAlign.center,
            ),
            if (description != null) ...[
              const SizedBox(height: AppSpacing.xs),
              Text(
                description!,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: cs.outline,
                    ),
                textAlign: TextAlign.center,
              ),
            ],
            if (action != null) ...[
              const SizedBox(height: AppSpacing.lg),
              action!,
            ],
          ],
        ),
      ),
    );
  }
}

/// Two-button row for dialogs/sheets (Cancel + Confirm).
class DialogActions extends StatelessWidget {
  final String confirmLabel;
  final VoidCallback onCancel;
  final VoidCallback onConfirm;
  final bool loading;
  final Color? confirmColor;
  final bool isDestructive;

  const DialogActions({
    super.key,
    required this.confirmLabel,
    required this.onCancel,
    required this.onConfirm,
    this.loading = false,
    this.confirmColor,
    this.isDestructive = false,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final effectiveColor = isDestructive ? cs.error : confirmColor;
    return Row(
      children: [
        Expanded(
          child: OutlinedButton(
            style: OutlinedButton.styleFrom(
              padding: const EdgeInsets.symmetric(vertical: 14),
            ),
            onPressed: onCancel,
            child: const Text('Cancel'),
          ),
        ),
        const SizedBox(width: AppSpacing.md),
        Expanded(
          child: FilledButton(
            style: FilledButton.styleFrom(
              padding: const EdgeInsets.symmetric(vertical: 14),
              backgroundColor: effectiveColor,
            ),
            onPressed: loading ? null : onConfirm,
            child: loading
                ? SizedBox(
                    height: 18,
                    width: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: isDestructive ? cs.onError : cs.onPrimary,
                    ),
                  )
                : Text(confirmLabel),
          ),
        ),
      ],
    );
  }
}

/// Labelled text field that matches the design system input style.
class AppTextField extends StatelessWidget {
  final TextEditingController controller;
  final String label;
  final String? hint;
  final IconData? prefixIcon;
  final Widget? suffixIcon;
  final TextInputType? keyboardType;
  final TextInputAction? textInputAction;
  final bool obscureText;
  final int? maxLines;
  final ValueChanged<String>? onChanged;
  final VoidCallback? onTap;
  final bool readOnly;

  const AppTextField({
    super.key,
    required this.controller,
    required this.label,
    this.hint,
    this.prefixIcon,
    this.suffixIcon,
    this.keyboardType,
    this.textInputAction,
    this.obscureText = false,
    this.maxLines = 1,
    this.onChanged,
    this.onTap,
    this.readOnly = false,
  });

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: controller,
      keyboardType: keyboardType,
      textInputAction: textInputAction ?? TextInputAction.next,
      obscureText: obscureText,
      maxLines: obscureText ? 1 : maxLines,
      onChanged: onChanged,
      onTap: onTap,
      readOnly: readOnly,
      decoration: InputDecoration(
        labelText: label,
        hintText: hint,
        prefixIcon: prefixIcon != null ? Icon(prefixIcon, size: 18) : null,
        suffixIcon: suffixIcon,
      ),
    );
  }
}

/// Settings list tile with icon + title + subtitle + optional trailing.
class SettingsTile extends StatelessWidget {
  final IconData icon;
  final Color? iconColor;
  final String title;
  final String? subtitle;
  final Widget? trailing;
  final VoidCallback? onTap;

  const SettingsTile({
    super.key,
    required this.icon,
    this.iconColor,
    required this.title,
    this.subtitle,
    this.trailing,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final effectiveIconColor = iconColor ?? cs.primary;

    return ListTile(
      leading: Container(
        width: 36,
        height: 36,
        decoration: BoxDecoration(
          color: effectiveIconColor.withAlpha(20),
          borderRadius: BorderRadius.circular(AppRadius.sm),
        ),
        alignment: Alignment.center,
        child: Icon(icon, size: 18, color: effectiveIconColor),
      ),
      title: Text(
        title,
        style: Theme.of(context).textTheme.bodyLarge?.copyWith(
              fontWeight: FontWeight.w500,
            ),
      ),
      subtitle: subtitle != null
          ? Text(
              subtitle!,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: cs.outline,
                  ),
            )
          : null,
      trailing: trailing ?? Icon(Icons.chevron_right_rounded, color: cs.outline),
      onTap: onTap,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadius.item),
      ),
    );
  }
}

// ── Legacy re-exports for backward compatibility ──────────────────────────

/// Alias so old code that imports providerColor() still compiles.
Color providerColor(String id) => ProviderColors.forId(id);
