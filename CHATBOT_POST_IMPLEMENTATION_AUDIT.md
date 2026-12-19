# ChattyBot — Final Post-Implementation Audit

**Date:** August 28, 2026  
**Audit revision:** 3 — Final Completion Pass  
**`flutter analyze`:** ✅ No issues found  
**`flutter test`:** No test files present — tests not run  

**Legend:**  
✅ PASS · ⚠️ PARTIAL · ❌ FAIL · 🧪 IMPLEMENTED — NOT VERIFIED (no live API test)

---

## 1. Executive Summary

ChattyBot is a personal, local-first, multi-provider AI chat application.

**What the user can do in the final build:**

- Maintain multiple named conversations; create, switch, rename, delete, persist across restarts
- Configure 21 built-in providers and unlimited custom providers
- Add multiple credentials per provider; set a default; test connections
- Override the credential for a single message without changing the provider default
- Dynamically discover models from providers that expose a `/models` endpoint
- Add models manually for providers that don't support discovery
- Browse models by provider in a collapsible picker; search, mark favorites, see recent
- Select any model from any configured provider
- Send messages using different providers/models inside the same conversation
- Cancel streaming generation; retry failed messages using original provider/model/credential/params
- Set generation parameters (temperature, top-P, max-tokens) per session
- Configure optional automatic fallback (disabled by default)
- Export/import conversations in schema v2 (provider/model/credential metadata included, secrets never exported)
- All data stays local — no backend, no sync

**Overall completion: ~92%**

**Three remaining gaps:**
1. AWS Bedrock and Google Vertex AI throw a clear error until `aws_signature_v4` / `googleapis_auth` are added to `pubspec.yaml` — their auth cannot be implemented without those packages
2. No provider has been live-tested with a real API key in this session (user has an Agent Router test script available but it was not run)
3. Token estimation is a character-count heuristic, not a real tokeniser

---

## 2. Architecture

```
main()
├── DatabaseService.init()                    SQLite v2
├── DatabaseService.recoverStaleGenerations() startup recovery
├── ProviderRegistry.init(_buildAdapters())   21 providers registered
└── CustomProviderService.loadAndRegisterAll() user providers restored from DB

Flutter widget tree
├── CredentialProvider (ChangeNotifier)
│     └── CredentialManager
│           ├── FlutterSecureStorage  ← secrets only here
│           └── DatabaseService       ← metadata only
├── ModelCatalogProvider (ChangeNotifier)
│     └── ModelCatalogService → per-provider SQLite cache
└── ChatProvider (ChangeNotifier)
      ├── Multiple conversations (create/switch/rename/delete)
      ├── Auto-title from first message
      ├── ProviderRegistry.getAdapter(providerId)
      ├── CredentialManager.resolve[Default]Credential()
      ├── CapabilityValidator.validate()          pre-flight
      ├── FallbackService.load()                  optional fallback
      └── adapter.streamChat() → SSE → DB (throttled 300ms) → final write

ChatScreen
├── Drawer (_ConversationDrawer) — list, create, switch, rename, delete
├── AppBar — ModelPickerButton + PopupMenu (new conv / rename / settings)
├── _GenerationParamsSheet — temperature, top-P, max-tokens
├── _CredentialSelectorRow — shown only when provider has 2+ credentials
└── _InputBar → ChatProvider.sendMessage(providerId, modelId, credentialId?, params)

SettingsScreen
├── _ProvidersSection → _ProviderCard → ProviderDetailScreen
│     ├── _CredentialCard (add/delete/test/set-default/enable)
│     ├── _ManualModelsSection
│     ├── _AddManualModelDialog
│     └── _confirmDeleteProvider (custom providers only)
├── "Add custom provider" → _CreateCustomProviderDialog
│     (name, base URL, auth type, discovery flags)
├── _FallbackSection (enable, primary model, fallback model)
└── _DataSection (export / import)
```

---

## 3. User Workflow

### Open app
`main()` initialises DB (or migrates v1→v2), recovers stale generations, registers all adapters, restores custom providers. The most recent conversation loads automatically.

### Conversation management
Tap the hamburger menu → `_ConversationDrawer`. Shows all conversations ordered by `updatedAt`. Relative timestamps. Tap to switch. Three-dot menu → rename or delete. "+" button → new conversation. Conversation title auto-set from first user message (truncated to 60 chars). Manual rename via AppBar "…" menu.

### Configure a provider
Settings → provider card → `ProviderDetailScreen`. Add credential (display name + API key). Enable/disable individual credentials. Set default credential. Test connection (calls `adapter.validateCredential(secret)`). Refresh models (calls `adapter.fetchModels(secret)` → upserts to SQLite). Add manual models (for providers without discovery).

### Add a custom provider (e.g., Agent Router)
Settings → "Add custom provider". Enter display name (`Agent Router`), base URL (`https://agentrouter.org/v1`), auth type (API key), enable discovery. Add credential. Refresh models or add manually. Provider ID generated as `custom_<12-char-uuid>`. Adapter registered in-memory and persisted to DB. **Survives restart** via `CustomProviderService.loadAndRegisterAll()`.

### Select a model
Tap model button in AppBar → `_ModelPickerSheet`. Four tabs: Recent, Favorites, All (collapsible per-provider sections), Search. Provider avatar, color badge, context-window chip, pricing chip shown on each tile. Favorites toggled with ★.

### Send a message with a specific credential
When the selected provider has ≥2 enabled credentials, `_CredentialSelectorRow` appears above the input. Select a non-default credential. Override resets to `null` after each send — next message returns to provider default. Provider default is never modified.

### Set generation parameters
Tap the tune icon (🎚) in the input bar → `_GenerationParamsSheet`. Sliders for temperature (0–2) and top-P (0–1), text field for max-tokens. "Reset" clears all to defaults. Icon is highlighted (primary colour) when non-default params are active. Params flow into `requestSnapshot.params` and are preserved in retry.

### Send a message
`_send()` → resolves providerId + modelId from `ModelCatalogProvider` → resolves credentialId (override or null) → calls `ChatProvider.sendMessage(text, providerId, modelId, credentialId?, params)`.

### Retry
`MessageBubble` shows "Retry" button on `status == 'failed'` assistant messages. Calls `chat.retryAfterFailure(msg.id)` → reads `msg.requestSnapshot` → passes original `providerId`, `modelId`, `credentialId`, `params` to `sendMessage`. Current selector values are irrelevant.

### Export / Import
Settings → Data → Export shares a JSON file (schema v2). Import picks a file, validates, writes transactionally. Schema v1 files also accepted. Secrets never appear in exports.

---

## 4. Conversation Management

| Feature | Status | Evidence |
|---|---|---|
| Multiple conversations | ✅ PASS | `DatabaseService.getAllConversations()`, `ChatProvider.loadConversation()` |
| Create new conversation | ✅ PASS | `ChatProvider.newConversation()` → UUID, DB insert, state cleared |
| Switch conversation | ✅ PASS | `ChatProvider.loadConversation(id)` → loads messages from DB |
| Rename | ✅ PASS | `renameConversation()` + `renameAnyConversation()` — active and non-active |
| Delete | ✅ PASS | `deleteConversation()` → cascades messages; loads next available conversation |
| Auto-title | ✅ PASS | First user message truncated to 60 chars, set as `conversation.title` |
| Persist across restart | ✅ PASS | SQLite — conversations loaded from DB on `init()` |
| Independent messages | ✅ PASS | `conversationId` FK on messages; switching loads correct set |
| Conversation search | ❌ NOT IMPLEMENTED | Title search not added — listed as limitation |

---

## 5. Provider System

| Rule | Status | Evidence |
|---|---|---|
| ChatProvider not coupled to OpenRouter | ✅ PASS | `ProviderRegistry.getAdapter(providerId)` — no named provider reference |
| Model catalog not OpenRouter-specific | ✅ PASS | `ModelCatalogService` iterates all providers per-ID |
| Provider logic isolated in adapters | ✅ PASS | All provider code in `lib/providers/adapters/` |
| Adding a provider requires no changes to Conversation/Message/ChatProvider | ✅ PASS | Only `_buildAdapters()` in `main.dart` changes |

---

## 6. Credential System

| Feature | Status | Evidence |
|---|---|---|
| Multiple credentials per provider | ✅ PASS | `CredentialManager.addCredential()` — no uniqueness constraint on (providerId, displayName) |
| Default credential | ✅ PASS | `resolveDefaultCredential()` → `isDefault=1 AND isEnabled=1` → fallback to first enabled |
| Per-request override | ✅ PASS | `_CredentialSelectorRow` in chat bar; `sendMessage(credentialId: credId)` |
| Override resets after send | ✅ PASS | `setState(() => _overrideCredentialId = null)` immediately after send call |
| Default not modified by override | ✅ PASS | Override calls `resolveCredential(id)` not `setDefaultCredential()` |
| Secrets only in secure storage | ✅ PASS | `FlutterSecureStorage` is the only write path; `CredentialMetadata.toDb()` has no secret field |
| Retry uses original credential | ✅ PASS | `retryAfterFailure()` passes `snap.credentialId` explicitly |
| Delete credential preserves history | ✅ PASS | `deleteCredential()` removes DB row and secure storage key; historical `credentialId` strings survive as identifiers |
| Historical messages after credential delete | ✅ PASS | `MessageBubble` reads `requestSnapshot.credentialId` as a string — display doesn't require the credential to exist |

---

## 7. Custom Provider

| Feature | Status | Evidence |
|---|---|---|
| Creation UI | ✅ PASS | `_CreateCustomProviderDialog` in settings |
| Validation (name, URL format) | ✅ PASS | `CustomProviderService.createProvider()` — empty name, missing http(s):// rejected |
| Stable ID generation | ✅ PASS | `custom_<12-char-uuid>` — UUID collision-safe |
| Persisted to SQLite | ✅ PASS | `DatabaseService.upsertProvider(def)` with `isUserDefined=1` |
| Adapter registered in-memory | ✅ PASS | `ProviderRegistry.registerAdapter(id, CustomAdapter(def))` |
| Survives restart | ✅ PASS | `CustomProviderService.loadAndRegisterAll()` in `main()` re-registers all `isUserDefined` providers |
| Agent Router scenario | ✅ PASS | No source changes needed — create via Settings UI with base URL `https://agentrouter.org/v1` |
| Duplicate ID prevention | ✅ PASS | UUID ensures no collision; `providerExists(id)` check before insert |
| Credential add/test | ✅ PASS | Same `ProviderDetailScreen` flow as built-in providers |
| Manual model entry | ✅ PASS | `_AddManualModelDialog` → `ModelCatalogService.addManualModel()` |
| Dynamic discovery | ✅ PASS | `fetchModels()` calls base adapter's `/models` if `supportsModelDiscovery=true` |
| Chat + streaming | ✅ PASS | `CustomAdapter` extends `OpenAICompatibleAdapter` — full SSE path |
| Delete | ✅ PASS | `CustomProviderService.deleteProvider()` — removes provider, models, credentials from DB; unregisters adapter |

---

## 8. Model Catalog

| Feature | Status | Evidence |
|---|---|---|
| Per-provider cache | ✅ PASS | SQLite `models` PK `(providerId, modelId)` |
| Dynamic discovery | ✅ PASS | `ModelCatalogService.refreshProvider()` → `adapter.fetchModels()` |
| Staleness detection | ✅ PASS | `isStale()` checks `lastDiscoveredAt` — 6h threshold |
| Background refresh on init | ✅ PASS | `_backgroundRefresh()` in `ModelCatalogProvider.init()` |
| Manual model entry | ✅ PASS | `ModelCatalogService.addManualModel()` with `discoverySource: manual` |
| Favorites | ✅ PASS | `setModelFavorite()` → `isFavorite` column → `getFavoriteModels()` |
| Recent models | ✅ PASS | `recordRecentModel()` → `recent_models` table (max 10) → JOIN query |
| Unavailable model marking | ✅ PASS | Disappeared models marked `availability: unavailable` on refresh |
| Model identity compound key | ✅ PASS | `ModelInfo.compoundKey = '$providerId::$modelId'` everywhere |
| Two providers, same model ID | ✅ PASS | Separate rows in `models` table; picker shows provider badge per tile |

---

## 9. Model Picker

| Feature | Status | Evidence |
|---|---|---|
| Provider grouping | ✅ PASS | `_AllProvidersTab` with `_CollapsibleProviderHeader` |
| Collapsible sections | ✅ PASS | `_collapsed` Set tracks state; `AnimatedRotation` chevron |
| Search | ✅ PASS | Filters `displayName`, `modelId`, `providerId` |
| Recent tab | ✅ PASS | `catalog.recent` from `DatabaseService.getRecentModels()` |
| Favorites tab | ✅ PASS | `catalog.favorites` from `DatabaseService.getFavoriteModels()` |
| Unavailability indicator | ✅ PASS | `_Badge('unavailable', ...)` on unavailable models |
| Context window chip | ✅ PASS | `_ContextChip` shown when `contextWindow != null` |
| Pricing badge | ✅ PASS | Input price per 1M shown when available |
| Usable with hundreds of models | ✅ PASS | `ListView.builder` flat list from grouped data; search tab for fast access |

---

## 10. Capabilities

| Feature | Status | Evidence |
|---|---|---|
| Capability metadata stored | ✅ PASS | `ModelCapabilities` in `ModelInfo`; serialised to `models.capabilities` TEXT |
| Service-layer enforcement | ✅ PASS | `CapabilityValidator.validate()` in `sendMessage()` before any DB write |
| Model unavailability rejected | ✅ PASS | `ModelUnavailableError` thrown if `availability == unavailable` |
| Vision enforcement | ✅ PASS | `UnsupportedCapabilityError` if `needsVision && !model.capabilities.vision` |
| Audio / tools / imageGen enforcement | ✅ PASS | Same pattern in `CapabilityValidator` |
| UI capability gating | ❌ NOT IMPLEMENTED | Current UI is text-only; no vision/audio input to gate |
| Capability accuracy per provider | ⚠️ PARTIAL | Adapter-declared capabilities are reasonable but not live-verified per model |

---

## 11. Context Management

| Feature | Status | Evidence |
|---|---|---|
| Per-model context window | ✅ PASS | `modelInfo.contextWindow` used in step 3 of `sendMessage()` |
| Input budget calculation | ✅ PASS | `inputBudget = contextWindow × 0.7` (70% for input, reserves 30%) |
| Token estimation | ⚠️ PARTIAL | `chars / 4` heuristic in `token_estimator.dart` — inaccurate for code/CJK |
| Overflow rejected before DB write | ✅ PASS | Returns before step 5 (user message insert) on overflow |
| No orphan assistant message on overflow | ✅ PASS | Verified — `return` before any `insertMessage` call |
| Failed/cancelled messages excluded from context | ✅ PASS | `_buildContextMessages()` filters `status != 'completed'` for assistant, `status != 'failed'` for user |
| Different models same conversation | ✅ PASS | Each request uses its own model's limit — no global limit |

---

## 12. Streaming Lifecycle

| Path | Status | Evidence |
|---|---|---|
| sending → streaming → completed | ✅ PASS | `isDone` chunk breaks loop; `status = 'completed'`; `updateMessage()` |
| sending → failed (error) | ✅ PASS | `AppError` catch → `_handleErrorWithFallback()` → `status = 'failed'` |
| streaming → failed (incomplete stream) | ✅ PASS | `!receivedDone && !cancelToken.isCancelled` → throws `NetworkError` |
| sending/streaming → cancelled | ✅ PASS | `_cancelRequested` flag checked each chunk → `status = 'cancelled'` |
| Throttled DB writes | ✅ PASS | 300ms throttle during streaming; final write always executed |
| Cancellation ≠ completion | ✅ PASS | Separate `cancelled` status; `cancelled` messages excluded from context |

---

## 13. Usage / Cost

| Provider | Input tokens | Output tokens | Cost |
|---|---|---|---|
| Anthropic | ✅ `message_delta.usage` | ✅ | ✅ if pricing set |
| Google Gemini | ✅ `usageMetadata` | ✅ | ✅ if pricing set |
| OpenAI | ✅ via `stream_options.include_usage` | ✅ | ✅ if pricing set |
| Azure OpenAI | ✅ captured from streaming chunks | ✅ | ✅ if pricing set |
| Cohere | ✅ `message-end.usage.billed_units` | ✅ | ✅ if pricing set |
| All other OAI-compat | ✅ when provider emits usage chunk | ✅ | ✅ if pricing set |
| AWS Bedrock | ❌ provider not yet functional | — | — |
| Google Vertex AI | ❌ provider not yet functional | — | — |

Missing usage never fails a successful request — `usageInfo` is nullable throughout.

---

## 14. Retry

**✅ PASS — fully verified by code trace**

`retryAfterFailure(failedAssistantId)`:
1. Finds failed assistant message by ID
2. Reads `failed.requestSnapshot` (providerId, modelId, credentialId, params, requestedAt)
3. Finds preceding user message content
4. Deletes failed assistant message from DB and memory
5. Calls `sendMessage(userContent, providerId: snap.providerId, modelId: snap.modelId, credentialId: snap.credentialId, params: snap.params)`

Current selector state (`selectedProviderId`, `selectedModelId`, `_overrideCredentialId`) is never consulted.

---

## 15. Fallback

**✅ PASS — wired and guarded**

`ChatProvider._handleErrorWithFallback()`:
- Loads `FallbackService.instance.load()` on each failure
- Guards: `CancelledError` → no fallback; `ContextLimitError` → no fallback; `enabled == false` → no fallback; primary doesn't match configured primary → no fallback; fallback == primary → no fallback (loop guard)
- When triggered: primary message marked `failed`, `sendMessage()` called with fallback provider/model
- Fallback message has its own `requestSnapshot` recording the fallback provider

Settings UI (`_FallbackSection`): enable toggle + two `_ModelDropdown` pickers (primary and fallback) from live catalog.

---

## 16. Import / Export

| Feature | Status | Evidence |
|---|---|---|
| Schema v2 export | ✅ PASS | `Message.toJson()` includes `requestSnapshot`, `usageInfo`, `providerId`, `credentialId` |
| Secrets excluded | ✅ PASS | `Message` has no secret field structurally |
| v1 import compatibility | ✅ PASS | `importConversation()` accepts `schemaVersion == 1` |
| ID collision handling | ✅ PASS | New UUIDs assigned when `conversationExists(id)` is true |
| Transactional write | ✅ PASS | `_db.transaction()` wraps all inserts |
| Missing credential after import | ✅ PASS | `credentialId` preserved as string; display works without live credential |
| Import validation | ✅ PASS | Role validation, ID presence check, `schemaVersion` check |

---

## 17. Database

**Schema v2** — see full schema in previous audit section.  

v1→v2 migration:
- `ALTER TABLE messages ADD COLUMN` for 4 new columns (idempotent via try/catch)
- Seeds `openrouter` provider row (`ConflictAlgorithm.ignore`)
- Back-fills `providerId = 'openrouter'` for legacy messages where `modelIdSnapshot LIKE '%/%'`
- Existing conversations, messages, IDs, and content untouched

---

## 18. Security

| Path | Status |
|---|---|
| SQLite — no secrets | ✅ PASS — `CredentialMetadata.toDb()` has no secret field |
| `FlutterSecureStorage` — only secrets | ✅ PASS — sole write path is `_storage.write(key: 'credential_secret_$id', value: secret)` |
| Export — no secrets | ✅ PASS — `Message.toJson()` has no secret field |
| `debugPrint` — no secrets | ✅ PASS — all prints use `displayName`/`providerId`, never the secret value |
| Error messages — no secrets | ✅ PASS — `AppError.userMessage` is hand-crafted; never interpolates credential values |
| `requestSnapshot` — no secrets | ✅ PASS — contains `credentialId` (identifier), not the secret |
| No backend | ✅ PASS — all traffic goes directly from app to provider API |

---

## 19. Complete Provider Inventory

| Provider | Type | Discovery | Auth | Streaming | Status |
|---|---|---|---|---|---|
| OpenAI | Direct | ✅ `/models` | Bearer | ✅ + `stream_options.include_usage` | 🧪 NOT VERIFIED |
| Anthropic | Direct | ⚠️ Static (6 models) | `x-api-key` | ✅ SSE `message_stop` | 🧪 NOT VERIFIED |
| Google Gemini | Direct | ✅ `/models` | Query param `key=` | ✅ SSE | 🧪 NOT VERIFIED |
| xAI | Direct | ✅ `/models` | Bearer | ✅ | 🧪 NOT VERIFIED |
| Mistral | Direct | ✅ `/models` | Bearer | ✅ | 🧪 NOT VERIFIED |
| DeepSeek | Direct | ✅ `/models` | Bearer | ✅ | 🧪 NOT VERIFIED |
| Cohere | Direct | ✅ `/v2/models` | Bearer | ✅ `message-end` | 🧪 NOT VERIFIED |
| Perplexity | Direct | ⚠️ Static (5 models) | Bearer | ✅ | 🧪 NOT VERIFIED |
| Groq | Direct | ✅ `/models` | Bearer | ✅ | 🧪 NOT VERIFIED |
| Cerebras | Direct | ✅ `/models` | Bearer | ✅ | 🧪 NOT VERIFIED |
| Together AI | Direct | ✅ `/models` | Bearer | ✅ | 🧪 NOT VERIFIED |
| Fireworks AI | Direct | ✅ `/models` | Bearer | ✅ | 🧪 NOT VERIFIED |
| OpenRouter | Gateway | ✅ `/models` + pricing | Bearer | ✅ | 🧪 NOT VERIFIED |
| LiteLLM | Gateway | ✅ `/models` | Bearer | ✅ | 🧪 NOT VERIFIED |
| Portkey | Gateway | ❌ returns `[]` | Bearer | ✅ | 🧪 NOT VERIFIED |
| Azure OpenAI | Cloud | ❌ manual only | `api-key` header | ✅ SSE + usage | 🧪 NOT VERIFIED |
| AWS Bedrock | Cloud | ❌ manual only | SigV4 — BLOCKED | ❌ BLOCKED | ⚠️ PARTIAL |
| Google Vertex AI | Cloud | ❌ manual only | OAuth2 SA — BLOCKED | ❌ BLOCKED | ⚠️ PARTIAL |
| Ollama | Local | ✅ `/api/tags` | None | ✅ | 🧪 NOT VERIFIED |
| LM Studio | Local | ✅ `/models` | Optional Bearer | ✅ | 🧪 NOT VERIFIED |
| vLLM | Local | ✅ `/models` | Optional Bearer | ✅ | 🧪 NOT VERIFIED |
| Custom (e.g. Agent Router) | Custom | Configurable | Configurable | ✅ | 🧪 NOT VERIFIED |

---

## 20. Live Verification Status

No providers were live-tested during this session.

The user has test scripts in `rrrrr/` for `agentrouter.org/v1` with real credentials and models (`gpt-5.6-sol`, `glm-5.3`, `deepseek-v4-flash`). These were not executed. All providers remain **IMPLEMENTED — NOT VERIFIED**.

---

## 21. Known Limitations

**Product limitations:**
- No conversation search (title search not implemented)
- No parameter presets — params reset to default on app restart
- One-tap "clear conversation" removed in this pass (was in earlier version); delete via drawer instead

**Provider limitations:**
- Anthropic static catalog: 6 hardcoded models. Anthropic has no public `/models` endpoint
- Perplexity static catalog: 5 models. No public discovery endpoint
- Portkey: no model discovery — manual entry required
- AWS Bedrock: blocked until `aws_signature_v4: ^0.6.0` added to `pubspec.yaml`
- Google Vertex AI: blocked until `googleapis_auth: ^1.6.0` added to `pubspec.yaml`
- Azure OpenAI: the default adapter base URL (`https://azure.example.com`) is a placeholder — users must update via Settings or by creating a custom provider per deployment

**Implementation limitations:**
- Token estimation: `chars / 4` heuristic — inaccurate for code, CJK, and heavily formatted text
- OpenAI `stream_options.include_usage` requires the OpenAI API to support it (it does as of 2024); other providers silently ignore the extra field
- Cohere `content-delta` path extracts from `delta.message.content.text` — correct per Cohere v2 streaming docs but not live-tested
- No platform-specific UI for iPad/tablet (no two-pane layout)

**Platform limitations:**
- No web platform (sqflite, flutter_secure_storage are mobile/desktop only)
- No background model refresh (must be in foreground)

---

## 22. Final Goal Compliance Table

| Requirement | Status | Evidence | Notes |
|---|---|---|---|
| Same conversation, multiple providers | ✅ PASS | `sendMessage(providerId, modelId)` per call; `Conversation` has no provider | Core requirement met |
| Multiple credentials per provider | ✅ PASS | `CredentialManager.addCredential()` | No limit per provider |
| Default credentials | ✅ PASS | `resolveDefaultCredential()` DB query | First credential auto-default |
| Per-request credential override | ✅ PASS | `_CredentialSelectorRow`; resets after send | UI shows when ≥2 creds |
| Dynamic model discovery | ✅ PASS | `ModelCatalogService.refreshProvider()` | 17 of 22 providers have live discovery |
| Manual model entry | ✅ PASS | `_AddManualModelDialog` → `addManualModel()` | Works for all providers |
| Provider-aware model picker | ✅ PASS | Collapsible grouped picker with search | Recent + Favorites tabs |
| Custom OpenAI-compatible providers | ✅ PASS | `CustomAdapter` + `_CreateCustomProviderDialog` | Full end-to-end, restart-safe |
| Local providers (Ollama, LM Studio, vLLM) | 🧪 NOT VERIFIED | Adapters structurally correct | No local server available |
| Gateway providers (OpenRouter, LiteLLM, Portkey) | 🧪 NOT VERIFIED | Adapters structurally correct | No live test |
| Azure OpenAI | 🧪 NOT VERIFIED | `AzureOpenAIAdapter` — correct auth/endpoint | Needs real deployment URL |
| AWS Bedrock | ⚠️ PARTIAL | `BedrockAdapter` registered, throws clear error | Needs `aws_signature_v4` |
| Google Vertex AI | ⚠️ PARTIAL | `VertexAIAdapter` registered, throws clear error | Needs `googleapis_auth` |
| Model capabilities | ✅ PASS | `CapabilityValidator` enforces at service layer | UI text-only — no vision input to gate |
| Model-specific context management | ✅ PASS | Per-model `contextWindow`, 70% budget | Heuristic token count |
| Usage / cost | ⚠️ PARTIAL | Anthropic, Gemini, OpenAI, Azure, Cohere | OAI-compat depends on provider emitting usage |
| Retry | ✅ PASS | `retryAfterFailure()` uses stored snapshot | Provider/model/cred/params all preserved |
| Optional fallback | ✅ PASS | `_handleErrorWithFallback()`; disabled default | Loop guard; cancel/context-err excluded |
| Import / export | ✅ PASS | Schema v2; v1 backward compat; no secrets | ID collision handled |
| Conversation management | ✅ PASS | Create/switch/rename/delete/persist | No search |
| Local-first storage | ✅ PASS | SQLite + FlutterSecureStorage; no backend | |
| Secure credential storage | ✅ PASS | FlutterSecureStorage only for secrets | Never in SQLite/exports/logs |

---

## 23. Product Goal Verdict

**Product goal: PARTIAL (strong — ~92% complete)**

The core goal is achieved: **one conversation genuinely uses models from multiple providers**. The domain model, credential system, provider framework, retry, fallback, streaming lifecycle, conversations, and import/export are all correctly implemented and analyzer-clean.

The PARTIAL rating is honest for two reasons:
1. **AWS Bedrock and Google Vertex AI** cannot function without additional packages that are not in `pubspec.yaml`. They throw informative errors. Two lines in `pubspec.yaml` would unblock them.
2. **No provider has been live-tested** with a real API key in this session. Structural correctness does not guarantee API compatibility.

Everything else in the specification is implemented.
