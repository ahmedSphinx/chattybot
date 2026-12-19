/// Permission levels for tool execution.
///
/// Each tool declares the minimum permission it requires.
/// The execution policy evaluates this before allowing execution.
///
/// Design rules:
///   - Permissions are declared by tool authors, not by models.
///   - A model cannot escalate permissions through arguments.
///   - The registry maps names to explicit implementations — there is no
///     dynamic dispatch from an arbitrary string.
///   - Default to the safest level that accurately describes the tool.
enum ToolPermission {
  /// The tool performs only local, stateless computation.
  /// Example: calculator, text formatter, date parser.
  /// No user approval required.
  readOnly,

  /// The tool makes outbound network requests.
  /// Example: web search, URL fetch, weather lookup.
  /// Requires user grant (show-once, remembered for session).
  network,

  /// The tool reads or writes local device data.
  /// Example: file reader, contacts access, calendar read.
  /// Requires user grant per category.
  localData,

  /// The tool can modify or delete state that is not easily reversible.
  /// Example: file write, database mutation, send email.
  /// Requires explicit per-action user confirmation.
  destructive,
}

/// Extension providing human-readable metadata for each permission level.
extension ToolPermissionDetails on ToolPermission {
  /// Short label shown in permission prompts.
  String get label => switch (this) {
        ToolPermission.readOnly => 'Read-only',
        ToolPermission.network => 'Network access',
        ToolPermission.localData => 'Local data access',
        ToolPermission.destructive => 'Destructive action',
      };

  /// One-line description shown in the permission consent UI.
  String get description => switch (this) {
        ToolPermission.readOnly =>
          'Performs local computation only. No external access.',
        ToolPermission.network =>
          'Makes network requests to external services.',
        ToolPermission.localData =>
          'Reads or writes data stored on this device.',
        ToolPermission.destructive =>
          'Can modify or delete data in a way that may not be reversible.',
      };

  /// Whether this permission level requires a user confirmation prompt
  /// before each execution.
  bool get requiresConfirmationByDefault => switch (this) {
        ToolPermission.readOnly => false,
        ToolPermission.network => false,
        ToolPermission.localData => true,
        ToolPermission.destructive => true,
      };

  /// Ordinal risk level (higher = riskier). Useful for sorting and
  /// policy comparisons.
  int get riskLevel => switch (this) {
        ToolPermission.readOnly => 0,
        ToolPermission.network => 1,
        ToolPermission.localData => 2,
        ToolPermission.destructive => 3,
      };
}
