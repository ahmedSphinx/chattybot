# ChattyBot — Complete Product, Codebase, Capability & Flow Audit

**Date:** 2026-08-30  
**Audit Method:** Full source code inspection, static analysis, test execution  
**Analyzer Result:** `dart analyze lib/` — **No issues found** (exit 0)  
**Test Result:** `flutter test test/provider_settings_test.dart` — **15/15 passed**  
**Note:** All claims below are sourced from actual source code. Previous audit documents were used as navigation guides only.

---

## 1. Executive Summary

ChattyBot is a Flutter mobile application (Android primary target, iOS/Web scaffolded). It is a personal multi-provider AI chat workspace supporting 21 built-in providers plus unlimited custom OpenAI-compatible endpoints.

**What fully works:** Text chat, streaming, cancellation, retry, fallback, credentials, model discovery, favorites, recent models, custom providers, import/export, conversation management.

**What is infrastructure-only:** Tools/function calling (capability flags exist, validation logic exists, but `ChatRequest` only carries text; no tool schema is ever sent to any provider), vision/multimodal (flags exist, no actual image bytes are ever constructed or sent), agents (absent entirely).

**What is missing:** Files, images, voice, tools execution, agents, memory, web search (as a standalone app feature), MCP, connectors, projects, artifacts, browser, automations.

---

## 2. Codebase Inventory

### Repository structure

```
chattybot/
├── lib/
│   ├── main.dart                        App entry point, provider wiring, routes
│   ├── errors.dart                      14 sealed AppError subclasses
│   ├── models/
│   │   ├── conversation.dart            Conversation model + SQLite serde
│   │   ├── message.dart                 Message model, all statuses, snapshots
│   │   ├── credential.dart              CredentialMetadata (no secrets)
│   │   ├── model_info.dart              ModelInfo, ModelCapabilities, enums
│   │   ├── provider_definition.dart     ProviderDefinition, ProviderType, AuthType
│   │   ├── generation_params.dart       temperature, top_p, max_tokens
│   │   ├── request_snapshot.dart        Immutable per-message generation record
│   │   └── usage_info.dart              Token counts + cost
│   ├── providers/
│   │   ├── ai_provider.dart             Abstract AIProvider, ChatRequest, ChatStreamChunk
│   │   ├── chat_provider.dart           ChangeNotifier — all chat state
│   │   ├── credential_provider.dart     ChangeNotifier — all credential/provider state
│   │   ├── model_catalog_provider.dart  ChangeNotifier — model list, selection
│   │   ├── provider_registry.dart       21 built-in defs + adapter map
│   │   └── adapters/ (24 files)
│   │       ├── openai_compatible_adapter.dart  Base for 16 providers
│   │       ├── openai_adapter.dart
│   │       ├── anthropic_adapter.dart          Custom SSE protocol
│   │       ├── gemini_adapter.dart             Custom REST protocol
│   │       ├── cohere_adapter.dart             Custom SSE v2 protocol
│   │       ├── azure_openai_adapter.dart       api-key header + api-version param
│   │       ├── ollama_adapter.dart             /api/tags discovery, no auth
│   │       ├── bedrock_adapter.dart            BLOCKED (SigV4 missing)
│   │       ├── vertex_ai_adapter.dart          BLOCKED (OAuth2 missing)
│   │       ├── custom_adapter.dart             Dynamic OpenAI-compatible
│   │       ├── dio_error_mapper.dart           Shared error normalisation
│   │       └── [12 thin OpenAI-compatible wrappers]
│   ├── services/
│   │   ├── database_service.dart        SQLite v2, all CRUD
│   │   ├── credential_manager.dart      Secrets in flutter_secure_storage
│   │   ├── model_catalog_service.dart   Discovery, cache, staleness, recent
│   │   ├── custom_provider_service.dart Custom provider CRUD + adapter registration
│   │   ├── fallback_service.dart        FallbackConfig in SharedPreferences
│   │   ├── export_import_service.dart   JSON export (share_plus) + import (file_picker)
│   │   ├── capability_validator.dart    Pre-flight request validation
│   │   └── secure_storage_service.dart  Legacy shim (OpenRouter migration only)
│   ├── screens/
│   │   ├── chat_screen.dart             Primary screen + drawer + composer
│   │   └── settings_screen.dart        Settings hub + all sub-screens
│   ├── widgets/
│   │   ├── message_bubble.dart          Full message renderer
│   │   └── model_picker.dart            Bottom sheet picker + AppBar button
│   ├── theme/
│   │   └── app_theme.dart               AppTheme light/dark, tokens, 14 shared widgets
│   └── utils/
│       └── token_estimator.dart         characters/4 heuristic
├── test/
│   ├── provider_settings_test.dart      15 unit tests (ALL PASS)
│   └── widget_test.dart                 Empty placeholder
├── pubspec.yaml
└── analysis_options.yaml               flutter_lints default
```

### Dependencies

| Package | Version | Purpose |
|---------|---------|---------|
| flutter | sdk | Framework |
| dio | ^5.11.0 | HTTP, SSE streaming |
| sqflite | ^2.4.3 | SQLite persistence |
| flutter_secure_storage | ^9.2.1 | API key storage |
| shared_preferences | ^2.5.5 | Fallback config, model selection |
| provider | ^6.1.5+1 | State management (ChangeNotifier) |
| share_plus | ^10.1.4 | Export share sheet |
| file_picker | ^10.3.10 | Import file selection |
| flutter_markdown_plus | ^1.0.12 | Markdown rendering |
| uuid | ^4.6.0 | ID generation |
| path_provider | ^2.1.6 | Temp dir for export |
| path | ^1.9.1 | DB path |
| cupertino_icons | ^1.0.8 | Icons |

**Notable absences:** `aws_signature_v4` (Bedrock blocked), `googleapis_auth` (Vertex blocked), `image_picker`, `camera`, `speech_to_text`, `flutter_tts`, any MCP SDK, any web scraping library, any tool execution framework.

---

## 3. Architecture

### Pattern
Provider pattern (ChangeNotifier) for UI state. Singleton services for I/O. Pure Dart models.

### Dependency graph

```
main.dart
  └── registers: ChatProvider, CredentialProvider, ModelCatalogProvider

ChatProvider
  ├── DatabaseService (SQLite)
  ├── CredentialManager (secure storage + SQLite)
  ├── ModelCatalogService (SQLite + SharedPreferences)
  ├── ProviderRegistry (adapter map)
  ├── FallbackService (SharedPreferences)
  ├── CapabilityValidator (pure validation)
  └── TokenEstimator (pure heuristic)

CredentialProvider
  ├── CredentialManager
  └── DatabaseService

ModelCatalogProvider
  ├── ModelCatalogService
  └── DatabaseService

ProviderRegistry
  └── AIProvider adapters (21 built-in + N custom at runtime)

AIProvider (abstract)
  └── implemented by each adapter using Dio
```

### Separation of concerns
- Models: pure data, no dependencies
- Services: I/O, no Flutter widgets
- Providers (ChangeNotifier): UI state, delegate to services
- Adapters: one per external API, extend OpenAICompatibleAdapter or implement AIProvider directly
- Screens/Widgets: UI only, read from ChangeNotifiers

**Violations identified:**
- `AzureOpenAIAdapter` is instantiated in `main.dart` with a hardcoded placeholder URL (`https://azure.example.com`) — user cannot override the base URL from the UI
- `LiteLLMAdapter.fromDb()` static factory exists but is never called — the adapter always uses the constructor default (`localhost:4000`). The DB stores the URL but it's never read at runtime
- `CredentialProvider` has `_states` as a private `Map` but rebuilds it entirely on every reload — this causes the entire settings screen to rebuild on any credential change

---

## 4. Database

### Schema version: 2
### File: `chattybot.db` (SQLite via sqflite)

#### Tables

**conversations**
```sql
id        TEXT PRIMARY KEY
title     TEXT
createdAt TEXT NOT NULL
updatedAt TEXT NOT NULL
```

**messages**
```sql
id               TEXT PRIMARY KEY
conversationId   TEXT NOT NULL  → FOREIGN KEY conversations(id)
role             TEXT NOT NULL  -- 'user' | 'assistant' | 'system'
content          TEXT NOT NULL
status           TEXT NOT NULL  -- idle|sending|streaming|completed|failed|cancelled|interrupted
createdAt        TEXT NOT NULL
modelIdSnapshot  TEXT           -- legacy
paramsSnapshot   TEXT           -- JSON string, legacy
providerId       TEXT           -- v2 addition
credentialId     TEXT           -- v2 addition
requestSnapshot  TEXT           -- JSON string (RequestSnapshot)
usageInfo        TEXT           -- JSON string (UsageInfo)
INDEX: idx_messages_conversation(conversationId)
```

**providers**
```sql
id                    TEXT PRIMARY KEY
displayName           TEXT NOT NULL
type                  TEXT NOT NULL  -- direct|gateway|local|custom
baseUrl               TEXT NOT NULL
authType              TEXT NOT NULL  -- apiKey|bearerToken|basicAuth|none
supportsModelDiscovery INTEGER NOT NULL DEFAULT 1
supportsManualModels  INTEGER NOT NULL DEFAULT 0
isUserDefined         INTEGER NOT NULL DEFAULT 0
isEnabled             INTEGER NOT NULL DEFAULT 1
```

**credentials_metadata**
```sql
credentialId   TEXT PRIMARY KEY
providerId     TEXT NOT NULL  → FOREIGN KEY providers(id)
displayName    TEXT NOT NULL
credentialType TEXT NOT NULL
createdAt      TEXT NOT NULL
lastUsedAt     TEXT
isEnabled      INTEGER NOT NULL DEFAULT 1
isDefault      INTEGER NOT NULL DEFAULT 0
INDEX: idx_credentials_provider(providerId)
```

**models**
```sql
providerId        TEXT NOT NULL  → FOREIGN KEY providers(id)  
modelId           TEXT NOT NULL
displayName       TEXT NOT NULL
contextWindow     INTEGER
inputPricePer1M   REAL
outputPricePer1M  REAL
capabilities      TEXT           -- JSON string
discoverySource   TEXT NOT NULL DEFAULT 'dynamic'  -- dynamic|cached|manual|static_
lastDiscoveredAt  TEXT
lastVerifiedAt    TEXT
availability      TEXT NOT NULL DEFAULT 'available'  -- available|unavailable|unknown
isFavorite        INTEGER NOT NULL DEFAULT 0
rawMetadata       TEXT           -- JSON string (provider raw response)
PRIMARY KEY (providerId, modelId)
INDEX: idx_models_provider(providerId)
```

**recent_models**
```sql
id         INTEGER PRIMARY KEY AUTOINCREMENT
providerId TEXT NOT NULL
modelId    TEXT NOT NULL
usedAt     TEXT NOT NULL
UNIQUE(providerId, modelId)
```
Max 10 entries (pruned on insert).

#### Migrations
- v1 → v2: `_migrateToV2` — adds v2 columns, seeds openrouter, backfills `providerId` for legacy messages with `/` in modelId

#### Deletion behavior
- `deleteConversation`: cascade deletes all messages in same transaction
- `deleteProvider`: cascade deletes credentials_metadata, models, recent_models, providers in same transaction
- `deleteCredential`: removes only metadata row (secret deleted from secure storage separately)
- `deleteMessage`: single row only
- `deleteAllMessagesForConversation`: bulk delete, no conversation delete

#### Recovery behavior
On startup: `recoverStaleGenerations()` sets status=`interrupted` for any message in `sending` or `streaming` state.

#### Data with no UI
- `lastVerifiedAt` — stored in schema, never written by any service
- `rawMetadata` in models — stored from provider responses, never displayed
- `paramsSnapshot` in messages — legacy field, still written but `requestSnapshot` supersedes it
- `modelIdSnapshot` in messages — legacy field, still written

---

## 5. Provider System

### 21 built-in providers

| ID | Display Name | Category | Adapter Base | Auth | Discovery | Manual | Streaming | Status |
|----|-------------|----------|--------------|------|-----------|--------|-----------|--------|
| openai | OpenAI | Direct | OpenAICompatible | apiKey | Yes | No | SSE | IMPLEMENTED — NOT VERIFIED LIVE |
| anthropic | Anthropic | Direct | Custom | apiKey | Static list | Yes | Anthropic SSE | IMPLEMENTED — NOT VERIFIED LIVE |
| google | Google Gemini | Direct | Custom | apiKey (query) | Yes | No | Gemini SSE | IMPLEMENTED — NOT VERIFIED LIVE |
| xai | xAI (Grok) | Direct | OpenAICompatible | apiKey | Yes | No | SSE | IMPLEMENTED — NOT VERIFIED LIVE |
| mistral | Mistral AI | Direct | OpenAICompatible | apiKey | Yes | No | SSE | IMPLEMENTED — NOT VERIFIED LIVE |
| deepseek | DeepSeek | Direct | OpenAICompatible | apiKey | Yes | No | SSE | IMPLEMENTED — NOT VERIFIED LIVE |
| cohere | Cohere | Direct | Custom (v2 API) | apiKey (Bearer) | Yes | No | Cohere SSE | IMPLEMENTED — NOT VERIFIED LIVE |
| perplexity | Perplexity | Direct | OpenAICompatible | apiKey | Static list | Yes | SSE | IMPLEMENTED — NOT VERIFIED LIVE |
| groq | Groq | Direct | OpenAICompatible | apiKey | Yes | No | SSE | IMPLEMENTED — NOT VERIFIED LIVE |
| cerebras | Cerebras | Direct | OpenAICompatible | apiKey | Yes | No | SSE | IMPLEMENTED — NOT VERIFIED LIVE |
| together | Together AI | Direct | OpenAICompatible | apiKey | Yes | No | SSE | IMPLEMENTED — NOT VERIFIED LIVE |
| fireworks | Fireworks AI | Direct | OpenAICompatible | apiKey | Yes | No | SSE | IMPLEMENTED — NOT VERIFIED LIVE |
| openrouter | OpenRouter | Gateway | OpenAICompatible | apiKey | Yes | No | SSE | IMPLEMENTED — NOT VERIFIED LIVE |
| litellm | LiteLLM | Gateway | OpenAICompatible | apiKey | Yes | No | SSE | PARTIAL (base URL not read from DB at runtime — always localhost:4000) |
| portkey | Portkey | Gateway | OpenAICompatible | apiKey | No | Yes | SSE | IMPLEMENTED — NOT VERIFIED LIVE |
| azure_openai | Azure OpenAI | Cloud | Custom | apiKey (api-key header) | No | Yes | SSE | PARTIAL (base URL hardcoded to placeholder in main.dart) |
| bedrock | AWS Bedrock | Cloud | Stub | basicAuth | No | Yes | Stub | INFRASTRUCTURE ONLY (SigV4 missing — always throws) |
| vertex_ai | Google Vertex AI | Cloud | Stub | bearerToken | No | Yes | Stub | INFRASTRUCTURE ONLY (OAuth2 missing — always throws) |
| ollama | Ollama | Local | OpenAICompatible | none | /api/tags | No | SSE | IMPLEMENTED — NOT VERIFIED LIVE |
| lmstudio | LM Studio | Local | OpenAICompatible | none | /v1/models | No | SSE | IMPLEMENTED — NOT VERIFIED LIVE |
| vllm | vLLM | Local | OpenAICompatible | none | /v1/models | No | SSE | IMPLEMENTED — NOT VERIFIED LIVE |
| custom_* | User-defined | Custom | CustomAdapter (OpenAICompatible) | configurable | Optional | Optional | SSE | IMPLEMENTED — NOT VERIFIED LIVE |

**OmniRoute:** Does not exist. No such concept in the codebase. Not referenced anywhere.

---

## 6. Credential System

### Storage
- Secrets: `flutter_secure_storage` under key `credential_secret_<uuid>`
- Metadata: SQLite `credentials_metadata` table
- Secrets never appear in: SQLite, exports, logs, error messages, snapshots

### Capabilities

| Capability | Status | Evidence |
|-----------|--------|----------|
| Create credential | IMPLEMENTED — VERIFIED | `CredentialManager.addCredential()`, `_AddCredentialDialog` in settings_screen.dart |
| Read metadata | IMPLEMENTED — VERIFIED | `CredentialManager.getCredential()`, `CredentialProvider._reload()` |
| Read secret | IMPLEMENTED — VERIFIED | `CredentialManager.getSecret()`, `resolveCredential()` |
| Multiple credentials per provider | IMPLEMENTED — VERIFIED | DB schema + `provider_settings_test.dart` test 6 |
| First credential auto-set as default | IMPLEMENTED — VERIFIED | `CredentialManager.addCredential()` isFirst check |
| Set default credential | IMPLEMENTED — VERIFIED | `CredentialManager.setDefault()` → `DB.setDefaultCredential()` (transaction) |
| Enable/disable credential | IMPLEMENTED — VERIFIED | `CredentialProvider.setEnabled()` |
| Rename credential | IMPLEMENTED — VERIFIED | `CredentialManager.updateDisplayName()`, `_CredentialCard` overflow menu |
| Update secret (key rotation) | IMPLEMENTED — VERIFIED | `CredentialManager.updateSecret()` (secure storage only), `_CredentialCard` overflow menu |
| Delete credential | IMPLEMENTED — VERIFIED | `CredentialManager.deleteCredential()` — DB row + secure storage |
| Test credential | IMPLEMENTED — VERIFIED | `CredentialManager.testCredential()` → adapter.validateCredential() |
| Per-request credential override | IMPLEMENTED — VERIFIED | `_CredentialSelector` in chat composer, `sendMessage(credentialId:)` |
| Default credential resolution | IMPLEMENTED — VERIFIED | `resolveDefaultCredential()` with AuthType.none fallback |
| No-auth synthetic credential | IMPLEMENTED — VERIFIED | `_noAuthCredential()` in CredentialManager |
| Touch (update lastUsedAt) | IMPLEMENTED — VERIFIED | `touchCredential()` called after successful generation |
| Legacy OpenRouter migration | IMPLEMENTED — VERIFIED | `migrateLegacyOpenRouterKey()` |
| Export safety | IMPLEMENTED — VERIFIED | `toJson()` has no secret field; test 13 in provider_settings_test.dart |

### Credential trace: Create → Use → Historical

1. User enters name + secret in `_AddCredentialDialog`
2. `CredentialProvider.addCredential()` → `CredentialManager.addCredential()`
3. UUID generated, metadata written to `credentials_metadata`, secret written to flutter_secure_storage under `credential_secret_<uuid>`
4. On send: `ChatProvider.sendMessage()` → `CredentialManager.resolveCredential()` or `resolveDefaultCredential()`
5. Secret retrieved from secure storage, passed to `adapter.streamChat(request, credentialSecret)`
6. On completion: `credMgr.touchCredential()` updates `lastUsedAt`
7. `RequestSnapshot` stores `credentialId` (UUID only, never the secret)
8. Historical messages show `snap.credentialId` in detail panel — secret never stored

---

## 7. Model System

### ModelInfo fields
`providerId`, `modelId`, `displayName`, `contextWindow`, `inputPricePer1M`, `outputPricePer1M`, `capabilities` (ModelCapabilities), `discoverySource`, `lastDiscoveredAt`, `lastVerifiedAt` (never written), `availability`, `isFavorite`, `rawMetadata`

### ModelCapabilities fields
`text`, `vision`, `audio`, `tools`, `reasoning`, `structuredOutput`, `imageGeneration`, `webSearch`, `streaming`

### Discovery flow

```
ProviderRegistry.init() → seeded in DB (built-ins)
ModelCatalogProvider.init()
  → ModelCatalogService.loadLastSelection() (SharedPreferences)
  → _loadFromCache() (DB)
  → _backgroundRefresh() (async, for stale providers)
    → ModelCatalogService.refreshProvider(id)
      → CredentialManager.getDefaultSecret(id)
      → adapter.fetchModels(secret)
      → preserve isFavorite from existing DB records
      → DB.upsertModels() (batch)
      → mark disappeared models as unavailable
```

### Compound identity
`$providerId::$modelId` — used as SharedPreferences key for last selection and as compoundKey getter on ModelInfo.

### Manual models
`ModelCatalogService.addManualModel()` → `discoverySource = manual`. `deleteManualModel()` marks as unavailable (does not hard-delete from DB).

### Cache staleness
6-hour max age. `isStale()` checks newest `lastDiscoveredAt` in provider's model list.

### Recent models
Up to 10, stored in `recent_models` table, pruned on insert. Joined with `models` table on retrieval (only models still in catalog appear in recent list).

---

## 8. Conversation System

### Operations supported
- Create: `ChatProvider.newConversation()` — new UUID, persisted, switches active
- Load: `ChatProvider.loadConversation(id)` — loads from DB
- Switch: same as load
- Rename current: `ChatProvider.renameConversation()`
- Rename any: `ChatProvider.renameAnyConversation(id, title)`
- Delete: `ChatProvider.deleteConversation()` — cascade deletes messages, switches to next
- Clear messages: `ChatProvider.clearConversation()` — deletes messages, keeps conversation
- Get all: `ChatProvider.getAllConversations()` — ordered by updatedAt DESC
- Auto-title: first user message (up to 60 chars) set as title
- Default conversation: `getOrCreateDefaultConversation()` — creates id='default' if none exists
- Persistence: SQLite, survives restart
- Provider/model switching: no new conversation created — model change in UI only
- Multi-provider in one conversation: IMPLEMENTED — messages have individual `providerId` + `requestSnapshot`

### Missing
- Search/filter conversations
- Pagination (unbounded list)
- Bulk export (only active conversation exportable from UI)
- Conversation tags/folders

---

## 9. Chat Flow

### Complete send-message execution path

```
User taps Send
→ _ChatScreenState._send()
→ validates: providerId != null && modelId != null (shows SnackBar if not)
→ ChatProvider.sendMessage(text, providerId, modelId, credentialId?, params)
  → guard: isBusy → return
  → Step 1: Resolve credential
    → CredentialManager.resolveCredential(credentialId) or resolveDefaultCredential(providerId)
    → On fail: sets errorMessage, returns
  → Step 2: Resolve provider + model info
    → DB.getProvider(providerId) → providerDisplayName
    → ModelCatalogService.getModel(providerId, modelId) → modelInfo
  → Step 2b: Provider pre-flight
    → providerDef.isEnabled check → error if disabled
    → ProviderRegistry.hasAdapter(providerId) check → error if missing
  → Step 2c: Model availability
    → CapabilityValidator.validate(modelInfo, requirements)
    → requirements always: needsStreaming=true (vision/tools/audio hardcoded false)
    → throws ModelUnavailableError if model.availability == unavailable
  → Step 3: Context-length guard
    → estimateChatTokenCount(messages) — chars/4 heuristic
    → budget = contextWindow * 0.7
    → throws ContextLimitError if over budget
  → Step 4: Build RequestSnapshot (immutable, stored before request)
  → Step 5: Insert user message to DB + _messages list
  → Step 5b: Auto-title first message
  → Step 6: Insert assistant placeholder (status=sending) to DB + _messages
  → Step 7: Stream
    → adapter.streamChat(request, credentialSecret)
    → per-chunk: accumulate, throttled DB write (300ms), notifyListeners
    → on cancel: status=cancelled, final DB write, return
    → on isDone: capture finalUsage, break
  → Step 8: Finalise
    → status=completed, final DB write
    → touchCredential (updates lastUsedAt)
    → update conversation.updatedAt
    → catalog.setSelection (records recent model)
  → On AppError: _handleErrorWithFallback
  → On unexpected error: normalizeError → _handleErrorWithFallback
```

### Message statuses (from source)
`idle` | `sending` | `streaming` | `completed` | `failed` | `cancelled` | `interrupted`

### Orphan message risk
- Assistant placeholder inserted to DB in step 6 before the network call
- If app is killed mid-generation, placeholder remains with `sending` or `streaming` status
- On next startup: `recoverStaleGenerations()` marks them `interrupted`
- This is the intended recovery mechanism — WORKING

---

## 10. Streaming

### Protocol per provider

| Provider | Protocol | Completion Detection |
|----------|---------|---------------------|
| OpenAI, xAI, Mistral, DeepSeek, Groq, Cerebras, Together, Fireworks, OpenRouter, LiteLLM, Ollama, LM Studio, vLLM, Custom, Portkey | SSE via Dio `ResponseType.stream`, `data: [DONE]` marker | `[DONE]` line |
| Anthropic | SSE, custom event types | `message_stop` event |
| Google Gemini | SSE, JSON per line | Stream end (no explicit DONE) |
| Cohere v2 | SSE, `message-end` event | `message-end` event |
| Azure OpenAI | SSE, `data: [DONE]` | `[DONE]` line |
| AWS Bedrock | N/A | Always throws (SigV4 blocked) |
| Google Vertex AI | N/A | Always throws (OAuth2 blocked) |

### Cancellation
- `ChatProvider.stopGeneration()` sets `_cancelRequested = true`
- `streamChat` `onCancel` callback: available in interface but **not called by any adapter** — cancellation relies entirely on the `_cancelRequested` flag checked between chunks
- `CancelToken` created in `OpenAICompatibleAdapter` but `onCancel` parameter is not wired to cancel it
- Effective cancellation: polled between SSE chunks — delay of up to one chunk

### Partial responses
- Content accumulated in `StringBuffer`
- Throttled DB writes every 300ms during streaming
- On cancellation: final content written, status=`cancelled`

### Interrupted streams
- Streams that end without completion signal throw `NetworkError`
- These are caught by `_handleErrorWithFallback`, status=`failed`

---

## 11. Retry

### `retryAfterFailure(failedAssistantId)` — primary UI retry path
1. Find index of failed message
2. Find preceding user message content
3. Delete failed assistant message from DB and `_messages`
4. Call `sendMessage(userContent, providerId: snap.providerId, modelId: snap.modelId, credentialId: snap.credentialId, params: snap.params)`

### `retryMessage(messageId)` — secondary path (not wired to UI)
1. Reads RequestSnapshot from failed message
2. Deletes the message
3. Re-sends using `_messages.lastWhere((m) => m.role == 'user').content`

### Preservation from original request

| Field | Preserved from snapshot | Verified |
|-------|------------------------|---------|
| Provider ID | YES | source: `snap.providerId` |
| Model ID | YES | source: `snap.modelId` |
| Credential ID | YES | source: `snap.credentialId` |
| Generation params | YES | source: `snap.params` |
| User text content | YES | sourced from preceding user message |
| Vision/attachments | N/A — not supported |
| Tools | N/A — not supported |
| System prompt | NOT PRESERVED — no system prompt in current request model |

---

## 12. Fallback

### Configuration
Stored in `SharedPreferences` via `FallbackService`. Keys: `fallback_enabled`, `fallback_primary_provider`, `fallback_primary_model`, `fallback_fallback_provider`, `fallback_fallback_model`.

### Execution path (verified from `ChatProvider._handleErrorWithFallback`)

```
Primary request fails with AppError
→ if error is CancelledError or ContextLimitError → no fallback, mark failed, return
→ FallbackService.load()
→ if !config.enabled || !config.isComplete → no fallback
→ if fallbackProviderId == primaryProviderId → no fallback (same provider)
→ if config.primaryProviderId != primaryProviderId || config.primaryModelId != primaryModelId
   → no fallback (current request doesn't match configured primary)
→ _handleError(assistantMsg, error) — marks placeholder as failed
→ sendMessage(userText, providerId: fallbackProviderId, modelId: fallbackModelId, params: params)
   → this creates a NEW assistant message with the fallback provider identity
```

### Important behavior
- Fallback only triggers if the exact `primaryProviderId` + `primaryModelId` match the configured fallback primary
- Fallback does NOT trigger automatically for any failing request — only for requests matching the specific configured primary
- Historical messages correctly record which provider (primary or fallback) actually generated the response via `requestSnapshot`

### UI
- ChatSettingsScreen → Fallback toggle + model dropdowns
- All available models shown in dropdowns (no filtering by provider health)

---

## 13. Capabilities

### Capability matrix

| Capability | Metadata | Validation | Request Construction | Any Adapter | UI Exposed | Actual Execution |
|-----------|---------|-----------|---------------------|------------|------------|-----------------|
| text | YES | YES (availability check) | YES | YES (all) | YES | YES |
| streaming | YES | infrastructure exists, not enforced | YES | YES (all) | YES (implicitly) | YES |
| vision | YES (ModelCapabilities.vision) | YES (in CapabilityValidator) | NO — ChatRequest has no image field | OpenAI, Anthropic, Gemini, Ollama, OpenRouter (metadata only) | NO | NO |
| audio | YES (ModelCapabilities.audio) | YES (in CapabilityValidator) | NO | None | NO | NO |
| tools | YES (ModelCapabilities.tools) | YES (in CapabilityValidator) | NO — ChatRequest has no tools field | OpenAI, Anthropic, Gemini, Groq, Mistral, vLLM, Cohere, Azure (metadata only) | NO | NO |
| reasoning | YES | NO validation | NO | DeepSeek (metadata only) | NO | NO |
| structuredOutput | YES | NO validation | NO | OpenAI (metadata only) | NO | NO |
| imageGeneration | YES | YES (in CapabilityValidator) | NO | None | NO | NO |
| webSearch | YES | NO validation | NO | Cohere, Perplexity (metadata only) | NO | NO |

**Critical finding:** `RequestRequirements.fromChatRequest()` always returns `const RequestRequirements(needsStreaming: true)`. All other requirements (`needsVision`, `needsAudio`, `needsTools`, `needsImageGeneration`) are always `false`. Even if a model has `vision: true`, the capability validator will never check it because the request always claims `needsVision: false`. The capability system exists as infrastructure with no path to activation from the current request construction.

---

## 14. Files

**MISSING.**

There is no file attachment system. `file_picker` package is used only for JSON import. No file upload, no file preview, no file storage, no multipart request construction, no file persistence.

---

## 15. Images

**MISSING** (as input/attachment).

**Not present:**
- `image_picker` package not in pubspec
- No camera access
- No image bytes anywhere in `ChatRequest`, `ChatMessage`, or any adapter
- No image preview widget
- No image storage

**Present as infrastructure only:**
- `ModelCapabilities.vision = true` metadata on some models
- `UnsupportedCapabilityError` for vision in `CapabilityValidator`
- But: the validation is never triggered because `needsVision` is always `false`

**Image generation:** MISSING. No DALL-E/Stable Diffusion/Imagen integration. No image generation request, no image display from model output.

---

## 16. Voice

**MISSING.**

No `speech_to_text` package, no `flutter_tts` package, no microphone permission, no audio recording, no TTS playback, no audio model routing.

`ModelCapabilities.audio = true` exists as a field but no model sets it to true in any adapter and no adapter sends audio data.

---

## 17. Tools

**INFRASTRUCTURE ONLY.**

### What exists
- `ModelCapabilities.tools` flag — set to `true` for OpenAI, Anthropic, Gemini, Groq, Mistral, Cohere, Azure, vLLM adapters in `providerCapabilities`
- `CapabilityValidator` can throw `UnsupportedCapabilityError` for tools
- `AppError` subclasses exist for all tool-related errors

### What does not exist
- `Tool` class — absent
- `ToolCall` / `ToolResult` models — absent
- Tool registry — absent
- Tool schemas — absent
- `ChatRequest` has no `tools` field
- No adapter sends `tools` in any request body
- No adapter parses `tool_calls` from response
- No tool execution loop
- No tool UI
- No permission system for tools

**Function calling is 0% implemented.** The capability flag is metadata only.

---

## 18. Artifacts

**MISSING.**

No artifact system, no document generation, no downloadable outputs beyond JSON export.

The app can render markdown in message bubbles (via flutter_markdown_plus) but this is display-only — the user cannot extract, save, or manage the content as an artifact.

---

## 19. Projects / Workspaces

**MISSING.**

No project model, no workspace concept, no per-project instructions, no project memory, no shared context across conversations, no project-level tools or models.

---

## 20. Memory

**MISSING** (as a dedicated system).

**What exists:** Conversation history is sent as context on every request (completed messages only). This is standard chat context, not memory.

**What does not exist:** User memory, cross-conversation memory, context compaction/summarization, memory retrieval, persistent facts, long-term preferences.

---

## 21. Search

**MISSING** (as a standalone app feature).

Perplexity and Cohere have `web_search` in `providerCapabilities` as metadata. This means those provider APIs may perform web search internally, but:
- The app sends no search query separately
- There is no search results UI
- There is no citations display
- There is no research mode

---

## 22. Research

**MISSING.**

No multi-step research, no source collection, no citation tracking, no research artifacts, no research reports.

---

## 23. Agents

**MISSING.**

No agent loop, no task planning, no autonomous tool use, no multi-step execution, no agent state machine, no agent history.

Current architecture: single request/response cycle with streaming. No mechanism to loop model output back as tool results and re-request.

---

## 24. Browser / Computer Use

**MISSING.**

No web view, no URL fetching, no browser automation, no computer control.

---

## 25. MCP (Model Context Protocol)

**MISSING.**

No MCP client, no MCP server configuration, no tool/resource/prompt exposure via MCP.

---

## 26. Connectors

**MISSING.**

No integrations with Google Drive, Gmail, GitHub, Slack, Notion, OneDrive, Dropbox, or any other external service.

---

## 27. Automations

**MISSING.**

No scheduled tasks, no recurring tasks, no background execution beyond the active streaming session, no reminders, no conditional triggers, no notifications.

---

## 28. Frontend

### Screens

| Screen | Entry Point | Purpose | State Dependencies | Missing Functionality |
|--------|------------|---------|-------------------|-----------------------|
| ChatScreen | `/` (initial route) | Primary chat UI | ChatProvider, ModelCatalogProvider, CredentialProvider | File attachments, image input, tool UI, system prompt, conversation search |
| SettingsScreen | `/settings` from chat AppBar or drawer | Navigation hub to sub-screens | None | — |
| ProvidersScreen | SettingsScreen → Providers | Configured provider list | CredentialProvider | Provider health status indicator |
| ProviderDiscoveryScreen | ProvidersScreen → Add → Connect built-in | Browse/search built-in providers | CredentialProvider | — |
| ProviderDetailScreen | ProvidersScreen card or Discovery tile | Manage one provider | CredentialProvider, ModelCatalogProvider | Edit base URL for built-in providers, edit base URL for custom providers (service exists, no UI) |
| ChatSettingsScreen | SettingsScreen → Chat | Fallback configuration | ModelCatalogProvider | Default model setting, generation defaults |
| DataScreen | SettingsScreen → Data | Export/Import | ChatProvider | Bulk export, conversation picker for export |
| AboutScreen | SettingsScreen → About | Version info | None | — |

### Conversation Drawer
Entry via hamburger menu. Contains: conversation list (all conversations, updatedAt DESC), New button, Settings footer link. Has loading state and empty state.

### Routes
```
/          → ChatScreen
/settings  → SettingsScreen
```
All other screens are pushed via `Navigator.push` (not named routes).

### Widgets
| Widget | Location | Purpose |
|--------|----------|---------|
| MessageBubble | widgets/message_bubble.dart | User/assistant message rendering, usage details |
| ModelPickerButton | widgets/model_picker.dart | AppBar model selector |
| _ModelPickerSheet | widgets/model_picker.dart | Recent/Favorites/All/Search tabs |
| _ConversationDrawer | chat_screen.dart | Conversation list |
| _Composer | chat_screen.dart | Text input + send/stop + controls |
| _CredentialSelector | chat_screen.dart | Per-request credential override |
| _GenerationParamsSheet | chat_screen.dart | temperature/top_p/max_tokens |
| _ErrorBanner | chat_screen.dart | Error display with dismiss |
| All design system widgets | theme/app_theme.dart | ProviderAvatar, StatusChip, EmptyState, etc. |

---

## 29. Backend ↔ Frontend Gap

| Backend Capability | Exists in Backend | Exposed in UI | Usable End-to-End | Tested | Status |
|--------------------|------------------|--------------|------------------|--------|--------|
| Text chat + streaming | YES | YES | YES | Code only | FULLY FUNCTIONAL |
| Multiple providers | YES | YES | YES | Code only | FULLY FUNCTIONAL |
| Multiple credentials per provider | YES | YES | YES | Unit tested | FULLY FUNCTIONAL |
| Credential rename | YES | YES | YES | Code only | FULLY FUNCTIONAL |
| Credential key rotation | YES | YES | YES | Code only | FULLY FUNCTIONAL |
| Credential test | YES | YES | YES | Code only | FULLY FUNCTIONAL |
| Credential enable/disable | YES | YES | YES | Code only | FULLY FUNCTIONAL |
| Custom provider create | YES | YES | YES | Code only | FULLY FUNCTIONAL |
| Custom provider delete | YES | YES | YES | Code only | FULLY FUNCTIONAL |
| Custom provider update base URL | YES (`CustomProviderService.updateBaseUrl`) | NO | NO | NO | **GAP: no UI entry** |
| Built-in provider base URL override | YES (DB stores baseUrl, `copyWith` available) | NO | NO | NO | **GAP: no UI entry** |
| LiteLLM base URL from DB | YES (DB stores it) | YES (stored) | NO (adapter always uses localhost) | NO | **BUG: `LiteLLMAdapter.fromDb()` never called** |
| Model favorites | YES | YES | YES | Code only | FULLY FUNCTIONAL |
| Recent models | YES | YES | YES | Code only | FULLY FUNCTIONAL |
| Manual model add | YES | YES | YES | Code only | FULLY FUNCTIONAL |
| Manual model delete | YES | YES | YES | Code only | FULLY FUNCTIONAL |
| Model availability display | YES | YES | YES | Code only | FULLY FUNCTIONAL |
| Fallback routing | YES | YES | YES (conditionally) | Code only | FULLY FUNCTIONAL |
| Import conversation | YES | YES | YES | Code only | FULLY FUNCTIONAL |
| Export conversation (active only) | YES | YES | YES | Code only | FULLY FUNCTIONAL |
| Export arbitrary conversation | NO | NO | NO | NO | **MISSING in service** |
| Clear messages | YES | YES | YES | Code only | FULLY FUNCTIONAL |
| Retry | YES | YES | YES | Code only | FULLY FUNCTIONAL |
| Cancellation | YES | YES | YES (polled, not immediate) | Code only | FUNCTIONAL (minor delay) |
| Usage/cost display | YES | YES | YES | Code only | FULLY FUNCTIONAL |
| Context-length guard | YES | YES (implicit error) | YES | Code only | FULLY FUNCTIONAL |
| Vision input | NO — in ChatRequest | NO | NO | NO | **INFRASTRUCTURE ONLY** |
| Tool calling | NO — in ChatRequest | NO | NO | NO | **INFRASTRUCTURE ONLY** |
| File attachment | NO | NO | NO | NO | MISSING |
| Voice input | NO | NO | NO | NO | MISSING |
| System prompt per conversation | NO | NO | NO | NO | MISSING |
| `lastVerifiedAt` | YES (DB column) | NO | NO | NO | DATA WITH NO USE |
| `rawMetadata` in models | YES (DB column) | NO | NO | NO | DATA WITH NO USE |
| `ModelCatalogProvider.refreshAll()` | YES | NO | NO | NO | **GAP: no UI entry** |
| `retryMessage()` (direct) | YES | NO | NO | NO | Not wired to UI (retryAfterFailure used instead — acceptable) |
| Provider enable/disable | YES | YES | YES | Code only | FULLY FUNCTIONAL |
| Conversation search | NO | NO | NO | NO | MISSING |
| Pagination | NO | NO | NO | NO | MISSING |

---

## 30. Existing User Flows

### First launch
START: App opens → `main()` initialises DB, recovers stale generations, registers adapters, loads custom providers → `ChatScreen` displayed → `init()` called → `getOrCreateDefaultConversation()` → empty chat with no model selected displayed → Model picker button shown with "Select model" text → END: User sees empty state

### Provider setup
START: Settings → Providers → Add Provider → Connect built-in → browse/search ProviderDiscoveryScreen → tap provider → ProviderDetailScreen → Credentials → Add → enter name + API key → Save → credential appears, provider appears in Providers list → END: Provider configured

### Credential setup (subsequent credential)
START: Settings → Providers → tap provider → Credentials → Add → enter name + key → Save → provider shows N credentials → optionally Set default on new credential → END

### Model discovery
START: Provider configured → navigate away from Settings → chat screen opens model picker → `ModelCatalogProvider.init()` fires background refresh → `ModelCatalogService.refreshProvider()` → adapter.fetchModels() → models cached → model picker populates → END

### New conversation
START: Chat screen → hamburger → New in drawer header OR AppBar overflow → New conversation → `ChatProvider.newConversation()` → new UUID created, DB row inserted, active conversation switched, messages cleared → END: Empty chat screen, new title "ChattyBot"

### Send message
See section 9 for complete trace.

### Streaming
START: Message sent → assistant placeholder inserted with status=sending → typing dots displayed → first chunk received → status=streaming → streaming cursor displayed → content accumulates → message updates every notifyListeners() call → END: status=completed, cursor disappears

### Cancel
START: Stop button tapped → `ChatProvider.stopGeneration()` → `_cancelRequested = true` → next iteration in stream loop detects flag → status=cancelled, final content written → END: message shows "Stopped" footer

### Retry
START: Failed message with Retry button → `retryAfterFailure(failedAssistantId)` → finds preceding user message → deletes failed assistant message → re-sends with original snapshot params → new assistant message created → END: new streaming begins

### Fallback
START: Primary request fails → `_handleErrorWithFallback()` → checks FallbackService config → if enabled AND primary matches config → marks primary message failed → `sendMessage()` called with fallback provider/model → new assistant message with fallback provider's snapshot → END

### Switch provider/model
START: Tap ModelPickerButton → bottom sheet → select different model from any provider → `catalog.selectModel()` → sheet closes → same conversation continues → next message uses new model → END: no new conversation created

### Credential override
START: Multiple credentials exist for selected provider → credential chip appears in composer → tap chip → bottom sheet picker → select non-default credential → chip highlighted → send message → credential ID passed to `sendMessage(credentialId:)` → on send, override cleared → END: original default restored

### Custom provider
START: Settings → Providers → Add → Create custom provider → enter name + base URL + auth type → Create → CustomProviderService creates DB record + registers CustomAdapter → provider appears in list → add credential → add manual models if needed → END

### Import
START: Settings → Data → Import → FilePicker opens → select JSON file → `ExportImportService.importConversation()` → validate + transactional write → `ChatProvider.reload()` → SnackBar success → END

### Export
START: Settings → Data → Export → `ExportImportService.exportConversation(conversation, messages)` → JSON file written to temp dir → system share sheet opened → END

### Conversation management
START: Hamburger drawer → long tap / overflow on conversation tile → Rename or Delete → confirm/enter → `ChatProvider.renameConversation()` or `deleteConversation()` → drawer refreshes → END

### Clear messages
START: AppBar overflow → Clear messages → confirm dialog → `ChatProvider.clearConversation()` → messages deleted from DB, list cleared → empty chat state shown → END

### Settings navigation
START: Settings → one of: Providers / Chat / Data / About → sub-screen pushed → back button returns → END

---

## 31. Missing User Flows

Based on product intent and current codebase:

| Missing Flow | What's Absent |
|-------------|---------------|
| File attachment flow | No file picker in chat, no multipart request, no file storage |
| Image input flow | No image picker, no vision request construction |
| Image generation flow | No generation request, no image display |
| Voice input flow | No microphone access, no STT |
| Tool invocation flow | No tool registry, no function call construction, no result loop |
| Agent task flow | No agent loop, no task state |
| Web search flow | No search API integration, no results display |
| System prompt / persona flow | No system prompt per conversation or per provider |
| Memory management flow | No memory store, no cross-conversation context |
| Project/workspace flow | No project concept |
| Bulk export flow | No conversation picker for export |
| Edit base URL for existing provider | No UI for `CustomProviderService.updateBaseUrl()` |
| Edit base URL for built-in provider | DB supports it, no UI |

---

## 32. Capability Matrix

| Capability | Backend | Frontend | End-to-End | Tested | Status |
|-----------|---------|---------|-----------|--------|--------|
| Text chat | YES | YES | YES | Code | FULLY FUNCTIONAL |
| Multi-provider chat | YES | YES | YES | Code | FULLY FUNCTIONAL |
| Streaming | YES | YES | YES | Code | FULLY FUNCTIONAL |
| Cancellation | YES | YES | PARTIAL (polled) | Code | PARTIAL |
| Retry | YES | YES | YES | Code | FULLY FUNCTIONAL |
| Fallback routing | YES | YES | YES (conditioned) | Code | FULLY FUNCTIONAL |
| Multiple credentials | YES | YES | YES | Unit tests | FULLY FUNCTIONAL |
| Credential test | YES | YES | YES | Code | FULLY FUNCTIONAL |
| Model discovery | YES | YES | YES | Code | FULLY FUNCTIONAL |
| Model favorites | YES | YES | YES | Code | FULLY FUNCTIONAL |
| Recent models | YES | YES | YES | Code | FULLY FUNCTIONAL |
| Manual models | YES | YES | YES | Code | FULLY FUNCTIONAL |
| Custom providers | YES | YES | YES | Unit tests | FULLY FUNCTIONAL |
| Import/export | YES | YES | YES (active conv only) | Code | PARTIAL |
| Usage display | YES | YES | YES | Code | FULLY FUNCTIONAL |
| Cost display | YES | YES | YES | Code | FULLY FUNCTIONAL |
| Context-length guard | YES | YES | YES | Code | FULLY FUNCTIONAL |
| Generation params | YES | YES | YES | Code | FULLY FUNCTIONAL |
| Dark/light theme | YES | YES | YES | Code | FULLY FUNCTIONAL |
| Files | NO | NO | NO | NO | MISSING |
| Images (input) | NO | NO | NO | NO | MISSING |
| Image generation | NO | NO | NO | NO | MISSING |
| Voice | NO | NO | NO | NO | MISSING |
| Tools/function calling | PARTIAL (metadata) | NO | NO | NO | INFRASTRUCTURE ONLY |
| Agents | NO | NO | NO | NO | MISSING |
| Web search | PARTIAL (provider metadata) | NO | NO | NO | INFRASTRUCTURE ONLY |
| Research | NO | NO | NO | NO | MISSING |
| Artifacts | NO | NO | NO | NO | MISSING |
| Projects | NO | NO | NO | NO | MISSING |
| Memory | NO | NO | NO | NO | MISSING |
| Browser | NO | NO | NO | NO | MISSING |
| MCP | NO | NO | NO | NO | MISSING |
| Connectors | NO | NO | NO | NO | MISSING |
| Automations | NO | NO | NO | NO | MISSING |
| System prompts | NO | NO | NO | NO | MISSING |
| AWS Bedrock | STUB | PARTIAL | NO (auth blocked) | NO | INFRASTRUCTURE ONLY |
| Google Vertex AI | STUB | PARTIAL | NO (auth blocked) | NO | INFRASTRUCTURE ONLY |

---

## 33. Architecture Readiness

| Future Capability | Readiness | Reasoning |
|------------------|-----------|-----------|
| Tool calling | READY WITH SMALL EXTENSION | Add `tools` field to `ChatRequest`, update adapters to send/parse tool_calls, add tool execution loop in `ChatProvider`. Provider capability flags already set. |
| File attachments (text) | READY WITH SMALL EXTENSION | Add `attachments` field to `ChatRequest`, extend adapters to encode as message content parts |
| Vision / image input | READY WITH SMALL EXTENSION | Same as file attachments; image bytes as base64 in message parts. Adapters already declare vision capability. |
| System prompt per conversation | READY WITH SMALL EXTENSION | Add `systemPrompt` field to `Conversation` model + DB column. Pass as `system` role message in `_buildContextMessages`. |
| Memory | REQUIRES ARCHITECTURAL WORK | No memory store, no retrieval system, no compaction logic. New service, new DB table, new context injection in `ChatProvider`. |
| Artifacts | REQUIRES ARCHITECTURAL WORK | New model, new storage, new rendering, new management UI |
| Agents | REQUIRES ARCHITECTURAL WORK | Needs tool execution loop, task state machine, multi-turn planning. Significant extension to `ChatProvider`. |
| MCP | REQUIRES ARCHITECTURAL WORK | Needs MCP client library, server config, tool/resource/prompt bridging |
| Projects | REQUIRES ARCHITECTURAL WORK | New model, new DB tables, new navigation layer, context injection |
| AWS Bedrock | READY WITH SMALL EXTENSION | Add `aws_signature_v4` package. Adapter stub already written. |
| Google Vertex AI | READY WITH SMALL EXTENSION | Add `googleapis_auth` package. Adapter stub already written. |
| Base URL editing | READY WITH SMALL EXTENSION | Service exists (`updateBaseUrl`). UI entry point missing. |
| Bulk export | REQUIRES ARCHITECTURAL WORK | `ExportImportService` only exports one conversation. Needs API change. |
| Voice input | REQUIRES ARCHITECTURAL WORK | Needs `speech_to_text`, microphone permission, STT pipeline |
| Connectors | UNKNOWN | No existing integration framework |
| Automations | UNKNOWN | No existing scheduling infrastructure |

---

## 34. Technical Debt

| Item | Location | Severity |
|------|----------|---------|
| `LiteLLMAdapter.fromDb()` never called — adapter always uses localhost:4000 default | `litellm_adapter.dart`, `main.dart` | Medium |
| `AzureOpenAIAdapter` instantiated with placeholder URL in `main.dart` — user base URL from DB not used | `main.dart:_buildAdapters()`, `azure_openai_adapter.dart` | Medium |
| `CustomProviderService.updateBaseUrl()` has no UI entry point | `settings_screen.dart`, `custom_provider_service.dart` | Medium |
| `lastVerifiedAt` stored in DB schema, never written | `database_service.dart`, `model_catalog_service.dart` | Low |
| `rawMetadata` stored in DB, never displayed | `database_service.dart`, model_picker | Low |
| `paramsSnapshot` in `Message` is a legacy field superseded by `requestSnapshot.params` — both are still written | `chat_provider.dart`, `database_service.dart` | Low |
| `modelIdSnapshot` in `Message` is a legacy field superseded by `requestSnapshot.modelId` — both still written | Same | Low |
| `SecureStorageService` is a legacy class kept only for migration. Could be inlined or removed after migration completes | `secure_storage_service.dart` | Low |
| `ProviderCredentialState._states` fully rebuilt on every reload — entire settings screen rebuilds on any credential change | `credential_provider.dart` | Low |
| `token_estimator.dart` uses chars/4 heuristic — inaccurate for non-Latin scripts, code-heavy conversations | `token_estimator.dart` | Low |
| `RequestRequirements.fromChatRequest()` always returns hardcoded values — capability validation is permanently bypassed | `capability_validator.dart` | Medium |
| Cancellation relies on per-chunk polling, not `CancelToken.cancel()` — delay up to one SSE chunk | `openai_compatible_adapter.dart`, `chat_provider.dart` | Low |
| `ProviderRegistry.builtInProviders` seeded only once (if not exists) — changes to built-in definitions after first run require manual DB migration | `provider_registry.dart` | Low |
| No `integration_test/` directory — no end-to-end tests | — | Medium |
| `widget_test.dart` is an empty placeholder | `test/widget_test.dart` | Medium |
| `analyze_final.txt` and `analyze_output.txt` are stale artifact files in the repo root | repo root | Low |

---

## 35. Test Coverage

| Test File | Tests | Coverage |
|-----------|-------|---------|
| `test/provider_settings_test.dart` | 15 unit tests, ALL PASS | `CredentialProvider.configuredStates`, `ProviderCredentialState`, `ProviderDefinition` serialization, `CredentialMetadata.toJson` security, `ProviderRegistry.builtInProviders` count |
| `test/widget_test.dart` | 0 (empty placeholder) | Nothing |

### Untested areas
- `ChatProvider` (all message flows)
- `CredentialManager` (all I/O operations)
- `ModelCatalogService` (discovery, cache, staleness)
- `DatabaseService` (all CRUD)
- `FallbackService` (config persistence)
- `ExportImportService` (export/import)
- `CapabilityValidator` (validation logic)
- All adapters (streaming, error mapping)
- All screens and widgets

---

## 36. Security

| Area | Finding | Evidence |
|------|---------|---------|
| Secret storage | Secrets stored in `flutter_secure_storage` only. Never in SQLite, logs, exports | `credential_manager.dart:_secretKey()`, `updateMessage()` only updates content/status/usageInfo |
| Export safety | `Message.toJson()` has no secret field; `CredentialMetadata.toJson()` has no secret field; test 13 verifies no secret fields | `export_import_service.dart`, `provider_settings_test.dart` |
| Request snapshots | Store `credentialId` (UUID) only, never the secret | `request_snapshot.dart`, `chat_provider.dart` step 4 |
| Log safety | `debugPrint` calls in services log operation descriptions, never secret values | All service files |
| Temp files | Export writes to `getTemporaryDirectory()` — platform-managed cleanup. No cleanup on failure. | `export_import_service.dart` |
| Credential deletion | Deletes both DB metadata and secure storage entry | `credential_manager.dart:deleteCredential()` |
| Secure storage on Android | `AndroidOptions()` with defaults — no explicit `encryptedSharedPreferences: true` | `credential_manager.dart` constructor |
| Legacy key cleanup | After migration, old `openrouter_api_key` key is deleted from secure storage | `migrateLegacyOpenRouterKey()` |

**Note:** `AndroidOptions()` without explicit `encryptedSharedPreferences: true` relies on the default Android Keystore behavior. This is generally secure but should be verified for the minimum Android SDK target.

---

## 37. Performance

| Concern | Location | Notes |
|---------|----------|-------|
| Full `_states` rebuild on every credential change | `credential_provider.dart:_reload()` | Queries all providers, queries all credentials per provider. On large credential sets this runs many DB queries per change. |
| `_loadFromCache()` queries all providers + all models per provider | `model_catalog_provider.dart` | Runs on every credential change that triggers `credProv.reload()` indirectly. Not directly coupled but same rebuild chain. |
| 300ms streaming write throttle | `chat_provider.dart` | Intentional, prevents write storms. Acceptable. |
| `estimateChatTokenCount` chars/4 | `token_estimator.dart` | O(n) over all context messages. Acceptable for current scale. |
| Background refresh fires for all stale providers on init | `model_catalog_provider.dart:_backgroundRefresh()` | Sequential, unawaited. Could slow first-open if many providers are stale. |
| `getAllConversations()` unbounded | `database_service.dart` | No LIMIT. Ordered by updatedAt DESC. Fine at personal scale, but will slow if thousands of conversations exist. |
| `getRecentModels()` JOIN query | `database_service.dart` | Efficient for max 10 results. |
| Large conversation streaming `notifyListeners()` | `chat_provider.dart` | Every streaming chunk triggers rebuild of entire message list. Mitigated by `ValueKey(msg.id)` on each `MessageBubble`. |

---

## 38. Known Limitations

1. **Bedrock and Vertex AI cannot be used** — `SigV4` and `OAuth2` libraries not in pubspec. Both adapters throw immediately.
2. **LiteLLM base URL is ignored** — adapter always connects to `localhost:4000` regardless of DB-stored base URL.
3. **Azure base URL is a placeholder** — `main.dart` passes `https://azure.example.com`. User has no way to change it from the UI.
4. **Export is active-conversation-only** — `ExportImportService.exportConversation()` takes one conversation. No bulk export, no conversation picker.
5. **No system prompt** — no per-conversation or global system instruction field.
6. **Cancellation has up to one SSE chunk delay** — `CancelToken` is not wired to the `onCancel` callback.
7. **Token estimation is approximate** — chars/4 heuristic. Inaccurate for code-heavy, emoji-heavy, or CJK conversations.
8. **No widget tests** — only 15 unit tests covering credential/provider logic.
9. **Conversation list unbounded** — no pagination, will degrade with very large history.
10. **Tool calling, vision, audio are non-functional** — capability flags exist, no actual request construction.

---

## 39. Final Inventory Table

| Area | Current Reality | Status | Evidence | User Can Use It? | Work Required |
|------|----------------|--------|----------|-----------------|---------------|
| Text chat | Full streaming with throttled persistence and state recovery | FULLY FUNCTIONAL | `chat_provider.dart:sendMessage()`, all adapters | YES | None |
| Streaming | SSE via Dio, all providers, proper chunk accumulation | FULLY FUNCTIONAL | `openai_compatible_adapter.dart:streamChat()`, protocol-specific adapters | YES | None |
| Cancellation | Per-chunk polling of `_cancelRequested` flag | PARTIAL | `chat_provider.dart`, `stopGeneration()` | YES (with minor delay) | Wire CancelToken to onCancel |
| Retry | Full snapshot-based retry with original provider/model/cred/params | FULLY FUNCTIONAL | `retryAfterFailure()`, `retryMessage()` | YES | None |
| Fallback | Conditional primary→fallback routing, new message per attempt | FULLY FUNCTIONAL | `_handleErrorWithFallback()`, `FallbackService` | YES (requires config) | None |
| 21 built-in providers | 19 functional, 2 blocked (Bedrock, Vertex) | PARTIAL | All adapter files, `provider_registry.dart` | 19/21 YES | Add SigV4 + OAuth2 packages |
| Custom providers | Full OpenAI-compatible with configurable auth | FULLY FUNCTIONAL | `custom_adapter.dart`, `custom_provider_service.dart` | YES | None |
| Credentials | Full lifecycle: create, rename, rotate, test, enable, delete, default | FULLY FUNCTIONAL | `credential_manager.dart`, `credential_provider.dart`, `settings_screen.dart` | YES | None |
| Per-request credential override | Bottom-sheet picker in composer | FULLY FUNCTIONAL | `_CredentialSelector`, `sendMessage(credentialId:)` | YES (when >1 credential) | None |
| Model discovery | Live API fetch with DB cache, 6-hr staleness, background refresh | FULLY FUNCTIONAL | `model_catalog_service.dart`, all adapter `fetchModels()` | YES | None |
| Model favorites | Toggle persisted to DB, shown in picker | FULLY FUNCTIONAL | `setFavorite()`, `_FavoritesTab` | YES | None |
| Recent models | Up to 10, persisted, shown in picker | FULLY FUNCTIONAL | `recordRecentModel()`, `_RecentTab` | YES | None |
| Manual models | Add/delete per provider, manual discoverySource | FULLY FUNCTIONAL | `addManualModel()`, `_ManualModelsSection` | YES | None |
| Conversations | Full CRUD, auto-title, clear, switch, rename, delete | FULLY FUNCTIONAL | `chat_provider.dart`, `_ConversationDrawer` | YES | None |
| Import/export | JSON schema v2, transactional import, share-sheet export | PARTIAL (active conv only) | `export_import_service.dart`, `DataScreen` | YES (current conv) | Add conversation picker + bulk export |
| Generation params | temperature, top_p, max_tokens per message | FULLY FUNCTIONAL | `_GenerationParamsSheet`, `GenerationParams` | YES | None |
| Usage/cost display | Tokens + estimated cost in expandable message detail | FULLY FUNCTIONAL | `_UsageDetailPanel`, `_attachCost()` | YES | None |
| Context-length guard | chars/4 heuristic, 70% budget | FULLY FUNCTIONAL (inaccurate) | `estimateChatTokenCount()`, step 3 in sendMessage | YES | Replace with proper tokenizer |
| Dark/light theme | System-adaptive Material 3 theme | FULLY FUNCTIONAL | `AppTheme.light/dark`, `main.dart:ThemeMode.system` | YES | None |
| Vision/multimodal | Capability flags only; no actual image transport | INFRASTRUCTURE ONLY | `ModelCapabilities.vision`, `CapabilityValidator` | NO | Add image fields to ChatRequest + adapters |
| Tools/function calling | Capability flags only; no tool schema, no execution | INFRASTRUCTURE ONLY | `ModelCapabilities.tools`, `CapabilityValidator` | NO | Full tool system design required |
| Files | Absent | MISSING | pubspec.yaml (no image_picker), ChatRequest has no attachment | NO | New feature |
| Voice | Absent | MISSING | pubspec.yaml (no speech_to_text/tts) | NO | New feature |
| Agents | Absent | MISSING | No agent loop, no tool execution | NO | New feature |
| Memory | Absent | MISSING | No memory store or retrieval | NO | New feature |
| MCP | Absent | MISSING | No MCP client or SDK | NO | New feature |
| Web search | Absent (provider metadata only) | INFRASTRUCTURE ONLY | `providerCapabilities` in Cohere/Perplexity | NO | New feature |
| Connectors | Absent | MISSING | No external service integrations | NO | New feature |
| Artifacts | Absent | MISSING | No artifact model or UI | NO | New feature |
| Projects | Absent | MISSING | No project model | NO | New feature |
| Automations | Absent | MISSING | No scheduling infrastructure | NO | New feature |
| LiteLLM base URL from DB | Stored in DB, ignored at runtime | BUG | `litellm_adapter.dart`, `main.dart:_buildAdapters()` | NO (uses localhost) | Call `LiteLLMAdapter.fromDb()` |
| Azure base URL from DB | Stored in DB, placeholder used | BUG | `main.dart:AzureOpenAIAdapter(baseUrl: 'https://azure.example.com')` | NO | Read from DB at runtime |
| Custom provider base URL edit | Service exists, no UI | GAP | `custom_provider_service.dart:updateBaseUrl()` | NO | Add UI entry |
| Bedrock | Adapter stubs, SigV4 missing | INFRASTRUCTURE ONLY | `bedrock_adapter.dart` | NO | Add aws_signature_v4 package |
| Vertex AI | Adapter stub, OAuth2 missing | INFRASTRUCTURE ONLY | `vertex_ai_adapter.dart` | NO | Add googleapis_auth package |
| Tests | 15 unit tests (credential/provider logic), 0 widget tests | PARTIAL | `test/` directory | — | Add widget + integration tests |
| Static analysis | 0 errors, 0 warnings | PASS | `dart analyze lib/` | — | None |

---

**Audit complete. No source code was modified.**
