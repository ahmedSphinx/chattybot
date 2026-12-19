/// Phase 3A extension to [ToolDefinition].
///
/// [ToolDefinition] itself lives in lib/providers/ai_provider.dart and must
/// not be modified — it is the provider-neutral wire contract used by adapters.
///
/// This file adds the Phase 3A runtime metadata that the Tool Engine needs
/// (permissions, confirmation, category, enabled flag) as a parallel
/// record. The registry stores [ToolEntry] objects, which bundle a
/// [ToolDefinition] with its runtime metadata.
///
/// Rationale for keeping them separate:
///   - [ToolDefinition] is serialised to provider API payloads. It must stay
///     lean and provider-neutral.
///   - [ToolEntry] is internal to the Tool Engine. It never leaves the app.
library;

import 'package:chattybot/providers/ai_provider.dart' show ToolDefinition;
import 'tool_permission.dart';

/// Broad category used for grouping tools in the UI and policy decisions.
enum ToolCategory {
  /// Stateless computation (calculator, text transform, etc.).
  computation,

  /// External network access (search, fetch, API calls).
  network,

  /// Device file system access.
  fileSystem,

  /// Device data stores (contacts, calendar, notifications).
  deviceData,

  /// Image or document analysis.
  mediaAnalysis,

  /// Content creation (code execution, image generation, etc.).
  contentGeneration,

  /// Catch-all for tools that do not fit other categories.
  general,
}

/// The complete Tool Engine record for one registered tool.
///
/// Bundles the provider-neutral [ToolDefinition] with runtime metadata
/// needed by the execution policy.
///
/// This is what [ToolRegistry] stores and what [ToolExecutor] operates on.
class ToolEntry {
  /// The provider-neutral wire definition.
  final ToolDefinition definition;

  /// Required permission level.
  /// The execution policy uses this before allowing a call.
  final ToolPermission permission;

  /// Broad category for grouping and policy.
  final ToolCategory category;

  /// Whether this tool should ask the user for confirmation before executing.
  ///
  /// If null, the default is derived from [permission.requiresConfirmationByDefault].
  /// If explicitly set, this overrides the default.
  final bool? requiresConfirmation;

  /// Whether the tool is currently enabled.
  /// Disabled tools are registered (so names are reserved) but cannot execute.
  final bool isEnabled;

  const ToolEntry({
    required this.definition,
    required this.permission,
    this.category = ToolCategory.general,
    this.requiresConfirmation,
    this.isEnabled = true,
  });

  /// Effective confirmation requirement: explicit override or derived from
  /// permission level.
  bool get effectivelyRequiresConfirmation =>
      requiresConfirmation ?? permission.requiresConfirmationByDefault;

  /// Convenience accessor.
  String get name => definition.name;

  /// Returns a copy with the given fields replaced.
  ToolEntry copyWith({
    ToolDefinition? definition,
    ToolPermission? permission,
    ToolCategory? category,
    bool? requiresConfirmation,
    bool? isEnabled,
  }) => ToolEntry(
        definition: definition ?? this.definition,
        permission: permission ?? this.permission,
        category: category ?? this.category,
        requiresConfirmation: requiresConfirmation ?? this.requiresConfirmation,
        isEnabled: isEnabled ?? this.isEnabled,
      );
}
