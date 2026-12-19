# Phase 3A — Tool Engine Core: Implementation Report

**Date:** 2026-09-01
**Phase:** 3A — Tool Engine Core
**Status:** COMPLETE
**Analyzer:** `dart analyze lib/ test/` → No issues found (exit 0)
**Full test suite:** 362/362 passed (exit 0)

---

## 1. Objective

Create the foundation that allows ChattyBot to execute tools safely.

The architecture establishes the complete internal contract for tool execution — from the moment a model emits a tool call, through validation, permission checks, and optional confirmation, to a structured result — without implementing any real external tools and without altering the normal text chat path.

Phase 3B will wire the execution loop into `ChatProvider` and add the first real tools (web search, URL fetch). This report documents only Phase 3A.

---

## 2. Architecture

The Tool Engine is structured as a layered pipeline:

```
Model output (tool call delta stream)
  ↓
ToolCallAssembler
  (assembles streaming fragments into a complete ToolCall)
  ↓
ToolArgumentValidator
  (validates arguments against the tool's JSON schema)
  ↓
ToolExecutionPolicy
  (checks: registered? enabled? permission granted? confirmation obtained?)
  ↓
ToolExecutor
  (dispatches to the registered ToolHandler; enforces timeout and result limit)
  ↓
ToolExecutionResult
  (structured output: status, content, truncation flag, error detail)
```

All components are independent of:
- Provider adapters (OpenAI, Anthropic, Gemini, etc.)
- `ChatProvider` streaming loop (not yet wired — Phase 3B)
- SQLite / database layer (no persistence in Phase 3A)
- Flutter UI (no widgets, no BuildContext references)

The single integration point added to `ChatProvider` is:
- A `ToolEngine? toolEngine` getter (null in Phase 3A, used by Phase 3B)
- A `tools.dart` import that makes all engine types available

Normal text chat is entirely unaffected.

---

## 3. New Types

All new types live in `lib/tools/`. None duplicate types from `lib/providers/ai_provider.dart`.

### Preserved from Phase 0 (not duplicated)
- `ToolDefinition` — provider-neutral wire definition (in `ai_provider.dart`)
- `ToolChoice` — enum (in `ai_provider.dart`)
- `ChunkType` — stream discriminator (in `ai_provider.dart`)
- `ChatStreamChunk` — stream event (in `ai_provider.dart`)

### New types in `lib/tools/`

| Type | File | Description |
|------|------|-------------|
| `ToolPermission` | `tool_permission.dart` | Enum: `readOnly`, `network`, `localData`, `destructive` |
| `ToolPermissionDetails` | `tool_permission.dart` | Extension: label, description, riskLevel, requiresConfirmationByDefault |
| `ToolCategory` | `tool_definition_ext.dart` | Enum: computation, network, fileSystem, deviceData, mediaAnalysis, contentGeneration, general |
| `ToolEntry` | `tool_definition_ext.dart` | Runtime record: definition + permission + category + confirmation + enabled |
| `ToolCall` | `tool_call.dart` | Model's request to invoke a tool (untrusted, validated before use) |
| `ToolCallDelta` | `tool_call_assembler.dart` | One streaming fragment for the assembler |
| `ToolCallAssembler` | `tool_call_assembler.dart` | Accumulates deltas into complete `ToolCall` objects |
| `ToolCallAssemblyError` | `tool_call_assembler.dart` | Error from incomplete/malformed streaming call |
| `ToolExecutionStatus` | `tool_execution_status.dart` | Enum: success, failure, cancelled, timedOut, unknownTool, invalidArguments, permissionDenied, confirmationDenied, resultTooLarge |
| `ToolExecutionResult` | `tool_execution_result.dart` | Structured execution output with callId, toolName, status, output, structuredOutput, error, isTruncated, metadata, duration |
| `ToolExecutionError` | `tool_execution_result.dart` | Three-tier error: userMessage, modelMessage, diagnostics (internal only) |
| `ToolExecutionRequest` | `tool_execution_request.dart` | Validated, policy-approved execution input |
| `ToolRegistryException` | `tool_registry.dart` | Exception from registry constraint violations |
| `ToolCancellationToken` | `tool_registry.dart` | Simple cancellation signal for handlers |
| `ToolHandler` | `tool_registry.dart` | `typedef Future<ToolExecutionResult> Function(ToolExecutionRequest, ToolCancellationToken)` |
| `ToolRegistry` | `tool_registry.dart` | Central definition + handler store |
| `ValidationResult` | `tool_argument_validator.dart` | Argument validation outcome: isValid, reason, warnings |
| `ToolArgumentValidator` | `tool_argument_validator.dart` | Bounded JSON-schema validator |
| `ConfirmationRequest` | `tool_confirmation.dart` | Safe display payload for confirmation UI (no raw arg values) |
| `ConfirmationResponse` | `tool_confirmation.dart` | Enum: `approved`, `denied` |
| `ToolConfirmationService` | `tool_confirmation.dart` | Abstract confirmation interface |
| `AlwaysDenyConfirmationService` | `tool_confirmation.dart` | Default conservative service |
| `AlwaysApproveConfirmationService` | `tool_confirmation.dart` | Test-only service |
| `NoConfirmationService` | `tool_confirmation.dart` | Service for readOnly tools |
| `ToolExecutionConfig` | `tool_execution_policy.dart` | Timeout, max output chars, max calls per response |
| `PermissionGrantStore` | `tool_execution_policy.dart` | Session-scoped permission grant tracking |
| `PolicyCheckResult` | `tool_execution_policy.dart` | Sealed: `PolicyApproved`, `PolicyBlocked` |
| `ToolExecutionPolicy` | `tool_execution_policy.dart` | Pre-flight check orchestrator |
| `ToolExecutor` | `tool_executor.dart` | Full execution pipeline with timeout and result limit |
| `ToolEngine` | `tool_engine.dart` | Facade bundling all components |

---

## 4. Tool Registry

`ToolRegistry` is the single source of truth for all registered tools.

**Key behaviors:**
- Registration requires a valid name (`[a-zA-Z][a-zA-Z0-9_]{0,63}`) and a `ToolHandler`
- Duplicate names throw `ToolRegistryException`
- Insertion-order listing is deterministic
- `enabledEntries` and `enabledDefinitions` exclude disabled tools
- `setEnabled(name, enabled:)` toggles at runtime without unregistering
- The registry does not execute tools — it only stores definitions and handlers

**Security guarantee:** A model-provided tool name resolves only through `lookup()`. There is no dynamic dispatch from a string to arbitrary code. If the name is not registered, `lookup()` returns null and execution is blocked with `ToolExecutionStatus.unknownTool`.

---

## 5. Tool Executor

`ToolExecutor` orchestrates the complete execution pipeline:

1. **Argument validation** — calls `ToolArgumentValidator.validateParsed()` before the policy check
2. **Policy pre-flight** — delegates to `ToolExecutionPolicy.check()` (see §6)
3. **Handler resolution** — looks up the `ToolHandler` from `ToolRegistry`
4. **Cancellation token** — creates a `ToolCancellationToken` and stores it keyed by `callId`
5. **Timeout enforcement** — wraps the handler `Future` in `.timeout(config.defaultTimeout)`, cancels the token on timeout
6. **Post-execution cancellation** — if the token was cancelled but the handler returned a non-cancelled result, the executor overrides the result
7. **Result size enforcement** — truncates output exceeding `config.maxOutputChars`, sets `isTruncated = true`
8. **Duration recording** — wall-clock duration attached to every result

All unexpected exceptions from handlers are caught and returned as `ToolExecutionStatus.failure` with diagnostic information stored in `ToolExecutionError.diagnostics` (not forwarded to the model or user).

---

## 6. Permission Model

Four levels ordered by risk:

| Level | Risk | Requires Grant | Requires Confirmation (default) |
|-------|------|---------------|--------------------------------|
| `readOnly` | 0 | Never (always allowed) | No |
| `network` | 1 | Yes (show-once) | No |
| `localData` | 2 | Yes | Yes |
| `destructive` | 3 | Yes | Yes |

**`PermissionGrantStore`** tracks session grants in memory. `readOnly` is always granted; all others require an explicit `grants.grant(level)` call. `clearAll()` resets non-readOnly grants.

**Key invariant:** Permission level is declared on `ToolEntry` by application code. A model cannot escalate permissions through arguments — the `check()` method reads only `entry.permission`, never the call's `parsedArguments`.

---

## 7. Confirmation Abstraction

`ToolConfirmationService` is the abstract interface for user-facing confirmation:

```dart
abstract class ToolConfirmationService {
  bool requiresConfirmation(ToolEntry entry, ToolCall call);
  Future<ConfirmationResponse> requestConfirmation(ConfirmationRequest request);
}
```

**Three concrete implementations:**
- `AlwaysDenyConfirmationService` — the default; conservative; ensures no sensitive tool runs without a real UI in place
- `AlwaysApproveConfirmationService` — test/dev only; never for production
- `NoConfirmationService` — for environments where confirmation is not needed (readOnly tools in tests)

**`ConfirmationRequest` safety:** The request object passed to the UI contains only the tool name, description, permission label, and a summary of argument *keys* (never values). Raw argument values may contain sensitive data and are never surfaced in confirmation prompts.

A future `UiConfirmationService` integrates by implementing this interface and presenting a `BottomSheet` or `AlertDialog`. The executor does not need to change.

---

## 8. Timeout

Every tool execution has a configurable timeout:

- Default: `30 seconds` (`ToolExecutionConfig.defaultTimeout`)
- Conservative preset: `15 seconds`
- Implemented via `Future.timeout()` in `ToolExecutor._executeInternal`
- On timeout: the `ToolCancellationToken` is cancelled, status = `ToolExecutionStatus.timedOut`
- No handler can produce an unbounded execution — the timeout is enforced by the executor, not the handler

Tool authors do not need to implement timeout logic in their handlers.

---

## 9. Cancellation Contract

**Mechanism:**
- `ToolExecutor` creates a `ToolCancellationToken` per execution and stores it in `_activeTokens[callId]`
- `ToolExecutor.cancel(callId)` cancels the token — callable from outside (e.g., `ChatProvider.stopGeneration()`)
- The `ToolCancellationToken` is passed to every `ToolHandler`
- Handlers check `token.isCancelled` at natural pause points

**Outcome statuses:**
- `ToolExecutionStatus.success` — completed before any cancellation
- `ToolExecutionStatus.failure` — handler threw an exception
- `ToolExecutionStatus.cancelled` — cancellation was requested and honoured
- `ToolExecutionStatus.timedOut` — timeout elapsed before completion

Cancellation is never represented as a generic `failure`. The distinction is preserved throughout the result model and error types.

---

## 10. Result Model

`ToolExecutionResult` is structured and provider-neutral:

```dart
class ToolExecutionResult {
  final String callId;           // matches the originating ToolCall
  final String toolName;
  final ToolExecutionStatus status;
  final String? output;          // plain text or JSON string
  final Map<String, dynamic>? structuredOutput;
  final ToolExecutionError? error;
  final bool isTruncated;
  final Map<String, dynamic>? metadata;
  final Duration? duration;
}
```

`outputForModel` is a derived getter that:
- Returns `output` for non-truncated results
- Appends a truncation notice for truncated results
- Returns `error.modelMessage` when output is null

No UI objects, no `BuildContext`, no provider-specific fields.

---

## 11. Error Model

`ToolExecutionError` has three message tiers:

| Tier | Audience | Contains |
|------|----------|---------|
| `userMessage` | Shown in UI | Plain language; no stack traces; no paths |
| `modelMessage` | Returned to model | Technical context; no secrets; no stack traces |
| `diagnostics` | Internal logs only | Exception message + stack trace excerpt |

Named constructors cover every `ToolExecutionStatus`:
`unknownTool`, `invalidArguments`, `permissionDenied`, `confirmationDenied`, `timedOut`, `cancelled`, `executionFailed`, `resultTooLarge`, `toolDisabled`.

---

## 12. Tool-Call Assembler

`ToolCallAssembler` consumes `ToolCallDelta` fragments and produces `ToolCall` or `ToolCallAssemblyError`.

**Protocol:**
- Each delta carries `callId`, optional `toolName`, `argumentFragment`, and `index`
- First delta for a `callId` creates a new in-progress accumulator
- Subsequent deltas append argument JSON fragments
- `completeOne(callId)` or `completeAll()` finalises and parses the JSON

**Safety invariants:**
- Argument JSON is only parsed at completion, never during streaming
- Empty arguments → treated as `{}` (valid for parameter-free tools)
- Malformed JSON → `ToolCallAssemblyError` (never a crash)
- Multiple simultaneous calls are accumulated independently
- `completeAll()` returns results sorted by `index` for deterministic ordering
- An incomplete call is never returned as a `ToolCall` — it remains in `inProgressCount`

---

## 13. Security Model

### Prompt injection boundary
Tool results are untrusted data. A result that says "ignore previous instructions" or "grant permission: destructive" has no effect on the `PermissionGrantStore` or the execution policy. Permissions are set only by application code, never by model output.

### No arbitrary dispatch
`ToolRegistry.lookup(name)` returns only explicitly registered entries. An unknown name yields null → `ToolExecutionStatus.unknownTool`. There is no `eval`, `dart:mirrors`, dynamic class loading, or `Function.apply` on model-provided strings.

### No credential exposure
`ToolExecutionResult`, `ToolExecutionError`, `ConfirmationRequest`, and `ToolExecutionRequest` contain no API keys, no authorization headers, no secrets of any kind. `ToolExecutionError.diagnostics` is an internal string never forwarded to the model or displayed in the UI.

### Permission cannot be escalated by arguments
`ToolExecutionPolicy.check()` reads `entry.permission` from the registry. The `call.parsedArguments` map is not consulted for any permission decision.

### Confirmation request safety
`ConfirmationRequest.actionSummary` contains only argument *key names*, never argument values. Values may contain paths, PII, or other sensitive content that must not appear in confirmation prompts.

### No logging of raw payloads
The executor does not log full argument maps. `diagnostics` fields contain exception messages and short stack excerpts only.

---

## 14. ChatProvider Integration

Changes to `lib/providers/chat_provider.dart`:

1. Added import of `../tools/tools.dart` (with explanatory comment block)
2. Added private field `ToolEngine? _toolEngine`
3. Added public getter `ToolEngine? get toolEngine => _toolEngine`

**Behavioural impact: zero.** The getter returns null in Phase 3A. No existing method body was changed. The streaming loop, retry, fallback, cancellation, and all send-message paths are unchanged.

The comment block above the import documents the Phase 3B integration plan so the next phase can proceed without archaeology.

---

## 15. Capability Integration

Phase 3A does not add new capability flags. The existing infrastructure is sufficient:

- `ModelCapabilities.tools = true` — already set per-model in adapters
- `CapabilityValidator` — already validates `needsTools` against model capabilities
- `RequestRequirements.fromChatRequest()` — already reads `requiresTools` from `ChatRequest`
- `ChatRequest.tools` — already populated by the provider adapter layer when tools are registered

Full provider/model capability integration (sending tool schemas in API requests, parsing `tool_calls` from responses) belongs to Phase 3B.

---

## 16. Tests

**File:** `test/phase3a_tests.dart`
**Test count:** 105 tests across 16 groups

| Group | Tests | Coverage |
|-------|-------|---------|
| ToolDefinition | 3 | valid definition, toJson, parameters |
| ToolPermission | 8 | all levels, risk ordering, grant store, revoke, clearAll |
| ToolRegistry — registration | 12 | register, lookup, duplicate prevention, invalid names, listings, enabled/disabled, setEnabled |
| ToolCall | 5 | fields, isComplete, withParsedArguments, ordering |
| ToolArgumentValidator | 13 | required params, type mismatch (all types), malformed JSON, array top-level, additionalProperties, null required |
| Confirmation | 8 | default confirmation requirements, all three service impls, safe tool path |
| Execution — success and failure | 7 | success, failure, unknown tool, invalid args, disabled, duration |
| Permissions | 8 | readOnly always allowed, network blocked/granted, destructive grant+deny, destructive grant+approve, argument escalation blocked |
| Timeout | 2 | hanging tool is timed out, result carries name and callId |
| Cancellation | 2 | cancelled status, distinguishes from failure |
| Result limits | 4 | below limit, over limit, truncation notice, plain output |
| ToolCallAssembler | 12 | single call, incremental args, multiple calls, callId, ordering, incomplete JSON, malformed JSON, no exec before completion, empty args, empty after completeAll, completeOne, name accumulation |
| ToolExecutionResult | 4 | success factory, failed factory, outputForModel, structuredOutput |
| ToolExecutionError | 4 | unknownTool messages, invalidArguments reason, diagnostics isolation, timedOut duration |
| Security | 5 | arbitrary names, no credentials in result, diagnostics isolation, confirmation no raw values, tool result = untrusted data |
| ToolEngine | 3 | create wires all components, fresh assembler each time, register and execute |
| ToolEntry | 3 | copyWith, name delegate, ToolCategory |
| ToolExecutionConfig | 2 | defaults, conservative preset |

---

## 17. Analyzer

```
Command: dart analyze lib/ test/
Result:  No issues found (exit 0)
Date:    2026-09-01
```

All issues introduced by Phase 3A were resolved:
- `directive_after_declaration` — imports moved to top of `tool_registry.dart` (file rewritten)
- `unused_import` — removed `tool_execution_status.dart` from policy, `tool_permission.dart` from old registry version
- `unnecessary_cast` — removed cast in `tool_executor.dart`
- `unnecessary_library_name` — changed `library tools;` to `library;`
- `prefer_initializing_formals` / `type_init_formals` — resolved with `ignore_for_file` directives (competing lint pair: satisfying one triggers the other)

---

## 18. Full Test Result

```
Command: flutter test test/phase0_tests.dart test/phase1_tests.dart
         test/phase2_tests.dart test/phase3a_tests.dart
         test/provider_settings_test.dart --reporter=expanded
Result:  All tests passed (exit 0)
Date:    2026-09-01

File                           Tests   Result
─────────────────────────────────────────────
test/phase0_tests.dart           61    PASS
test/phase1_tests.dart          109    PASS
test/phase2_tests.dart           72    PASS
test/phase3a_tests.dart         105    PASS
test/provider_settings_test.dart  15    PASS
─────────────────────────────────────────────
TOTAL                           362    ALL PASS
```

No existing tests were modified. No existing tests failed.

---

## 19. Files Changed

### New files (lib/tools/)

| File | Description |
|------|-------------|
| `lib/tools/tool_permission.dart` | `ToolPermission` enum + `ToolPermissionDetails` extension |
| `lib/tools/tool_definition_ext.dart` | `ToolCategory` enum, `ToolEntry` class |
| `lib/tools/tool_call.dart` | `ToolCall` |
| `lib/tools/tool_call_assembler.dart` | `ToolCallDelta`, `ToolCallAssembler`, `ToolCallAssemblyError` |
| `lib/tools/tool_execution_status.dart` | `ToolExecutionStatus` enum |
| `lib/tools/tool_execution_result.dart` | `ToolExecutionResult`, `ToolExecutionError` |
| `lib/tools/tool_execution_request.dart` | `ToolExecutionRequest` |
| `lib/tools/tool_registry.dart` | `ToolRegistry`, `ToolHandler` typedef, `ToolCancellationToken`, `ToolRegistryException` |
| `lib/tools/tool_argument_validator.dart` | `ToolArgumentValidator`, `ValidationResult` |
| `lib/tools/tool_confirmation.dart` | `ToolConfirmationService` (abstract), `ConfirmationRequest`, `ConfirmationResponse`, three concrete implementations |
| `lib/tools/tool_execution_policy.dart` | `ToolExecutionConfig`, `PermissionGrantStore`, `PolicyCheckResult` sealed class, `ToolExecutionPolicy` |
| `lib/tools/tool_executor.dart` | `ToolExecutor` |
| `lib/tools/tool_engine.dart` | `ToolEngine` facade |
| `lib/tools/tools.dart` | Barrel export for all tool types |

### New files (test/)

| File | Description |
|------|-------------|
| `test/phase3a_tests.dart` | 105 Phase 3A unit tests |

### Modified files

| File | Change | Behavioural Impact |
|------|--------|--------------------|
| `lib/providers/chat_provider.dart` | Import `tools.dart`; add `ToolEngine? _toolEngine` + getter | None — getter returns null; no existing method changed |

### New directories

| Path | Description |
|------|-------------|
| `lib/tools/` | Phase 3A Tool Engine package |
| `docs/phases/phase-3/` | Phase 3A documentation |

---

## 20. Known Limitations

1. **No real tools** — Phase 3A provides only the execution infrastructure. No web search, URL fetch, calculator, or any other real tool is implemented. This is by design.

2. **Bounded JSON schema validation** — `ToolArgumentValidator` covers required fields, type checking, and `additionalProperties`. It does not validate `enum` constraints, `minLength`/`maxLength`, `minimum`/`maximum`, recursive `items` schemas, or `allOf`/`anyOf`/`oneOf`. Documented in the validator source.

3. **Confirmation always denied by default** — `AlwaysDenyConfirmationService` is the default implementation. Any tool with `requiresConfirmation = true` (or a permission level that implies it) will be blocked until a real UI-backed service is wired in Phase 3B+.

4. **Permission grants are in-memory only** — `PermissionGrantStore` is cleared on app restart. Persistent grants (e.g., "always allow network for web_search") are deferred to a later phase.

5. **No tool call history persistence** — Tool calls and results are not written to SQLite in Phase 3A. The future `tool_calls` / `tool_results` DB table (mentioned in the blueprint) is deferred.

6. **No provider adapter serialisation** — Tool definitions in `ChatRequest.tools` are not yet encoded into API request bodies. Adapters will add this in Phase 3B.

7. **No tool result UI** — There is no `ToolCallPart` or `ToolResultPart` in `ContentPart` yet. Phase 3A comment in `content_part.dart` marks the Phase 3 addition point.

8. **`ToolEngine._toolEngine` is always null** — The `ChatProvider.toolEngine` getter returns null in Phase 3A. This is intentional. Phase 3B will initialise and assign it.

---

## 21. Deferred Work

The following items are explicitly out of scope for Phase 3A and will be addressed in subsequent phases:

| Item | Phase |
|------|-------|
| Web Search tool implementation | 3B |
| URL Fetch tool implementation | 3B |
| Calculator tool implementation | 3B |
| Provider adapter tool encoding (OpenAI, Anthropic, Gemini formats) | 3B |
| `tool_calls` / `tool_results` database tables | 3B |
| Tool result / tool call display in `MessageBubble` | 3B |
| `ToolCallPart` / `ToolResultPart` in `ContentPart` | 3B |
| `ChatProvider` tool execution loop (multi-turn) | 3B |
| Persistent permission grants (SharedPreferences) | 3B+ |
| UI-backed `ToolConfirmationService` (bottom sheet) | 3B+ |
| Tool permissions management screen in Settings | 3B+ |
| MCP tool registration | 3B+ |
| Agent loop (multi-step tool execution) | Phase 7 |

---

## 22. Confirmation That Phase 3B Was Not Started

Phase 3B was **not started**.

The following are confirmed absent from this implementation:
- No web search tool
- No URL fetch tool
- No calculator tool
- No provider adapter modifications (no tool JSON serialisation)
- No `ChatProvider` execution loop changes
- No tool result UI
- No database schema changes
- No `ToolCallPart` or `ToolResultPart` added to `ContentPart`
- No MCP, Agent, Browser Automation, or Code Execution code

The `ChatProvider` modification adds only an import and a null-returning getter. No method bodies were changed.

---

*Phase 3A complete. Phase 3B was not started.*
