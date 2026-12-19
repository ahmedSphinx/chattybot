import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';

import '../models/agent_task.dart';
import '../providers/ai_provider.dart';
import '../providers/provider_registry.dart';
import '../services/credential_manager.dart';
import '../services/database_service.dart';
import '../tools/tool_call.dart';
import '../tools/tool_call_assembler.dart';
import '../tools/tool_engine.dart';

/// Callback type for step-level progress updates.
///
/// Receives the current [AgentTask] snapshot after every state change so
/// the UI can rebuild without re-querying the DB.
typedef AgentProgressCallback = void Function(AgentTask task);

/// Executes an [AgentTask] across multiple model turns using the existing
/// [ToolEngine] infrastructure.
///
/// Design rules:
///   - Uses the existing [ToolEngine] — no parallel tool system.
///   - Uses [ContextComposer] for context assembly — no parallel context
///     system.
///   - Cancellation is checked at every step boundary and tool call.
///   - Hard limit on steps ([AgentLimits.absoluteMaxSteps]) enforced even
///     if the task's [AgentTask.maxSteps] is higher.
///   - Every state change is persisted to the DB before notifying UI.
///   - Never throws — all errors surface as [AgentTaskStatus.failed].
///
/// Integration:
///   - Called by [AgentProvider.runTask].
///   - Does NOT modify ChatProvider or the active conversation.
///   - Uses its own isolated DB rows (agent_tasks, agent_steps).
class AgentExecutor {
  AgentExecutor._();
  static final AgentExecutor instance = AgentExecutor._();

  final _uuid = const Uuid();
  final _db = DatabaseService.instance;
  final _registry = ProviderRegistry.instance;
  final _credMgr = CredentialManager.instance;

  // Active cancellation flags keyed by task ID.
  final Map<String, bool> _cancelFlags = {};

  // ══════════════════════════════════════════════════════════════════════════
  // PUBLIC API
  // ══════════════════════════════════════════════════════════════════════════

  /// Executes [task] from start to completion (or failure/cancellation).
  ///
  /// [engine] must already be initialised with desired tools registered.
  /// [onProgress] is called after every state change with the latest task snapshot.
  ///
  /// Returns the final [AgentTask] state.
  /// Never throws.
  Future<AgentTask> run({
    required AgentTask task,
    required ToolEngine engine,
    AgentProgressCallback? onProgress,
  }) async {
    // Register the cancellation flag for this task.
    _cancelFlags[task.id] = false;

    AgentTask current = task;

    try {
      // ── Resolve credential ──────────────────────────────────────────────
      String credentialSecret;
      try {
        final resolved = task.credentialId != null
            ? await _credMgr.resolveCredential(task.credentialId!)
            : await _credMgr.resolveDefaultCredential(task.providerId);
        credentialSecret = resolved.secret;
      } catch (e) {
        return await _failTask(
          current,
          'Failed to resolve credential: $e',
          onProgress,
        );
      }

      // ── Get adapter ─────────────────────────────────────────────────────
      if (!_registry.hasAdapter(task.providerId)) {
        return await _failTask(
          current,
          'No adapter registered for provider "${task.providerId}".',
          onProgress,
        );
      }
      final adapter = _registry.getAdapter(task.providerId);

      // ── Mark running ────────────────────────────────────────────────────
      current = await _updateTask(
        current.copyWith(
          status: AgentTaskStatus.running,
          updatedAt: DateTime.now().toUtc(),
        ),
        onProgress,
      );

      // ── Step loop ───────────────────────────────────────────────────────
      final effectiveMaxSteps = current.maxSteps.clamp(
        1,
        AgentLimits.absoluteMaxSteps,
      );

      // Accumulated conversation context for multi-step tasks.
      // Each step appends its instruction + response to allow the next step
      // to see the full history.
      final stepHistory = <ChatMessage>[];

      for (int stepNum = 1; stepNum <= effectiveMaxSteps; stepNum++) {
        if (_isCancelled(current.id)) {
          return await _cancelTask(current, onProgress);
        }

        // Build instruction for this step.
        // Step 1 always uses the task goal. Subsequent steps ask the model
        // to continue or confirm completion.
        final instruction = stepNum == 1
            ? current.goal
            : 'Continue working on the task. '
                  'If the task is fully complete, respond with exactly: '
                  'TASK_COMPLETE. Otherwise continue.';

        // Create the step record.
        var step = AgentStep(
          id: _uuid.v4(),
          taskId: current.id,
          stepNumber: stepNum,
          instruction: instruction,
          status: AgentStepStatus.running,
          createdAt: DateTime.now().toUtc(),
          updatedAt: DateTime.now().toUtc(),
        );
        await _db.insertAgentStep(step.toDb());

        current = await _updateTask(
          current.copyWith(
            currentStepIndex: stepNum - 1,
            steps: [...current.steps, step],
            updatedAt: DateTime.now().toUtc(),
          ),
          onProgress,
        );

        // ── Execute one step ──────────────────────────────────────────────
        final stepResult = await _runStep(
          taskId: current.id,
          step: step,
          stepHistory: stepHistory,
          instruction: instruction,
          adapter: adapter,
          engine: engine,
          credentialSecret: credentialSecret,
          params: current.params,
        );

        // Update step in DB and in-memory list.
        await _db.updateAgentStep(stepResult.toDb());

        final updatedSteps = current.steps
            .map((s) => s.id == stepResult.id ? stepResult : s)
            .toList();
        current = await _updateTask(
          current.copyWith(
            steps: updatedSteps,
            updatedAt: DateTime.now().toUtc(),
          ),
          onProgress,
        );

        // ── Handle step outcome ───────────────────────────────────────────
        if (stepResult.isFailed) {
          return await _failTask(
            current,
            stepResult.errorMessage ?? 'Step $stepNum failed.',
            onProgress,
          );
        }

        if (_isCancelled(current.id)) {
          return await _cancelTask(current, onProgress);
        }

        // Append this step to history for next round.
        stepHistory.add(ChatMessage(role: 'user', content: instruction));
        if (stepResult.response.isNotEmpty) {
          stepHistory.add(
            ChatMessage(role: 'assistant', content: stepResult.response),
          );
        }

        // Check for explicit completion signal.
        final response = stepResult.response.trim();
        if (response == 'TASK_COMPLETE' ||
            response.endsWith('TASK_COMPLETE') ||
            (stepNum > 1 && _looksComplete(response))) {
          return await _completeTask(current, onProgress);
        }

        // If no tool calls were made on step > 1, treat as complete.
        if (stepNum > 1 &&
            (stepResult.toolCallsJson == null ||
                stepResult.toolCallsJson!.isEmpty)) {
          return await _completeTask(current, onProgress);
        }
      }

      // Max steps reached without explicit completion.
      return await _failTask(
        current,
        'Maximum steps (${current.maxSteps}) reached without task completion.',
        onProgress,
      );
    } catch (e, st) {
      debugPrint('AgentExecutor: unexpected error: $e\n$st');
      return await _failTask(
        current,
        'Unexpected executor error: $e',
        onProgress,
      );
    } finally {
      _cancelFlags.remove(task.id);
    }
  }

  /// Requests cancellation of a running task.
  void cancel(String taskId) {
    if (_cancelFlags.containsKey(taskId)) {
      _cancelFlags[taskId] = true;
    }
  }

  /// Whether a task is currently executing.
  bool isRunning(String taskId) => _cancelFlags.containsKey(taskId);

  // ══════════════════════════════════════════════════════════════════════════
  // STEP EXECUTION
  // ══════════════════════════════════════════════════════════════════════════

  /// Runs one model turn for a step, including up to
  /// [AgentLimits.maxToolRoundsPerStep] tool-call rounds.
  Future<AgentStep> _runStep({
    required String taskId,
    required AgentStep step,
    required List<ChatMessage> stepHistory,
    required String instruction,
    required AIProvider adapter,
    required ToolEngine engine,
    required String credentialSecret,
    required Map<String, dynamic> params,
  }) async {
    final accumulated = StringBuffer();
    final allToolCallsJson = <Map<String, dynamic>>[];
    final allToolResultsJson = <Map<String, dynamic>>[];

    // Build context: history + current instruction.
    final messages = [
      // System message: sets the agent's role and completion protocol.
      const ChatMessage(
        role: 'system',
        content:
            'You are a task execution agent. Work through the given task '
            'step by step using available tools. When you have fully '
            'completed the task, respond with TASK_COMPLETE on its own line.',
      ),
      ...stepHistory,
      ChatMessage(role: 'user', content: instruction),
    ];

    try {
      for (int round = 0; round < AgentLimits.maxToolRoundsPerStep; round++) {
        if (_isCancelled(taskId)) {
          return step.copyWith(
            status: AgentStepStatus.skipped,
            errorMessage: 'Cancelled',
            updatedAt: DateTime.now().toUtc(),
          );
        }

        final toolDefs = engine.registry.enabledDefinitions;
        final request = ChatRequest(
          modelId: params['modelId'] as String? ?? '',
          messages: messages,
          params: Map<String, dynamic>.from(params)..remove('modelId'),
          tools: toolDefs,
          toolChoice: ToolChoice.auto,
        );

        // Stream this round.
        final assembler = ToolCallAssembler();
        final roundText = StringBuffer();

        try {
          await for (final chunk in adapter.streamChat(
            request,
            credentialSecret,
          )) {
            if (_isCancelled(taskId)) {
              return step.copyWith(
                status: AgentStepStatus.skipped,
                errorMessage: 'Cancelled',
                updatedAt: DateTime.now().toUtc(),
              );
            }
            if (chunk.isDone) break;
            if (chunk.type == ChunkType.toolCallDelta &&
                chunk.toolCallDelta != null) {
              assembler.addDelta(chunk.toolCallDelta!);
              continue;
            }
            roundText.write(chunk.delta);
          }
        } catch (e) {
          return step.copyWith(
            status: AgentStepStatus.failed,
            response: accumulated.toString(),
            errorMessage: 'Stream error: $e',
            updatedAt: DateTime.now().toUtc(),
          );
        }

        accumulated.write(roundText.toString());

        // Assemble tool calls.
        final assembled = assembler.completeAll();
        final calls = assembled.whereType<ToolCall>().toList();

        if (calls.isEmpty) {
          // No tool calls — this round is the final response.
          break;
        }

        // Execute tool calls.
        final toolResultMessages = <ChatMessage>[];

        for (final call in calls) {
          if (_isCancelled(taskId)) {
            return step.copyWith(
              status: AgentStepStatus.skipped,
              response: accumulated.toString(),
              errorMessage: 'Cancelled',
              updatedAt: DateTime.now().toUtc(),
            );
          }

          allToolCallsJson.add({
            'callId': call.callId,
            'toolName': call.toolName,
            'argumentsJson': call.argumentsJson,
          });

          final result = await engine.executor.execute(call);

          allToolResultsJson.add({
            'callId': result.callId,
            'toolName': result.toolName,
            'isSuccess': result.isSuccess,
            'output': result.outputForModel,
          });

          toolResultMessages.add(
            ChatMessage(role: 'tool', content: result.outputForModel),
          );
        }

        // Append this round's assistant message + tool results to messages
        // so the next round has full context.
        if (roundText.isNotEmpty) {
          messages.add(
            ChatMessage(role: 'assistant', content: roundText.toString()),
          );
        }
        messages.addAll(toolResultMessages);
      }

      // Step completed.
      return step.copyWith(
        status: AgentStepStatus.completed,
        response: accumulated.toString(),
        toolCallsJson: allToolCallsJson.isNotEmpty
            ? jsonEncode(allToolCallsJson)
            : null,
        toolResultsJson: allToolResultsJson.isNotEmpty
            ? jsonEncode(allToolResultsJson)
            : null,
        updatedAt: DateTime.now().toUtc(),
      );
    } catch (e) {
      return step.copyWith(
        status: AgentStepStatus.failed,
        response: accumulated.toString(),
        errorMessage: 'Step execution failed: $e',
        updatedAt: DateTime.now().toUtc(),
      );
    }
  }

  // ══════════════════════════════════════════════════════════════════════════
  // STATE HELPERS
  // ══════════════════════════════════════════════════════════════════════════

  Future<AgentTask> _updateTask(
    AgentTask task,
    AgentProgressCallback? onProgress,
  ) async {
    await _db.updateAgentTask(task.toDb());
    onProgress?.call(task);
    return task;
  }

  Future<AgentTask> _failTask(
    AgentTask task,
    String errorMessage,
    AgentProgressCallback? onProgress,
  ) async {
    debugPrint('AgentExecutor: task ${task.id} failed: $errorMessage');
    return _updateTask(
      task.copyWith(
        status: AgentTaskStatus.failed,
        errorMessage: errorMessage,
        updatedAt: DateTime.now().toUtc(),
      ),
      onProgress,
    );
  }

  Future<AgentTask> _cancelTask(
    AgentTask task,
    AgentProgressCallback? onProgress,
  ) async {
    debugPrint('AgentExecutor: task ${task.id} cancelled');
    return _updateTask(
      task.copyWith(
        status: AgentTaskStatus.cancelled,
        updatedAt: DateTime.now().toUtc(),
      ),
      onProgress,
    );
  }

  Future<AgentTask> _completeTask(
    AgentTask task,
    AgentProgressCallback? onProgress,
  ) async {
    debugPrint(
      'AgentExecutor: task ${task.id} completed '
      '(${task.steps.length} steps)',
    );
    return _updateTask(
      task.copyWith(
        status: AgentTaskStatus.completed,
        updatedAt: DateTime.now().toUtc(),
      ),
      onProgress,
    );
  }

  bool _isCancelled(String taskId) => _cancelFlags[taskId] == true;

  /// Heuristic: a response that is short, contains no code blocks, and
  /// doesn't end with a question mark likely signals task completion.
  bool _looksComplete(String response) {
    if (response.length > 500) return false;
    if (response.contains('```')) return false;
    if (response.endsWith('?')) return false;
    return true;
  }
}
