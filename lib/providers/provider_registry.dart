import '../errors.dart';
import '../models/provider_definition.dart';
import '../services/database_service.dart';
import 'ai_provider.dart';

/// Central registry that maps provider IDs to their [AIProvider] adapter
/// instances.
///
/// Responsibilities:
///   - Hold the list of built-in [ProviderDefinition] entries.
///   - Seed the database with built-in providers on first run.
///   - Look up the correct [AIProvider] adapter for a given provider ID.
///   - Support dynamically registered user-defined providers.
///
/// Adding a new provider requires:
///   1. A new [ProviderDefinition] constant below.
///   2. A concrete [AIProvider] subclass in lib/providers/adapters/.
///   3. Registering the adapter in [_buildAdapters].
///
/// Nothing in Conversation, Message, ChatProvider, or the main UI needs to
/// change when a new provider is added.
class ProviderRegistry {
  ProviderRegistry._();
  static final ProviderRegistry instance = ProviderRegistry._();

  final Map<String, AIProvider> _adapters = {};
  bool _initialized = false;

  // ── Built-in provider definitions ────────────────────────────────────────

  static final List<ProviderDefinition> builtInProviders = [
    // ── Direct providers ────────────────────────────────────────────────────
    ProviderDefinition(
      id: 'openai',
      displayName: 'OpenAI',
      type: ProviderType.direct,
      baseUrl: 'https://api.openai.com/v1',
      authType: AuthType.apiKey,
      supportsModelDiscovery: true,
    ),
    ProviderDefinition(
      id: 'anthropic',
      displayName: 'Anthropic',
      type: ProviderType.direct,
      baseUrl: 'https://api.anthropic.com',
      authType: AuthType.apiKey,
      supportsModelDiscovery: false, // Anthropic has no /models endpoint
      supportsManualModels: true,
    ),
    ProviderDefinition(
      id: 'google',
      displayName: 'Google Gemini',
      type: ProviderType.direct,
      baseUrl: 'https://generativelanguage.googleapis.com',
      authType: AuthType.apiKey,
      supportsModelDiscovery: true,
    ),
    ProviderDefinition(
      id: 'xai',
      displayName: 'xAI (Grok)',
      type: ProviderType.direct,
      baseUrl: 'https://api.x.ai/v1',
      authType: AuthType.apiKey,
      supportsModelDiscovery: true,
    ),
    ProviderDefinition(
      id: 'mistral',
      displayName: 'Mistral AI',
      type: ProviderType.direct,
      baseUrl: 'https://api.mistral.ai/v1',
      authType: AuthType.apiKey,
      supportsModelDiscovery: true,
    ),
    ProviderDefinition(
      id: 'deepseek',
      displayName: 'DeepSeek',
      type: ProviderType.direct,
      baseUrl: 'https://api.deepseek.com/v1',
      authType: AuthType.apiKey,
      supportsModelDiscovery: true,
    ),
    ProviderDefinition(
      id: 'cohere',
      displayName: 'Cohere',
      type: ProviderType.direct,
      baseUrl: 'https://api.cohere.com/v2',
      authType: AuthType.apiKey,
      supportsModelDiscovery: true,
    ),
    ProviderDefinition(
      id: 'perplexity',
      displayName: 'Perplexity',
      type: ProviderType.direct,
      baseUrl: 'https://api.perplexity.ai',
      authType: AuthType.apiKey,
      supportsModelDiscovery: false,
      supportsManualModels: true,
    ),
    ProviderDefinition(
      id: 'groq',
      displayName: 'Groq',
      type: ProviderType.direct,
      baseUrl: 'https://api.groq.com/openai/v1',
      authType: AuthType.apiKey,
      supportsModelDiscovery: true,
    ),
    ProviderDefinition(
      id: 'cerebras',
      displayName: 'Cerebras',
      type: ProviderType.direct,
      baseUrl: 'https://api.cerebras.ai/v1',
      authType: AuthType.apiKey,
      supportsModelDiscovery: true,
    ),
    ProviderDefinition(
      id: 'together',
      displayName: 'Together AI',
      type: ProviderType.direct,
      baseUrl: 'https://api.together.xyz/v1',
      authType: AuthType.apiKey,
      supportsModelDiscovery: true,
    ),
    ProviderDefinition(
      id: 'fireworks',
      displayName: 'Fireworks AI',
      type: ProviderType.direct,
      baseUrl: 'https://api.fireworks.ai/inference/v1',
      authType: AuthType.apiKey,
      supportsModelDiscovery: true,
    ),

    // ── Gateways ────────────────────────────────────────────────────────────
    ProviderDefinition(
      id: 'openrouter',
      displayName: 'OpenRouter',
      type: ProviderType.gateway,
      baseUrl: 'https://openrouter.ai/api/v1',
      authType: AuthType.apiKey,
      supportsModelDiscovery: true,
    ),
    // GoRouter (gorouter.app) — QuantumNous/new-api instance.
    // Authentication: Bearer token generated from https://gorouter.app
    //   (Console → Token Management → Create token).
    // Model discovery via GET /v1/models works when the token is valid.
    // If discovery fails, fall back to supportsManualModels to add model IDs
    // directly (e.g. gpt-3.5-turbo, claude-3-haiku-20240307, gemini-2.5-flash).
    ProviderDefinition(
      id: 'gorouter',
      displayName: 'GoRouter',
      type: ProviderType.gateway,
      baseUrl: 'https://gorouter.app/v1',
      authType: AuthType.apiKey,
      supportsModelDiscovery: true,
      supportsManualModels: true,
    ),
    ProviderDefinition(
      id: 'litellm',
      displayName: 'LiteLLM',
      type: ProviderType.gateway,
      baseUrl: 'http://localhost:4000/v1',
      authType: AuthType.apiKey,
      supportsModelDiscovery: true,
    ),
    ProviderDefinition(
      id: 'portkey',
      displayName: 'Portkey',
      type: ProviderType.gateway,
      baseUrl: 'https://api.portkey.ai/v1',
      authType: AuthType.apiKey,
      supportsModelDiscovery: false,
      supportsManualModels: true,
    ),

    // ── Cloud platforms ─────────────────────────────────────────────────────
    ProviderDefinition(
      id: 'azure_openai',
      displayName: 'Azure OpenAI',
      type: ProviderType.direct,
      baseUrl:
          'https://YOUR-RESOURCE.openai.azure.com/openai/deployments/YOUR-DEPLOYMENT',
      authType: AuthType.apiKey,
      supportsModelDiscovery: false,
      supportsManualModels: true,
    ),
    ProviderDefinition(
      id: 'bedrock',
      displayName: 'AWS Bedrock',
      type: ProviderType.direct,
      baseUrl: 'https://bedrock-runtime.us-east-1.amazonaws.com',
      authType: AuthType.basicAuth, // stores accessKeyId:secretKey pair
      supportsModelDiscovery: false,
      supportsManualModels: true,
    ),
    ProviderDefinition(
      id: 'vertex_ai',
      displayName: 'Google Vertex AI',
      type: ProviderType.direct,
      baseUrl: 'https://us-central1-aiplatform.googleapis.com/v1',
      authType: AuthType.bearerToken, // service account JSON → token exchange
      supportsModelDiscovery: false,
      supportsManualModels: true,
    ),

    // ── Local / self-hosted ─────────────────────────────────────────────────
    ProviderDefinition(
      id: 'ollama',
      displayName: 'Ollama',
      type: ProviderType.local,
      baseUrl: 'http://localhost:11434',
      authType: AuthType.none,
      supportsModelDiscovery: true,
    ),
    ProviderDefinition(
      id: 'lmstudio',
      displayName: 'LM Studio',
      type: ProviderType.local,
      baseUrl: 'http://localhost:1234/v1',
      authType: AuthType.none,
      supportsModelDiscovery: true,
    ),
    ProviderDefinition(
      id: 'vllm',
      displayName: 'vLLM',
      type: ProviderType.local,
      baseUrl: 'http://localhost:8000/v1',
      authType: AuthType.none,
      supportsModelDiscovery: true,
    ),
  ];

  // ── Init ──────────────────────────────────────────────────────────────────

  /// Must be called once during app startup, after the database is ready.
  /// Registers all built-in provider definitions in the DB (ignore on
  /// conflict so user overrides are preserved) and registers all adapters
  /// in memory.
  Future<void> init(Map<String, AIProvider> adapters) async {
    if (_initialized) return;
    _initialized = true;

    // Persist built-in definitions. ConflictAlgorithm.ignore means we never
    // overwrite user changes to baseUrl / isEnabled for a built-in provider.
    final db = DatabaseService.instance;
    for (final def in builtInProviders) {
      if (!await db.providerExists(def.id)) {
        await db.upsertProvider(def);
      }
    }

    _adapters.addAll(adapters);
  }

  // ── Adapter lookup ────────────────────────────────────────────────────────

  /// Returns the adapter for [providerId].
  /// Throws [UnknownProviderError] if no adapter is registered.
  AIProvider getAdapter(String providerId) {
    final adapter = _adapters[providerId];
    if (adapter == null) {
      throw UnknownProviderError(
        'No adapter registered for provider "$providerId".',
      );
    }
    return adapter;
  }

  bool hasAdapter(String providerId) => _adapters.containsKey(providerId);

  // ── Dynamic adapter registration (custom providers) ───────────────────────

  void registerAdapter(String providerId, AIProvider adapter) {
    _adapters[providerId] = adapter;
  }

  void unregisterAdapter(String providerId) {
    _adapters.remove(providerId);
  }

  /// All IDs for which an adapter exists.
  Iterable<String> get registeredProviderIds => _adapters.keys;
}
