import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';

import '../models/agent_task.dart';
import '../services/agent_executor.dart';
import '../services/database_service.dart';
import '../services/search_credential_service.dart';
import '../tools/tool_engine.dart';

/// State management for the Agents feature.
///
/// Follows the existing ChangeNotifier pattern used by ChatProvider,
/// ProjectProvider, and MemoryProvider.
///
/// Responsibilities:
///   - Load / display all agent tasks
///   - Create and start new tasks
///   - Track active task progress via [AgentExecutor] callback
///   - Cancel running tasks
///   - Delete tasks
///   - Manage the shared [ToolEngine] for agent execution
class AgentProvider extends ChangeNotifier {
  final _uuid = const Uuid();
  final _db = DatabaseService.instance;
  final _executor = AgentExecutor.instance;
  final _searchCredSvc = SearchCredentialService.instance;

  List<AgentTask> _tasks = [];
  AgentTask? _activeTask;
  bool _isLoading = false;
  bool _isStarting = false;
  String? _errorMessage;

  /// Shared [ToolEngine] for all agent executions.
  /// Initialised lazily on first use.
  ToolEngine? _toolEngine;

  // ── Getters ───────────────────────────────────────────────────────────────

  List<AgentTask> get tasks => List.unmodifiable(_tasks);

  List<AgentTask> get activeTasks =>
      _tasks.where((t) => t.isRunning).toList();

  List<AgentTask> get completedTasks =>
      _tasks.where((t) => t.isTerminal).toList();

  AgentTask? get activeTask => _activeTask;
  bool get hasActiveTask => _activeTask != null;
  bool get isLoading => _isLoading;
  bool get isStarting => _isStarting;
  String? get errorMessage => _errorMessage;

  // ══════════════════════════════════════════════════════════════════════════
  // INIT
  // ══════════════════════════════════════════════════════════════════════════

  /// Loads all persisted agent tasks and initialises the tool engine.
  Future<void> init() async {
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    try {
      await _ensureToolEngine();
      await _loadTasks();
    } catch (e) {
      _errorMessage = 'Failed to initialise agents: $e';
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<void> _loadTasks() async {
    final taskRows = await _db.getAllAgentTaskRows();
    final tasks = <AgentTask>[];

    for (final row in taskRows) {
      final stepRows = await _db.getAgentStepRows(row['id'] as String);
      final steps = stepRows.map(AgentStep.fromDb).toList();
      tasks.add(AgentTask.fromDb(row, steps));
    }

    _tasks = tasks;
  }

  Future<void> _ensureToolEngine() async {
    if (_toolEngine != null) return;
    final backend = await _searchCredSvc.buildBackend(grounded: true);
    _toolEngine = ToolEngine.create(maxToolRounds: AgentLimits.maxToolRoundsPerStep);
    _toolEngine!.registerBuiltInTools(searchBackend: backend);
  }

  // ══════════════════════════════════════════════════════════════════════════
  // CREATE & RUN
  // ══════════════════════════════════════════════════════════════════════════

  /// Creates an [AgentTask] and starts execution.
  ///
  /// Returns the created task (already running) or null on failure.
  Future<AgentTask?> createAndRun({
    required String goal,
    required String providerId,
    required String modelId,
    String? credentialId,
    String? projectId,
    int maxSteps = AgentLimits.defaultMaxSteps,
    Map<String, dynamic> params = const {},
  }) async {
    // Validate goal.
    final trimmedGoal = goal.trim();
    if (trimmedGoal.isEmpty) {
      _errorMessage = 'Agent goal cannot be empty.';
      notifyListeners();
      return null;
    }
    if (trimmedGoal.length > AgentLimits.maxGoalLength) {
      _errorMessage =
          'Agent goal exceeds ${AgentLimits.maxGoalLength} characters.';
      notifyListeners();
      return null;
    }

    // Validate maxSteps.
    final clampedMax = maxSteps.clamp(1, AgentLimits.absoluteMaxSteps);

    _isStarting = true;
    _errorMessage = null;
    notifyListeners();

    try {
      await _ensureToolEngine();

      final now = DateTime.now().toUtc();

      // Store modelId in params so AgentExecutor can pass it to ChatRequest.
      final fullParams = Map<String, dynamic>.from(params)
        ..['modelId'] = modelId;

      final task = AgentTask(
        id: _uuid.v4(),
        goal: trimmedGoal,
        projectId: projectId,
        providerId: providerId,
        modelId: modelId,
        credentialId: credentialId,
        status: AgentTaskStatus.pending,
        maxSteps: clampedMax,
        createdAt: now,
        updatedAt: now,
        params: fullParams,
      );

      // Persist before starting.
      await _db.insertAgentTask(task.toDb());
      _tasks = [task, ..._tasks];
      _activeTask = task;
      _isStarting = false;
      notifyListeners();

      // Run asynchronously — do NOT await here so the UI can update.
      _runTask(task);

      return task;
    } catch (e) {
      _isStarting = false;
      _errorMessage = 'Failed to start agent task: $e';
      notifyListeners();
      return null;
    }
  }

  void _runTask(AgentTask task) {
    _executor.run(
      task: task,
      engine: _toolEngine!,
      onProgress: (updated) {
        _onTaskProgress(updated);
      },
    ).then((finalTask) {
      _onTaskProgress(finalTask);
      if (_activeTask?.id == finalTask.id) {
        _activeTask = finalTask;
      }
      notifyListeners();
    });
  }

  void _onTaskProgress(AgentTask updated) {
    final idx = _tasks.indexWhere((t) => t.id == updated.id);
    if (idx != -1) {
      _tasks = List.of(_tasks)..[idx] = updated;
    }
    if (_activeTask?.id == updated.id) {
      _activeTask = updated;
    }
    notifyListeners();
  }

  // ══════════════════════════════════════════════════════════════════════════
  // CANCEL
  // ══════════════════════════════════════════════════════════════════════════

  /// Requests cancellation of [taskId].
  ///
  /// The executor checks this flag at every step boundary and tool call.
  void cancelTask(String taskId) {
    _executor.cancel(taskId);
  }

  // ══════════════════════════════════════════════════════════════════════════
  // VIEW / REFRESH
  // ══════════════════════════════════════════════════════════════════════════

  /// Opens a task for detailed viewing (loads fresh from DB).
  Future<AgentTask?> loadTask(String taskId) async {
    try {
      final row = await _db.getAgentTaskRow(taskId);
      if (row == null) return null;
      final stepRows = await _db.getAgentStepRows(taskId);
      final steps = stepRows.map(AgentStep.fromDb).toList();
      final task = AgentTask.fromDb(row, steps);

      // Update in-memory list.
      final idx = _tasks.indexWhere((t) => t.id == taskId);
      if (idx != -1) {
        _tasks = List.of(_tasks)..[idx] = task;
      }
      if (_activeTask?.id == taskId) _activeTask = task;
      notifyListeners();
      return task;
    } catch (e) {
      _errorMessage = 'Failed to load task: $e';
      notifyListeners();
      return null;
    }
  }

  /// Refreshes the full task list from the DB.
  Future<void> refresh() async {
    try {
      await _loadTasks();
      notifyListeners();
    } catch (e) {
      _errorMessage = 'Failed to refresh tasks: $e';
      notifyListeners();
    }
  }

  // ══════════════════════════════════════════════════════════════════════════
  // DELETE
  // ══════════════════════════════════════════════════════════════════════════

  /// Permanently deletes a task and all its steps.
  ///
  /// Running tasks are cancelled first.
  Future<void> deleteTask(String taskId) async {
    cancelTask(taskId);
    try {
      await _db.deleteAgentTask(taskId);
      _tasks = _tasks.where((t) => t.id != taskId).toList();
      if (_activeTask?.id == taskId) _activeTask = null;
      notifyListeners();
    } catch (e) {
      _errorMessage = 'Failed to delete task: $e';
      notifyListeners();
    }
  }

  // ══════════════════════════════════════════════════════════════════════════
  // HELPERS
  // ══════════════════════════════════════════════════════════════════════════

  void clearError() {
    _errorMessage = null;
    notifyListeners();
  }

  void setActiveTask(AgentTask? task) {
    _activeTask = task;
    notifyListeners();
  }
}
