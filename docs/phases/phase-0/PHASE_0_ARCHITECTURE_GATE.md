# ChattyBot — Phase 0 Architecture Gate Report

**Date:** 2026-08-30
**Gate type:** Pre-Phase-1 architecture review
**Scope:** Full audit of all Phase 0 code against the Master Product Blueprint
**Analyzer result:** `dart analyze lib/ test/` → **No issues found** (exit 0)
**Test result:** `flutter test` → **76/76 passed** (exit 0)

---

## Purpose

This gate verifies that the Phase 0 foundation is architecturally sound before Phase 1 (multimodal input) begins. Phase 1 will touch `ChatRequest`, `ChatMessage`, `ContentPart`, and every provider adapter. A structural problem left in place now would force a rewrite mid-phase.

The gate checks 10 areas, makes fix-or-defer decisions for each, and records what was changed and why.

---

## Gate Verdict

**PASS WITH FIXES APPLIED.**

Five required fixes were identified and implemented during this gate. All were additive or corrective — no existing behavior was changed. All 76 tests pass after the fixes. The codebase is cleared for Phase 1.

---

## Audit Method

1. Every Phase 0 modified file was read in full.
2. Each of the 10 gate areas was audited against the actual source code (not the audit reports).
3. Fix-or-defer decisions were made based on: does the issue block Phase 1, will fixing it later require a breaking change, or is it a safety risk?
4. Only required fixes were implemented. No speculative changes were made.

---

## Area-by-Area Findings

---

### Area 1 — ContentPart Extensibility

**Verdict: PASS — with required fix applied (FIX E)**

**Finding:**
`ContentPart`, `TextPart`, `ImagePart`, and `FilePart` were declared inside `lib/providers/ai_provider.dart`. This file is the abstract provider interface — a runtime concern. Content parts are data models. Placing model types inside the provider interface creates a layering violation:

- `ImagePart` and `FilePart` will be heavily used in Phase 1 by UI code, DB serialization, attachment pickers, and adapters.
- If they lived in `ai_provider.dart`, every one of those consumers would import the provider interface just to access a data type.
- More critically, the sealed class hierarchy would be impossible to extend without touching the provider interface.

**Fix applied:** Moved `ContentPart`, `TextPart`, `ImagePart`, `FilePart` to `lib/models/content_part.dart`. `ai_provider.dart` re-exports from there so existing import paths continue to work during the Phase 1 migration period.

**Deferred:** `ImagePart.toJson()` uses a generic internal format (`{'type':'image','data':...}`) that does not match OpenAI or Anthropic wire formats. This is intentional — Phase 1 will implement provider-specific image encoding inside each adapter. The `toJson()` method carries a comment explicitly stating adapters must not use it for API requests.

---

### Area 2 — ChatRequest Architecture

**Verdict: FAIL → fixed (FIX A)**

**Finding:**
`ChatRequest` contained a `systemPrompt` field with this documentation:

> "Handled by `ChatProvider` — adapters do not need to handle it."

This is architecturally incorrect. The field breaks a core contract: **everything in `ChatRequest` is sent to the provider API**. `ChatProvider._buildContextMessages()` already prepends the system prompt as the first `ChatMessage(role: 'system', ...)` *before* constructing `ChatRequest`. The field on `ChatRequest` was therefore:

- Never read by any adapter
- Never serialized into any API request body
- A false signal that would mislead Phase 3 adapter authors into thinking they needed to handle it
- A violation of the principle that `ChatRequest` only carries data consumed by adapters

**Fix applied:** Removed `systemPrompt` from `ChatRequest`. The system prompt lives on `Conversation.systemPrompt`, is injected by `ChatProvider._buildContextMessages()` as a leading system `ChatMessage`, and arrives at adapters through the normal `messages` list — exactly as every provider API expects.

**Not changed:** The injection logic in `_buildContextMessages()` is correct and complete. `ChatProvider.setSystemPrompt()` is correct. `Conversation.systemPrompt` is correct.

**Deferred:** `params` is typed as `Map<String, dynamic>` rather than a typed `GenerationParams` object. Acceptable for Phase 0 — the params map is already used consistently across all adapters.

---

### Area 3 — ChatMessage Architecture

**Verdict: PASS — no fix required**

**Finding:**
`ChatMessage.toJson()` serializes only `{role, content}`, ignoring the `parts` list. This is intentional and correct for Phase 0 — all messages are text-only and `parts` is always empty. The `content` field is guaranteed to be populated on every message (either directly or via `fromParts()`), so all existing adapters continue to work.

The deferred concern: when Phase 1 activates `ImagePart`, `toJson()` will need to be extended or adapters will need to read `parts` directly. The decision on which approach to use (extend `toJson()` into a provider-aware method vs. let each adapter inspect `parts`) belongs in Phase 1 where the actual provider formats are being implemented.

**No changes made.**

---

### Area 4 — ChatStreamChunk Limitations

**Verdict: PASS — with required fix applied (FIX B)**

**Finding:**
`ChatStreamChunk` had no type discriminator. The stream contract was:

```dart
// caller checks isDone to know when the stream ends
if (chunk.isDone) break;
buffer.write(chunk.delta);
```

Phase 3 will add tool-call support. A model can respond with a mix of text deltas and tool-call fragments in the same stream. Without a `type` field, distinguishing them requires inspecting content heuristically, or adding boolean flags per-type, or changing the `isDone` semantics — all of which would break every existing adapter and every stream consumer.

Adding a `ChunkType` enum now costs nothing and prevents that breaking change entirely.

**Fix applied:**

```dart
enum ChunkType { text, toolCallDelta, toolResult, done }
```

`ChatStreamChunk` gains a `type` field defaulting to `ChunkType.text`. All existing adapters and stream consumers are unaffected — they continue to check `isDone` and read `delta` as before. The `ChatStreamChunk.done()` named constructor is added as a convenience.

**No existing behavior changed.**

---

### Area 5 — ToolDefinition Architecture

**Verdict: PASS — no fix required**

**Finding:**
`ToolDefinition` uses `typedef JsonSchema = Map<String, dynamic>` for the `parameters` field. This is correct for Phase 0 — JSON Schema is inherently a free-form map. The `toJson()` produces the OpenAI-compatible tool format which all three major tool-supporting APIs (OpenAI, Anthropic, Gemini) understand with minor variations.

Minor observation: `ToolDefinition` is declared with a `const` constructor but `JsonSchema` (a `Map`) makes it non-const-constructible in practice. This is harmless — the constructor is not marked `const` at call sites and Dart does not complain.

**No changes made.**

---

### Area 6 — System Prompt Implementation

**Verdict: FAIL → fixed as part of FIX A**

This area and Area 2 identified the same root issue from different perspectives. See Area 2 for the full analysis and fix description.

The injection mechanism (`_buildContextMessages` prepending a system `ChatMessage`) is architecturally correct and complete. It handles:
- `null` systemPrompt → no system message prepended
- Empty string → trimmed to `null` by `setSystemPrompt()` → no system message prepended
- Non-empty string → prepended as `ChatMessage(role: 'system', content: prompt)`

All three cases are tested.

---

### Area 7 — Database v3 Migration

**Verdict: PASS — with required fix applied (FIX C)**

**Finding:**
`_addColumnIfMissing()` in `database_service.dart` used a bare `catch (_)`:

```dart
try {
  await db.execute('ALTER TABLE $table ADD COLUMN $column $type');
} catch (_) {
  // Column already exists — safe to ignore.
}
```

The intent was to ignore the SQLite "duplicate column name" error that occurs when the column already exists. The bare `catch (_)` also silently swallowed:
- `DatabaseException` from a misspelled table name
- Any I/O error (disk full, permissions)
- Database corruption errors
- Wrong `$type` syntax errors

In a migration function called during app startup, silent failure means a broken schema with no error surface.

**Fix applied:** The catch block now inspects the exception message for the specific SQLite "duplicate column name" string and re-throws everything else:

```dart
} catch (e) {
  final message = e.toString().toLowerCase();
  if (message.contains('duplicate column name') ||
      message.contains('duplicate column')) {
    return; // expected — column already exists
  }
  rethrow; // real error: disk full, wrong table, corruption, etc.
}
```

**Happy-path behavior unchanged.** The check is string-based because SQLite does not expose typed exception subclasses through the sqflite package.

---

### Area 8 — Provider Adapter Abstraction

**Verdict: PASS — with required fix applied (FIX D)**

**Finding:**
All 24 adapter files declared `providerCapabilities` using raw string literals:

```dart
Set<String> get providerCapabilities => {'text', 'streaming', 'vision', 'tools'};
```

Problems with raw strings:
1. **Silent typos:** `'web_search'` in Perplexity and Cohere was not `'webSearch'` — these would never match the capability key used elsewhere in the codebase.
2. **No discoverability:** A developer adding a new capability has no way to know what strings are valid without reading every adapter.
3. **Future filtering fragility:** Phase 2 features like "find all providers that support vision" depend on every adapter using identical strings.

**Fix applied:** Created `lib/models/provider_capability.dart` — an `abstract final class ProviderCapability` with `static const String` fields:

```dart
abstract final class ProviderCapability {
  static const String text = 'text';
  static const String streaming = 'streaming';
  static const String vision = 'vision';
  static const String audio = 'audio';
  static const String tools = 'tools';
  static const String reasoning = 'reasoning';
  static const String structuredOutput = 'structuredOutput';
  static const String imageGeneration = 'imageGeneration';
  static const String webSearch = 'webSearch';
  static const Set<String> all = { ... };
}
```

All 24 adapters updated to use constants. The old `'web_search'` in Perplexity and Cohere was corrected to `ProviderCapability.webSearch`.

`ProviderCapability` is re-exported through `ai_provider.dart` so adapters that import `ai_provider.dart` get it automatically.

---

### Area 9 — Backward Compatibility

**Verdict: PASS — no fix required**

All Phase 0 changes are backward compatible:

| Concern | Status |
|---------|--------|
| `Conversation.fromJson()` — missing `systemPrompt` key | Handled: `json['systemPrompt'] as String?` returns null |
| `Conversation.toJson()` — omits `systemPrompt` key when null | Correct: old exports remain identical |
| `ChatMessage.content` — always populated | Guaranteed: `fromParts()` derives it |
| Adapter request bodies | Unchanged: all adapters read `request.messages` and `request.params` as before |
| DB migration v1→v2→v3 | Additive only: `ALTER TABLE ADD COLUMN` |
| `RequestSnapshot` | Unchanged |
| Import paths | `ai_provider.dart` re-exports `content_part.dart` and `provider_capability.dart` |

---

### Area 10 — Future Compatibility

**Verdict: PASS with deferred note**

**Deferred items documented here for Phase 1 authors:**

| Item | Deferred To | Action Required |
|------|------------|----------------|
| `ImagePart.toJson()` uses generic format | Phase 1 | Adapters must NOT call `part.toJson()` for API requests. Each adapter builds provider-specific image payloads from `part.base64Data + part.mimeType` directly. |
| `ChatMessage.toJson()` ignores `parts` | Phase 1 | When Phase 1 activates multimodal, adapters that support vision must check `message.parts` and encode accordingly. Text-only adapters can continue reading `message.content`. |
| `ChatRequest.params` as `Map<String, dynamic>` | Future | When generation parameters become more structured (e.g., response format, stop sequences), consider introducing a typed `GenerationParams` class. |
| `ToolDefinition` Phase 3 activation | Phase 3 | Adapters must be extended to serialize `request.tools` into their specific tool-call formats (OpenAI function schema, Anthropic tools array, Gemini function declarations). |
| `ChunkType.toolCallDelta` and `toolResult` | Phase 3 | These enum values exist but no adapter emits them yet. Phase 3 will implement the tool execution loop. |

---

## Files Changed in This Gate

### New files

| File | Purpose |
|------|---------|
| `lib/models/content_part.dart` | ContentPart sealed class hierarchy moved here from ai_provider.dart |
| `lib/models/provider_capability.dart` | ProviderCapability string constants class |
| `docs/phases/phase-0/PHASE_0_ARCHITECTURE_GATE.md` | This document |

### Modified files

| File | Change |
|------|--------|
| `lib/providers/ai_provider.dart` | Removed `systemPrompt` from `ChatRequest`; added `ChunkType` enum; added `ChatStreamChunk.done()` constructor; removed `ContentPart`/`ImagePart`/`FilePart` (now in models); added re-exports |
| `lib/services/database_service.dart` | Fixed `_addColumnIfMissing` to only swallow "duplicate column" exceptions |
| `lib/providers/chat_provider.dart` | Removed `systemPrompt:` from `ChatRequest` constructor calls |
| `lib/providers/adapters/openai_compatible_adapter.dart` | Updated `providerCapabilities` to use `ProviderCapability` constants |
| `lib/providers/adapters/openai_adapter.dart` | Same; corrected `'structured_output'` → `ProviderCapability.structuredOutput` |
| `lib/providers/adapters/anthropic_adapter.dart` | Same |
| `lib/providers/adapters/gemini_adapter.dart` | Same |
| `lib/providers/adapters/cohere_adapter.dart` | Same; corrected `'web_search'` → `ProviderCapability.webSearch` |
| `lib/providers/adapters/perplexity_adapter.dart` | Same; corrected `'web_search'` → `ProviderCapability.webSearch` |
| `lib/providers/adapters/azure_openai_adapter.dart` | Same; cleaned up stray duplicate imports |
| `lib/providers/adapters/bedrock_adapter.dart` | Same |
| `lib/providers/adapters/vertex_ai_adapter.dart` | Same |
| `lib/providers/adapters/xai_adapter.dart` | Same |
| `lib/providers/adapters/vllm_adapter.dart` | Same |
| `lib/providers/adapters/fireworks_adapter.dart` | Same |
| `lib/providers/adapters/groq_adapter.dart` | Same |
| `lib/providers/adapters/mistral_adapter.dart` | Same |
| `lib/providers/adapters/deepseek_adapter.dart` | Same; `'reasoning'` → `ProviderCapability.reasoning` |
| `lib/providers/adapters/together_adapter.dart` | Same |
| `lib/providers/adapters/ollama_adapter.dart` | Same; cleaned up stray duplicate import |
| `lib/providers/adapters/cerebras_adapter.dart` | Same |
| `lib/providers/adapters/lmstudio_adapter.dart` | Same |
| `lib/providers/adapters/litellm_adapter.dart` | Same |
| `lib/providers/adapters/portkey_adapter.dart` | Same |
| `lib/providers/adapters/openrouter_adapter.dart` | Same |
| `lib/providers/adapters/custom_adapter.dart` | Same |
| `test/phase0_tests.dart` | Updated tests for `systemPrompt` removal; added Groups 11–14 |

---

## Required Fixes Summary

| Fix | Area | Description | Behavioral Change? |
|-----|------|-------------|-------------------|
| FIX A | 2, 6 | Remove `systemPrompt` from `ChatRequest` | None — it was never read |
| FIX B | 4 | Add `ChunkType` enum to `ChatStreamChunk` | None — defaults to `text` |
| FIX C | 7 | Fix `_addColumnIfMissing` to rethrow non-duplicate errors | Safety fix only |
| FIX D | 8 | Add `ProviderCapability` constants; update all 24 adapters | None + corrects 2 wrong strings |
| FIX E | 1 | Move `ContentPart` hierarchy to `lib/models/content_part.dart` | None — re-exported |

---

## Deferred Items (not blocking Phase 1)

| Item | Deferred To | Reason |
|------|------------|--------|
| `ImagePart.toJson()` provider-specific format | Phase 1 | Format defined when transport is implemented |
| `ChatMessage.toJson()` — parts ignored | Phase 1 | Parts are empty in Phase 0; handled by each adapter |
| `params` typed as `Map<String, dynamic>` | Future | Acceptable until generation params expand |
| `ToolDefinition` wire formats per provider | Phase 3 | No adapter sends tools yet |
| `lastVerifiedAt` DB column never written | Future | Low priority; not blocking |
| `rawMetadata` DB column never displayed | Future | Low priority; not blocking |
| Legacy `paramsSnapshot` + `modelIdSnapshot` fields | Future | Preserved for backward compat; superseded by `requestSnapshot` |

---

## Test Results

```
dart analyze lib/ test/
→ No issues found (exit 0)

flutter test test/provider_settings_test.dart test/phase0_tests.dart --reporter=expanded
→ 76/76 passed (exit 0)
```

### Test count by group

| Group | Tests | Area Covered |
|-------|-------|-------------|
| ContentPart (Phase 0) | 7 | ContentPart types, ChatMessage.fromParts |
| ChatRequest (Phase 0) | 4 | Fields, defaults, requiresTools getter |
| ToolDefinition (Phase 0) | 1 | toJson structure |
| RequestRequirements (Phase 0) | 5 | fromChatRequest fix |
| CapabilityValidator (Phase 0) | 9 | All capability checks |
| Conversation.systemPrompt (Phase 0) | 10 | Field, copyWith, toDb/fromDb/toJson |
| ProviderDefinition (Phase 0) | 2 | baseUrl round-trip |
| ProviderRegistry (Phase 0) | 5 | Count, IDs, auth types |
| CredentialMetadata security (Phase 0) | 2 | No secret in JSON |
| Base URL validation (Phase 0) | 4 | URL format rules |
| ChunkType + ChatStreamChunk **(Gate)** | 5 | FIX B verification |
| ProviderCapability constants **(Gate)** | 3 | FIX D verification |
| systemPrompt placement **(Gate)** | 2 | FIX A verification |
| ContentPart file placement **(Gate)** | 2 | FIX E verification |
| provider_settings (original) | 15 | Credential/provider logic |
| **Total** | **76** | |

---

## Phase 1 Readiness Assessment

The following Phase 1 entry conditions are now met:

| Condition | Status |
|-----------|--------|
| `ContentPart` in `lib/models/` | PASS — moved by FIX E |
| `ChatRequest` contains only adapter-consumed fields | PASS — FIX A removed redundant field |
| `ChatStreamChunk` has type discriminator for Phase 3 forward-compat | PASS — FIX B |
| DB migration safety | PASS — FIX C |
| All adapters use consistent capability strings | PASS — FIX D |
| `dart analyze` clean | PASS |
| All tests pass | PASS — 76/76 |
| No Phase 0 bugs blocking chat functionality | PASS |

**Phase 1 may begin.**

---

*Architecture gate complete. No source code was modified outside the scope of the five required fixes.*
