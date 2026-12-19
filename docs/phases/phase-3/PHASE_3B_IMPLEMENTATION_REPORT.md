# Phase 3B — Tool Calling Integration: Implementation Report

**Date (original):** 2026-09-02
**Date (hardening):** 2026-09-02
**Phase:** 3B — Tool Calling Integration + Hardening
**Status:** COMPLETE (structurally verified; live provider verification not available — see §6)
**Analyzer:** `dart analyze lib/ test/` → Exit 0 (2 `info` style hints only, zero errors, zero warnings)
**Full test suite:** 466/466 passed (exit 0)

---

## 1. What Was Implemented

### Phase 3B Core (original)
- `ToolCallPart` and `ToolResultPart` added to the `ContentPart` sealed hierarchy
- `Source` and `Citation` models for web search citations
- `Message` extended with `toolParts`, `sources`, `citations`
- Database schema v5 (`toolCallsJson`, `sourcesJson` columns)
- `ChatStreamChunk.toolDelta()` constructor to carry `ToolCallDelta` payloads
- OpenAI-compatible adapter: sends tool definitions + parses streamed `tool_calls` deltas
- Anthropic adapter: sends tools in Anthropic format + parses streaming `content_block_start/delta` events
- Gemini adapter: sends `functionDeclarations` + collects `functionCall` parts
- `OpenAIAdapter.supportsTools = true`
- `Calculator` tool (safe recursive-descent parser, no eval, readOnly)
- `WebSearchService` abstraction + `StubSearchBackend` + `SearchResult` model
- `UrlFetchService` with full SSRF protection
- `ToolEngine.registerBuiltInTools()` registers all three tools + grants network permission
- `ChatProvider.initToolEngine()` + `_runToolLoop()` bounded multi-round execution loop
- `UiConfirmationService` bottom-sheet confirmation UI
- `_SourcesPanel` widget in `MessageBubble`
- `RecommendationEngine.recommend(requiresTools:)` explicit tool capability filter

### Phase 3B Hardening (this pass)
- **Bug fix:** `ChatMessage.fromMessage` now carries `toolParts` into `ChatMessage.parts`
  — critical for multi-turn tool conversations; tool-result messages were previously losing
  their typed parts before being re-sent to the model
- **Bug fix:** `GroqAdapter.supportsTools = true` — capability declaration matched wire behaviour
- **Bug fix:** `VLLMAdapter.supportsTools = true` — same
- **Real search backend:** `BraveSearchBackend` (Brave Search API) implemented; injectable via `initToolEngine(searchBackend: ...)`
- **`NotConfiguredSearchBackend`:** replaces `StubSearchBackend` as the default. Returns a clear `SearchNotConfiguredException` so the model knows search is unconfigured, instead of silently returning placeholder results
- **Tool UI:** `_ToolCallsPanel` widget added to `MessageBubble` — renders each tool invocation as a compact expandable chip showing tool name, status (Running/Completed/Failed), and a safe result preview (200 chars max, no credentials/paths)
- **Barrel exports:** `BraveSearchBackend`, `NotConfiguredSearchBackend`, `SearchNotConfiguredException`, `SsrfGuard`, `UrlFetchService`, `UrlFetchConfig` exported from `tools.dart`
- **10 regression tests** added to `phase3b_tests.dart`

---

## 2. Architecture / Flow

```
User message
    ↓
ChatProvider.sendMessage()
    │
    ├── capability check (vision, tools)
    ├── insert user message
    ├── insert assistant placeholder
    │
    └── _runToolLoop()
            │
            ┌─ Round 1..N (max: engine.maxToolRounds = 5) ───────────┐
            │                                                         │
            │  build ChatRequest (tools included if model supports)  │
            │       ↓                                                 │
            │  adapter.streamChat() → text + toolCallDelta chunks    │
            │       ↓                                                 │
            │  ToolCallAssembler.completeAll()                        │
            │       ↓                                                 │
            │  no calls? → break (final text response)               │
            │       ↓                                                 │
            │  ToolExecutionPolicy.check() per call                   │
            │  ToolExecutor.execute() per call                        │
            │       ↓                                                 │
            │  extract sources from structuredOutput                  │
            │  insert tool-result message (role=tool)                 │
            │       ↓                                                 │
            └──────────────────────── next round ────────────────────┘
            │
            finalise assistant message (content + sources + tool parts)
```

The `ChatMessage.fromMessage(m)` fix ensures that when `_buildContextMessages` rebuilds history for each round, `role=tool` messages carry their `ToolResultPart` list as typed `parts` — which adapters then encode in the correct provider-specific format (OpenAI: `role: tool`, Anthropic: `role: user` + `tool_result` block, Gemini: `functionResponse` part).

---

## 3. Provider Support

| Provider | Tool Definitions | Streamed Tool Calls | Tool Results | `supportsTools` | Notes |
|---|---|---|---|---|---|
| OpenAI | ✅ | ✅ streaming `tool_calls` delta | ✅ `role: tool` | `true` | Fully verified structurally |
| Anthropic | ✅ | ✅ `content_block_start` + `input_json_delta` | ✅ `role: user` + `tool_result` | N/A (own adapter) | Fully verified structurally |
| Gemini | ✅ | ✅ `functionCall` parts (complete per chunk) | ✅ `functionResponse` | N/A (own adapter) | Fully verified structurally |
| Groq | ✅ | ✅ OpenAI-compatible | ✅ | `true` | Groq officially supports function calling on Llama 3.x |
| vLLM | ✅ | ✅ OpenAI-compatible | ✅ | `true` | vLLM supports function calling when served model does |
| DeepSeek | ❌ | ❌ | ❌ | `false` (default) | No tool capability declared; not verified |
| Cohere | ❌ | ❌ | ❌ | N/A (own adapter, no tool encoding yet) | Tool support deferred |
| Custom | ❌ | ❌ | ❌ | `false` (default) | Unknown providers never auto-enabled |
| OpenAI-compatible (others) | ❌ | ❌ | ❌ | `false` (default) | Must explicitly override `supportsTools` after verification |

**Design rule:** `supportsTools` defaults to `false` in `OpenAICompatibleAdapter`. Concrete adapters set it to `true` only after explicit verification. This prevents sending unexpected `tools` fields to providers that may reject or mishandle them.

---

## 4. Security

### SSRF Protection (`SsrfGuard`)
- HTTP/HTTPS only — all other schemes blocked
- Loopback blocked: `127.x.x.x`, `localhost`, `*.localhost`
- Private IPv4 ranges blocked: `10.x`, `172.16–31.x`, `192.168.x`
- Link-local blocked: `169.254.x.x`
- mDNS blocked: `*.local`, `*.internal`
- IPv6 literals blocked — both `[::1]` bracket form and parsed `::1` (colon detection)
- Redirects re-validated before following (max 3)
- Response size: 512 KB max
- Text content-types only

### Tool Execution Security
- All names resolve through `ToolRegistry` — no dynamic dispatch
- Arguments validated by `ToolArgumentValidator` before execution
- Permissions declared on `ToolEntry`, never derivable from arguments
- Tool results are untrusted data — never interpreted as authorization
- `ToolExecutionError.diagnostics` never forwarded to model or user
- `ConfirmationRequest` carries only key names, never argument values
- `BraveSearchBackend` key is embedded in Dio headers at construction — never stored as a field, never accessible from tool arguments, never logged

### Tool UI security
- `_ToolCallsPanel` shows only tool name, status, and a 200-char result preview
- No credentials, internal paths, or security diagnostics shown
- `_safePreview()` truncates to 200 characters

---

## 5. Persistence

### Schema v5 migration
Two nullable TEXT columns added to `messages`:

| Column | Content |
|---|---|
| `toolCallsJson` | JSON array of `ToolCallPart` / `ToolResultPart` |
| `sourcesJson` | `{"sources": [...], "citations": [...]}` |

Safe for existing databases at any prior version via `_addColumnIfMissing`. No data loss.

`DatabaseService.updateMessageToolParts()` and `updateMessageSources()` for targeted updates.

---

## 6. Tests / Results

**File:** `test/phase3b_tests.dart`
**Test count:** 104 tests (94 original + 10 hardening regression tests)

| Group | Tests |
|---|---|
| ToolCallPart | 3 |
| ToolResultPart | 3 |
| ContentPart sealed hierarchy | 3 |
| Source + Citation | 4 |
| Message tool parts + sources | 6 |
| ToolCallAssembler streaming | 6 |
| ChatStreamChunk tool delta | 3 |
| Calculator tool | 11 |
| WebSearchService | 7 |
| SSRF protection | 14 |
| Provider tool serialisation | 5 |
| Tool execution loop | 7 |
| Timeout and cancellation | 2 |
| RecommendationEngine tool filter | 4 |
| ToolEngine.registerBuiltInTools | 6 |
| DB v5 columns | 3 |
| Phase 3B Security | 4 |
| **Hardening: ChatMessage.fromMessage** | **4** |
| **Hardening: NotConfiguredSearchBackend** | **3** |
| **Hardening: ToolEngine default backend** | **2** |
| **Hardening: BraveSearchBackend** | **1** |

**Full suite:**

| File | Tests | Result |
|---|---|---|
| phase0_tests.dart | 61 | PASS |
| phase1_tests.dart | 109 | PASS |
| phase2_tests.dart | 72 | PASS |
| phase3a_tests.dart | 105 | PASS |
| **phase3b_tests.dart** | **104** | **PASS** |
| provider_settings_test.dart | 15 | PASS |
| **Total** | **466** | **ALL PASS** |

---

## 7. Tested Locally

The following were verified through unit and integration tests in this environment:

- All 466 unit tests pass
- `ToolCallPart` / `ToolResultPart` toJson/fromJson/toDb/fromDb round-trips
- `ChatMessage.fromMessage` preserves tool parts (regression H1)
- `SsrfGuard` blocks all private IP ranges, IPv6, localhost, .local, non-http schemes
- Calculator for all arithmetic operations (11 test cases)
- `NotConfiguredSearchBackend` throws `SearchNotConfiguredException` — not stub results
- `BraveSearchBackend` constructs without throwing; key not exposed via `name`
- `ToolEngine.registerBuiltInTools()` without searchBackend fails search calls (not fakes)
- `ToolCallAssembler` handles multi-call, incremental, malformed, empty, ordered cases
- `PermissionGrantStore` grants/revokes correctly
- Tool execution policy: permission, confirmation, disabled, unknown tool
- Timeout and cancellation are first-class statuses
- Result truncation at configured limit
- Recommendation engine filters by `requiresTools`

---

## 8. Live Verified

**No live provider credentials were available in this development environment.**

Checked: `OPENAI_API_KEY`, `ANTHROPIC_API_KEY`, `GEMINI_API_KEY`, `GROQ_API_KEY`, `BRAVE_SEARCH_API_KEY` — all absent.

No live provider tool calls were made. No live search queries were executed.

---

## 9. Not Live Verified

The following require live credentials and network access:

| Item | Blocker |
|---|---|
| OpenAI streaming tool calls (calculator, web search) | No `OPENAI_API_KEY` |
| Anthropic streaming tool calls | No `ANTHROPIC_API_KEY` |
| Gemini function calling | No `GEMINI_API_KEY` |
| Groq function calling | No `GROQ_API_KEY` |
| Brave Search live queries | No `BRAVE_SEARCH_API_KEY` |
| URL Fetch against real public URLs | No network-capable test runner |
| Multi-round tool continuation | Requires live model |

**Instructions for live verification** when credentials are available:

```dart
// In main.dart:
chatProvider.initToolEngine(
  confirmationService: UiConfirmationService(navKey: _navKey),
  searchBackend: BraveSearchBackend(apiKey: Platform.environment['BRAVE_SEARCH_API_KEY']!),
);
// Then send: "What is 2+2?" — calculator should be called
// Then send: "Search for latest Flutter news" — web_search should be called
```

---

## 10. Bugs Fixed During Hardening

| Bug | Severity | Fix |
|---|---|---|
| `ChatMessage.fromMessage` discarded `ToolCallPart`/`ToolResultPart` — tool-result messages were re-sent to the model as plain text, breaking multi-turn tool conversations | **Critical** | `fromMessage` now copies `toolParts` into `ChatMessage.parts` |
| `GroqAdapter` declared `ProviderCapability.tools` but `supportsTools=false` — Groq models would receive tool definitions stripped from requests | **High** | Added `supportsTools = true` to `GroqAdapter` |
| `VLLMAdapter` same mismatch | **High** | Added `supportsTools = true` to `VLLMAdapter` |
| `registerBuiltInTools()` defaulted to `StubSearchBackend` — model would receive fake "placeholder" search results when no backend was configured, with no indication that real search was unavailable | **High** | Changed default to `NotConfiguredSearchBackend` which throws `SearchNotConfiguredException` |

---

## 11. Analyzer

```
Command: dart analyze lib/ test/
Result:  Exit 0 — no errors, no warnings
Date:    2026-09-02
Remaining hints: 2 × info-level use_null_aware_elements in anthropic_adapter.dart
  (if (x != null) map entry form — the ?x form produces invalid_null_aware_operator
   on Dart 3.12.2 in this context; the if form is correct and idiomatic)
```

---

## 12. Files Changed (Hardening Pass)

### New files
| File | Description |
|---|---|
| `lib/tools/implementations/brave_search_backend.dart` | `BraveSearchBackend`, `NotConfiguredSearchBackend`, `SearchNotConfiguredException` |

### Modified files
| File | Change |
|---|---|
| `lib/providers/ai_provider.dart` | `ChatMessage.fromMessage` now copies `toolParts` into `parts` |
| `lib/providers/adapters/groq_adapter.dart` | Added `supportsTools = true` |
| `lib/providers/adapters/vllm_adapter.dart` | Added `supportsTools = true` |
| `lib/tools/tool_engine.dart` | `registerBuiltInTools` defaults to `NotConfiguredSearchBackend`; added `BraveSearchBackend` import |
| `lib/tools/tools.dart` | Exported `BraveSearchBackend`, `NotConfiguredSearchBackend`, `SearchNotConfiguredException`, `SsrfGuard`, `UrlFetchService`, `UrlFetchConfig` |
| `lib/widgets/message_bubble.dart` | Added `_ToolCallsPanel` widget; added `content_part.dart` import |
| `test/phase3b_tests.dart` | Added 10 hardening regression tests; added `brave_search_backend.dart` import |

---

## 13. Known Limitations

1. **No live provider verification** — see §8/§9. All structural tests pass; live testing requires valid API keys.
2. **Cohere tool support not implemented** — Cohere's v2 chat API supports tool use but the adapter does not yet encode tools. Deferred.
3. **DeepSeek tools not verified** — DeepSeek supports function calling on some models but it has not been structurally verified against the actual API format.
4. **Tool call UI is display-only** — `_ToolCallsPanel` renders status and preview; there is no retry/re-run action for individual tool calls.
5. **Permission grants are in-memory** — network permission auto-granted by `registerBuiltInTools`; no persistent per-tool grant toggle in Settings UI yet.
6. **Custom adapter tools disabled** — custom providers default to `supportsTools = false`. Users must subclass or configure explicitly.

---

## 14. Prerequisites for Phase 3C

- Supply `BRAVE_SEARCH_API_KEY` (or another `SearchBackend`) to `initToolEngine` for live search
- Supply provider credentials for live tool-call E2E testing
- Consider Cohere tool support (separate `tool_use` / `tool_results` block format)
- Consider DeepSeek function calling verification
- Add Settings UI section for per-tool enable/disable (uses existing `ToolRegistry.setEnabled`)
- Persistent `PermissionGrantStore` (SharedPreferences)
- Tool call detail/retry UI
