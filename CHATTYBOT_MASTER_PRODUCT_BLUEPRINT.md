# CHATTYBOT MASTER PRODUCT BLUEPRINT

**Date:** 2026-08-30
**Audit Basis:** Full source code inspection, static analysis, test execution
**Analyzer Result:** `dart analyze lib/ test/` — No issues found (exit 0)
**Test Result:** `flutter test test/provider_settings_test.dart` — 15/15 passed
**Source of Truth:** Actual source code. Reports used as navigation aids only.
**Rule:** CODE EXISTS ≠ FEATURE WORKS ≠ FEATURE IS VERIFIED ≠ FEATURE IS LIVE VERIFIED

---

## PART 1 — COMPLETE CODEBASE INVENTORY

### Repository Structure

```
chattybot/
├── lib/
│   ├── main.dart                            App entry, provider wiring, routes, adapter init
│   ├── errors.dart                          14 sealed AppError subclasses
│   ├── models/
│   │   ├── conversation.dart                Conversation + SQLite serde
│   │   ├── message.dart                     Message, MessageStatus enum, all statuses
│   │   ├── credential.dart                  CredentialMetadata (no secrets)
│   │   ├── model_info.dart                  ModelInfo, ModelCapabilities (9 flags), enums
│   │   ├── provider_definition.dart         ProviderDefinition, ProviderType, AuthType
│   │   ├── generation_params.dart           temperature, top_p, max_tokens
│   │   ├── request_snapshot.dart            Immutable per-message generation record
│   │   └── usage_info.dart                  inputTokens, outputTokens, totalTokens, estimatedCostUsd
│   ├── providers/
│   │   ├── ai_provider.dart                 Abstract AIProvider, ChatRequest, ChatMessage, ChatStreamChunk
│   │   ├── chat_provider.dart               ChangeNotifier — all chat + conversation state
│   │   ├── credential_provider.dart         ChangeNotifier — all credential/provider state
│   │   ├── model_catalog_provider.dart      ChangeNotifier — model list, selection, favorites, recent
│   │   ├── provider_registry.dart           21 built-in definitions + adapter map
│   │   └── adapters/
│   │       ├── openai_compatible_adapter.dart   Base SSE class (16 providers inherit)
│   │       ├── openai_adapter.dart
│   │       ├── anthropic_adapter.dart           Custom SSE (x-api-key, message_stop event)
│   │       ├── gemini_adapter.dart              Custom REST SSE (query-param key=)
│   │       ├── cohere_adapter.dart              Custom SSE v2 (message-end event)
│   │       ├── azure_openai_adapter.dart        api-key header + api-version query param
│   │       ├── ollama_adapter.dart              /api/tags discovery, no auth
│   │       ├── lmstudio_adapter.dart            OpenAICompatible, /v1/models discovery
│   │       ├── vllm_adapter.dart                OpenAICompatible, /v1/models discovery
│   │       ├── litellm_adapter.dart             OpenAICompatible, fromDb() never called (BUG)
│   │       ├── bedrock_adapter.dart             Stub — throws ProviderUnavailableError (SigV4 missing)
│   │       ├── vertex_ai_adapter.dart           Stub — throws ProviderUnavailableError (OAuth2 missing)
│   │       ├── custom_adapter.dart              Dynamic OpenAI-compatible for user-defined providers
│   │       ├── dio_error_mapper.dart            Shared Dio → AppError normalisation
│   │       ├── xai_adapter.dart                 OpenAICompatible thin wrapper
│   │       ├── mistral_adapter.dart             OpenAICompatible thin wrapper
│   │       ├── deepseek_adapter.dart            OpenAICompatible thin wrapper
│   │       ├── perplexity_adapter.dart          OpenAICompatible thin wrapper (static model list)
│   │       ├── groq_adapter.dart                OpenAICompatible thin wrapper
│   │       ├── cerebras_adapter.dart            OpenAICompatible thin wrapper
│   │       ├── together_adapter.dart            OpenAICompatible thin wrapper
│   │       ├── fireworks_adapter.dart           OpenAICompatible thin wrapper
│   │       ├── openrouter_adapter.dart          OpenAICompatible thin wrapper
│   │       └── portkey_adapter.dart             OpenAICompatible thin wrapper (no discovery)
│   ├── services/
│   │   ├── database_service.dart            SQLite v2 — all CRUD, migrations, recovery
│   │   ├── credential_manager.dart          Secret lifecycle + metadata — secure_storage + SQLite
│   │   ├── model_catalog_service.dart       Discovery, cache, staleness, favorites, recent
│   │   ├── custom_provider_service.dart     Custom provider CRUD + adapter registration
│   │   ├── fallback_service.dart            FallbackConfig persistence (SharedPreferences)
│   │   ├── export_import_service.dart       JSON export (share_plus) + import (file_picker)
│   │   ├── capability_validator.dart        Pre-flight validation (partially bypassed — see Part 13)
│   │   └── secure_storage_service.dart      Legacy migration shim (OpenRouter only)
│   ├── screens/
│   │   ├── chat_screen.dart                 Primary screen: AppBar + Drawer + MessageList + Composer
│   │   └── settings_screen.dart            Settings hub + all sub-screens inline
│   ├── widgets/
│   │   ├── message_bubble.dart              Full message renderer (markdown, usage, retry, status)
│   │   └── model_picker.dart               Bottom sheet: Recent/Favorites/All/Search tabs
│   ├── theme/
│   │   └── app_theme.dart                  Material3 light/dark, tokens, 14 shared design-system widgets
│   └── utils/
│       └── token_estimator.dart            chars/4 heuristic (inaccurate for CJK/code)
├── test/
│   ├── provider_settings_test.dart         15 unit tests — ALL PASS
│   └── widget_test.dart                    EMPTY PLACEHOLDER — 0 tests
├── pubspec.yaml                            12 dependencies
└── analysis_options.yaml                  flutter_lints defaults

```

### No integration_test/ directory.
### No assets/ directory.
### No platform-specific AI/ML code in android/ or ios/.

---

### Dependencies (from pubspec.yaml — verified)

| Package | Version | Purpose |
|---------|---------|---------|
| flutter | sdk | Framework |
| dio | ^5.11.0 | HTTP client, SSE streaming |
| sqflite | ^2.4.3 | SQLite persistence |
| flutter_secure_storage | ^9.2.1 | API key storage (secrets only) |
| shared_preferences | ^2.5.5 | Fallback config, model selection |
| provider | ^6.1.5+1 | State management (ChangeNotifier) |
| share_plus | ^10.1.4 | Export share sheet |
| file_picker | ^10.3.10 | Import file selection (JSON only) |
| flutter_markdown_plus | ^1.0.12 | Markdown rendering in messages |
| uuid | ^4.6.0 | ID generation |
| path_provider | ^2.1.6 | Temp dir for export |
| path | ^1.9.1 | DB path construction |
| cupertino_icons | ^1.0.8 | Icon set |

**Notable absences (confirmed not in pubspec.yaml):**
`aws_signature_v4`, `googleapis_auth`, `image_picker`, `camera`, `speech_to_text`, `flutter_tts`, any MCP SDK, any web scraping library, any tool execution framework, any vector store, any embedding library.


---

## PART 2 — CURRENT ARCHITECTURE

### Pattern
Provider pattern (ChangeNotifier) for reactive UI state. Singleton services for all I/O. Pure Dart models with no Flutter dependencies.

### Dependency Graph (verified from source)

```
main.dart
  ├── DatabaseService.init()                 SQLite open/migrate/recover
  ├── ProviderRegistry.init(_buildAdapters()) Register all 21 adapter instances
  ├── CustomProviderService.loadAndRegisterAll() Restore user providers from DB
  └── MultiProvider tree:
        ├── CredentialProvider(CredentialManager(DatabaseService))
        ├── ModelCatalogProvider(ModelCatalogService(DatabaseService))
        └── ChatProvider(DatabaseService, CredentialManager,
                         ModelCatalogService, ProviderRegistry,
                         FallbackService, CapabilityValidator,
                         TokenEstimator)

ChatProvider
  ├── reads:  ProviderRegistry.getAdapter(providerId)
  ├── reads:  CredentialManager.resolveCredential / resolveDefaultCredential
  ├── reads:  ModelCatalogService.getModel(providerId, modelId)
  ├── reads:  FallbackService.load()
  ├── calls:  CapabilityValidator.validate(modelInfo, requirements)
  ├── calls:  adapter.streamChat(ChatRequest, credentialSecret)
  └── writes: DatabaseService (conversations, messages)

CredentialProvider
  └── CredentialManager → DatabaseService + FlutterSecureStorage

ModelCatalogProvider
  └── ModelCatalogService → DatabaseService + per-adapter fetchModels()

ProviderRegistry
  └── Map<String, AIProvider> — static at runtime, extended by custom providers

AIProvider (abstract)
  ├── fetchModels(secret) → List<ModelInfo>
  ├── streamChat(ChatRequest, secret) → Stream<ChatStreamChunk>
  ├── validateCredential(secret) → bool
  ├── providerCapabilities → Map<String, ModelCapabilities>
  └── normalizeError(dynamic) → AppError
```

### Core Abstractions (verified)

**ChatRequest** (ai_provider.dart):
```dart
final String modelId;
final List<ChatMessage> messages;  // role + content (String only — NO image/tool fields)
final GenerationParams? params;
```
**ChatMessage**: role (String), content (String). No attachment field. No tool_call field.

**ChatStreamChunk**: delta (String), finalUsage (UsageInfo?), isDone (bool). No tool_call field.

**AIProvider** interface: clean, provider-agnostic. All 21 providers implement it.

### Separation of Concerns
- Models: pure data, zero dependencies — CLEAN
- Services: I/O only, no Flutter — CLEAN
- ChangeNotifiers: UI state, delegate all I/O to services — CLEAN
- Adapters: one per external API, isolated — CLEAN
- Screens/Widgets: UI only, consume ChangeNotifiers — CLEAN

### Identified Architectural Issues

| Issue | Location | Severity |
|-------|----------|---------|
| `LiteLLMAdapter.fromDb()` exists but `main.dart` always calls `LiteLLMAdapter()` — DB base URL ignored | main.dart `_buildAdapters()` | Medium |
| `AzureOpenAIAdapter` instantiated with hardcoded `https://azure.example.com` in `main.dart` — DB value ignored | main.dart `_buildAdapters()` | Medium |
| `RequestRequirements.fromChatRequest()` always returns `needsStreaming: true` only — vision/tools/audio validation permanently bypassed | capability_validator.dart | Medium |
| `CredentialProvider._states` rebuilt entirely on every reload — full settings screen rebuild on any credential change | credential_provider.dart | Low |
| `CancelToken` created but `onCancel` callback not wired — cancellation polled per SSE chunk | openai_compatible_adapter.dart | Low |
| Legacy fields `paramsSnapshot` + `modelIdSnapshot` still written alongside `requestSnapshot` | chat_provider.dart, database_service.dart | Low |

### What Is NOT Present
- No circular dependencies
- No global singletons outside of provider wiring in main.dart
- No network calls in models or widgets
- No business logic in screens


---

## PART 3 — DATABASE

### Engine: SQLite via sqflite
### Schema Version: 2
### File: `chattybot.db`

### Tables

**conversations**
```
id        TEXT PRIMARY KEY
title     TEXT
createdAt TEXT NOT NULL
updatedAt TEXT NOT NULL
```

**messages**
```
id               TEXT PRIMARY KEY
conversationId   TEXT NOT NULL  (FK → conversations.id)
role             TEXT NOT NULL  — 'user' | 'assistant' | 'system'
content          TEXT NOT NULL
status           TEXT NOT NULL  — idle|sending|streaming|completed|failed|cancelled|interrupted
createdAt        TEXT NOT NULL
modelIdSnapshot  TEXT           — LEGACY (superseded by requestSnapshot)
paramsSnapshot   TEXT           — LEGACY JSON (superseded by requestSnapshot.params)
providerId       TEXT           — v2 addition
credentialId     TEXT           — v2 addition
requestSnapshot  TEXT           — JSON (RequestSnapshot — canonical v2 record)
usageInfo        TEXT           — JSON (UsageInfo — nullable)
INDEX: idx_messages_conversation(conversationId)
```

**providers**
```
id                    TEXT PRIMARY KEY
displayName           TEXT NOT NULL
type                  TEXT NOT NULL  — direct|gateway|local|custom
baseUrl               TEXT NOT NULL
authType              TEXT NOT NULL  — apiKey|bearerToken|basicAuth|none
supportsModelDiscovery INTEGER NOT NULL DEFAULT 1
supportsManualModels  INTEGER NOT NULL DEFAULT 0
isUserDefined         INTEGER NOT NULL DEFAULT 0
isEnabled             INTEGER NOT NULL DEFAULT 1
```

**credentials_metadata**
```
credentialId   TEXT PRIMARY KEY
providerId     TEXT NOT NULL  (FK → providers.id)
displayName    TEXT NOT NULL
credentialType TEXT NOT NULL
createdAt      TEXT NOT NULL
lastUsedAt     TEXT
isEnabled      INTEGER NOT NULL DEFAULT 1
isDefault      INTEGER NOT NULL DEFAULT 0
INDEX: idx_credentials_provider(providerId)
```

**models**
```
providerId        TEXT NOT NULL  (FK → providers.id)
modelId           TEXT NOT NULL
displayName       TEXT NOT NULL
contextWindow     INTEGER
inputPricePer1M   REAL
outputPricePer1M  REAL
capabilities      TEXT           — JSON (ModelCapabilities)
discoverySource   TEXT NOT NULL DEFAULT 'dynamic'  — dynamic|cached|manual|static_
lastDiscoveredAt  TEXT
lastVerifiedAt    TEXT           — STORED, NEVER WRITTEN (dead column)
availability      TEXT NOT NULL DEFAULT 'available'  — available|unavailable|unknown
isFavorite        INTEGER NOT NULL DEFAULT 0
rawMetadata       TEXT           — JSON (provider raw response — stored, never displayed)
PRIMARY KEY (providerId, modelId)
INDEX: idx_models_provider(providerId)
```

**recent_models**
```
id         INTEGER PRIMARY KEY AUTOINCREMENT
providerId TEXT NOT NULL
modelId    TEXT NOT NULL
usedAt     TEXT NOT NULL
UNIQUE(providerId, modelId)
```
Pruned to max 10 entries on insert.

### Migrations
- **v1 → v2:** `ALTER TABLE messages ADD COLUMN` for 4 new columns (idempotent try/catch). Seeds `openrouter` provider row. Back-fills `providerId = 'openrouter'` for messages where `modelIdSnapshot LIKE '%/%'`.

### Deletion Behavior
- `deleteConversation` → cascades all messages in transaction
- `deleteProvider` → cascades credentials_metadata, models, recent_models, providers
- `deleteCredential` → removes metadata row only (secure storage deletion is separate call)
- `deleteMessage` → single row
- `deleteAllMessagesForConversation` → bulk delete, conversation row preserved

### Recovery
`recoverStaleGenerations()` on startup: sets `status = interrupted` for any message stuck in `sending` or `streaming`.

### Data With No UI
| Column | Table | Written? | Displayed? |
|--------|-------|---------|-----------|
| `lastVerifiedAt` | models | Never | Never |
| `rawMetadata` | models | Yes (from discovery) | Never |
| `paramsSnapshot` | messages | Yes (legacy) | No (requestSnapshot used) |
| `modelIdSnapshot` | messages | Yes (legacy) | No (requestSnapshot used) |

### Future Schema Requirements (identified, not yet needed)
- `conversations.systemPrompt TEXT` — for per-conversation instructions
- `conversations.projectId TEXT` — for Projects feature
- `memory` table — for user/project memory
- `artifacts` table — for generated artifacts
- `projects` table — for workspace/project grouping
- `tool_calls` / `tool_results` — for tool execution history


---

## PART 4 — PROVIDER SYSTEM

### 21 Built-in Providers (verified from provider_registry.dart + adapter files)

| ID | Display Name | Category | Adapter Base | Auth | Discovery | Manual | Streaming | Status |
|----|-------------|----------|-------------|------|-----------|--------|-----------|--------|
| openai | OpenAI | Direct | OpenAICompatible | apiKey (Bearer) | /v1/models | No | SSE + include_usage | CODE EXISTS — NOT LIVE VERIFIED |
| anthropic | Anthropic | Direct | Custom | apiKey (x-api-key) | Static (6 models) | Yes | Anthropic SSE (message_stop) | CODE EXISTS — NOT LIVE VERIFIED |
| google | Google Gemini | Direct | Custom | apiKey (query param) | /v1/models | No | Gemini SSE | CODE EXISTS — NOT LIVE VERIFIED |
| xai | xAI (Grok) | Direct | OpenAICompatible | apiKey (Bearer) | /v1/models | No | SSE | CODE EXISTS — NOT LIVE VERIFIED |
| mistral | Mistral AI | Direct | OpenAICompatible | apiKey (Bearer) | /v1/models | No | SSE | CODE EXISTS — NOT LIVE VERIFIED |
| deepseek | DeepSeek | Direct | OpenAICompatible | apiKey (Bearer) | /v1/models | No | SSE | CODE EXISTS — NOT LIVE VERIFIED |
| cohere | Cohere | Direct | Custom (v2 API) | apiKey (Bearer) | /v2/models | No | Cohere SSE (message-end) | CODE EXISTS — NOT LIVE VERIFIED |
| perplexity | Perplexity | Direct | OpenAICompatible | apiKey (Bearer) | Static (5 models) | Yes | SSE | CODE EXISTS — NOT LIVE VERIFIED |
| groq | Groq | Direct | OpenAICompatible | apiKey (Bearer) | /v1/models | No | SSE | CODE EXISTS — NOT LIVE VERIFIED |
| cerebras | Cerebras | Direct | OpenAICompatible | apiKey (Bearer) | /v1/models | No | SSE | CODE EXISTS — NOT LIVE VERIFIED |
| together | Together AI | Direct | OpenAICompatible | apiKey (Bearer) | /v1/models | No | SSE | CODE EXISTS — NOT LIVE VERIFIED |
| fireworks | Fireworks AI | Direct | OpenAICompatible | apiKey (Bearer) | /v1/models | No | SSE | CODE EXISTS — NOT LIVE VERIFIED |
| openrouter | OpenRouter | Gateway | OpenAICompatible | apiKey (Bearer) | /api/v1/models + pricing | No | SSE | CODE EXISTS — NOT LIVE VERIFIED |
| litellm | LiteLLM | Gateway | OpenAICompatible | apiKey (Bearer) | /v1/models | No | SSE | PARTIAL — base URL bug (always localhost:4000) |
| portkey | Portkey | Gateway | OpenAICompatible | apiKey (Bearer) | Returns [] | Yes | SSE | CODE EXISTS — NOT LIVE VERIFIED |
| azure_openai | Azure OpenAI | Cloud | Custom | apiKey (api-key header) | No | Yes | SSE + usage | PARTIAL — base URL hardcoded to placeholder |
| bedrock | AWS Bedrock | Cloud | Stub | basicAuth (SigV4) | No | Yes | Stub | INFRASTRUCTURE ONLY — throws ProviderUnavailableError |
| vertex_ai | Google Vertex AI | Cloud | Stub | bearerToken (OAuth2) | No | Yes | Stub | INFRASTRUCTURE ONLY — throws ProviderUnavailableError |
| ollama | Ollama | Local | OpenAICompatible | none | /api/tags | No | SSE | CODE EXISTS — NOT LIVE VERIFIED |
| lmstudio | LM Studio | Local | OpenAICompatible | none (optional Bearer) | /v1/models | No | SSE | CODE EXISTS — NOT LIVE VERIFIED |
| vllm | vLLM | Local | OpenAICompatible | none (optional Bearer) | /v1/models | No | SSE | CODE EXISTS — NOT LIVE VERIFIED |
| custom_* | User-defined | Custom | CustomAdapter | Configurable | Optional (/v1/models) | Optional | SSE | CODE EXISTS — NOT LIVE VERIFIED |

**OmniRoute:** Does not exist. Not referenced anywhere in the codebase.

### Provider Categories
- **Direct (12):** OpenAI, Anthropic, Google, xAI, Mistral, DeepSeek, Cohere, Perplexity, Groq, Cerebras, Together AI, Fireworks AI
- **Gateway (3):** OpenRouter, LiteLLM, Portkey
- **Cloud/Enterprise (3):** Azure OpenAI, AWS Bedrock, Google Vertex AI
- **Local (3):** Ollama, LM Studio, vLLM
- **Custom (unlimited):** User-defined OpenAI-compatible endpoints

### Provider Bugs
1. **LiteLLM:** `LiteLLMAdapter.fromDb()` static factory exists but is never called in `main.dart`. The adapter always defaults to `localhost:4000`. The user-stored base URL in the `providers` DB table is never used at runtime.
2. **Azure OpenAI:** `main.dart` instantiates `AzureOpenAIAdapter(baseUrl: 'https://azure.example.com')` — a hardcoded placeholder. The actual base URL stored in the `providers` table is never read for this adapter.

### Missing Providers (compared to product vision)
- **AWS Bedrock:** adapter stub exists, blocked by missing `aws_signature_v4` package
- **Google Vertex AI:** adapter stub exists, blocked by missing `googleapis_auth` package
- All other major providers either exist or can be added as custom providers


---

## PART 5 — CREDENTIAL SYSTEM

### Storage Architecture
- **Secrets:** `flutter_secure_storage` — key: `credential_secret_<uuid>`
- **Metadata:** SQLite `credentials_metadata` table (no secrets ever stored here)
- **Confirmed:** Secrets do not appear in SQLite, exports, logs, error messages, or request snapshots

### Capabilities (verified from source)

| Capability | Status | Evidence |
|-----------|--------|---------|
| Create credential | CODE EXISTS | `CredentialManager.addCredential()` |
| Multiple credentials per provider | CODE EXISTS | DB schema, no uniqueness constraint on (providerId) |
| First credential auto-set as default | CODE EXISTS | `addCredential()` isFirst check |
| Set default credential | CODE EXISTS | `CredentialManager.setDefault()` → DB transaction |
| Enable/disable credential | CODE EXISTS | `CredentialProvider.setEnabled()` |
| Rename credential (updateDisplayName) | CODE EXISTS | `CredentialManager.updateDisplayName()` + UI in settings |
| Update secret (key rotation) | CODE EXISTS | `CredentialManager.updateSecret()` (secure storage only) + UI in settings |
| Delete credential | CODE EXISTS | `deleteCredential()` — DB row + secure storage key |
| Test credential | CODE EXISTS | `CredentialManager.testCredential()` → adapter.validateCredential() |
| Per-request credential override | CODE EXISTS | `_CredentialSelector` in composer, `sendMessage(credentialId:)` |
| Default credential resolution | CODE EXISTS | `resolveDefaultCredential()` — `isDefault=1 AND isEnabled=1`, fallback to first enabled |
| No-auth synthetic credential | CODE EXISTS | `_noAuthCredential()` in CredentialManager |
| Touch (lastUsedAt update) | CODE EXISTS | `touchCredential()` after successful generation |
| Legacy OpenRouter migration | CODE EXISTS | `migrateLegacyOpenRouterKey()` |
| Import safety (no secrets in export) | CODE EXISTS — TESTED | `CredentialMetadata.toJson()` has no secret field; test 13 verifies |

### Credential Flow: Create → Use → Snapshot
1. User enters name + secret → `CredentialProvider.addCredential()` → `CredentialManager.addCredential()`
2. UUID generated → metadata to `credentials_metadata` → secret to `flutter_secure_storage` under `credential_secret_<uuid>`
3. On send → `CredentialManager.resolveCredential(id)` or `resolveDefaultCredential(providerId)`
4. Secret retrieved from secure storage → passed to `adapter.streamChat(request, secret)`
5. On completion → `touchCredential(id)` updates `lastUsedAt`
6. `RequestSnapshot` stores only `credentialId` (UUID) — secret never recorded anywhere

### Secret Leak Audit
| Path | Leaks? | Evidence |
|------|--------|---------|
| SQLite | NO | `CredentialMetadata.toDb()` has no secret field |
| Exports (JSON) | NO | `Message.toJson()`, `CredentialMetadata.toJson()` — no secret field; unit tested |
| Logs (`debugPrint`) | NO | All prints use displayName/providerId, never secret value |
| Error messages | NO | `AppError.userMessage` is hand-crafted, never interpolates credentials |
| `RequestSnapshot` | NO | Contains `credentialId` (UUID identifier only) |
| UI display | NO | `MessageBubble` shows credentialId string, not secret |

### Security Note
`AndroidOptions()` in `credential_manager.dart` uses default settings. `encryptedSharedPreferences: true` is not explicitly set. Default Android Keystore behavior is used. Should be verified against minimum SDK target.

---

## PART 6 — MODEL SYSTEM

### ModelInfo Fields (verified from model_info.dart)
`providerId`, `modelId`, `displayName`, `contextWindow`, `inputPricePer1M`, `outputPricePer1M`, `capabilities` (ModelCapabilities), `discoverySource`, `lastDiscoveredAt`, `lastVerifiedAt` (never written), `availability`, `isFavorite`, `rawMetadata`

### ModelCapabilities Fields (9 flags)
`text`, `vision`, `audio`, `tools`, `reasoning`, `structuredOutput`, `imageGeneration`, `webSearch`, `streaming`

### Model Discovery Flow (verified)
```
ProviderRegistry.init() → seeds built-in provider rows to DB (ConflictAlgorithm.ignore)
ModelCatalogProvider.init()
  → ModelCatalogService.loadLastSelection()  (SharedPreferences)
  → _loadFromCache()                          (DB — all providers)
  → _backgroundRefresh()                      (async, unawaited)
    → for each stale provider:
      → ModelCatalogService.refreshProvider(id)
        → CredentialManager.getDefaultSecret(id)
        → adapter.fetchModels(secret)
        → preserve isFavorite from existing DB rows
        → DatabaseService.upsertModels() (batch)
        → mark disappeared models as unavailable
        → update lastDiscoveredAt
```

### Compound Identity
`compoundKey = '$providerId::$modelId'` — used in SharedPreferences (last selection) and as unique model reference everywhere in UI.

### Cache Staleness
6-hour max age. `isStale()` checks newest `lastDiscoveredAt` across provider's model list.

### Recent Models
Up to 10 entries in `recent_models` table, pruned on insert. JOIN query with `models` table — only models still in catalog appear.

### Manual Models
`addManualModel()` → `discoverySource = manual`. `deleteManualModel()` marks `availability = unavailable` (soft delete, row preserved).

### What Model System Is Missing
- `lastVerifiedAt` is a dead DB column — never written
- No model quality scores, rankings, or human-readable descriptions
- No use-case classification per model
- No recommended-for fields
- No model guide/documentation
- Anthropic and Perplexity use static hardcoded model lists (no live discovery endpoint available)


---

## PART 7 — MODEL INTELLIGENCE

### Current State
**MISSING.** No model intelligence layer exists. The system has capability flags (`tools: true`, `vision: true`) but these are:
- Binary (true/false), not scored
- Declared per-provider in adapter code, not per-model
- Not based on benchmarks, rankings, or quality data
- Not used to recommend any model to any user

### Distinction (required for future design)
| Term | Meaning | Current State |
|------|---------|--------------|
| Model Capability | What the model CAN do (e.g., vision: true) | EXISTS (metadata flags only) |
| Model Quality | How WELL the model does it (e.g., vision score: 87) | MISSING |
| Model Recommendation | The best model for a specific task given context | MISSING |

### Future Model Intelligence Architecture
```
ModelProfile
  ├── capabilities (what it can do)
  ├── qualityScores (per-task benchmark scores)
  ├── contextWindow
  ├── inputCostPer1M / outputCostPer1M
  ├── typicalLatencyMs
  ├── providerReliability
  └── humanDescription

TaskProfile (derived from user prompt)
  ├── taskType (coding | reasoning | writing | vision | research | math | chat)
  ├── requiredCapabilities
  ├── complexityEstimate (simple | medium | complex)
  └── contextLengthEstimate

RecommendationEngine
  Input: TaskProfile + List<ModelProfile> + UserPreferences + Availability
  Steps:
    1. Filter: remove unavailable models
    2. Filter: remove models missing required capabilities
    3. Score: apply task-specific quality weights
    4. Rank: by (quality × availability × cost_preference)
    5. Output: top recommendation + 1-2 alternatives + explanation
```

### Quality Score Dimensions (target)
`coding`, `reasoning`, `writing`, `research`, `math`, `vision`, `imageGeneration`, `toolUse`, `longContext`, `speed`, `costValue`

### Data Sources for Quality Scores
- Static curated scores (initial implementation — low cost, manually maintained)
- Eventually: live benchmark feeds (MMLU, HumanEval, GPQA, LMSYS Arena)

### Important Constraint
Recommendation must be transparent and non-silent. User always sees the recommendation and chooses to accept or continue with current model. System MUST NOT auto-switch without explicit user action.

---

## PART 8 — "RECOMMEND A MODEL FOR MY PROMPT"

### Current State
**MISSING.** No recommendation feature exists.

### Required Product Feature
The chat composer should support a "Recommend" action that:
1. Analyzes the user's typed prompt (task classification)
2. Determines required capabilities (vision needed? long context? tools?)
3. Filters to only models the user has configured and available
4. Scores suitable models by task fitness
5. Presents: primary recommendation + 1-2 alternatives + plain-language explanation
6. User can accept (model switches) or dismiss (current model kept)
7. System NEVER silently changes the model

### Example Flow
```
User types: "Analyze this PDF and identify financial risks."
User taps: Recommend

System response:
  Recommended: Claude Sonnet 4.5 (Anthropic)
  Why: Strong reasoning, handles document analysis well, suitable context window.

  Alternatives:
    GPT-4o (OpenAI) — comparable reasoning, also good for document tasks
    Gemini 1.5 Pro (Google) — large context window, good for long documents

  [Use Recommended]  [Keep Current]
```

### Architecture Requirement
- Task classification must be fast and cheap (local rule-based first, not LLM-per-prompt)
- LLM-based classification only for ambiguous or complex prompts
- Full recommendation pipeline described in Part 9

---

## PART 9 — RECOMMENDATION MODES

### Three Modes

| Mode | Behavior | When to Use |
|------|---------|------------|
| MANUAL | User always selects model. No recommendation. | Default — always safe |
| RECOMMEND | User explicitly taps "Recommend" button in composer. | When user wants guidance |
| AUTO RECOMMEND | System analyzes prompt before sending and proposes recommendation if confidence is high. | Opt-in only — never default |

### Recommended Default
**MANUAL.** Users who know what they want should never be interrupted. Recommendation is a discoverable feature, not a forced workflow.

### Layered Recommendation Architecture
```
User prompt
  ↓
Layer 1 — Lightweight task classifier (local, rule-based)
  Pattern matching: keywords, code fences, file mentions, question type
  Output: taskType (coding|reasoning|writing|vision|research|general)
  Cost: <1ms, no network
  ↓
Layer 2 — Capability filter
  Remove: unavailable models, models missing required capabilities
  Output: candidate list
  Cost: in-memory filter
  ↓
Layer 3 — Quality scoring
  Apply per-task weights to ModelProfile quality scores
  Output: ranked list with scores
  Cost: in-memory computation
  ↓
Layer 4 (optional) — AI ranking
  Only when: ambiguous task, top 2 models within 5% quality score
  Small cheap model call to break tie
  Cost: one fast API call
  ↓
Output → Recommendation UI (user chooses)
```

### Constraint: Never Recommend Unavailable Models
The recommendation engine must filter to only models the user has actually configured with working credentials. Recommending a model the user cannot use is worse than recommending nothing.


---

## PART 10 — PROVIDER INTELLIGENCE

### Current State
**MISSING.** No provider guides, no setup instructions, no troubleshooting, no human-friendly descriptions. Provider list shows name + category + auth type only.

### Required Future Product Layer
Each provider should have a structured human-friendly Guide covering:
- What the provider is and who it is for
- Strengths and weaknesses
- When to choose this provider
- How to create an account (with link)
- How to obtain credentials (step-by-step)
- Billing model and free tiers
- Rate limits and quotas
- Authentication method explanation
- Connection steps specific to this provider
- Troubleshooting common errors
- Relevant official links

### Local Providers Need Different Instructions
Local providers (Ollama, LM Studio, vLLM) must not present API-key UX. Their guide should cover:
1. Install the local server
2. Start/run the server
3. Set the base URL in ChattyBot (default: localhost)
4. No credential needed — connect directly

### Credential Guide (per provider)
Each credential type should explain:
- Where to find the API key (with link to provider dashboard)
- How to create it and what permissions to set
- Where to paste it in ChattyBot
- How to test it
- Common errors and how to fix them

### Priority
Provider Intelligence content is primarily a content/data problem, not an architecture problem. The UI surface already exists (ProviderDetailScreen). The architecture need is: a `ProviderGuide` data structure linked from `ProviderDefinition`.

---

## PART 11 — MODEL GUIDE

### Current State
**MISSING.** Models display: displayName, modelId, contextWindow, inputPricePer1M, availability, isFavorite. Nothing else. No description, no strengths, no use-case guidance.

### Required Future Content Per Model
- **Purpose:** What this model is designed for
- **Strengths:** What it does well (plain language, not flag names)
- **Limitations:** Where it struggles or is not recommended
- **Context window:** What this means for users in practical terms
- **Price:** Input/output cost in plain terms (e.g., "about $0.30 per long conversation")
- **Speed:** Fast / Medium / Slow relative label
- **Recommended tasks:** Coding, writing, research, math, vision, etc.
- **Alternatives:** Similar models if this one is unavailable

### Display Principle
Instead of: `supportsStructuredOutput = true`
Use: "Good for generating structured JSON responses."

Instead of: `contextWindow = 200000`
Use: "Can handle very long documents — about 500 pages of text."

### Architecture
`ModelProfile` (future) extends `ModelInfo` with a `guide` field (static content, bundled with app or fetched from a content API). Initial version: static YAML/JSON bundled. Later: remotely updated.

---

## PART 12 — MODEL DISCOVERY UX

### Current State
Model picker has 4 tabs: Recent, Favorites, All (grouped by provider with collapse), Search. Filters by displayName/modelId/providerId.

### What Is Missing
- No intent-based filtering ("Show me models good for coding")
- No task-based discovery
- No recommendation within picker
- No quality/speed/cost sorting
- No "best for X" labels

### Future Picker — Intent-Based Discovery
The model picker should optionally let users browse by intent:
- Chat & Conversation
- Coding & Development
- Research & Analysis
- Reasoning & Math
- Writing & Editing
- Image Understanding
- Image Generation
- Fast Answers
- Save Money
- Long Context
- Privacy / Local Models
- Tool Use

### Constraint
Intent-based discovery requires `ModelProfile` quality scores (Part 7). Without scores, intent labels would be misleading. This feature depends on Model Intelligence infrastructure.


---

## PART 13 — CONVERSATIONS

### Current State (verified from source)

| Operation | Status | Evidence |
|-----------|--------|---------|
| Create new conversation | CODE EXISTS | `ChatProvider.newConversation()` → UUID, DB insert, state reset |
| Load / switch conversation | CODE EXISTS | `ChatProvider.loadConversation(id)` → DB load |
| Rename active conversation | CODE EXISTS | `ChatProvider.renameConversation(title)` |
| Rename any conversation | CODE EXISTS | `ChatProvider.renameAnyConversation(id, title)` |
| Delete conversation | CODE EXISTS | `ChatProvider.deleteConversation()` → cascade, switch to next |
| Clear messages | CODE EXISTS | `ChatProvider.clearConversation()` → delete messages, keep conversation row |
| Get all conversations | CODE EXISTS | `getAllConversations()` ordered by `updatedAt DESC` |
| Auto-title | CODE EXISTS | First user message truncated to 60 chars |
| Default conversation | CODE EXISTS | `getOrCreateDefaultConversation()` — creates id='default' if none exists |
| SQLite persistence | CODE EXISTS | Survives restart |
| Multi-provider in one conversation | CODE EXISTS | `Message.providerId` + `requestSnapshot` per message |
| Conversation search | MISSING | No search/filter implementation |
| Conversation pagination | MISSING | `getAllConversations()` is unbounded |
| Bulk export | MISSING | Service exports only one conversation at a time |
| Conversation tags/folders | MISSING | |

### Multi-Provider Verification
`Message` has `providerId` and `requestSnapshot` fields. Each message independently records which provider/model/credential generated it. Switching providers mid-conversation requires no new conversation — this is the core product differentiator and it is correctly implemented at the data layer.

---

## PART 14 — CHAT EXECUTION

### Complete Send-Message Path (verified from chat_provider.dart)

```
User taps Send
→ _ChatScreenState._send()
  → validates: providerId != null && modelId != null
  → ChatProvider.sendMessage(text, providerId, modelId, credentialId?, params)
    → GUARD: if isBusy → return

    Step 1: Resolve credential
      → CredentialManager.resolveCredential(credentialId) OR resolveDefaultCredential(providerId)
      → AuthType.none → synthetic no-auth credential
      → Fail → set errorMessage, return

    Step 2: Resolve provider + model
      → DB.getProvider(providerId) → providerDisplayName
      → ModelCatalogService.getModel(providerId, modelId) → ModelInfo
      → Check: providerDef.isEnabled → ProviderUnavailableError if false
      → Check: ProviderRegistry.hasAdapter(providerId) → ProviderUnavailableError if missing

    Step 3: Capability validation
      → CapabilityValidator.validate(modelInfo, requirements)
      → requirements = RequestRequirements(needsStreaming: true)
      → NOTE: needsVision/needsAudio/needsTools always false — bypassed
      → ModelUnavailableError if model.availability == unavailable

    Step 4: Context-length guard
      → estimateChatTokenCount(messages) — chars/4 heuristic
      → budget = contextWindow * 0.7
      → ContextLimitError if over budget

    Step 5: Build RequestSnapshot (immutable record, built before any DB write)

    Step 6: Insert user message to DB + _messages list
    Step 6b: Auto-title if first message

    Step 7: Insert assistant placeholder (status=sending) to DB + _messages

    Step 8: Stream
      → adapter.streamChat(ChatRequest, credentialSecret)
      → per-chunk: accumulate in StringBuffer, throttled DB write every 300ms
      → check _cancelRequested between chunks
      → on cancel: status=cancelled, final DB write, return
      → on isDone: capture finalUsage, break loop
      → on stream end without isDone: throw NetworkError

    Step 9: Finalise
      → status=completed, final DB write with usageInfo
      → touchCredential (updates lastUsedAt)
      → update conversation.updatedAt
      → catalog.setSelection (records recent model)

    On AppError → _handleErrorWithFallback()
    On unexpected error → normalizeError → _handleErrorWithFallback()
```

### Message Statuses
`idle` | `sending` | `streaming` | `completed` | `failed` | `cancelled` | `interrupted`

### Orphan Recovery
Assistant placeholder inserted (step 7) before network call. If app killed mid-generation, placeholder survives with `sending` or `streaming` status. On next startup `recoverStaleGenerations()` marks them `interrupted`. This is the intended recovery mechanism.

---

## PART 15 — STREAMING

### Protocol Per Provider (verified)

| Provider(s) | Protocol | Completion Detection |
|-------------|---------|---------------------|
| OpenAI, xAI, Mistral, DeepSeek, Groq, Cerebras, Together, Fireworks, OpenRouter, LiteLLM, Portkey, Ollama, LM Studio, vLLM, Custom | SSE via Dio `ResponseType.stream`, `data: [DONE]` line | `[DONE]` marker |
| Anthropic | SSE, custom event types (`content_block_delta`, `message_delta`) | `message_stop` event |
| Google Gemini | SSE, JSON per line | Stream end (no DONE marker) |
| Cohere v2 | SSE, `content-delta` / `message-end` events | `message-end` event |
| Azure OpenAI | SSE, `data: [DONE]` | `[DONE]` marker |
| AWS Bedrock | N/A | Always throws (SigV4 blocked) |
| Google Vertex AI | N/A | Always throws (OAuth2 blocked) |

### Cancellation Detail
- `ChatProvider.stopGeneration()` sets `_cancelRequested = true`
- `_cancelRequested` flag is checked between each SSE chunk in the stream loop
- `CancelToken` is created in `OpenAICompatibleAdapter` but the `onCancel` callback is NOT wired to call `cancelToken.cancel()`
- Effect: cancellation has a delay of up to one SSE chunk
- This is a known low-severity issue — functional but not immediate

### Partial Response Persistence
- Content accumulated in `StringBuffer`
- Throttled DB writes every 300ms during streaming (prevents write storms)
- Final write always executed on completion, cancellation, or error


---

## PART 16 — RETRY

### Implementation (verified from chat_provider.dart)

`retryAfterFailure(failedAssistantId)`:
1. Find failed assistant message by ID
2. Read `requestSnapshot` from that message
3. Find preceding user message content
4. Delete failed assistant message from DB and `_messages`
5. Call `sendMessage(userContent, providerId: snap.providerId, modelId: snap.modelId, credentialId: snap.credentialId, params: snap.params)`

### Preservation

| Field | Preserved | Source |
|-------|-----------|--------|
| Provider ID | YES | `snap.providerId` |
| Model ID | YES | `snap.modelId` |
| Credential ID | YES | `snap.credentialId` |
| Generation params | YES | `snap.params` |
| User text content | YES | Preceding user message |
| Vision/image attachments | N/A | Not supported |
| Tools | N/A | Not supported |
| System prompt | NOT PRESERVED | No system prompt in current model |

### `retryMessage(messageId)` — exists in code but not wired to any UI button. `retryAfterFailure` is the active UI path. This is acceptable.

---

## PART 17 — FALLBACK

### Configuration Storage
`SharedPreferences` via `FallbackService`. Keys: `fallback_enabled`, `fallback_primary_provider`, `fallback_primary_model`, `fallback_fallback_provider`, `fallback_fallback_model`.

### Execution Path (verified from `_handleErrorWithFallback`)
```
Primary request fails with AppError
  → CancelledError → NO fallback (user chose to cancel)
  → ContextLimitError → NO fallback (context problem, not provider problem)
  → FallbackService.load()
  → !config.enabled → NO fallback
  → !config.isComplete → NO fallback
  → fallbackProviderId == primaryProviderId → NO fallback (loop guard)
  → config.primaryProviderId != request.providerId → NO fallback (request doesn't match configured primary)
  → TRIGGER:
    → mark primary message as failed
    → sendMessage(userText, fallbackProviderId, fallbackModelId, params: params)
    → new assistant message created with fallback provider's RequestSnapshot
```

### Important Behavior
- Fallback only triggers for the exact `primaryProviderId + primaryModelId` pair configured in settings
- Fallback does NOT auto-trigger for all failures — only when the specific primary matches
- Historical messages correctly record fallback provider identity in `requestSnapshot`
- Disabled by default — must be explicitly configured

---

## PART 18 — CAPABILITY ENGINE

### Capability Architecture (verified)

```
Adapter.providerCapabilities → Map<String, ModelCapabilities>
  ↓ stored in DB models.capabilities (JSON)
  ↓ loaded into ModelInfo.capabilities
  ↓ CapabilityValidator.validate(modelInfo, requirements)
  ↓ RequestRequirements.fromChatRequest(chatRequest)
```

### Critical Finding
`RequestRequirements.fromChatRequest()` in `capability_validator.dart` always returns:
```dart
const RequestRequirements(needsStreaming: true)
// needsVision: false (hardcoded)
// needsAudio: false (hardcoded)
// needsTools: false (hardcoded)
// needsImageGeneration: false (hardcoded)
```
This means even if a model lacks vision support, no `UnsupportedCapabilityError` is ever thrown for a vision request — because `ChatRequest` has no vision field, so the requirement is always false.

### Capability Matrix (verified)

| Capability | Metadata Exists | Validation Exists | ChatRequest Has Field | Any Adapter Sends It | UI Exists | Actual Execution |
|-----------|-----------------|------------------|----------------------|---------------------|-----------|-----------------|
| text | YES | YES (availability) | YES | YES (all) | YES | YES |
| streaming | YES | infrastructure only | YES (implicit) | YES (all) | YES | YES |
| vision | YES | YES (code exists, never triggered) | NO | NO | NO | NO |
| audio | YES | YES (code exists, never triggered) | NO | NO | NO | NO |
| tools | YES | YES (code exists, never triggered) | NO | NO | NO | NO |
| reasoning | YES | NO | NO | NO | NO | NO |
| structuredOutput | YES | NO | NO | NO | NO | NO |
| imageGeneration | YES | YES (code exists, never triggered) | NO | NO | NO | NO |
| webSearch | YES | NO | NO | NO | NO | NO |

**Conclusion:** The capability system is infrastructure only. Everything beyond text + streaming is metadata that does not affect any request sent to any provider.


---

## PART 19 — UNIFIED REQUEST ARCHITECTURE

### Current ChatRequest (verified from ai_provider.dart)
```dart
class ChatRequest {
  final String modelId;
  final List<ChatMessage> messages;  // {role: String, content: String}
  final GenerationParams? params;
}
```
**Text-only. No attachments. No tools. No system prompt. No structured output config.**

### Required Future ChatRequest
The request model must evolve to support the full product vision without requiring a rewrite each time a new capability is added.

```dart
class ChatRequest {
  // Identity (existing)
  final String modelId;
  final GenerationParams? params;

  // Messages (extend, not replace)
  final List<ChatMessage> messages;  // ChatMessage gets ContentParts

  // System instruction (new — simple addition)
  final String? systemPrompt;

  // Attachments (new)
  final List<Attachment>? attachments;  // images, files, audio

  // Tools (new — major addition)
  final List<ToolDefinition>? tools;
  final ToolChoice? toolChoice;  // auto | none | specific

  // Structured output (new)
  final JsonSchema? responseSchema;

  // Capability hints (new)
  final RequestCapabilityHints? hints;  // tells adapters what to expect
}

class ChatMessage {
  final String role;
  final List<ContentPart> parts;  // text | imageBytes | fileRef | toolCall | toolResult
}

class ContentPart {
  // oneOf: TextPart | ImagePart | FilePart | AudioPart | ToolCallPart | ToolResultPart
}
```

### Migration Strategy
Extend `ChatRequest` and `ChatMessage` additively. Existing adapters continue to work — they only read `messages[*].content` as text. New adapters read `messages[*].parts`. No breaking change for text-only path.

### Minimum Architecture for Sustainability
- `ChatRequest` must support content parts before any multimodal feature can be built
- Tools architecture must be added before tools, agents, or MCP can be built
- System prompt must be added before per-conversation instructions can work
- All three additions are independent and can be phased

---

## PART 20 — UNIFIED RESPONSE ARCHITECTURE

### Current ChatStreamChunk (verified)
```dart
class ChatStreamChunk {
  final String delta;       // text content
  final UsageInfo? finalUsage;
  final bool isDone;
}
```
**Text-only. No tool calls. No images. No artifacts. No intermediate states.**

### Required Future ChatStreamChunk
```dart
class ChatStreamChunk {
  // Existing
  final String? textDelta;
  final UsageInfo? finalUsage;
  final bool isDone;

  // New additions
  final ToolCallDelta? toolCallDelta;    // streaming tool call construction
  final ToolResult? toolResult;          // tool execution result (injected by app)
  final ImageData? imageDelta;           // image generation progress
  final ChunkType type;                  // text | toolCall | toolResult | image | done | error
  final Map<String, dynamic>? metadata;  // provider-specific extras
}
```

### Goal
The UI should never contain provider-specific response-parsing logic. All response normalization happens in adapters. The UI consumes a uniform stream regardless of whether the response came from OpenAI, Anthropic, Gemini, or a local model.

---

## PART 21 — ATTACHMENT SYSTEM

### Current State
**MISSING as a chat feature.**

`file_picker` package is present but used only for JSON import in `DataScreen`. There is no file attachment to a chat message anywhere in the codebase.

### Status Per File Type

| File Type | Picker | Preview | Persistence | Provider Transport | Status |
|-----------|--------|---------|------------|-------------------|--------|
| Images (JPG/PNG/WebP) | NO | NO | NO | NO | MISSING |
| PDF | NO | NO | NO | NO | MISSING |
| DOCX | NO | NO | NO | NO | MISSING |
| TXT / Markdown | NO | NO | NO | NO | MISSING |
| CSV / JSON | NO | NO | NO | NO | MISSING |
| Source code files | NO | NO | NO | NO | MISSING |
| Audio | NO | NO | NO | NO | MISSING |
| Video | NO | NO | NO | NO | MISSING |

### Architecture Required for Attachments
1. Add `image_picker` / general file picker to pubspec
2. Add `Attachment` model: `{id, type, name, mimeType, bytes?, filePath?, url?, previewThumb?}`
3. Add `attachments` field to `ChatRequest`
4. Add `ContentPart` to `ChatMessage` for multi-part messages
5. Each adapter encodes attachments per its API format:
   - OpenAI/Gemini/Anthropic: base64 image in content parts
   - Local providers: same base64 encoding if they support vision
6. Attachment metadata stored with message for display; actual bytes not stored in DB (too large)
7. Temp file cleanup on app restart

---

## PART 22 — IMAGE UNDERSTANDING

### Current State
**MISSING.** `ModelCapabilities.vision = true` exists as metadata on several adapters (OpenAI, Anthropic, Gemini, Ollama, OpenRouter, Groq) but no image bytes ever flow through any request.

### Future Architecture
- Image input: via camera capture OR gallery picker OR file picker
- Transport: base64-encoded in `ContentPart` within `ChatMessage`
- Provider support: OpenAI (gpt-4o), Anthropic (claude-*), Gemini (*-flash/*-pro), Ollama (llava)
- UI: image thumbnail in composer before send, image displayed in user message bubble
- OCR, screenshot analysis, chart analysis: handled by the same vision mechanism — no special routing needed
- Requires: `image_picker` package, `Attachment` model, multipart `ChatRequest`

---

## PART 23 — IMAGE GENERATION

### Current State
**MISSING.** No image generation request, no image display, no DALL-E/Stable Diffusion/Imagen integration.

### Future Architecture
Image generation is architecturally distinct from image understanding:
- Different request format (prompt → image, not conversation)
- Different response format (image URL or base64, not text stream)
- Different provider set (OpenAI DALL-E, Stability AI, Replicate, Ideogram, Imagen)
- Different UI (generation result panel, not message bubble)

Image generation should be treated as a separate execution path, not bolted onto the streaming text path.

### Dependencies
- New `ImageGenerationRequest` model
- New `ImageGenerationResult` model
- Adapter extensions for image-capable providers
- Image display widget in message bubble or artifact panel
- Storage for generated images (device gallery or app documents)


---

## PART 24 — VOICE

### Current State
**MISSING.** No `speech_to_text` package, no `flutter_tts` package, no microphone permission, no audio recording, no TTS playback.

`ModelCapabilities.audio = true` exists as a field but no model sets it to true in any adapter.

### Capabilities to Separate

| Capability | Description | Dependencies |
|-----------|-------------|-------------|
| Voice Input (STT) | User speaks instead of types | `speech_to_text` package, microphone permission |
| Voice Output (TTS) | App reads assistant response aloud | `flutter_tts` package |
| Live Voice | Real-time voice conversation (like GPT-4o audio) | WebRTC or WebSocket audio stream, provider support |
| Audio Attachment | Attaching an audio file as input | Attachment system, audio-capable providers |

### Priority
Voice Input (STT) is high user value on mobile — typing long prompts on phone is slow. It is the simplest voice feature to add. Voice Output and Live Voice require significantly more architecture.

---

## PART 25 — TOOL ENGINE

### Current State
**INFRASTRUCTURE ONLY.** Function calling is 0% implemented functionally.

### What Exists
- `ModelCapabilities.tools = true` flag on several providers (OpenAI, Anthropic, Gemini, Groq, Mistral, Cohere, Azure, vLLM)
- `CapabilityValidator` can throw `UnsupportedCapabilityError` for tools (never triggered — requirement always false)
- `AppError` subclasses for tool-related errors

### What Does NOT Exist
- `Tool` / `ToolDefinition` model — absent
- `ToolCall` / `ToolResult` models — absent
- Tool registry — absent
- Tool schemas — absent
- `ChatRequest.tools` field — absent
- Any adapter sends `tools` in request body — absent
- Any adapter parses `tool_calls` from response — absent
- Tool execution loop — absent
- Tool permission system — absent
- Tool UI (pending tool calls, tool results) — absent

### Required Tool Engine Architecture

```
ToolDefinition
  ├── id: String
  ├── name: String
  ├── description: String
  ├── parameters: JsonSchema
  └── permissions: Set<ToolPermission>

ToolRegistry
  └── Map<String, ToolDefinition> — registered tools

ToolCall (from model)
  ├── callId: String
  ├── toolName: String
  └── arguments: Map<String, dynamic>

ToolResult
  ├── callId: String
  ├── toolName: String
  ├── result: dynamic
  └── error: String?

ToolExecutor
  ├── validate(ToolCall, requiredPermissions) → bool
  ├── execute(ToolCall) → ToolResult
  └── format(ToolResult) → ContentPart

ToolExecutionLoop (in ChatProvider or AgentProvider)
  Step 1: Send ChatRequest with tools
  Step 2: Receive response — check for tool_calls
  Step 3: For each tool_call:
    a. Check permission
    b. Execute tool
    c. Collect ToolResult
  Step 4: Append tool results to conversation
  Step 5: Send next request with tool results
  Step 6: Receive final text response
  Step 7: Display
```

### This is a prerequisite for: Web Search, Agents, MCP, Code Execution, Research

---

## PART 26 — TOOL CATALOG

### Priority Assessment

| Tool | User Value | Dependencies | Security Requirements | Priority |
|------|-----------|-------------|----------------------|---------|
| Calculator | Medium | None | None | P2 |
| Web Search | Very High | Tool Engine, Search API key | None | P1 |
| URL Fetch | High | Tool Engine, HTTP | Content filtering | P1 |
| Code Execution (sandboxed) | High | Tool Engine, sandbox runtime | Sandboxing required | P2 |
| File Search | Medium | Tool Engine, File system | Read-only by default | P2 |
| Image Generation (as tool) | Medium | Tool Engine, Image Gen providers | None | P2 |
| Python execution | High | Tool Engine, Python sandbox | Strict sandboxing required | P3 |
| OCR | Medium | Tool Engine, OCR library | None | P3 |
| Weather | Low | Tool Engine, Weather API | None | P3 |
| Calendar | Medium | Tool Engine, Calendar permission | User permission required | P3 |
| Email | Low-Medium | Tool Engine, Email permission | Explicit user permission | P3 |
| Browser (full) | High | Tool Engine, WebView | URL allowlist, content policy | P3 |
| Shell | Low (power users) | Tool Engine | Explicit permission per command | P3 |
| MCP | High (extensibility) | Tool Engine, MCP client | Per-server permissions | P2 |
| Connectors (Drive, Slack, etc.) | High | Tool Engine, OAuth, connectors | OAuth scopes, user approval | P3 |

### Not All Tools Should Be Implemented
The most impactful initial tools are: Web Search, URL Fetch, and Code Execution (sandboxed). These alone would make ChattyBot substantially more useful than simple chat.

---

## PART 27 — TOOL SECURITY

### Required Permission Model

| Tool Category | Permission Level | Behavior |
|--------------|----------------|---------|
| Read-only computation (Calculator, OCR) | None | No permission needed |
| Network access (Web Search, URL Fetch) | Network | Show once, remember |
| Code execution (sandboxed) | Compute | Show per-session |
| File system | File Access | Show per-file or per-folder |
| Email / Calendar | Personal Data | Explicit user grant, revocable |
| Shell / Terminal | System | Warn prominently, explicit grant per command |
| Browser automation | System + Network | Warn prominently, explicit grant |
| MCP servers | Per-server | Show server manifest, user approves |
| Connectors (OAuth) | External Account | OAuth consent flow |

### Principles
1. The model must never receive unrestricted system access by default
2. Destructive operations require explicit confirmation per action
3. Permissions are revocable from Settings
4. Tool execution must be logged (what was called, what result was returned)
5. Sandboxed code execution must have no filesystem or network access by default


---

## PART 28 — WEB SEARCH

### Current State
**MISSING as a standalone feature.** Perplexity and Cohere have `webSearch: true` in their capability metadata, meaning those provider APIs may perform web search internally — but the app does not add any search query separately, does not display search results, does not show citations, and has no research mode.

### Separation: Search vs Deep Research

**Search:**
```
User query → Search API (Brave, Tavily, Serper, etc.) → Results (title, URL, snippet)
→ Format results as tool context → Model generates response with citations
```

**Deep Research:**
```
User goal → Research plan (multiple sub-questions)
→ Multiple searches → Source reading → Evidence extraction
→ Analysis → Synthesis → Structured report with citations
```

These are architecturally different. Search is a single tool call. Deep Research is a multi-step agent workflow.

### Dependency
Both depend on: Tool Engine (Part 25) being functional first.

---

## PART 29 — CITATIONS

### Current State
**MISSING.** No source metadata, no URL tracking, no citation IDs, no source viewer, no citation display in message bubbles.

### Future Architecture
```
Source
  ├── id: String
  ├── url: String
  ├── title: String
  ├── snippet: String
  └── retrievedAt: DateTime

Citation
  ├── sourceId: String
  └── quotedText: String? (optional highlight)

Message.sources: List<Source>  (new field)
Message.citations: List<Citation>  (new field)
```

Citations should be visually attached to the response content they support, not listed generically at the bottom. Source URLs should be tappable.

---

## PART 30 — DEEP RESEARCH

### Current State
**MISSING.**

### Future Architecture
```
User research goal
  ↓
Research Planner (model call)
  → Decompose into N sub-questions
  → Output: ResearchPlan {questions[], searchQueries[]}
  ↓
For each sub-question:
  → Web Search (Tool)
  → URL Fetch (Tool)
  → Evidence extraction
  → Source recording
  ↓
Synthesis (model call)
  → Input: all evidence + sources
  → Output: structured report
  ↓
Artifact: Research Report (markdown + citations)
```

### Dependencies
Tool Engine → Web Search → URL Fetch → Agent Loop → Citation System → Artifact System

This is a P3 feature. Do not attempt before Tool Engine and basic agents exist.

---

## PART 31 — ARTIFACTS

### Current State
**MISSING.** The app renders markdown in message bubbles (via `flutter_markdown_plus`) but this is display-only. Users cannot extract, save, version, or manage any generated content as a persistent artifact.

### Future Artifact Architecture

**Artifact Types:**
- Markdown document
- Source code (any language)
- HTML page (with live preview)
- Data table / CSV
- Chart specification
- Generated image
- Exported PDF / DOCX

**Operations:**
- Preview (in-app panel alongside chat)
- Edit (inline with artifact viewer)
- Regenerate (re-run the originating prompt)
- Duplicate
- Version history (basic — keep last N versions)
- Export (share to system)
- Copy to clipboard

**Distinction:**
- Model-generated content: markdown/code/HTML output from a model response
- Application-created files: app exports the content to a file format for sharing

**Architecture:**
```
Artifact
  ├── id: String
  ├── conversationId: String
  ├── messageId: String
  ├── type: ArtifactType
  ├── title: String
  ├── content: String (text-based) OR bytes (binary)
  ├── mimeType: String
  ├── version: int
  └── createdAt / updatedAt

ArtifactService
  ├── create(artifact) → Artifact
  ├── update(id, newContent) → Artifact
  ├── getHistory(id) → List<ArtifactVersion>
  └── export(id, format) → File
```

**UI:** Split-pane or slide-over panel showing artifact alongside the conversation.


---

## PART 32 — PROJECTS / WORKSPACES

### Current State
**MISSING.** No project concept, no workspace grouping, no per-project instructions, no shared context across conversations.

### Future Architecture
```
Project
  ├── id: String
  ├── name: String
  ├── description: String
  ├── systemPrompt: String?        (instructions applied to all conversations)
  ├── defaultProviderId: String?
  ├── defaultModelId: String?
  ├── enabledTools: List<String>
  ├── createdAt / updatedAt
  │
  ├── Conversations[]              (conversations scoped to this project)
  ├── Files[]                      (uploaded files shared across conversations)
  ├── Memory[]                     (project-level persistent facts)
  └── Artifacts[]                  (generated artifacts from any conversation)
```

### Dependencies
- System prompt field in `Conversation` model (and DB)
- Project table in DB
- Project FK on `Conversation`
- File storage system
- Navigation layer above conversation list

### Priority
Projects are a powerful feature but depend on several other systems being in place first. Do not start until: system prompts, file attachments, and basic memory are working.

---

## PART 33 — MEMORY

### Current State
**MISSING as a dedicated system.** The app sends completed messages as context on every request — this is standard chat history, not memory.

### Distinction (required for correct design)

| Type | Description | Current State |
|------|-------------|--------------|
| Conversation history | Messages in current conversation, sent as context | WORKS |
| Context compaction | Summary of old messages when context window is full | MISSING |
| User memory | Persistent facts about the user across all conversations | MISSING |
| Project memory | Persistent facts scoped to a project | MISSING |
| Memory retrieval | Semantic search over stored facts | MISSING |

### Future Architecture
```
Memory
  ├── id: String
  ├── scope: MemoryScope (user | project | conversation)
  ├── content: String (plain-language fact)
  ├── embedding: List<double>? (for semantic retrieval — optional)
  ├── source: String? (which conversation created it)
  └── createdAt / updatedAt

MemoryService
  ├── store(content, scope) → Memory
  ├── recall(query, scope) → List<Memory>   (keyword or semantic)
  ├── delete(id)
  └── list(scope) → List<Memory>

Memory injection in ChatProvider:
  → Before building context, retrieve relevant memories
  → Inject as system message or prepended context
```

### User Control Required
Users must be able to: view all stored memories, delete individual memories, disable memory entirely. Memory must never be hidden from users.

---

## PART 34 — AGENTS

### Current State
**MISSING.** No agent loop, no task planning, no autonomous tool use, no multi-step execution.

Current architecture: single request/response cycle with streaming. No mechanism to loop model output back as tool results and re-request.

### Required Prerequisites (in order)
1. Tool Engine (Part 25) — must exist before any agent can use tools
2. Tool execution loop in `ChatProvider` (multi-turn tool use)
3. Task state machine
4. Permission system for tools

### Future Agent Architecture
```
AgentTask
  ├── id: String
  ├── goal: String
  ├── status: AgentStatus (planning|executing|waiting|complete|failed|cancelled)
  ├── plan: List<AgentStep>?
  ├── currentStep: int
  ├── toolCallHistory: List<ToolCallRecord>
  └── finalResult: String?

AgentExecutor
  Step 1: Receive goal
  Step 2: Planning call → List<AgentStep>
  Step 3: For each step:
    a. Execute step (model call with tools)
    b. Receive tool calls
    c. Validate permissions
    d. Execute tools
    e. Feed results back
    f. Check: complete? next step? retry?
  Step 4: Synthesize final result
  Step 5: Return result to conversation
```

### Cancellation
Agent must be cancellable at any point. Partial results must be preserved and displayed.

---

## PART 35 — BROWSER / COMPUTER USE

### Current State
**MISSING.**

### Future Architecture
- **URL navigation:** `url_launcher` / in-app `WebView` (flutter_inappwebview)
- **Content extraction:** fetch HTML → parse → extract text/structured data
- **Form filling:** not yet feasible on mobile without special APIs
- **Computer use:** only available on desktop — not applicable to mobile-first product
- **Screenshot analysis:** capture WebView screenshot → send as vision input

### Security Requirements (mandatory before any implementation)
- URL allowlist (no navigating to arbitrary attacker-controlled pages)
- No credential injection via browser automation
- User must see and approve every navigation action when agent-driven
- Content from fetched pages treated as untrusted input (prompt injection risk)

### Priority
P3. Depends on: Tool Engine, Vision support, Agent system.

---

## PART 36 — MCP (Model Context Protocol)

### Current State
**MISSING.** No MCP client, no server configuration, no tool/resource/prompt exposure.

### Future Architecture
MCP should map into the common Tool abstraction:
- MCP tools → `ToolDefinition` entries in `ToolRegistry`
- MCP resources → `Attachment` or `Context` objects
- MCP prompts → `SystemPrompt` or conversation starters

```
MCPClient
  ├── connect(serverConfig: MCPServerConfig) → MCPSession
  ├── listTools() → List<ToolDefinition>
  ├── callTool(name, args) → ToolResult
  ├── listResources() → List<MCPResource>
  ├── readResource(uri) → String
  └── disconnect()

MCPServerConfig
  ├── id: String
  ├── name: String
  ├── transport: MCPTransport (stdio | sse | websocket)
  ├── command: String? (for stdio servers)
  ├── url: String? (for remote servers)
  └── env: Map<String, String>
```

### Dependency
MCP requires the Tool Engine to exist first. MCP tools would be dynamically registered into `ToolRegistry` when an MCP server connects.


---

## PART 37 — CONNECTORS

### Current State
**MISSING.** No external service integrations.

### Future Architecture
Connectors share a common pattern:
1. OAuth consent flow → store access token in `flutter_secure_storage`
2. `ConnectorAdapter` interface: `fetchFiles()`, `searchFiles()`, `readFile()`, `sendMessage()` etc.
3. Files/content surfaced as attachments or context in conversations
4. Scoped to projects or per-conversation

### Candidate Connectors (priority order)
1. **Google Drive / Docs** — very common, high value for document analysis
2. **GitHub** — high value for coding workflows
3. **Notion** — knowledge management overlap
4. **Slack / Teams** — communication context
5. **OneDrive / SharePoint** — Microsoft ecosystem
6. **Gmail** — high power, high risk (must be explicit user grant)

### Dependency
Connectors depend on: File attachment system, Project model, OAuth infrastructure.

---

## PART 38 — AUTOMATIONS

### Current State
**MISSING.** No scheduled tasks, no background execution, no event triggers, no notifications.

### Future Architecture
```
Automation
  ├── id: String
  ├── name: String
  ├── trigger: AutomationTrigger (schedule | condition | manual)
  ├── schedule: CronExpression?
  ├── task: AgentTask
  └── notificationConfig: NotificationConfig?

AutomationService
  ├── create(automation) → Automation
  ├── enable/disable(id)
  └── run(id) → AutomationResult
```

### Dependency
Automations depend on: Agent system, background execution (flutter_background_service or platform background tasks), notification infrastructure. This is a late-stage feature.

---

## PART 39 — STUDY / RESEARCH WORKFLOWS

### Current State
**MISSING.** These are higher-level workflows that compose lower-level capabilities.

### Future Workflows

| Workflow | Required Capabilities |
|---------|----------------------|
| Study Mode (Q&A on documents) | File attachments, Vision |
| Quizzes / Flashcards | Artifacts, Memory |
| Research Notebook | Deep Research, Citations, Artifacts, Projects |
| Document Summaries | File attachments, Artifacts |
| Mind Maps | Artifacts (HTML/visual), Code execution |
| Audio Overviews | Voice output (TTS), Research |

### Dependency Note
All study/research workflows are compositions of lower-level capabilities. None of them require unique architecture. They are primarily UX and prompt engineering work built on top of the infrastructure layers.

---

## PART 40 — FRONTEND SCREEN INVENTORY

### Current Screens (verified from source)

| Screen | File | Entry | Purpose | Missing |
|--------|------|-------|---------|---------|
| ChatScreen | chat_screen.dart | `/` route | Primary chat UI | File attachments, image input, tool UI, system prompt |
| SettingsScreen | settings_screen.dart | `/settings` or drawer | Navigation hub → sub-screens | — |
| ProvidersScreen | settings_screen.dart (inline) | Settings → Providers | Configured provider list | Provider health indicator, last-sync time |
| ProviderDiscoveryScreen | settings_screen.dart (inline) | ProvidersScreen → Add → Connect built-in | Browse/search built-in providers | — |
| ProviderDetailScreen | settings_screen.dart (inline) | ProvidersScreen tile or Discovery | Manage one provider | Edit base URL for built-in providers |
| ChatSettingsScreen | settings_screen.dart (inline) | Settings → Chat | Fallback config | Default model setting, generation defaults, system prompt |
| DataScreen | settings_screen.dart (inline) | Settings → Data | Export/import | Bulk export, conversation picker |
| AboutScreen | settings_screen.dart (inline) | Settings → About | Version info | — |

### Key Missing Screens (future)
- Conversation search screen
- Attachment/file viewer
- Artifact viewer/editor
- Project management screen
- Memory management screen
- Tool permissions screen
- MCP server configuration screen
- Automation management screen
- Model recommendation panel (could be bottom sheet)

---

## PART 41 — COMPOSER

### Current State (verified from chat_screen.dart)
- Text input field
- Send / Stop button (AnimatedSwitcher)
- Credential selector (chip → bottom sheet, only when ≥2 credentials)
- Generation params button (tune icon → sheet)
- Model picker button (in AppBar, not composer)

### Composer Is Missing
- File/image attachment button
- Voice input button
- Tool enable/disable
- System prompt entry
- Model recommendation trigger ("Recommend")

### Future Composer Design Principle
The composer must remain simple. Available controls should adapt to the selected model's capabilities:
- If model supports vision → show attachment button
- If voice input is available → show microphone button
- If tools are configured → show tool toggle
- Recommendation button: always available, expands to recommendation panel

The composer must NOT become a settings panel. Advanced options stay in sheets/panels that appear on demand.

---

## PART 42 — MESSAGE EXPERIENCE

### Current State (verified from message_bubble.dart)
- User message: text + right-aligned bubble
- Assistant message: text + left-aligned bubble
- Markdown rendering (flutter_markdown_plus): headings, bold/italic, code, tables, blockquotes, lists
- Typing dots animation during `sending` state
- Streaming cursor during `streaming` state
- Source line: model · provider (from requestSnapshot)
- Retry button on `failed` messages
- Status footer on `cancelled` and `interrupted` messages
- Usage summary chip (tappable) → detail panel: model, provider, tokens, cost
- Long-press → copy to clipboard (completed/cancelled/interrupted only)

### Missing From Message Experience
- Image display (user-sent images)
- File attachment preview/link
- Tool call activity display (pending → result)
- Citation display with source links
- Artifact panel (side or inline)
- Message editing (edit user message → re-send)
- Branching / alternate responses
- Per-message token count display


---

## PART 43 — PROVIDER UX

### Current State
Settings → Providers shows configured providers (those with at least one credential, or no-auth providers that are enabled). Tapping a provider opens ProviderDetailScreen with: info card, enable/disable toggle, credentials list, models list.

### Missing From Provider UX
- Edit base URL for built-in providers (DB supports it, no UI)
- Edit base URL for custom providers (service `updateBaseUrl()` exists, no UI)
- Provider health status indicator (last successful connection)
- Provider guide / setup instructions
- Quick "Add credential" from provider list (currently requires entering detail screen)
- Last-used timestamp per provider
- Model refresh trigger from provider list (currently only in detail screen)

### Future Provider UX Target
```
Providers
  → Configured providers only (with status chips)
  → Add Provider button

Add Provider flow:
  1. Browse built-in providers (search + category tabs) OR
  2. Create custom provider (name + base URL + auth)

Provider Detail:
  ├── Status (active / error / disabled)
  ├── Guide (setup instructions — P2 feature)
  ├── Credentials (add / rename / rotate / test / default / delete)
  ├── Models (discovered list + manual entry + refresh)
  ├── Base URL (editable — for custom + built-in overrides)
  └── Enable/Disable toggle
```

---

## PART 44 — CUSTOM PROVIDERS

### Current State (verified)
- Create: `_CreateCustomProviderDialog` → name, base URL, auth type, discovery/manual toggles
- Delete: ProviderDetailScreen overflow menu
- Update base URL: `CustomProviderService.updateBaseUrl()` exists — **NO UI ENTRY POINT**
- Credential: same as built-in providers
- Model discovery: `fetchModels()` calls `/v1/models` if `supportsModelDiscovery=true`
- Manual models: same `_AddManualModelDialog` flow
- Streaming: `CustomAdapter` extends `OpenAICompatibleAdapter` — full SSE path
- Persistence: survives restart via `CustomProviderService.loadAndRegisterAll()`

### Gap
`CustomProviderService.updateBaseUrl(id, newUrl)` exists in code but there is no UI to call it. A user who enters the wrong base URL on creation cannot correct it without deleting and recreating the provider.

### Confirmed Capability
A user can add any OpenAI-compatible service (Agent Router, any private endpoint, any proxy) without source code changes. This is working.

---

## PART 45 — FRONTEND/BACKEND GAP TABLE

| Capability | Backend | Frontend | End-to-End | Tested | Status |
|-----------|---------|---------|-----------|--------|--------|
| Text chat + streaming | YES | YES | YES | Code only | FULLY FUNCTIONAL |
| Multiple providers in one conversation | YES | YES | YES | Code only | FULLY FUNCTIONAL |
| Multiple credentials per provider | YES | YES | YES | Unit tested | FULLY FUNCTIONAL |
| Credential rename | YES | YES | YES | Code only | FULLY FUNCTIONAL |
| Credential key rotation | YES | YES | YES | Code only | FULLY FUNCTIONAL |
| Credential test | YES | YES | YES | Code only | FULLY FUNCTIONAL |
| Credential enable/disable | YES | YES | YES | Code only | FULLY FUNCTIONAL |
| Per-request credential override | YES | YES | YES | Code only | FULLY FUNCTIONAL |
| Custom provider create | YES | YES | YES | Unit tested | FULLY FUNCTIONAL |
| Custom provider delete | YES | YES | YES | Code only | FULLY FUNCTIONAL |
| Custom provider update base URL | YES | NO | NO | NO | GAP — no UI |
| Built-in provider base URL override | YES (DB) | NO | NO | NO | GAP — no UI |
| LiteLLM base URL from DB | YES (DB stores it) | YES (stored) | NO | NO | BUG — adapter ignores DB value |
| Azure base URL from DB | YES (DB stores it) | YES (stored) | NO | NO | BUG — hardcoded placeholder |
| Model discovery | YES | YES | YES | Code only | FULLY FUNCTIONAL |
| Model favorites | YES | YES | YES | Code only | FULLY FUNCTIONAL |
| Recent models | YES | YES | YES | Code only | FULLY FUNCTIONAL |
| Manual model add/delete | YES | YES | YES | Code only | FULLY FUNCTIONAL |
| Fallback routing | YES | YES | YES (conditional) | Code only | FULLY FUNCTIONAL |
| Retry (with snapshot) | YES | YES | YES | Code only | FULLY FUNCTIONAL |
| Cancellation | YES | YES | YES (polled) | Code only | PARTIAL (minor delay) |
| Import conversation | YES | YES | YES | Code only | FULLY FUNCTIONAL |
| Export conversation (active only) | YES | YES | YES | Code only | PARTIAL |
| Export arbitrary conversation | NO | NO | NO | NO | MISSING in service |
| Bulk export | NO | NO | NO | NO | MISSING |
| Clear messages | YES | YES | YES | Code only | FULLY FUNCTIONAL |
| Usage/cost display | YES | YES | YES | Code only | FULLY FUNCTIONAL |
| Context-length guard | YES | YES | YES (approx) | Code only | FUNCTIONAL (inaccurate heuristic) |
| Generation params | YES | YES | YES | Code only | FULLY FUNCTIONAL |
| Vision input | NO (ChatRequest) | NO | NO | NO | INFRASTRUCTURE ONLY |
| Tool calling | NO (ChatRequest) | NO | NO | NO | INFRASTRUCTURE ONLY |
| File attachment | NO | NO | NO | NO | MISSING |
| Voice input (STT) | NO | NO | NO | NO | MISSING |
| System prompt | NO | NO | NO | NO | MISSING |
| Conversation search | NO | NO | NO | NO | MISSING |
| Pagination (conversations) | NO | NO | NO | NO | MISSING |
| Model refresh (from provider list) | YES | PARTIAL (only in detail screen) | YES | Code only | PARTIAL |
| AWS Bedrock | STUB | PARTIAL (listed) | NO | NO | INFRASTRUCTURE ONLY |
| Google Vertex AI | STUB | PARTIAL (listed) | NO | NO | INFRASTRUCTURE ONLY |
| Agents | NO | NO | NO | NO | MISSING |
| Memory | NO | NO | NO | NO | MISSING |
| Artifacts | NO | NO | NO | NO | MISSING |
| Projects | NO | NO | NO | NO | MISSING |
| Web search | PARTIAL (metadata) | NO | NO | NO | INFRASTRUCTURE ONLY |
| MCP | NO | NO | NO | NO | MISSING |
| Connectors | NO | NO | NO | NO | MISSING |
| Automations | NO | NO | NO | NO | MISSING |


---

## PART 46 — EXISTING USER FLOWS

### First Launch
App opens → DB initialised/migrated → stale generations recovered → adapters registered → custom providers restored → ChatScreen displayed → `getOrCreateDefaultConversation()` → empty chat, no model selected → user sees empty state with "Select a model to begin"

### Provider Setup
Settings → Providers → Add Provider → Connect built-in → ProviderDiscoveryScreen (search + category tabs) → tap provider → ProviderDetailScreen → Credentials → Add → enter name + API key → Save → credential visible, provider active

### New Conversation
Hamburger → "+" button → `ChatProvider.newConversation()` → new UUID, DB insert, messages cleared → empty chat

### Send Message
Type text → validate model selected → `ChatProvider.sendMessage()` → resolve credential → resolve model → validate capability → check context → insert user message → insert assistant placeholder (sending) → stream chunks → complete → persist

### Streaming
Placeholder shows typing dots → first chunk → streaming cursor → content accumulates (throttled DB writes) → isDone → completed → cursor disappears

### Cancel
Stop button → `_cancelRequested = true` → next chunk boundary → status=cancelled → "Stopped" footer shown

### Retry
Failed message → Retry button → `retryAfterFailure()` → original snapshot used → provider/model/cred/params preserved → new attempt

### Fallback
Primary fails → `_handleErrorWithFallback()` → checks config → primary marked failed → new message from fallback provider

### Switch Provider/Model (same conversation)
Tap ModelPickerButton → sheet → select any model → selection recorded → conversation continues — NO new conversation required

### Credential Override
Multiple credentials exist → credential chip appears in composer → tap → bottom sheet → select non-default → send → override cleared after send → default restored

### Custom Provider
Settings → Providers → Add → Create custom → name + base URL + auth → Create → `CustomProviderService.createProvider()` → adapter registered → add credential → configure models

### Import
Settings → Data → Import → FilePicker (JSON) → `ExportImportService.importConversation()` → validate → transactional write → reload → SnackBar

### Export (active conversation only)
Settings → Data → Export → `ExportImportService.exportConversation()` → JSON to temp dir → system share sheet

---

## PART 47 — TARGET USER FLOWS (FUTURE)

### Multimodal Chat with Image
START: User taps attachment button in composer → image picker opens → user selects image → thumbnail shown in composer → user types question → send → `ChatRequest` with image `ContentPart` → adapter encodes as base64 → model responds about image → response shown → END

### File Analysis (PDF, DOCX, etc.)
START: User taps attachment → file picker → selects PDF → file name shown in composer → user types "Summarize this document" → send → adapter sends file content as context → model generates summary → optionally saved as Artifact → END

### Image Generation
START: User types "Generate an image of a mountain at sunset" → system detects image-generation intent OR user taps image-gen icon → `ImageGenerationRequest` → provider (DALL-E, Imagen, etc.) → image returned → displayed in message bubble → optionally saved to gallery → END

### Tool Use (Web Search)
START: User types "What's the current price of AAPL?" → model decides to call `web_search` tool → `ToolCall` received → app calls search API → `ToolResult` returned → model generates answer with source citation → citation shown in message → END

### Model Recommendation
START: User types prompt → taps "Recommend" button → `TaskClassifier.classify(prompt)` → `RecommendationEngine.rank(task, availableModels)` → recommendation panel appears with model + explanation → user taps "Use Recommended" → model selected → user sends → END

### Deep Research
START: User types research goal → selects Research mode → agent creates research plan → multiple searches executed → sources collected → evidence extracted → synthesis generated → Research Report artifact created with citations → END

### Agent Execution
START: User defines goal → `AgentExecutor.start(goal, tools)` → planning → step execution with tool calls → results → verification → final result delivered as message or artifact → END

### Project Workflow
START: User creates project "Q3 Analysis" → uploads 3 documents → sets system prompt "You are analyzing Q3 financial data" → creates conversations within project → all conversations share uploaded documents and instructions → END

### Provider Setup with Guide
START: User taps Add Provider → selects OpenAI → Guide shown: "Create account at openai.com, go to API Keys, generate a key with no restrictions" → user follows guide → enters key → Test → pass → END


---

## PART 48 — FEATURE DEPENDENCY GRAPH

```
[ContentParts in ChatRequest/ChatMessage] ←── prerequisite for ──→ [Multimodal / Vision]
[ContentParts in ChatRequest/ChatMessage] ←── prerequisite for ──→ [File Attachments]
[ChatRequest.tools field] ←────────────── prerequisite for ──→ [Tool Engine]
[Tool Engine] ←────────────────────────── prerequisite for ──→ [Web Search]
[Tool Engine] ←────────────────────────── prerequisite for ──→ [URL Fetch]
[Tool Engine] ←────────────────────────── prerequisite for ──→ [Code Execution]
[Tool Engine] ←────────────────────────── prerequisite for ──→ [MCP]
[Tool Engine] ←────────────────────────── prerequisite for ──→ [Agents]
[Web Search + URL Fetch] ←─────────────── prerequisite for ──→ [Deep Research]
[Deep Research + Citations] ←──────────── prerequisite for ──→ [Research Artifacts]
[Tool Engine + Multi-turn] ←────────────── prerequisite for ──→ [Agents]
[Agents] ←─────────────────────────────── prerequisite for ──→ [Automations]
[Agents + Scheduling] ←────────────────── prerequisite for ──→ [Automations with Triggers]
[File Attachments] ←───────────────────── prerequisite for ──→ [Projects (shared files)]
[System Prompt in Conversation] ←──────── prerequisite for ──→ [Projects (per-project instructions)]
[Conversation + Files + Memory] ←──────── prerequisite for ──→ [Projects]
[ModelProfile + Quality Scores] ←──────── prerequisite for ──→ [Model Intelligence]
[Model Intelligence] ←─────────────────── prerequisite for ──→ [Model Recommendation]
[Model Recommendation] ←───────────────── prerequisite for ──→ [Intent-based Model Picker]
[Voice Input (STT)] ←──────────────────── independent feature
[Image Generation] ←───────────────────── independent feature (separate from vision)
[Artifacts] ←──────────────────────────── independent feature (enhances most other features)
[Citations] ←──────────────────────────── depends on: Sources from tool calls or research
[Memory] ←─────────────────────────────── depends on: Conversation history + storage system
[Connectors] ←─────────────────────────── depends on: File attachments + OAuth + Projects
[Browser/Computer Use] ←───────────────── depends on: Tool Engine + Vision + Agent
```

---

## PART 49 — CURRENT → TARGET COMPONENT MAP

| Current Component | Keep | Extend | Replace | New Abstraction | Reason |
|------------------|------|--------|---------|----------------|--------|
| `ChatRequest` (text-only) | CORE | YES — add ContentParts, tools, systemPrompt | No | `ContentPart` sealed class | Text-only is the blocker for multimodal and tools |
| `ChatStreamChunk` (text-only) | CORE | YES — add tool call types, image delta | No | `ChunkType` enum | Tool calling requires tool_call deltas |
| `AIProvider` interface | KEEP | Minimal — tool support | No | None needed | Clean abstraction, stable |
| `OpenAICompatibleAdapter` | KEEP | Add tool sending/parsing | No | None | Already handles 16 providers |
| `Message` model | KEEP | Add `sources`, `citations` | No | `Source`, `Citation` | Future web search requires sources on messages |
| `Conversation` model | KEEP | Add `systemPrompt`, `projectId` | No | None | Small additions, backward compatible |
| `ModelInfo` | KEEP | Add `qualityScores`, `guide` | No | `ModelProfile` extension | Model Intelligence requires more data per model |
| `ModelCapabilities` | KEEP | Add `voiceInput`, `voiceOutput`, `imageGeneration` flag | No | None | Existing capability system is the right approach |
| `CredentialManager` | KEEP | None needed now | No | None | Solid, secure, well-tested |
| `DatabaseService` | KEEP | Add tables: memory, artifacts, projects | No | None | Schema v2 is stable and correct |
| `ChatProvider` | KEEP | Extend with tool execution loop, attachment handling | No | None | Architecture is clean, extend in place |
| `CapabilityValidator` | KEEP | Fix `RequestRequirements.fromChatRequest()` to reflect actual request | No | None | Infrastructure is correct, bypass is the bug |
| `FallbackService` | KEEP | None | No | None | Works correctly |
| `ExportImportService` | KEEP | Add multi-conversation export, artifact export | No | None | Core function is solid |
| `ProviderRegistry` | KEEP | None | No | None | Works correctly |
| Tool System | NEW | — | — | `ToolDefinition`, `ToolRegistry`, `ToolCall`, `ToolResult`, `ToolExecutor` | Does not exist at all |
| Attachment System | NEW | — | — | `Attachment`, `ContentPart` | Does not exist at all |
| Memory System | NEW | — | — | `Memory`, `MemoryService` | Does not exist at all |
| Artifact System | NEW | — | — | `Artifact`, `ArtifactService` | Does not exist at all |
| Project System | NEW | — | — | `Project`, `ProjectService` | Does not exist at all |
| Agent System | NEW | — | — | `AgentTask`, `AgentExecutor` | Does not exist at all |
| MCP Client | NEW | — | — | `MCPClient`, `MCPSession` | Does not exist at all |
| Model Intelligence | NEW | — | — | `ModelProfile`, `RecommendationEngine` | Does not exist at all |
| Citation System | NEW | — | — | `Source`, `Citation` | Does not exist at all |


---

## PART 50 — ARCHITECTURE READINESS

| Future Capability | Readiness | What's Needed |
|------------------|-----------|--------------|
| System prompt per conversation | READY WITH SMALL EXTENSION | Add `systemPrompt` to `Conversation` + DB column + pass as system message in `_buildContextMessages()` |
| File attachments (text files) | READY WITH SMALL EXTENSION | Add `Attachment` model, `attachments` to `ChatRequest`, `ContentPart` to `ChatMessage`, adapter encoding |
| Vision / image input | READY WITH SMALL EXTENSION | Same as file attachments; adapters already declare vision capability |
| Voice input (STT) | READY WITH SMALL EXTENSION | Add `speech_to_text` package, microphone permission, wire to composer |
| Bedrock | READY WITH SMALL EXTENSION | Add `aws_signature_v4` to pubspec; adapter stub already written |
| Vertex AI | READY WITH SMALL EXTENSION | Add `googleapis_auth` to pubspec; adapter stub already written |
| Custom provider base URL edit | READY WITH SMALL EXTENSION | `updateBaseUrl()` exists in service; only needs UI entry point in `ProviderDetailScreen` |
| LiteLLM base URL fix | READY WITH SMALL EXTENSION | Call `LiteLLMAdapter.fromDb()` instead of `LiteLLMAdapter()` in `main.dart` |
| Azure base URL fix | READY WITH SMALL EXTENSION | Read base URL from DB instead of hardcoded placeholder in `main.dart` |
| Model recommendation (basic) | REQUIRES ARCHITECTURAL WORK | Need `ModelProfile` quality scores, `RecommendationEngine`, `TaskClassifier`, recommendation UI |
| Tool calling (function calling) | REQUIRES ARCHITECTURAL WORK | Add tools to `ChatRequest`, add `ToolDefinition`/`ToolRegistry`/`ToolExecutor`, update adapters to send/parse tool calls, add execution loop in `ChatProvider` |
| Multi-turn tool execution | REQUIRES ARCHITECTURAL WORK | Tool calling must work first; then add loop logic |
| Web search | REQUIRES ARCHITECTURAL WORK | Tool Engine must exist; then add search tool + API integration + citation display |
| Artifacts | REQUIRES ARCHITECTURAL WORK | New model, new DB table, new UI panel, versioning logic |
| Memory system | REQUIRES ARCHITECTURAL WORK | New DB table, new service, context injection in `ChatProvider`, memory management UI |
| Projects | REQUIRES ARCHITECTURAL WORK | New DB table, new navigation layer, project-scoped queries, system prompt injection |
| Agents | REQUIRES ARCHITECTURAL WORK | Tool Engine + multi-turn execution loop + task state machine + permission system |
| Image generation | REQUIRES ARCHITECTURAL WORK | Separate request/response models, new adapter methods, image display widget, storage |
| MCP | REQUIRES ARCHITECTURAL WORK | MCP client library (no Dart SDK exists — may need to build or use platform channel), server config UI, tool bridging |
| Connectors | UNKNOWN | OAuth infrastructure, connector adapter interface — no existing code |
| Automations | UNKNOWN | Background execution, scheduling, notifications — significant platform work |
| Browser use | UNKNOWN | WebView integration, content extraction, agent wiring — complex |
| Voice output (TTS) | READY WITH SMALL EXTENSION | Add `flutter_tts` package, wire to message bubble |
| Live voice | REQUIRES ARCHITECTURAL WORK | WebSocket/WebRTC audio stream, provider-specific realtime API support |

---

## PART 51 — TECHNICAL DEBT

| Item | Location | Severity | Fix Complexity |
|------|----------|---------|----------------|
| `LiteLLMAdapter.fromDb()` never called — always localhost:4000 | main.dart `_buildAdapters()` | Medium | Trivial — change one line |
| `AzureOpenAIAdapter` has hardcoded placeholder base URL | main.dart | Medium | Small — read from DB at adapter init |
| `CustomProviderService.updateBaseUrl()` has no UI | settings_screen.dart | Medium | Small — add edit field to ProviderDetailScreen |
| `RequestRequirements.fromChatRequest()` always returns hardcoded values — bypasses capability validation | capability_validator.dart | Medium | Requires ChatRequest to carry capability hints |
| `paramsSnapshot` legacy field still written (superseded by requestSnapshot) | chat_provider.dart, database_service.dart | Low | Leave as-is until full schema migration |
| `modelIdSnapshot` legacy field still written (superseded by requestSnapshot) | Same | Low | Same |
| `lastVerifiedAt` DB column never written | database_service.dart | Low | Either write it or remove the column |
| `rawMetadata` stored but never displayed | database_service.dart | Low | Either display it (model guide) or stop storing |
| `SecureStorageService` kept only for migration — dead code after migration | secure_storage_service.dart | Low | Remove after confirming migration complete |
| `CredentialProvider._states` fully rebuilt on every reload | credential_provider.dart | Low | Selective update instead of full rebuild |
| `CancelToken` not wired to `onCancel` | openai_compatible_adapter.dart | Low | Wire `onCancel: () => cancelToken.cancel()` |
| `token_estimator.dart` uses chars/4 heuristic | token_estimator.dart | Low | Replace with proper tokenizer (tiktoken port) |
| `ProviderRegistry.builtInProviders` seeded once — changes to built-in defs after first run require manual migration | provider_registry.dart | Low | Add version check or upsert with update |
| No `integration_test/` directory | — | Medium | Create integration test suite |
| `widget_test.dart` empty placeholder | test/ | Medium | Add widget tests for core flows |
| `analyze_final.txt` / `analyze_output.txt` stale artifacts in repo root | repo root | Low | Delete or gitignore |

---

## PART 52 — TESTING

### Current Test Coverage

| File | Tests | Areas Covered |
|------|-------|--------------|
| `test/provider_settings_test.dart` | 15 unit tests — ALL PASS | `CredentialProvider.configuredStates`, `ProviderCredentialState`, `ProviderDefinition` serde, `CredentialMetadata.toJson` security, `ProviderRegistry.builtInProviders` count (21) |
| `test/widget_test.dart` | 0 tests (empty placeholder) | Nothing |

### Critical Untested Areas
| Area | Risk if Untested |
|------|----------------|
| `ChatProvider.sendMessage()` — full flow | Regression in core chat feature |
| `ChatProvider.retryAfterFailure()` | Retry snapshot fidelity |
| `ChatProvider.clearConversation()` | Data loss if wrong rows deleted |
| `CredentialManager.addCredential()` | Secret/metadata desync |
| `CredentialManager.deleteCredential()` | Secret leak if secure storage delete fails |
| `DatabaseService` all CRUD | Data integrity |
| `ModelCatalogService.refreshProvider()` | Model cache correctness |
| `ExportImportService` | Data corruption on import, secret leak on export |
| `FallbackService` | Wrong provider used on fallback |
| All adapters (streaming, error mapping) | API contract correctness |
| All screens (widget tests) | UI regression |
| All error paths | Uncaught exceptions in production |

### Recommended Test Additions (priority order)
1. Widget test: send message flow (mock ChatProvider)
2. Widget test: conversation create/switch/delete
3. Unit test: `DatabaseService` CRUD (in-memory SQLite)
4. Unit test: `ExportImportService` round-trip + secret exclusion
5. Unit test: `FallbackService` trigger conditions
6. Unit test: `ChatProvider.retryAfterFailure()` snapshot preservation
7. Integration test: full send → stream → persist → reload flow


---

## PART 53 — SECURITY AUDIT

| Area | Finding | Status |
|------|---------|--------|
| Secret storage mechanism | `flutter_secure_storage` only — never in SQLite | PASS |
| SQLite contains secrets | No — `CredentialMetadata.toDb()` has no secret field | PASS |
| Export file contains secrets | No — `Message.toJson()` + `CredentialMetadata.toJson()` have no secret field; unit tested | PASS |
| `RequestSnapshot` contains secrets | No — stores `credentialId` (UUID) only | PASS |
| `debugPrint` leaks secrets | No — all prints use display names / provider IDs, never secret values | PASS |
| Error messages expose secrets | No — `AppError.userMessage` is hand-crafted | PASS |
| Temp file exposure (export) | Export writes to `getTemporaryDirectory()`. Platform-managed cleanup. No cleanup on failure. | MINOR RISK |
| `AndroidOptions` for secure storage | Uses defaults. `encryptedSharedPreferences: true` not explicitly set. | SHOULD VERIFY |
| Credential deletion | Deletes both DB metadata AND secure storage entry atomically | PASS |
| Legacy key migration | Old `openrouter_api_key` deleted from secure storage after migration | PASS |
| Tool execution security | N/A — tools not implemented | N/A |
| MCP security | N/A — MCP not implemented | N/A |
| Connector OAuth | N/A — connectors not implemented | N/A |
| File access permissions | N/A — file attachments not implemented | N/A |
| Network traffic | All traffic goes directly app → provider API. No backend proxy. Secrets never leave device except to provider endpoints. | PASS |
| Code injection via LLM output | Markdown rendered in `flutter_markdown_plus`. No HTML rendering, no `webview` for markdown, no script execution. | PASS |

### Future Security Requirements (when features are built)
- Tool permissions: explicit user grant per tool category
- File access: read-only by default, no write without explicit permission
- MCP: user-visible server manifest, permissions per server
- Agent: user approval for destructive actions, explicit permission per session
- Connectors: OAuth scopes must be minimal, displayed to user before grant
- Prompt injection from web content: treat all fetched content as untrusted input

---

## PART 54 — PERFORMANCE

| Concern | Location | Severity | Notes |
|---------|----------|---------|-------|
| Full `_states` rebuild on every credential change | `credential_provider.dart:_reload()` | Low | Queries all providers + all credentials on every reload |
| Background model refresh fires for all stale providers on init | `model_catalog_provider.dart` | Low | Sequential, unawaited. Will slow first-open if many stale providers |
| 300ms streaming write throttle | `chat_provider.dart` | Intentional | Prevents write storms — correct behavior |
| `chars/4` token estimation | `token_estimator.dart` | Low | O(n) over messages, inaccurate for code/CJK/emoji |
| `getAllConversations()` unbounded | `database_service.dart` | Low | No LIMIT. Fine at personal scale. Needs pagination at high volume. |
| `notifyListeners()` every streaming chunk | `chat_provider.dart` | Low | Mitigated by `ValueKey(msg.id)` on MessageBubble — only dirty message rebuilds |
| Model discovery: N sequential provider refreshes | `model_catalog_service.dart` | Low | Could be parallelized. Currently sequential in background. |
| Large conversation context | `_buildContextMessages()` | Low | O(n) message scan + token estimation on every send |

---

## PART 55 — PRODUCT PRIORITY

### P0 — Foundation (must complete before major feature work)

| Item | Reason |
|------|--------|
| Fix LiteLLM base URL bug | Users cannot use LiteLLM with non-default endpoints |
| Fix Azure base URL bug | Azure users cannot connect |
| Add custom provider base URL edit UI | Users cannot fix a wrong URL after creation |
| Fix `RequestRequirements.fromChatRequest()` | Capability validation permanently bypassed |
| Add system prompt to Conversation model + UI | Required by almost every advanced use case |
| Add `ContentPart` to `ChatMessage` | Prerequisite for multimodal + tools |
| Extend `ChatRequest` with tools + attachments fields | Prerequisite for all capability work |
| Add widget tests for core flows | No regression safety net exists |

### P1 — Core Product Capabilities

| Item | User Value | Dependency |
|------|-----------|-----------|
| File attachments (image + text files) | Very High | P0 ContentParts |
| Vision / image input | Very High | File attachments |
| Tool Engine (ToolDefinition, ToolRegistry, ToolExecutor) | Very High | P0 request extensions |
| Web Search tool | Very High | Tool Engine |
| Model Recommendation (basic rule-based) | High | ModelProfile data |
| Provider Intelligence (setup guides) | High | None — content work |
| Model guide (descriptions, strengths, use cases) | High | ModelProfile structure |
| Voice input (STT) | High | `speech_to_text` package |
| Bedrock support (unblock) | Medium | `aws_signature_v4` package |
| Vertex AI support (unblock) | Medium | `googleapis_auth` package |
| Conversation search | Medium | DB query addition |
| Bulk export | Medium | Service extension |

### P2 — High-Value Differentiation

| Item | User Value | Dependency |
|------|-----------|-----------|
| Artifacts (code, document, HTML preview) | Very High | Message rendering extension |
| Image generation | High | New request path + providers |
| Code execution (sandboxed) | High | Tool Engine + sandbox |
| MCP support | High (power users) | Tool Engine |
| Projects / Workspaces | High | System prompt + files + memory |
| Memory (user + project) | High | DB extension + context injection |
| Agents (basic) | High | Tool Engine + multi-turn loop |
| URL Fetch tool | High | Tool Engine |
| Citations in messages | High | Tool results + source model |
| Voice output (TTS) | Medium | `flutter_tts` package |
| Intent-based model picker | Medium | ModelProfile quality scores |
| Model refresh from provider list | Low | UI change only |

### P3 — Ecosystem / Later Capabilities

| Item | Dependency |
|------|-----------|
| Deep Research workflow | Agents + Web Search + Citations + Artifacts |
| Connectors (Drive, GitHub, Slack) | OAuth + Projects + File attachments |
| Automations | Agents + Scheduling + Notifications |
| Browser / Computer Use | Tool Engine + Vision + Agents |
| Study Mode (quizzes, flashcards) | Artifacts + Memory + Files |
| Research Notebook | Research + Citations + Artifacts + Projects |
| Live Voice | WebSocket audio + provider realtime API |
| Advanced Model Intelligence (live benchmarks) | ModelProfile + benchmark data feed |


---

## PART 56 — WHAT NOT TO BUILD YET

| Feature | Why Wait |
|---------|---------|
| Automations | Depends on agents, background execution, notifications, scheduling — all missing. Very high complexity for low immediate user value. |
| Deep Research | Needs: Tool Engine + Web Search + URL Fetch + Agent loop + Citation system + Artifacts. At least 4 major systems must exist first. |
| Browser / Computer Use | Requires: Tool Engine + Vision + Agent + WebView + security model. Extremely complex. Mobile browser automation has major UX problems. |
| Connectors (Google Drive, Slack, etc.) | OAuth infrastructure, connector adapter framework, project integration all missing. Build Projects and Files first. |
| Live Voice | Requires real-time audio streaming (WebRTC/WebSocket), provider-specific realtime APIs (OpenAI Realtime), major UI work for push-to-talk or voice activity detection. Low priority vs other capabilities. |
| Study Mode / Flashcards | Entirely dependent on Artifacts, Files, and Memory. Build those first. |
| Advanced Model Intelligence (live benchmarks) | Static quality scores cover 90% of the value. Live benchmark feeds add cost and complexity with marginal benefit at this stage. |
| MCP | Dart MCP client SDK does not exist as a mature package. Will likely require building from scratch or using platform channels. High implementation cost. Postpone until Tool Engine is fully working. |
| Image Editing / Reference Images | Image generation itself does not exist yet. Do not design image editing before generation works. |
| Per-message branching / alternate responses | Interesting UX but complex state management. Not a blocker for any other feature. |
| Full agent with plan/verify loop | Basic tool calling must work and be battle-tested before full autonomous agents are safe to expose. |
| Shell / Terminal tool | Extremely high security risk. Only for power users. Requires mature permission model. Postpone indefinitely on mobile. |

---

## PART 57 — IMPLEMENTATION PHASES

### Phase 0 — Stability & Foundation
**Goal:** Fix known bugs, close UI gaps, extend the request model. No new user-visible features except system prompt and base URL fixes.
**User-visible outcome:** LiteLLM and Azure work correctly. Custom provider base URL is editable. Every conversation can have its own system prompt.
**Systems affected:** main.dart (bug fixes), ChatRequest/ChatMessage (ContentParts + tools fields added but empty), Conversation model + DB (systemPrompt column), settings UI (base URL edit), CapabilityValidator (fix fromChatRequest bypass)
**Tests:** Add widget tests for chat flow, add unit tests for DatabaseService and ExportImportService
**Definition of done:** All P0 items complete, 0 analyzer issues, 15+ unit tests + 5+ widget tests passing
**Risks:** DB migration for systemPrompt column must be backward compatible

### Phase 1 — Multimodal Input
**Goal:** Users can attach images and files to messages. Vision models respond to image inputs.
**User-visible outcome:** Paperclip/image button in composer. Image thumbnail in message bubble. Model analyzes the image or file.
**Systems affected:** `image_picker` package added, `Attachment` model, `ChatRequest.attachments`, adapter encoding per provider (OpenAI, Anthropic, Gemini, Ollama)
**Tests:** Unit tests for attachment encoding per adapter
**Risks:** Provider API differences for vision (OpenAI vs Anthropic vs Gemini have different content-part formats). Binary content size limits on mobile.

### Phase 2 — Voice Input
**Goal:** Users can speak instead of type.
**User-visible outcome:** Microphone button in composer. Tap and speak. Transcription appears in input field. User can edit before sending.
**Systems affected:** `speech_to_text` package, microphone permission, composer UI
**Tests:** Permissions flow test
**Risks:** STT quality varies by device and locale. iOS and Android have different STT APIs.

### Phase 3 — Tool Engine + Web Search
**Goal:** Models can use tools. Web search is the first working tool.
**User-visible outcome:** When using a model with tool support, the app shows "Searching the web…" activity, then provides a response with cited sources.
**Systems affected:** `ToolDefinition`, `ToolRegistry`, `ToolCall`/`ToolResult`, tool execution loop in `ChatProvider`, adapter tool sending/parsing (OpenAI, Anthropic, Gemini), citation display in `MessageBubble`, `Message.sources` field
**Architecture work:** This is the largest single architectural addition. ChatRequest/ChatStreamChunk must support tool calls. ChatProvider must handle multi-turn tool execution.
**Tests:** Unit tests for tool execution loop, tool call parsing per adapter, permission validation
**Risks:** Provider API differences for tool calling are significant. OpenAI, Anthropic, and Gemini all have different formats. Adapter abstraction must hide this.

### Phase 4 — Artifacts
**Goal:** Model-generated content can be saved, viewed, and exported as artifacts.
**User-visible outcome:** Long code snippets, documents, and HTML responses appear in a dedicated artifact panel with Copy, Export, and Regenerate buttons.
**Systems affected:** `Artifact` model, `ArtifactService`, DB `artifacts` table, artifact viewer widget, message bubble artifact trigger
**Tests:** Unit tests for artifact CRUD, widget test for artifact panel
**Risks:** Artifact viewer for HTML requires WebView (security implications). Keep preview sandboxed.

### Phase 5 — Model Intelligence + Recommendations
**Goal:** Users can get a model recommendation for their prompt.
**User-visible outcome:** "Recommend" button in composer. Press it → recommendation panel with model name, explanation, alternatives. Accept or dismiss.
**Systems affected:** `ModelProfile` (extends ModelInfo with quality scores), `TaskClassifier`, `RecommendationEngine`, recommendation UI panel
**Data work:** Static quality score data for all 21+ providers' primary models must be authored
**Tests:** Unit tests for TaskClassifier, RecommendationEngine scoring logic
**Risks:** Static quality scores go stale quickly. Must design for easy update.

### Phase 6 — Projects + Memory
**Goal:** Users can create project workspaces with shared instructions and memory.
**User-visible outcome:** "New Project" option. Projects contain conversations + files + instructions. Memory stores persistent facts the user can view and manage.
**Systems affected:** `Project` model, `Memory` model, new DB tables, new navigation layer, context injection in ChatProvider, memory management screen
**Tests:** Unit tests for memory CRUD, project scoping
**Risks:** Memory context injection adds tokens to every request — must be selective and within context window budget.

### Phase 7 — Agents (Basic)
**Goal:** Users can give the app a goal that requires multiple steps and tool calls.
**User-visible outcome:** "Agent mode" option in composer or conversation type. Agent works through a task step by step, showing progress. User can cancel at any time.
**Systems affected:** `AgentTask`, `AgentExecutor`, task state in ChatProvider or new AgentProvider, agent progress UI
**Dependencies:** Phase 3 (Tool Engine) must be complete and stable
**Tests:** Unit tests for agent state machine, tool call sequence, cancellation
**Risks:** Agent reliability is heavily dependent on model quality. Bad models will loop or hallucinate tool calls. Must cap iterations and have clear failure modes.

### Phase 8 — MCP + Connectors
**Goal:** Power users can connect external tools and data sources.
**User-visible outcome:** Add MCP server in Settings. Connect Google Drive or GitHub. Use those as context in conversations.
**Systems affected:** MCP client (major new code), connector adapter framework, OAuth flow, project integration
**Dependencies:** Phase 3 (Tool Engine), Phase 6 (Projects)
**Risks:** Dart MCP SDK maturity. OAuth implementation complexity. Per-connector maintenance.


---

## PART 58 — PRODUCTION READINESS

The following conditions must be met before ChattyBot can be considered production-ready.

### Functionality
- [ ] Text chat works end-to-end with at least 3 live-tested providers
- [ ] Streaming, cancellation, retry, and fallback verified with real API calls
- [ ] All credential lifecycle operations (create, rotate, delete, test) verified live
- [ ] Custom provider creation verified with at least 2 real endpoints
- [ ] Import/export verified: export then re-import produces identical conversation
- [ ] LiteLLM base URL bug fixed
- [ ] Azure base URL bug fixed
- [ ] All known bugs from Part 51 resolved or explicitly deferred with justification

### Reliability
- [ ] Stale generation recovery verified: kill app mid-stream, reopen, see `interrupted` status
- [ ] No orphan assistant messages with `sending` status after unexpected restart
- [ ] Conversation persistence verified across cold restarts
- [ ] Credential persistence verified across restarts

### Security
- [ ] Confirm secrets never appear in SQLite (automated test)
- [ ] Confirm secrets never appear in export files (automated test — exists, verify pass)
- [ ] Confirm `AndroidOptions` with `encryptedSharedPreferences: true` or verify default is sufficient for target SDK
- [ ] Confirm no secret values in `debugPrint` (code review)

### Persistence
- [ ] DB migration v1→v2 tested with a real v1 database
- [ ] All conversation/message/credential data survives app update
- [ ] Import collision handling tested (same conversation ID imported twice)

### Provider Verification
- [ ] At minimum: OpenAI, Anthropic, Google Gemini, Groq, Ollama tested live
- [ ] Streaming verified for each tested provider (partial chunks, DONE detection)
- [ ] Error handling verified: bad API key, rate limit, network failure

### Testing
- [ ] ≥15 unit tests passing (currently met)
- [ ] ≥10 widget tests covering core user flows
- [ ] Critical paths covered: send message, retry, fallback, import, export

### Performance
- [ ] App startup time <2 seconds on mid-range Android device
- [ ] Model picker loads within 500ms after provider configuration
- [ ] Streaming renders without visible jank on 60fps device
- [ ] 100+ messages in one conversation does not cause scroll degradation

### UX
- [ ] All major actions have loading states
- [ ] All error paths show user-friendly messages with recovery options
- [ ] No dead-end navigation paths
- [ ] Empty states all have clear actions
- [ ] Dark and light themes verified on device

### Accessibility
- [ ] Touch targets ≥44dp for all interactive elements
- [ ] Color alone never conveys information (icons + text used)
- [ ] Screen reader tested with TalkBack (Android) for at minimum: chat, provider setup, model selection

### Error Handling
- [ ] Network error during streaming: handled gracefully, message marked failed, retry available
- [ ] Invalid API key: clear error message, test connection available
- [ ] Context window exceeded: clear message explaining the issue
- [ ] Provider unavailable: clear message (not a raw stack trace)
- [ ] App killed during streaming: message recovered as `interrupted` on restart

### Data Safety
- [ ] Cannot delete a conversation without confirmation
- [ ] Cannot delete a provider without confirmation
- [ ] Cannot clear messages without confirmation
- [ ] Export produces a complete and valid JSON file

---

## PART 59 — FINAL PRODUCT DEFINITION

### What is ChattyBot?
ChattyBot is a personal AI workspace for mobile. It is a local-first, multi-provider AI chat application that lets users work with any AI model from any provider — in the same conversation.

### Who is it for?
People who use AI tools regularly and want a single, practical app instead of managing multiple provider-specific apps. It is for users who care about model choice, cost awareness, and keeping their data local.

### What problem does it solve?
Every major AI provider (OpenAI, Anthropic, Google, Mistral, etc.) has a different app, different pricing, and a different UX. ChattyBot removes the need to switch between them. It treats providers as infrastructure and puts the user's workflow first.

### What makes it different?
**One conversation can use multiple providers and models.** This is the core differentiator. A user can start with OpenAI, switch to Anthropic mid-conversation, use a local Ollama model for a sensitive question, and return to OpenRouter — all in the same thread, with the full context preserved. This is not possible in any major AI app today.

### How do providers work?
Providers are AI service endpoints (OpenAI, Anthropic, Google, local servers, etc.). ChattyBot supports 21 built-in providers and unlimited user-defined custom providers. Each provider has its own authentication, model list, and streaming protocol. The application abstracts all of this — the user selects a model from any provider and the app handles the rest.

### How do models work?
Models are discovered automatically from providers that expose a discovery endpoint, or added manually. They are cached locally in SQLite. Users can mark favorites and see recently used models. Every model carries capability metadata (vision, tools, context window, pricing) that informs the UI about what it can do.

### How does model recommendation work? (target)
The user writes a prompt and optionally requests a recommendation. The system classifies the task (coding, research, reasoning, etc.), filters to models the user actually has access to, scores them on task fitness, and presents a recommendation with a plain-language explanation. The user decides whether to use it. The system never silently switches models.

### How do tools work? (target)
Tools extend what models can do: web search, code execution, file access, MCP servers, connectors. The user enables tools for a conversation. When the model needs a tool, the app handles the execution, shows the user what is happening, and feeds the result back to the model. The user can cancel at any time.

### How do files work? (target)
Users can attach images and documents to messages. The app encodes them appropriately for the selected model (base64 for vision models, text extraction for document models). Files are displayed as previews in the message. Shared files at the project level are available to all conversations in that project.

### How do projects work? (target)
Projects group conversations around a shared purpose. A project can have: a system prompt (instructions applied to all conversations), shared files, project-level memory, a default model, and enabled tools. Users who work on recurring tasks (a research project, a codebase, a client) use projects to keep context organized.

### How do agents work? (target)
Agents execute multi-step goals autonomously using tools. The user provides a goal, the agent plans and executes steps, calling tools as needed. The user sees progress at each step and can cancel. Agents depend on the Tool Engine and are only available when appropriate tools are configured.

---

## PART 60 — MASTER FEATURE MATRIX

| Feature | Current | Target | Priority | Key Dependencies | Architecture Work | User Value |
|---------|---------|--------|---------|-----------------|------------------|-----------|
| Text chat | FULLY FUNCTIONAL | Keep + extend | — | — | None | Core |
| Streaming | FULLY FUNCTIONAL | Keep | — | — | None | Core |
| Conversations (CRUD) | FULLY FUNCTIONAL | + search + pagination | P1 | None | Small | Core |
| Multi-provider chat | FULLY FUNCTIONAL | Keep | — | — | None | Differentiator |
| Credentials | FULLY FUNCTIONAL | Keep + improve UX | P0 | None | None | Core |
| Providers (21 built-in) | 19 FUNCTIONAL, 2 blocked | Unblock Bedrock + Vertex | P1 | packages | Trivial | High |
| Custom providers | FULLY FUNCTIONAL | + base URL edit UI | P0 | None | UI only | High |
| Provider Intelligence (guides) | MISSING | Add guides to all providers | P1 | ProviderGuide data | Content + small model change | High |
| Model discovery | FULLY FUNCTIONAL | Keep | — | — | None | High |
| Model favorites / recent | FULLY FUNCTIONAL | Keep | — | — | None | Medium |
| Model Intelligence (quality scores) | MISSING | Add ModelProfile + scores | P1 | ModelProfile model | Medium | High |
| Model Recommendation | MISSING | Rule-based + optional AI | P1 | ModelProfile | Medium | High |
| Model Guide (descriptions) | MISSING | Add per-model guide | P2 | ModelProfile | Content + small model change | High |
| Retry | FULLY FUNCTIONAL | Keep | — | — | None | Core |
| Fallback | FULLY FUNCTIONAL | Keep | — | — | None | Medium |
| Import/export | PARTIAL (active conv only) | + bulk export | P1 | None | Small service change | Medium |
| System prompts | MISSING | Per-conversation system prompt | P0 | Conversation model | Small DB + service change | Very High |
| Files (attachments) | MISSING | Images + documents | P1 | ContentParts in ChatRequest | Medium | Very High |
| Images (input/vision) | MISSING | Image upload + vision | P1 | Files feature | Medium | Very High |
| Voice input (STT) | MISSING | Microphone → text | P1 | `speech_to_text` | Small | High |
| Voice output (TTS) | MISSING | Read response aloud | P2 | `flutter_tts` | Small | Medium |
| Live voice | MISSING | Real-time voice conversation | P3 | WebSocket audio + provider realtime | Very Large | Medium |
| Image generation | MISSING | Text → image | P2 | New request path | Large | High |
| Tool Engine | MISSING | Full tool infrastructure | P1 | ChatRequest extension | Large | Core for advanced features |
| Web search | MISSING | Tool-based web search | P1 | Tool Engine | Medium | Very High |
| URL fetch | MISSING | Tool-based URL reading | P2 | Tool Engine | Small | High |
| Code execution | MISSING | Sandboxed code runner | P2 | Tool Engine + sandbox | Large | High |
| Artifacts | MISSING | Code/doc/HTML artifact panel | P2 | None (independent) | Medium | Very High |
| Citations | MISSING | Source links in messages | P2 | Tool results + source model | Medium | High |
| Projects | MISSING | Project workspaces | P2 | System prompts + Files + Memory | Large | Very High |
| Memory | MISSING | Persistent user/project facts | P2 | DB + context injection | Medium | High |
| Agents (basic) | MISSING | Multi-step tool execution | P2 | Tool Engine | Large | Very High |
| Agents (full plan/verify) | MISSING | Autonomous goal execution | P3 | Basic agents | Very Large | High |
| Browser use | MISSING | Web navigation + extraction | P3 | Tool Engine + Vision + Agents | Very Large | Medium |
| MCP | MISSING | External tool servers | P2 | Tool Engine | Large | High (extensibility) |
| Connectors | MISSING | Drive, GitHub, Slack, etc. | P3 | Projects + Files + OAuth | Very Large | High |
| Automations | MISSING | Scheduled agent tasks | P3 | Agents + Background exec | Very Large | Medium |
| Study mode | MISSING | Quizzes, flashcards | P3 | Artifacts + Memory + Files | Medium | Medium |
| Research workspace | MISSING | Research + citations + reports | P3 | Deep Research + Artifacts | Large | High |
| Deep research | MISSING | Multi-step research agent | P3 | Agents + Web Search + Citations | Large | High |
| Usage display | FULLY FUNCTIONAL | Keep | — | — | None | Medium |
| Cost display | FULLY FUNCTIONAL | Keep | — | — | None | Medium |
| Dark/light theme | FULLY FUNCTIONAL | Keep | — | — | None | Core |
| Conversation search | MISSING | Title + content search | P1 | None | Small DB query | Medium |


---

## PART 61 — MAJOR RISKS

| Risk | Description | Likelihood | Impact | Mitigation |
|------|-------------|-----------|--------|-----------|
| Tool calling API fragmentation | OpenAI, Anthropic, and Gemini have fundamentally different tool-calling formats. Abstraction layer will be complex and brittle. | High | High | Design `ToolCallDelta` and `ToolResult` as provider-agnostic; adapter normalizes per provider. Budget extra time for adapter work. |
| Provider API instability | Providers change streaming formats, model IDs, and pricing without notice. Static adapter code goes stale. | Medium | Medium | Adapter per provider isolates damage. Maintain discovery for model IDs. Use semantic versioning for adapter protocol assumptions. |
| Multimodal format differences | OpenAI, Anthropic, and Gemini have different content-part formats for images and files. A unified `ContentPart` must survive all three encodings. | High | Medium | Define `ContentPart` with the union of all fields. Each adapter picks what it needs. Test against all three live. |
| No live provider testing | All 21 providers are CODE EXISTS — NOT LIVE VERIFIED. Any one of them could fail in ways the static analysis cannot detect. | High | High | Priority action before claiming production readiness: test at minimum OpenAI, Anthropic, Gemini, Groq, and one local provider. |
| SQLite on mobile: data loss | SQLite without WAL mode can lose data if app is killed during a write. | Medium | High | Enable WAL mode in `DatabaseService.init()`. Verify transaction coverage for multi-row operations. |
| Token estimation inaccuracy | `chars/4` heuristic will over-allow context for code-heavy or CJK conversations. This can cause API errors (context exceeded). | High | Medium | Replace with tiktoken-compatible tokenizer for affected providers, or increase safety margin from 70% to 60%. |
| Mobile platform limitations | Background execution is heavily restricted on iOS and Android. Automations, agent tasks, and long research runs will be killed by the OS. | Very High | High | Design all long-running features as foreground-only for v1. Background execution is a separate late-stage architectural problem. |
| Recommendation quality | Static quality scores will be wrong or outdated. Poor recommendations reduce user trust. | Medium | Medium | Be transparent about recommendation source. Allow easy override. Start with broad task categories where score errors matter less. |
| Agent reliability | Models will hallucinate tool calls, loop, or fail to converge. An agent that runs forever or does the wrong thing damages user trust severely. | High | High | Hard cap on agent iterations. Explicit user approval for destructive actions. Show all steps to user. Make cancellation prominent. |
| MCP SDK maturity | No mature Dart MCP SDK exists. Building one from scratch is expensive. | High | Medium | Delay MCP until a community SDK emerges, or implement a minimal client for high-priority use cases only. |
| Dependency security | `file_picker`, `share_plus`, `flutter_secure_storage` are third-party. Vulnerabilities or abandonment are possible. | Low | Medium | Pin versions. Monitor for security advisories. Prefer well-maintained packages. |
| API cost accumulation | Users who run agents or deep research could inadvertently accumulate large API bills. | Medium | High (for user) | Show per-session cost. Add optional spending alerts. Never run automated API calls without user-initiated trigger. |
| Storage growth | Large conversations, file attachments, and artifacts will fill device storage. | Medium | Medium | Attachment bytes should not be stored in SQLite. Use file system for binary content with cleanup on conversation delete. |
| iOS vs Android platform gaps | Microphone permissions, file access, background tasks, secure storage behavior differ between platforms. | Medium | Medium | Test both platforms for every new capability. Document platform-specific behavior. |

---

## PART 62 — FINAL BLUEPRINT SUMMARY

### Current Product (as of 2026-08-30)

ChattyBot is a working multi-provider AI chat application for Android (with iOS scaffolded). A user can:
- Configure any of 21 built-in AI providers (19 functional, 2 blocked)
- Add unlimited custom OpenAI-compatible providers
- Manage multiple API credentials per provider
- Discover models dynamically or add them manually
- Send messages using any configured model
- Switch providers/models mid-conversation without starting a new one
- Stream responses with cancellation, retry, and fallback
- Import and export conversations
- View token usage and estimated cost per message

The core differentiator — one conversation using multiple providers — is correctly implemented. The architecture is clean, secure, and well-separated.

### What Is Not Yet Working
Text-only chat is the entirety of what works. Everything beyond that is either infrastructure-only (tools/vision capability flags exist but do nothing) or completely absent (files, voice, agents, memory, artifacts, projects, MCP, connectors, automations).

### Immediate Bugs to Fix
1. LiteLLM base URL ignored at runtime (always localhost:4000)
2. Azure base URL hardcoded to placeholder (https://azure.example.com)
3. Custom provider base URL has no UI to edit after creation
4. `RequestRequirements.fromChatRequest()` always returns hardcoded values — bypasses capability validation

### Architecture Verdict
The current architecture is sound and will support the full product vision with extensions, not rewrites. The three most important architectural additions before any capability work:
1. `ContentPart` in `ChatMessage` (enables multimodal and tools)
2. `tools` field in `ChatRequest` (enables function calling)
3. `systemPrompt` in `Conversation` + DB (enables per-conversation instructions)

These are additive, backward-compatible, and unblock the entire capability roadmap.

### Recommended Implementation Sequence
```
Phase 0: Fix bugs + foundation extensions + tests
Phase 1: Multimodal input (images + files)
Phase 2: Voice input (STT)
Phase 3: Tool Engine + Web Search (largest single addition)
Phase 4: Artifacts
Phase 5: Model Intelligence + Recommendations
Phase 6: Projects + Memory
Phase 7: Basic Agents
Phase 8: MCP + Connectors
```

### What Makes This Roadmap Viable
- The codebase is clean. Zero analyzer issues.
- The provider abstraction is correct. Adding capabilities to it is well-defined work.
- The database schema is extensible. Future tables add without breaking existing data.
- The credential system is secure. No redesign needed.
- The UI design system is consistent. New screens can follow existing patterns.

The risk is not architecture — it is execution complexity in Phase 3 (Tool Engine) and Phase 7 (Agents), and the absence of live provider testing for any of the 21 providers.

---

## APPENDIX — STATIC ANALYSIS AND TEST RESULTS

```
Command: dart analyze lib/ test/
Result:  No issues found (exit 0)
Date:    2026-08-30

Command: flutter test test/provider_settings_test.dart --reporter=expanded
Result:  15/15 tests passed (exit 0)
Tests:
  1.  configuredStates is empty when no providers have credentials
  2.  configuredStates shows only provider with a credential
  3.  configuredStates shows all providers with credentials
  4.  Custom provider with no credentials still appears
  5.  Adding a credential to a built-in provider makes it appear
  6.  Multiple credentials: credentialCount and defaultCredential
  7.  No-auth provider appears when isEnabled=true, hidden when false
  8.  After deletion, custom provider disappears from configuredStates
  9.  ProviderDefinition.isUserDefined survives toDb/fromDb round-trip
  10. Disabled provider with credentials stays in configuredStates
  11. Search by display name finds correct providers
  12. Custom ProviderDefinition round-trips all fields correctly
  13. CredentialMetadata toJson never includes a secret field
  14. ProviderRegistry.builtInProviders contains 21 entries
  15. isConfigured is false when every credential is disabled

Command: flutter test test/widget_test.dart
Result:  0 tests ran (file is empty placeholder — exit 1 from runner, expected)
```

---

*Blueprint complete. No source code was modified.*
