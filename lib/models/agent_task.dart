import 'dart:convert';

/// The lifecycle state of an [AgentTask].
///
/// Transitions:
///   pending  → running   (executor starts)
///   running  → completed (all steps succeeded)
///   running  → failed    (unrecoverable step error)
///   running  → cancelled (user cancelled)
///   failed   → pending   (user retries — creates new task)
///
/// There is no pause/resume in Phase 7 — that is deferred.
enum AgentTaskStatus {
  /// Task created but not yet started.
  pending,

  /// Executor is actively running steps.
  running,

  /// All steps completed successfully.
  completed,

  /// A step failed and the executor stopped.
  failed,

  /// User cancelled mid-execution.
  cancelled,
}

/// The status of a single [AgentStep].
enum AgentStepStatus {
  /// Step has not been started.
  pending,

  /// Step is currently executing.
  running,

  /// Step completed successfully.
  completed,

  /// Step failed (see [AgentStep.errorMessage]).
  failed,

  /// Step was skipped because the task was cancelled before it started.
  skipped,
}

/// A persistent agent task.
///
/// An agent task represents a user goal that the executor will pursue
/// across multiple model turns and tool calls.
///
/// Design rules:
///   - Tasks are independent of conversations (they have their own DB table).
///   - Tasks may optionally be associated with a project via [projectId].
///   - Execution uses the existing [ToolEngine] — no parallel tool system.
///   - [maxSteps] enforces a hard bound on execution rounds.
///   - All fields are treated as user data — no model output goes directly
///     into task metadata without validation.
class AgentTask {
  /// Stable UUID.
  final String id;

  /// User-visible goal description.
  final String goal;

  /// Optional project association (for context injection via ContextComposer).
  final String? projectId;

  /// Provider to use for model calls.
  final String providerId;

  /// Model ID to use for model calls.
  final String modelId;

  /// Credential ID for the provider (nullable → default credential used).
  final String? credentialId;

  /// Current lifecycle state.
  final AgentTaskStatus status;

  /// Hard limit on execution steps (prevents infinite loops).
  /// Default: 10. Maximum enforced by [AgentExecutor].
  final int maxSteps;

  /// Index of the current step (0-based). -1 = not started.
  final int currentStepIndex;

  /// Steps that have been created/executed for this task.
  /// Populated progressively during execution.
  final List<AgentStep> steps;

  /// When this task was created.
  final DateTime createdAt;

  /// When this task was last updated (status change, step added).
  final DateTime updatedAt;

  /// Human-readable error message when [status] == [AgentTaskStatus.failed].
  final String? errorMessage;

  /// Optional generation parameters (temperature etc.)
  final Map<String, dynamic> params;

  const AgentTask({
    required this.id,
    required this.goal,
    this.projectId,
    required this.providerId,
    required this.modelId,
    this.credentialId,
    required this.status,
    this.maxSteps = 10,
    this.currentStepIndex = -1,
    this.steps = const [],
    required this.createdAt,
    required this.updatedAt,
    this.errorMessage,
    this.params = const {},
  });

  // ── Convenience getters ───────────────────────────────────────────────────

  bool get isPending => status == AgentTaskStatus.pending;
  bool get isRunning => status == AgentTaskStatus.running;
  bool get isCompleted => status == AgentTaskStatus.completed;
  bool get isFailed => status == AgentTaskStatus.failed;
  bool get isCancelled => status == AgentTaskStatus.cancelled;
  bool get isTerminal =>
      status == AgentTaskStatus.completed ||
      status == AgentTaskStatus.failed ||
      status == AgentTaskStatus.cancelled;

  int get completedStepCount =>
      steps.where((s) => s.status == AgentStepStatus.completed).length;

  // ── copyWith ──────────────────────────────────────────────────────────────

  AgentTask copyWith({
    String? id,
    String? goal,
    String? projectId,
    String? providerId,
    String? modelId,
    String? credentialId,
    AgentTaskStatus? status,
    int? maxSteps,
    int? currentStepIndex,
    List<AgentStep>? steps,
    DateTime? createdAt,
    DateTime? updatedAt,
    String? errorMessage,
    Map<String, dynamic>? params,
  }) {
    return AgentTask(
      id: id ?? this.id,
      goal: goal ?? this.goal,
      projectId: projectId ?? this.projectId,
      providerId: providerId ?? this.providerId,
      modelId: modelId ?? this.modelId,
      credentialId: credentialId ?? this.credentialId,
      status: status ?? this.status,
      maxSteps: maxSteps ?? this.maxSteps,
      currentStepIndex: currentStepIndex ?? this.currentStepIndex,
      steps: steps ?? this.steps,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      errorMessage: errorMessage ?? this.errorMessage,
      params: params ?? this.params,
    );
  }

  // ── DB persistence ────────────────────────────────────────────────────────

  Map<String, dynamic> toDb() => {
    'id': id,
    'goal': goal,
    'projectId': projectId,
    'providerId': providerId,
    'modelId': modelId,
    'credentialId': credentialId,
    'status': status.name,
    'maxSteps': maxSteps,
    'currentStepIndex': currentStepIndex,
    'createdAt': createdAt.toIso8601String(),
    'updatedAt': updatedAt.toIso8601String(),
    'errorMessage': errorMessage,
    'params': params.isNotEmpty ? jsonEncode(params) : null,
  };

  factory AgentTask.fromDb(Map<String, dynamic> row, List<AgentStep> steps) {
    Map<String, dynamic> params = {};
    final paramsRaw = row['params'] as String?;
    if (paramsRaw != null && paramsRaw.isNotEmpty) {
      try {
        params = Map<String, dynamic>.from(jsonDecode(paramsRaw) as Map);
      } catch (_) {}
    }

    return AgentTask(
      id: row['id'] as String,
      goal: row['goal'] as String,
      projectId: row['projectId'] as String?,
      providerId: row['providerId'] as String,
      modelId: row['modelId'] as String,
      credentialId: row['credentialId'] as String?,
      status: AgentTaskStatus.values.firstWhere(
        (e) => e.name == row['status'],
        orElse: () => AgentTaskStatus.failed,
      ),
      maxSteps: row['maxSteps'] as int? ?? 10,
      currentStepIndex: row['currentStepIndex'] as int? ?? -1,
      steps: steps,
      createdAt: DateTime.parse(row['createdAt'] as String),
      updatedAt: DateTime.parse(row['updatedAt'] as String),
      errorMessage: row['errorMessage'] as String?,
      params: params,
    );
  }

  @override
  String toString() =>
      'AgentTask(id=$id, status=${status.name}, steps=${steps.length}/$maxSteps)';
}

// ══════════════════════════════════════════════════════════════════════════
// AGENT STEP
// ══════════════════════════════════════════════════════════════════════════

/// A single execution step within an [AgentTask].
///
/// Each step represents one model turn: the model receives context, may
/// call tools, and produces a response. The response either concludes the
/// task or feeds the next step.
class AgentStep {
  /// Stable UUID.
  final String id;

  /// The task this step belongs to.
  final String taskId;

  /// Step number (1-based, monotonically increasing).
  final int stepNumber;

  /// The instruction / sub-goal for this step.
  /// Either the original task goal (step 1) or a continuation instruction.
  final String instruction;

  /// The model's text response for this step (may be empty mid-execution).
  final String response;

  /// Tool calls made during this step (JSON-encoded list of ToolCallPart).
  final String? toolCallsJson;

  /// Tool results for this step (JSON-encoded list of ToolResultPart).
  final String? toolResultsJson;

  /// Current status of this step.
  final AgentStepStatus status;

  /// Human-readable error when [status] == [AgentStepStatus.failed].
  final String? errorMessage;

  /// When this step was created.
  final DateTime createdAt;

  /// When this step was last updated.
  final DateTime updatedAt;

  const AgentStep({
    required this.id,
    required this.taskId,
    required this.stepNumber,
    required this.instruction,
    this.response = '',
    this.toolCallsJson,
    this.toolResultsJson,
    required this.status,
    this.errorMessage,
    required this.createdAt,
    required this.updatedAt,
  });

  // ── Convenience getters ───────────────────────────────────────────────────

  bool get isPending => status == AgentStepStatus.pending;
  bool get isRunning => status == AgentStepStatus.running;
  bool get isCompleted => status == AgentStepStatus.completed;
  bool get isFailed => status == AgentStepStatus.failed;
  bool get isSkipped => status == AgentStepStatus.skipped;

  // ── copyWith ──────────────────────────────────────────────────────────────

  AgentStep copyWith({
    String? id,
    String? taskId,
    int? stepNumber,
    String? instruction,
    String? response,
    String? toolCallsJson,
    String? toolResultsJson,
    AgentStepStatus? status,
    String? errorMessage,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return AgentStep(
      id: id ?? this.id,
      taskId: taskId ?? this.taskId,
      stepNumber: stepNumber ?? this.stepNumber,
      instruction: instruction ?? this.instruction,
      response: response ?? this.response,
      toolCallsJson: toolCallsJson ?? this.toolCallsJson,
      toolResultsJson: toolResultsJson ?? this.toolResultsJson,
      status: status ?? this.status,
      errorMessage: errorMessage ?? this.errorMessage,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  // ── DB persistence ────────────────────────────────────────────────────────

  Map<String, dynamic> toDb() => {
    'id': id,
    'taskId': taskId,
    'stepNumber': stepNumber,
    'instruction': instruction,
    'response': response,
    'toolCallsJson': toolCallsJson,
    'toolResultsJson': toolResultsJson,
    'status': status.name,
    'errorMessage': errorMessage,
    'createdAt': createdAt.toIso8601String(),
    'updatedAt': updatedAt.toIso8601String(),
  };

  factory AgentStep.fromDb(Map<String, dynamic> row) => AgentStep(
    id: row['id'] as String,
    taskId: row['taskId'] as String,
    stepNumber: row['stepNumber'] as int,
    instruction: row['instruction'] as String,
    response: row['response'] as String? ?? '',
    toolCallsJson: row['toolCallsJson'] as String?,
    toolResultsJson: row['toolResultsJson'] as String?,
    status: AgentStepStatus.values.firstWhere(
      (e) => e.name == row['status'],
      orElse: () => AgentStepStatus.failed,
    ),
    errorMessage: row['errorMessage'] as String?,
    createdAt: DateTime.parse(row['createdAt'] as String),
    updatedAt: DateTime.parse(row['updatedAt'] as String),
  );

  @override
  String toString() =>
      'AgentStep(#$stepNumber, status=${status.name}, '
      '${response.length} chars response)';
}

// ══════════════════════════════════════════════════════════════════════════
// LIMITS
// ══════════════════════════════════════════════════════════════════════════

/// Hard limits for agent task fields.
class AgentLimits {
  const AgentLimits._();

  /// Maximum allowed value for [AgentTask.maxSteps].
  static const int absoluteMaxSteps = 20;

  /// Default value for [AgentTask.maxSteps].
  static const int defaultMaxSteps = 10;

  /// Maximum length of [AgentTask.goal] in characters.
  static const int maxGoalLength = 1000;

  /// Maximum number of tool rounds per step (mirrors ChatProvider).
  static const int maxToolRoundsPerStep = 5;
}
