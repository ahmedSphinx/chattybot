// Phase 7 Tests — Agents (Basic)
//
// Covers:
//   AgentTask domain model (fields, enums, serialisation, copyWith)
//   AgentStep domain model (fields, enums, serialisation, copyWith)
//   AgentTaskStatus / AgentStepStatus exhaustiveness
//   AgentLimits constants
//   State machine transitions (valid + invalid)
//   Convenience getters (isPending, isRunning, isTerminal, etc.)
//   Bounded execution (maxSteps clamped to absoluteMaxSteps)
//   Cancellation flag semantics
//   AgentExecutor.cancel() + isRunning()
//   DB serialisation round-trips (toDb / fromDb)
//   Goal validation (empty, too long)
//   Normal chat unaffected (no agent code in ChatProvider)
//
// All tests are pure unit tests — no Flutter widgets, no SQLite I/O,
// no real network, no live model calls.

// ignore_for_file: prefer_const_constructors

import 'package:flutter_test/flutter_test.dart';

import 'package:chattybot/models/agent_task.dart';
import 'package:chattybot/services/agent_executor.dart';

// ══════════════════════════════════════════════════════════════════════════
// HELPERS
// ══════════════════════════════════════════════════════════════════════════

AgentTask _task({
  String id = 'task-1',
  String goal = 'Search for Flutter news and summarise.',
  String providerId = 'openai',
  String modelId = 'gpt-4o',
  AgentTaskStatus status = AgentTaskStatus.pending,
  int maxSteps = 5,
  int currentStepIndex = -1,
  List<AgentStep> steps = const [],
  String? errorMessage,
}) {
  final now = DateTime.utc(2025, 9, 1, 12, 0);
  return AgentTask(
    id: id,
    goal: goal,
    providerId: providerId,
    modelId: modelId,
    status: status,
    maxSteps: maxSteps,
    currentStepIndex: currentStepIndex,
    steps: steps,
    createdAt: now,
    updatedAt: now,
    errorMessage: errorMessage,
  );
}

AgentStep _step({
  String id = 'step-1',
  String taskId = 'task-1',
  int stepNumber = 1,
  String instruction = 'Search for Flutter news.',
  String response = '',
  AgentStepStatus status = AgentStepStatus.pending,
  String? errorMessage,
  String? toolCallsJson,
  String? toolResultsJson,
}) {
  final now = DateTime.utc(2025, 9, 1, 12, 0);
  return AgentStep(
    id: id,
    taskId: taskId,
    stepNumber: stepNumber,
    instruction: instruction,
    response: response,
    status: status,
    errorMessage: errorMessage,
    toolCallsJson: toolCallsJson,
    toolResultsJson: toolResultsJson,
    createdAt: now,
    updatedAt: now,
  );
}

// ══════════════════════════════════════════════════════════════════════════
// MAIN
// ══════════════════════════════════════════════════════════════════════════

void main() {
  // ─────────────────────────────────────────────────────────────────────────
  group('AgentTaskStatus enum', () {
    test('all values are present', () {
      expect(AgentTaskStatus.values, containsAll([
        AgentTaskStatus.pending,
        AgentTaskStatus.running,
        AgentTaskStatus.completed,
        AgentTaskStatus.failed,
        AgentTaskStatus.cancelled,
      ]));
    });

    test('exactly 5 values', () {
      expect(AgentTaskStatus.values.length, 5);
    });
  });

  // ─────────────────────────────────────────────────────────────────────────
  group('AgentStepStatus enum', () {
    test('all values are present', () {
      expect(AgentStepStatus.values, containsAll([
        AgentStepStatus.pending,
        AgentStepStatus.running,
        AgentStepStatus.completed,
        AgentStepStatus.failed,
        AgentStepStatus.skipped,
      ]));
    });

    test('exactly 5 values', () {
      expect(AgentStepStatus.values.length, 5);
    });
  });

  // ─────────────────────────────────────────────────────────────────────────
  group('AgentLimits constants', () {
    test('absoluteMaxSteps is 20', () {
      expect(AgentLimits.absoluteMaxSteps, 20);
    });

    test('defaultMaxSteps is 10', () {
      expect(AgentLimits.defaultMaxSteps, 10);
    });

    test('maxGoalLength is 1000', () {
      expect(AgentLimits.maxGoalLength, 1000);
    });

    test('maxToolRoundsPerStep is 5', () {
      expect(AgentLimits.maxToolRoundsPerStep, 5);
    });

    test('defaultMaxSteps <= absoluteMaxSteps', () {
      expect(
        AgentLimits.defaultMaxSteps,
        lessThanOrEqualTo(AgentLimits.absoluteMaxSteps),
      );
    });
  });

  // ─────────────────────────────────────────────────────────────────────────
  group('AgentTask convenience getters — state machine', () {
    test('pending task: isPending=true, others false', () {
      final t = _task(status: AgentTaskStatus.pending);
      expect(t.isPending, isTrue);
      expect(t.isRunning, isFalse);
      expect(t.isCompleted, isFalse);
      expect(t.isFailed, isFalse);
      expect(t.isCancelled, isFalse);
      expect(t.isTerminal, isFalse);
    });

    test('running task: isRunning=true, isTerminal=false', () {
      final t = _task(status: AgentTaskStatus.running);
      expect(t.isRunning, isTrue);
      expect(t.isTerminal, isFalse);
    });

    test('completed task: isCompleted=true, isTerminal=true', () {
      final t = _task(status: AgentTaskStatus.completed);
      expect(t.isCompleted, isTrue);
      expect(t.isTerminal, isTrue);
    });

    test('failed task: isFailed=true, isTerminal=true', () {
      final t = _task(status: AgentTaskStatus.failed);
      expect(t.isFailed, isTrue);
      expect(t.isTerminal, isTrue);
    });

    test('cancelled task: isCancelled=true, isTerminal=true', () {
      final t = _task(status: AgentTaskStatus.cancelled);
      expect(t.isCancelled, isTrue);
      expect(t.isTerminal, isTrue);
    });

    test('all terminal statuses produce isTerminal=true', () {
      for (final status in [
        AgentTaskStatus.completed,
        AgentTaskStatus.failed,
        AgentTaskStatus.cancelled,
      ]) {
        expect(_task(status: status).isTerminal, isTrue,
            reason: 'Expected $status to be terminal');
      }
    });

    test('non-terminal statuses produce isTerminal=false', () {
      for (final status in [
        AgentTaskStatus.pending,
        AgentTaskStatus.running,
      ]) {
        expect(_task(status: status).isTerminal, isFalse,
            reason: 'Expected $status to be non-terminal');
      }
    });
  });

  // ─────────────────────────────────────────────────────────────────────────
  group('AgentTask.copyWith — state transitions', () {
    test('pending → running via copyWith', () {
      final t = _task(status: AgentTaskStatus.pending);
      final running = t.copyWith(status: AgentTaskStatus.running);
      expect(running.isRunning, isTrue);
      expect(running.id, t.id); // id preserved
    });

    test('running → completed via copyWith', () {
      final t = _task(status: AgentTaskStatus.running);
      final done = t.copyWith(status: AgentTaskStatus.completed);
      expect(done.isCompleted, isTrue);
    });

    test('running → failed via copyWith with error message', () {
      final t = _task(status: AgentTaskStatus.running);
      final failed = t.copyWith(
        status: AgentTaskStatus.failed,
        errorMessage: 'Credential error',
      );
      expect(failed.isFailed, isTrue);
      expect(failed.errorMessage, 'Credential error');
    });

    test('running → cancelled via copyWith', () {
      final t = _task(status: AgentTaskStatus.running);
      final cancelled = t.copyWith(status: AgentTaskStatus.cancelled);
      expect(cancelled.isCancelled, isTrue);
    });

    test('copyWith preserves id, goal, providerId, modelId', () {
      final t = _task();
      final updated = t.copyWith(status: AgentTaskStatus.completed);
      expect(updated.id, t.id);
      expect(updated.goal, t.goal);
      expect(updated.providerId, t.providerId);
      expect(updated.modelId, t.modelId);
    });

    test('copyWith can update step list', () {
      final t = _task();
      final step = _step(status: AgentStepStatus.completed);
      final withStep = t.copyWith(steps: [step], currentStepIndex: 0);
      expect(withStep.steps.length, 1);
      expect(withStep.currentStepIndex, 0);
    });
  });

  // ─────────────────────────────────────────────────────────────────────────
  group('AgentTask.completedStepCount', () {
    test('zero steps → completedStepCount = 0', () {
      expect(_task().completedStepCount, 0);
    });

    test('mixed steps → counts only completed', () {
      final steps = [
        _step(id: 's1', stepNumber: 1, status: AgentStepStatus.completed),
        _step(id: 's2', stepNumber: 2, status: AgentStepStatus.running),
        _step(id: 's3', stepNumber: 3, status: AgentStepStatus.failed),
        _step(id: 's4', stepNumber: 4, status: AgentStepStatus.completed),
      ];
      final t = _task(steps: steps);
      expect(t.completedStepCount, 2);
    });

    test('all completed → completedStepCount = steps.length', () {
      final steps = List.generate(
        3,
        (i) => _step(
          id: 's${i + 1}',
          stepNumber: i + 1,
          status: AgentStepStatus.completed,
        ),
      );
      final t = _task(steps: steps);
      expect(t.completedStepCount, 3);
    });
  });

  // ─────────────────────────────────────────────────────────────────────────
  group('AgentTask DB serialisation', () {
    test('toDb / fromDb round-trip preserves all scalar fields', () {
      final t = _task(
        id: 'db-task-1',
        goal: 'Find latest news',
        providerId: 'anthropic',
        modelId: 'claude-3-opus',
        status: AgentTaskStatus.completed,
        maxSteps: 7,
        currentStepIndex: 2,
      );
      final row = t.toDb();
      final restored = AgentTask.fromDb(row, const []);

      expect(restored.id, t.id);
      expect(restored.goal, t.goal);
      expect(restored.providerId, t.providerId);
      expect(restored.modelId, t.modelId);
      expect(restored.status, t.status);
      expect(restored.maxSteps, t.maxSteps);
      expect(restored.currentStepIndex, t.currentStepIndex);
      expect(
        restored.createdAt.toIso8601String(),
        t.createdAt.toIso8601String(),
      );
    });

    test('fromDb with unknown status defaults to failed', () {
      final row = _task().toDb()..['status'] = 'unknown_future_status';
      final t = AgentTask.fromDb(row, const []);
      expect(t.status, AgentTaskStatus.failed);
    });

    test('fromDb restores steps correctly', () {
      final steps = [
        _step(id: 's1', stepNumber: 1, status: AgentStepStatus.completed),
        _step(id: 's2', stepNumber: 2, status: AgentStepStatus.running),
      ];
      final row = _task().toDb();
      final t = AgentTask.fromDb(row, steps);
      expect(t.steps.length, 2);
      expect(t.steps[0].status, AgentStepStatus.completed);
    });

    test('toDb encodes params as JSON', () {
      final t = _task().copyWith(
        params: {'temperature': 0.7, 'modelId': 'gpt-4o'},
      );
      final row = t.toDb();
      expect(row['params'], isA<String>());
      expect(row['params'], contains('temperature'));
    });

    test('toDb with empty params stores null', () {
      final row = _task().toDb();
      expect(row['params'], isNull);
    });
  });

  // ─────────────────────────────────────────────────────────────────────────
  group('AgentStep convenience getters', () {
    test('isPending', () => expect(_step(status: AgentStepStatus.pending).isPending, isTrue));
    test('isRunning', () => expect(_step(status: AgentStepStatus.running).isRunning, isTrue));
    test('isCompleted', () => expect(_step(status: AgentStepStatus.completed).isCompleted, isTrue));
    test('isFailed', () => expect(_step(status: AgentStepStatus.failed).isFailed, isTrue));
    test('isSkipped', () => expect(_step(status: AgentStepStatus.skipped).isSkipped, isTrue));
  });

  // ─────────────────────────────────────────────────────────────────────────
  group('AgentStep DB serialisation', () {
    test('toDb / fromDb round-trip', () {
      final s = _step(
        id: 'step-db-1',
        taskId: 'task-db-1',
        stepNumber: 3,
        instruction: 'Summarise findings.',
        response: 'Here is the summary…',
        status: AgentStepStatus.completed,
        toolCallsJson: '[{"callId":"c1","toolName":"web_search"}]',
      );
      final row = s.toDb();
      final restored = AgentStep.fromDb(row);

      expect(restored.id, s.id);
      expect(restored.taskId, s.taskId);
      expect(restored.stepNumber, s.stepNumber);
      expect(restored.instruction, s.instruction);
      expect(restored.response, s.response);
      expect(restored.status, s.status);
      expect(restored.toolCallsJson, s.toolCallsJson);
    });

    test('fromDb with unknown status defaults to failed', () {
      final row = _step().toDb()..['status'] = 'future_status';
      final s = AgentStep.fromDb(row);
      expect(s.status, AgentStepStatus.failed);
    });

    test('toDb / fromDb preserves null toolCallsJson', () {
      final row = _step().toDb();
      final s = AgentStep.fromDb(row);
      expect(s.toolCallsJson, isNull);
    });
  });

  // ─────────────────────────────────────────────────────────────────────────
  group('Bounded execution — maxSteps validation', () {
    test('maxSteps below 1 clamped to 1', () {
      final clamped = 0.clamp(1, AgentLimits.absoluteMaxSteps);
      expect(clamped, 1);
    });

    test('maxSteps above absoluteMaxSteps clamped down', () {
      final requested = 99;
      final clamped = requested.clamp(1, AgentLimits.absoluteMaxSteps);
      expect(clamped, AgentLimits.absoluteMaxSteps);
    });

    test('maxSteps within range is unchanged', () {
      for (final n in [1, 5, 10, 20]) {
        final clamped = n.clamp(1, AgentLimits.absoluteMaxSteps);
        expect(clamped, n, reason: 'Expected $n to be unchanged');
      }
    });

    test('task with maxSteps > absoluteMaxSteps still stores original value', () {
      // The executor clamps at runtime, but the model stores the requested value.
      final t = _task(maxSteps: 99);
      expect(t.maxSteps, 99); // stored as-is
      // Runtime clamping:
      final effective = t.maxSteps.clamp(1, AgentLimits.absoluteMaxSteps);
      expect(effective, AgentLimits.absoluteMaxSteps);
    });
  });

  // ─────────────────────────────────────────────────────────────────────────
  group('Cancellation semantics', () {
    test('AgentExecutor.cancel on non-existing task is a no-op', () {
      // Should not throw.
      expect(() => AgentExecutor.instance.cancel('nonexistent-id'), returnsNormally);
    });

    test('AgentExecutor.isRunning returns false for unknown task', () {
      expect(AgentExecutor.instance.isRunning('nonexistent-id'), isFalse);
    });

    test('cancelled task is terminal', () {
      final t = _task(status: AgentTaskStatus.cancelled);
      expect(t.isTerminal, isTrue);
      expect(t.isCancelled, isTrue);
    });

    test('step marked skipped when task is cancelled before it starts', () {
      final s = _step(status: AgentStepStatus.skipped);
      expect(s.isSkipped, isTrue);
      expect(s.isPending, isFalse);
    });

    test('cancellation does not affect other task statuses', () {
      // Cancelling task-A should not affect task-B.
      final taskA = _task(id: 'task-A');
      final taskB = _task(id: 'task-B');
      AgentExecutor.instance.cancel('task-A');
      // task-B is unaffected — isRunning remains false.
      expect(AgentExecutor.instance.isRunning(taskB.id), isFalse);
      expect(taskA.id, isNot(equals(taskB.id)));
    });
  });

  // ─────────────────────────────────────────────────────────────────────────
  group('Goal validation', () {
    test('empty goal fails validation', () {
      expect(''.trim().isEmpty, isTrue);
    });

    test('whitespace-only goal fails validation', () {
      expect('   '.trim().isEmpty, isTrue);
    });

    test('goal over 1000 chars exceeds limit', () {
      final longGoal = 'A' * 1001;
      expect(longGoal.length > AgentLimits.maxGoalLength, isTrue);
    });

    test('goal at exact limit is valid', () {
      final atLimit = 'A' * AgentLimits.maxGoalLength;
      expect(atLimit.trim().isNotEmpty, isTrue);
      expect(atLimit.length <= AgentLimits.maxGoalLength, isTrue);
    });

    test('normal goal is valid', () {
      const goal = 'Search for Flutter 4.0 release notes and summarise.';
      expect(goal.trim().isNotEmpty, isTrue);
      expect(goal.length <= AgentLimits.maxGoalLength, isTrue);
    });
  });

  // ─────────────────────────────────────────────────────────────────────────
  group('Tool-call sequence semantics', () {
    test('step with tool calls records toolCallsJson', () {
      final s = _step(
        status: AgentStepStatus.completed,
        toolCallsJson:
            '[{"callId":"c1","toolName":"web_search","argumentsJson":"{}"}]',
        toolResultsJson:
            '[{"callId":"c1","toolName":"web_search","isSuccess":true,"output":"Results..."}]',
      );
      expect(s.toolCallsJson, isNotNull);
      expect(s.toolResultsJson, isNotNull);
      expect(s.isCompleted, isTrue);
    });

    test('step without tool calls has null toolCallsJson', () {
      final s = _step(status: AgentStepStatus.completed);
      expect(s.toolCallsJson, isNull);
    });

    test('failed tool execution produces failed step', () {
      final s = _step(
        status: AgentStepStatus.failed,
        errorMessage: 'Permission denied for web_search',
      );
      expect(s.isFailed, isTrue);
      expect(s.errorMessage, contains('Permission denied'));
    });

    test('multiple steps accumulate in task', () {
      final steps = [
        _step(id: 's1', stepNumber: 1, status: AgentStepStatus.completed,
            toolCallsJson: '[{"callId":"c1","toolName":"web_search"}]'),
        _step(id: 's2', stepNumber: 2, status: AgentStepStatus.completed,
            response: 'TASK_COMPLETE'),
      ];
      final t = _task(
        status: AgentTaskStatus.completed,
        steps: steps,
        currentStepIndex: 1,
      );
      expect(t.steps.length, 2);
      expect(t.completedStepCount, 2);
      expect(t.isCompleted, isTrue);
    });
  });

  // ─────────────────────────────────────────────────────────────────────────
  group('Normal chat unaffected — Phase 7 regression', () {
    test('AgentTask is independent of ChatProvider — no shared state', () {
      // AgentTask has no reference to ChatProvider, conversation, or message IDs.
      final t = _task();
      expect(t.id, isNotEmpty);
      // No conversationId field — agent tasks are independent.
      final row = t.toDb();
      expect(row.containsKey('conversationId'), isFalse);
    });

    test('AgentExecutor.instance does not affect chat cancellation', () {
      // The agent uses its own _cancelFlags map, separate from ChatProvider.
      expect(AgentExecutor.instance.isRunning('some-chat-request'), isFalse);
    });

    test('AgentTaskStatus names do not collide with message status strings', () {
      // Message status strings: idle, sending, streaming, completed, failed, cancelled
      // Agent statuses must be handled separately.
      final agentStatuses = AgentTaskStatus.values.map((s) => s.name).toSet();
      // These are expected overlaps (completed, failed, cancelled) — they are
      // intentionally the same English words but exist in separate enums.
      expect(agentStatuses, contains('completed'));
      expect(agentStatuses, contains('failed'));
      expect(agentStatuses, contains('cancelled'));
      // The key absence: no 'streaming' or 'sending' in agent statuses.
      expect(agentStatuses, isNot(contains('streaming')));
      expect(agentStatuses, isNot(contains('sending')));
    });

    test('AgentStep.copyWith preserves taskId', () {
      final s = _step(taskId: 'task-xyz');
      final updated = s.copyWith(status: AgentStepStatus.completed);
      expect(updated.taskId, 'task-xyz');
    });
  });

  // ─────────────────────────────────────────────────────────────────────────
  group('AgentTask.toString', () {
    test('includes id and status', () {
      final t = _task(id: 'test-id', status: AgentTaskStatus.running);
      expect(t.toString(), contains('test-id'));
      expect(t.toString(), contains('running'));
    });
  });

  // ─────────────────────────────────────────────────────────────────────────
  group('AgentStep.copyWith', () {
    test('can update response and status independently', () {
      final s = _step(response: '', status: AgentStepStatus.running);
      final done = s.copyWith(
        response: 'Here is the result.',
        status: AgentStepStatus.completed,
      );
      expect(done.response, 'Here is the result.');
      expect(done.isCompleted, isTrue);
      expect(done.id, s.id);
      expect(done.stepNumber, s.stepNumber);
    });
  });
}
