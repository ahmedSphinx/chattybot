/// Static intelligence catalog.
///
/// Contains [ProviderIntelligence] and [ModelProfile] records for all 21
/// built-in providers and their most commonly used models.
///
/// Provenance rules:
///   - Provider descriptions are based on publicly available documentation.
///   - Quality indicators are curated assessments, not benchmark scores.
///   - Pricing is indicative only and may not reflect current rates.
///   - All URLs must be official provider URLs verified at time of authoring.
///   - Unknown data is explicitly marked rather than estimated.
///
/// Catalog version: 1.0 (2026-08-30)

library;

import 'model_profile.dart';
import 'provider_intelligence.dart';

// ─────────────────────────────────────────────────────────────────────────
// Quality shorthand helpers (keep catalog entries readable)
// ─────────────────────────────────────────────────────────────────────────

const _src = IntelligenceSource.curatedOfficial;

QualityIndicator _qi(QualityLevel l, [String? note]) =>
    QualityIndicator(level: l, note: note, source: _src);

const _excellent = QualityLevel.excellent;
const _good      = QualityLevel.good;
const _adequate  = QualityLevel.adequate;
// ignore: unused_element
const _unknown   = QualityLevel.unknown;

// ═══════════════════════════════════════════════════════════════════════════
// INTELLIGENCE CATALOG — registry
// ═══════════════════════════════════════════════════════════════════════════

/// Central, immutable registry for all provider and model intelligence.
///
/// Access via [IntelligenceCatalog.providers] and [IntelligenceCatalog.models].
abstract final class IntelligenceCatalog {
  IntelligenceCatalog._();

  // ── Provider lookup ───────────────────────────────────────────────────────

  /// All provider intelligence records, keyed by [ProviderDefinition.id].
  static final Map<String, ProviderIntelligence> providers = {
    for (final p in _providerList) p.providerId: p,
  };

  static ProviderIntelligence? forProvider(String providerId) =>
      providers[providerId];

  // ── Model lookup ──────────────────────────────────────────────────────────

  /// All model profiles, keyed by compoundKey ('providerId::modelId').
  static final Map<String, ModelProfile> models = {
    for (final m in _modelList) m.compoundKey: m,
  };

  static ModelProfile? forModel(String providerId, String modelId) =>
      models['$providerId::$modelId'];

  static ModelProfile? forCompoundKey(String compoundKey) =>
      models[compoundKey];

  /// Returns all profiles for a given provider.
  static List<ModelProfile> modelsForProvider(String providerId) =>
      _modelList.where((m) => m.providerId == providerId).toList();

  /// Returns all profiles matching any of the given use cases.
  static List<ModelProfile> modelsForUseCase(UseCase useCase) =>
      _modelList.where((m) => m.supportsUseCase(useCase)).toList();

  // ── Version ───────────────────────────────────────────────────────────────

  static const String catalogVersion = '1.0';
  static const String catalogDate = '2026-08-30';
}

// ═══════════════════════════════════════════════════════════════════════════
// PROVIDER INTELLIGENCE DATA
// ═══════════════════════════════════════════════════════════════════════════

const List<ProviderIntelligence> _providerList = [

  // ── OpenAI ──────────────────────────────────────────────────────────────

  ProviderIntelligence(
    providerId: 'openai',
    displayName: 'OpenAI',
    tagline: 'GPT-4o, o3, DALL·E — leading general-purpose AI models',
    guide: ProviderGuide(
      description:
          'OpenAI offers GPT-4o, o3, and other state-of-the-art models for '
          'text, vision, and image generation through a REST API.',
      strengths: [
        'Very broad model selection covering text, vision, and image generation',
        'Strong general reasoning and instruction-following',
        'Excellent tool/function calling support',
        'Extensive documentation and wide ecosystem support',
      ],
      limitations: [
        'Higher cost compared to smaller providers for equivalent tasks',
        'Rate limits on free tier can be restrictive',
      ],
      recommendedFor: [
        'General-purpose assistants',
        'Coding help',
        'Vision and multimodal tasks',
        'Applications requiring reliable tool calling',
      ],
      hasFreeTier: false,
      billingModel: 'Pay-per-token. Input and output tokens billed separately.',
      limits: [
        'Rate limits depend on usage tier; higher tiers unlock faster access',
        'Context windows vary by model (up to 128k tokens for GPT-4o)',
      ],
      setupSteps: [
        'Create an account at platform.openai.com',
        'Add a payment method in the Billing section',
        'Go to API Keys and create a new key',
        'Copy the key and paste it in ChattyBot Settings → Providers → OpenAI → Add Credential',
        'Tap Test to verify the connection',
      ],
      testingTip: 'Use "Test connection" to verify the key is valid. '
          'A 401 error means the key is incorrect or has no permissions.',
      credentialGuide: CredentialGuide(
        credentialType: 'API key from the OpenAI platform',
        steps: [
          'Sign in at platform.openai.com',
          'Click your profile → API keys',
          'Click "Create new secret key"',
          'Give it a name (e.g. ChattyBot)',
          'Copy the key immediately — it will only be shown once',
          'Paste it in ChattyBot → Settings → Providers → OpenAI → Add Credential',
        ],
        whereToFind: 'platform.openai.com → API keys',
        permissionsNote: 'Default permissions are sufficient. '
            'Restrict to "All" or specific model access if needed.',
        commonErrors: [
          '401 Unauthorized: API key is incorrect or has been revoked',
          '429 Too Many Requests: You have hit your rate limit; wait or upgrade your plan',
          '402 Payment Required: Add or update your billing method',
        ],
        officialLink: OfficialLink(
          label: 'OpenAI API Keys',
          url: 'https://platform.openai.com/api-keys',
        ),
      ),
      troubleshooting: [
        'If models are not loading, click Refresh in the provider settings',
        'If you see "insufficient_quota", add a payment method at platform.openai.com/account/billing',
      ],
      officialLinks: [
        OfficialLink(label: 'Documentation', url: 'https://platform.openai.com/docs'),
        OfficialLink(label: 'API Keys', url: 'https://platform.openai.com/api-keys'),
        OfficialLink(label: 'Pricing', url: 'https://openai.com/api/pricing'),
        OfficialLink(label: 'Status', url: 'https://status.openai.com'),
      ],
      source: IntelligenceSource.curatedOfficial,
      catalogVersion: IntelligenceCatalog.catalogVersion,
    ),
  ),

  // ── Anthropic ────────────────────────────────────────────────────────────

  ProviderIntelligence(
    providerId: 'anthropic',
    displayName: 'Anthropic',
    tagline: 'Claude — safety-focused AI with exceptional reasoning',
    guide: ProviderGuide(
      description:
          'Anthropic builds Claude, a family of safety-focused models '
          'known for careful reasoning, long context, and thoughtful responses.',
      strengths: [
        'Excellent at nuanced reasoning and careful analysis',
        'Very large context window (200k tokens on Claude 3+)',
        'Strong at following complex instructions precisely',
        'Good at writing and creative tasks',
        'Safety-focused design reduces harmful outputs',
      ],
      limitations: [
        'No automatic model discovery — models must be added manually or use the static list',
        'Can be slower than Groq-hosted alternatives',
      ],
      recommendedFor: [
        'Long document analysis',
        'Complex reasoning tasks',
        'Careful, nuanced writing',
        'Code review and analysis',
      ],
      hasFreeTier: false,
      billingModel: 'Pay-per-token. Input and output priced separately per model.',
      limits: [
        'Rate limits by tier; Haiku has higher rate limits than Opus',
        'Context window: 200k tokens across the Claude 3 family',
      ],
      setupSteps: [
        'Create an account at console.anthropic.com',
        'Go to API Keys and create a new key',
        'Copy the key',
        'In ChattyBot, go to Settings → Providers → Anthropic → Add Credential',
        'Paste the key and tap Test',
      ],
      credentialGuide: CredentialGuide(
        credentialType: 'API key from the Anthropic console',
        steps: [
          'Sign in at console.anthropic.com',
          'Go to Settings → API Keys',
          'Click "Create Key"',
          'Name it (e.g. ChattyBot) and copy it immediately',
          'Paste it into ChattyBot → Settings → Providers → Anthropic → Add Credential',
        ],
        whereToFind: 'console.anthropic.com → Settings → API Keys',
        commonErrors: [
          '401: Invalid API key — check you copied it correctly',
          '529: Overloaded — Anthropic is experiencing high traffic; retry later',
        ],
        officialLink: OfficialLink(
          label: 'Anthropic Console',
          url: 'https://console.anthropic.com',
        ),
      ),
      troubleshooting: [
        'Anthropic does not expose a /models endpoint, so the model list is static. '
            'If a new Claude model is not appearing, it will be added in a catalog update.',
        'If you see 529 Overloaded, wait a few minutes and try again.',
      ],
      officialLinks: [
        OfficialLink(label: 'Console', url: 'https://console.anthropic.com'),
        OfficialLink(label: 'Documentation', url: 'https://docs.anthropic.com'),
        OfficialLink(label: 'Pricing', url: 'https://anthropic.com/pricing'),
      ],
      source: IntelligenceSource.curatedOfficial,
      catalogVersion: IntelligenceCatalog.catalogVersion,
    ),
  ),

  // ── Google Gemini ────────────────────────────────────────────────────────

  ProviderIntelligence(
    providerId: 'google',
    displayName: 'Google Gemini',
    tagline: 'Gemini — Google\'s multimodal AI via AI Studio',
    guide: ProviderGuide(
      description:
          'Google Gemini models via the Generative Language API (AI Studio). '
          'Supports text, vision, and structured output.',
      strengths: [
        'Generous free tier via AI Studio',
        'Very large context window (Gemini 1.5 Pro: up to 2M tokens)',
        'Strong multimodal support (text + images)',
        'Fast inference on Flash models',
        'Live model discovery from /models endpoint',
      ],
      limitations: [
        'Rate limits on free tier can be quite restrictive for heavy use',
        'Quality on some tasks slightly behind GPT-4o / Claude on benchmarks',
      ],
      recommendedFor: [
        'Long document analysis and very long contexts',
        'Vision and multimodal tasks',
        'Cost-sensitive use cases (free tier)',
        'Fast responses (Gemini Flash)',
      ],
      hasFreeTier: true,
      freeTierDescription: 'Generous free tier via Google AI Studio. '
          'Rate limits apply but suitable for personal use.',
      billingModel: 'Pay-per-token when using the paid tier. Free tier available.',
      setupSteps: [
        'Go to aistudio.google.com',
        'Sign in with a Google account',
        'Click "Get API key" → "Create API key in new project"',
        'Copy the key',
        'In ChattyBot, go to Settings → Providers → Google Gemini → Add Credential',
        'Paste the key and tap Test',
      ],
      credentialGuide: CredentialGuide(
        credentialType: 'API key from Google AI Studio',
        steps: [
          'Open aistudio.google.com',
          'Click "Get API key" in the left sidebar',
          'Click "Create API key" and select or create a Google Cloud project',
          'Copy the generated key',
          'Paste it into ChattyBot → Settings → Providers → Google Gemini → Add Credential',
        ],
        whereToFind: 'aistudio.google.com → Get API key',
        commonErrors: [
          'API_KEY_INVALID: Key not yet active or copied incorrectly',
          '429 RESOURCE_EXHAUSTED: Free tier quota exceeded; wait or upgrade',
        ],
        officialLink: OfficialLink(
          label: 'Google AI Studio',
          url: 'https://aistudio.google.com',
        ),
      ),
      officialLinks: [
        OfficialLink(label: 'AI Studio', url: 'https://aistudio.google.com'),
        OfficialLink(label: 'Documentation', url: 'https://ai.google.dev/docs'),
        OfficialLink(label: 'Pricing', url: 'https://ai.google.dev/pricing'),
      ],
      source: IntelligenceSource.curatedOfficial,
      catalogVersion: IntelligenceCatalog.catalogVersion,
    ),
  ),

  // ── xAI ──────────────────────────────────────────────────────────────────

  ProviderIntelligence(
    providerId: 'xai',
    displayName: 'xAI',
    tagline: 'Grok — xAI\'s fast reasoning models',
    guide: ProviderGuide(
      description:
          'xAI builds the Grok family of models, known for fast inference '
          'and strong reasoning capabilities.',
      strengths: [
        'Fast inference',
        'Strong reasoning models (Grok)',
        'OpenAI-compatible API makes migration easy',
      ],
      limitations: [
        'Smaller model selection than OpenAI or Anthropic',
      ],
      recommendedFor: [
        'Reasoning tasks',
        'Fast responses',
        'OpenAI-compatible workflows',
      ],
      hasFreeTier: false,
      setupSteps: [
        'Create an account at console.x.ai',
        'Generate an API key',
        'Add it in ChattyBot → Settings → Providers → xAI',
      ],
      credentialGuide: CredentialGuide(
        credentialType: 'API key from the xAI console',
        steps: [
          'Sign in at console.x.ai',
          'Navigate to API Keys',
          'Create a new key and copy it',
          'Add it in ChattyBot → Settings → Providers → xAI → Add Credential',
        ],
        whereToFind: 'console.x.ai → API Keys',
        commonErrors: ['401: Invalid API key'],
        officialLink: OfficialLink(label: 'xAI Console', url: 'https://console.x.ai'),
      ),
      officialLinks: [
        OfficialLink(label: 'Console', url: 'https://console.x.ai'),
        OfficialLink(label: 'Documentation', url: 'https://docs.x.ai'),
      ],
      source: IntelligenceSource.curatedOfficial,
      catalogVersion: IntelligenceCatalog.catalogVersion,
    ),
  ),

  // ── Mistral ───────────────────────────────────────────────────────────────

  ProviderIntelligence(
    providerId: 'mistral',
    displayName: 'Mistral AI',
    tagline: 'European AI — efficient models with strong multilingual support',
    guide: ProviderGuide(
      description:
          'Mistral AI is a French AI company offering efficient open-weight '
          'and proprietary models with strong multilingual capabilities.',
      strengths: [
        'Excellent multilingual support, especially European languages',
        'Efficient models with good quality-to-cost ratio',
        'Open-weight models available for self-hosting',
        'Strong coding capability (Codestral)',
      ],
      limitations: [
        'Smaller ecosystem than OpenAI',
        'Some advanced reasoning models are newer and less evaluated',
      ],
      recommendedFor: [
        'Multilingual tasks (especially French, Spanish, German)',
        'Cost-efficient text generation',
        'Coding (Codestral)',
        'EU data residency requirements',
      ],
      hasFreeTier: false,
      billingModel: 'Pay-per-token.',
      setupSteps: [
        'Create an account at console.mistral.ai',
        'Go to API Keys → Create new key',
        'Copy the key and add it in ChattyBot → Settings → Providers → Mistral AI',
      ],
      credentialGuide: CredentialGuide(
        credentialType: 'API key from the Mistral console',
        steps: [
          'Sign in at console.mistral.ai',
          'Go to API Keys',
          'Create a new key and copy it',
          'Add it in ChattyBot → Settings → Providers → Mistral AI → Add Credential',
        ],
        whereToFind: 'console.mistral.ai → API Keys',
        commonErrors: ['401: Invalid API key'],
        officialLink: OfficialLink(label: 'Mistral Console', url: 'https://console.mistral.ai'),
      ),
      officialLinks: [
        OfficialLink(label: 'Console', url: 'https://console.mistral.ai'),
        OfficialLink(label: 'Documentation', url: 'https://docs.mistral.ai'),
      ],
      source: IntelligenceSource.curatedOfficial,
      catalogVersion: IntelligenceCatalog.catalogVersion,
    ),
  ),

  // ── DeepSeek ──────────────────────────────────────────────────────────────

  ProviderIntelligence(
    providerId: 'deepseek',
    displayName: 'DeepSeek',
    tagline: 'DeepSeek — powerful reasoning models at low cost',
    guide: ProviderGuide(
      description:
          'DeepSeek offers high-capability reasoning and coding models at '
          'competitive prices, with an OpenAI-compatible API.',
      strengths: [
        'Very strong reasoning and coding performance',
        'Significantly lower cost than comparable frontier models',
        'OpenAI-compatible API',
        'Extended thinking / chain-of-thought on R1 series',
      ],
      limitations: [
        'Data residency: servers are based in China',
        'Rate limits may apply at peak times',
      ],
      recommendedFor: [
        'Reasoning and math tasks',
        'Coding assistance',
        'Cost-conscious workloads',
        'Chain-of-thought analysis (DeepSeek-R1)',
      ],
      hasFreeTier: false,
      billingModel: 'Pay-per-token at competitive rates.',
      setupSteps: [
        'Create an account at platform.deepseek.com',
        'Go to API Keys and create a new key',
        'Add it in ChattyBot → Settings → Providers → DeepSeek',
      ],
      credentialGuide: CredentialGuide(
        credentialType: 'API key from the DeepSeek platform',
        steps: [
          'Sign in at platform.deepseek.com',
          'Navigate to API Keys',
          'Create a key and copy it',
          'Add it in ChattyBot → Settings → Providers → DeepSeek → Add Credential',
        ],
        whereToFind: 'platform.deepseek.com → API Keys',
        commonErrors: ['401: Invalid key', '402: Insufficient balance'],
        officialLink: OfficialLink(label: 'DeepSeek Platform', url: 'https://platform.deepseek.com'),
      ),
      officialLinks: [
        OfficialLink(label: 'Platform', url: 'https://platform.deepseek.com'),
        OfficialLink(label: 'Documentation', url: 'https://platform.deepseek.com/api-docs'),
      ],
      source: IntelligenceSource.curatedOfficial,
      catalogVersion: IntelligenceCatalog.catalogVersion,
    ),
  ),

  // ── Cohere ────────────────────────────────────────────────────────────────

  ProviderIntelligence(
    providerId: 'cohere',
    displayName: 'Cohere',
    tagline: 'Enterprise NLP — Command models with built-in web search',
    guide: ProviderGuide(
      description:
          'Cohere specialises in enterprise NLP with Command models that '
          'support tool use and built-in web search.',
      strengths: [
        'Built-in web search on supported models',
        'Enterprise focus with strong RAG capabilities',
        'Reliable tool/function calling',
      ],
      limitations: [
        'Less popular for consumer use cases',
        'Smaller general-purpose model selection',
      ],
      recommendedFor: [
        'Enterprise search and RAG pipelines',
        'Web search integration',
        'Tool-heavy workflows',
      ],
      hasFreeTier: true,
      freeTierDescription: 'Trial API key available with rate limits.',
      setupSteps: [
        'Create an account at dashboard.cohere.com',
        'Go to API Keys → Create trial or production key',
        'Add it in ChattyBot → Settings → Providers → Cohere',
      ],
      credentialGuide: CredentialGuide(
        credentialType: 'API key from the Cohere dashboard',
        steps: [
          'Sign in at dashboard.cohere.com',
          'Go to API Keys',
          'Create a new key and copy it',
          'Add it in ChattyBot → Settings → Providers → Cohere → Add Credential',
        ],
        whereToFind: 'dashboard.cohere.com → API Keys',
        commonErrors: ['401: Invalid API key'],
        officialLink: OfficialLink(label: 'Cohere Dashboard', url: 'https://dashboard.cohere.com'),
      ),
      officialLinks: [
        OfficialLink(label: 'Dashboard', url: 'https://dashboard.cohere.com'),
        OfficialLink(label: 'Documentation', url: 'https://docs.cohere.com'),
      ],
      source: IntelligenceSource.curatedOfficial,
      catalogVersion: IntelligenceCatalog.catalogVersion,
    ),
  ),

  // ── Perplexity ────────────────────────────────────────────────────────────

  ProviderIntelligence(
    providerId: 'perplexity',
    displayName: 'Perplexity',
    tagline: 'AI-powered web search with cited responses',
    guide: ProviderGuide(
      description:
          'Perplexity\'s Sonar models combine language model generation with '
          'live web search, providing cited, up-to-date answers.',
      strengths: [
        'Built-in real-time web search with source citations',
        'Great for questions requiring current information',
        'Sources are cited inline',
      ],
      limitations: [
        'No general-purpose models without web search',
        'No live /models endpoint — model list is static',
        'Less suitable for pure reasoning or coding tasks',
      ],
      recommendedFor: [
        'Research requiring up-to-date information',
        'Fact-checking with citations',
        'News and current events',
      ],
      hasFreeTier: false,
      setupSteps: [
        'Create an account at perplexity.ai',
        'Go to perplexity.ai/settings/api → Generate API key',
        'Add it in ChattyBot → Settings → Providers → Perplexity',
      ],
      credentialGuide: CredentialGuide(
        credentialType: 'API key from Perplexity settings',
        steps: [
          'Sign in at perplexity.ai',
          'Go to Settings → API',
          'Generate a new API key and copy it',
          'Add it in ChattyBot → Settings → Providers → Perplexity → Add Credential',
        ],
        whereToFind: 'perplexity.ai/settings/api',
        commonErrors: ['401: Invalid API key', '402: Add credit to your account'],
        officialLink: OfficialLink(label: 'Perplexity API Settings', url: 'https://perplexity.ai/settings/api'),
      ),
      officialLinks: [
        OfficialLink(label: 'API Settings', url: 'https://perplexity.ai/settings/api'),
        OfficialLink(label: 'Documentation', url: 'https://docs.perplexity.ai'),
      ],
      source: IntelligenceSource.curatedOfficial,
      catalogVersion: IntelligenceCatalog.catalogVersion,
    ),
  ),

  // ── Groq ──────────────────────────────────────────────────────────────────

  ProviderIntelligence(
    providerId: 'groq',
    displayName: 'Groq',
    tagline: 'LPU inference — extremely fast AI responses',
    guide: ProviderGuide(
      description:
          'Groq runs open-source models on proprietary LPU hardware, '
          'delivering some of the fastest inference speeds available.',
      strengths: [
        'Extremely fast inference (often 100–500 tokens/sec)',
        'Generous free tier',
        'Runs popular open-source models: Llama, Mixtral, Gemma',
        'Low latency — great for real-time applications',
      ],
      limitations: [
        'Limited model selection (only what Groq has deployed)',
        'Context windows are shorter than some providers',
        'Rate limits on free tier',
      ],
      recommendedFor: [
        'Fast responses where speed matters',
        'Prototyping and experimentation',
        'Cost-conscious use with the free tier',
        'Open-source model inference',
      ],
      hasFreeTier: true,
      freeTierDescription: 'Free tier with rate limits — generous for personal use.',
      setupSteps: [
        'Create an account at console.groq.com',
        'Go to API Keys → Create API key',
        'Add it in ChattyBot → Settings → Providers → Groq',
      ],
      credentialGuide: CredentialGuide(
        credentialType: 'API key from the Groq console',
        steps: [
          'Sign in at console.groq.com',
          'Go to API Keys → Create API key',
          'Copy the key',
          'Add it in ChattyBot → Settings → Providers → Groq → Add Credential',
        ],
        whereToFind: 'console.groq.com → API Keys',
        commonErrors: [
          '401: Invalid API key',
          '429: Rate limit exceeded on free tier — wait and retry',
        ],
        officialLink: OfficialLink(label: 'Groq Console', url: 'https://console.groq.com'),
      ),
      officialLinks: [
        OfficialLink(label: 'Console', url: 'https://console.groq.com'),
        OfficialLink(label: 'Documentation', url: 'https://console.groq.com/docs'),
      ],
      source: IntelligenceSource.curatedOfficial,
      catalogVersion: IntelligenceCatalog.catalogVersion,
    ),
  ),

  // ── Cerebras ──────────────────────────────────────────────────────────────

  ProviderIntelligence(
    providerId: 'cerebras',
    displayName: 'Cerebras',
    tagline: 'Wafer-scale AI — ultra-fast inference on large models',
    guide: ProviderGuide(
      description:
          'Cerebras uses wafer-scale chip technology to run large models '
          'at exceptional inference speeds.',
      strengths: [
        'Very fast inference, especially for large models',
        'Low latency',
      ],
      limitations: [
        'Limited model selection',
        'Less established ecosystem',
      ],
      recommendedFor: ['Fast inference on large models'],
      hasFreeTier: false,
      setupSteps: [
        'Create an account at cloud.cerebras.ai',
        'Generate an API key',
        'Add it in ChattyBot → Settings → Providers → Cerebras',
      ],
      credentialGuide: CredentialGuide(
        credentialType: 'API key from Cerebras Cloud',
        steps: [
          'Sign in at cloud.cerebras.ai',
          'Navigate to API Keys and create one',
          'Add it in ChattyBot → Settings → Providers → Cerebras → Add Credential',
        ],
        whereToFind: 'cloud.cerebras.ai → API Keys',
        commonErrors: ['401: Invalid API key'],
        officialLink: OfficialLink(label: 'Cerebras Cloud', url: 'https://cloud.cerebras.ai'),
      ),
      officialLinks: [
        OfficialLink(label: 'Cloud', url: 'https://cloud.cerebras.ai'),
        OfficialLink(label: 'Documentation', url: 'https://inference-docs.cerebras.ai'),
      ],
      source: IntelligenceSource.curatedOfficial,
      catalogVersion: IntelligenceCatalog.catalogVersion,
    ),
  ),

  // ── Together AI ───────────────────────────────────────────────────────────

  ProviderIntelligence(
    providerId: 'together',
    displayName: 'Together AI',
    tagline: 'Open-source model marketplace with vision and fine-tuning',
    guide: ProviderGuide(
      description:
          'Together AI offers a wide range of open-source models including '
          'Llama, Mistral, and multimodal models, with fine-tuning support.',
      strengths: [
        'Hundreds of open-source models available',
        'Supports vision models',
        'Fine-tuning capabilities',
        'Competitive pricing',
      ],
      limitations: [
        'Quality varies significantly between models',
      ],
      recommendedFor: [
        'Exploring open-source models',
        'Fine-tuning and custom models',
        'Cost-efficient inference',
      ],
      hasFreeTier: false,
      setupSteps: [
        'Create an account at api.together.ai',
        'Go to Settings → API Keys',
        'Add it in ChattyBot → Settings → Providers → Together AI',
      ],
      credentialGuide: CredentialGuide(
        credentialType: 'API key from Together AI',
        steps: [
          'Sign in at api.together.ai',
          'Go to Settings → API Keys → Create new key',
          'Copy it and add it in ChattyBot → Settings → Providers → Together AI → Add Credential',
        ],
        whereToFind: 'api.together.ai → Settings → API Keys',
        commonErrors: ['401: Invalid API key'],
        officialLink: OfficialLink(label: 'Together AI', url: 'https://api.together.ai'),
      ),
      officialLinks: [
        OfficialLink(label: 'Platform', url: 'https://api.together.ai'),
        OfficialLink(label: 'Documentation', url: 'https://docs.together.ai'),
      ],
      source: IntelligenceSource.curatedOfficial,
      catalogVersion: IntelligenceCatalog.catalogVersion,
    ),
  ),

  // ── Fireworks AI ──────────────────────────────────────────────────────────

  ProviderIntelligence(
    providerId: 'fireworks',
    displayName: 'Fireworks AI',
    tagline: 'Fast open-source inference with vision support',
    guide: ProviderGuide(
      description:
          'Fireworks AI runs open-source models with fast inference and '
          'vision capabilities.',
      strengths: [
        'Fast inference on open-source models',
        'Vision support on select models',
        'Competitive pricing',
      ],
      limitations: ['Smaller model selection than Together AI'],
      recommendedFor: ['Fast open-source inference', 'Vision tasks on open models'],
      hasFreeTier: false,
      setupSteps: [
        'Create an account at fireworks.ai',
        'Go to API Keys and generate one',
        'Add it in ChattyBot → Settings → Providers → Fireworks AI',
      ],
      credentialGuide: CredentialGuide(
        credentialType: 'API key from Fireworks AI',
        steps: [
          'Sign in at fireworks.ai',
          'Go to API Keys → Create new key',
          'Copy and add it in ChattyBot → Settings → Providers → Fireworks AI → Add Credential',
        ],
        whereToFind: 'fireworks.ai → API Keys',
        commonErrors: ['401: Invalid API key'],
        officialLink: OfficialLink(label: 'Fireworks AI', url: 'https://fireworks.ai'),
      ),
      officialLinks: [
        OfficialLink(label: 'Platform', url: 'https://fireworks.ai'),
        OfficialLink(label: 'Documentation', url: 'https://readme.fireworks.ai'),
      ],
      source: IntelligenceSource.curatedOfficial,
      catalogVersion: IntelligenceCatalog.catalogVersion,
    ),
  ),

  // ── OpenRouter ────────────────────────────────────────────────────────────

  ProviderIntelligence(
    providerId: 'openrouter',
    displayName: 'OpenRouter',
    tagline: 'Single API for 100+ models from all major providers',
    guide: ProviderGuide(
      description:
          'OpenRouter is a gateway that routes requests to 100+ models from '
          'OpenAI, Anthropic, Google, Meta, Mistral, and more through a '
          'single OpenAI-compatible API.',
      strengths: [
        'Access to 100+ models from all major providers via one API key',
        'Automatic fallback and routing',
        'Includes pricing metadata for every model',
        'No need to manage separate keys for each provider',
        'Pay only for what you use',
      ],
      limitations: [
        'Adds a small markup over direct provider pricing',
        'Latency may be slightly higher than direct API calls',
      ],
      recommendedFor: [
        'Exploring models from many providers without multiple accounts',
        'Applications that need routing or fallback across providers',
        'Comparing models side-by-side',
      ],
      hasFreeTier: true,
      freeTierDescription: 'Some models are free on OpenRouter. '
          'Paid models require credits.',
      billingModel: 'Credit-based. Per-token pricing with a small markup over provider rates.',
      setupSteps: [
        'Create an account at openrouter.ai',
        'Go to Keys → Create API key',
        'Add it in ChattyBot → Settings → Providers → OpenRouter',
      ],
      credentialGuide: CredentialGuide(
        credentialType: 'API key from OpenRouter',
        steps: [
          'Sign in at openrouter.ai',
          'Go to Keys → Create key',
          'Copy the key',
          'Add it in ChattyBot → Settings → Providers → OpenRouter → Add Credential',
        ],
        whereToFind: 'openrouter.ai → Keys',
        commonErrors: [
          '401: Invalid API key',
          '402: No credits — add credits at openrouter.ai',
        ],
        officialLink: OfficialLink(label: 'OpenRouter Keys', url: 'https://openrouter.ai/keys'),
      ),
      officialLinks: [
        OfficialLink(label: 'OpenRouter', url: 'https://openrouter.ai'),
        OfficialLink(label: 'Model List', url: 'https://openrouter.ai/models'),
        OfficialLink(label: 'Documentation', url: 'https://openrouter.ai/docs'),
      ],
      source: IntelligenceSource.curatedOfficial,
      catalogVersion: IntelligenceCatalog.catalogVersion,
    ),
  ),

  // ── LiteLLM ───────────────────────────────────────────────────────────────

  ProviderIntelligence(
    providerId: 'litellm',
    displayName: 'LiteLLM',
    tagline: 'Self-hosted proxy for 100+ LLM providers',
    guide: ProviderGuide(
      description:
          'LiteLLM is an open-source proxy server that provides a unified '
          'OpenAI-compatible API for 100+ LLM providers. You run it yourself.',
      strengths: [
        'Runs on your own infrastructure — full data control',
        'Unified API for many providers',
        'Add logging, rate limiting, and fallback locally',
        'Free to self-host',
      ],
      limitations: [
        'Requires you to run and maintain the LiteLLM server',
        'Not a managed service — you are responsible for uptime',
      ],
      recommendedFor: [
        'Teams managing LLM costs and usage centrally',
        'Privacy-sensitive deployments',
        'Unified gateway for multiple providers',
      ],
      hasFreeTier: true,
      freeTierDescription: 'Open-source — free to self-host.',
      setupSteps: [
        'Install LiteLLM: pip install litellm',
        'Run: litellm --model openai/gpt-4o (or your chosen model)',
        'By default it listens on http://localhost:4000',
        'In ChattyBot → Settings → Providers → LiteLLM, tap the edit icon '
            'next to Base URL and set it to your LiteLLM server URL',
        'Add credentials for your configured backend providers',
      ],
      testingTip: 'Make sure your LiteLLM server is running before testing the connection.',
      credentialGuide: CredentialGuide(
        credentialType: 'Master key configured in your LiteLLM server',
        steps: [
          'Start your LiteLLM proxy server',
          'If you have set a LITELLM_MASTER_KEY, use that as the credential',
          'If no key is required, leave the credential blank',
          'Update the Base URL in ChattyBot to match your server address',
        ],
        whereToFind: 'Your LiteLLM server configuration',
        commonErrors: [
          'Connection refused: LiteLLM server is not running',
          '401: Master key is incorrect',
        ],
        officialLink: OfficialLink(label: 'LiteLLM Docs', url: 'https://docs.litellm.ai'),
      ),
      troubleshooting: [
        'Edit the Base URL in Settings → Providers → LiteLLM to point to your server.',
        'Ensure the server is running and reachable from your device\'s network.',
        'For remote servers, make sure the port is accessible.',
      ],
      officialLinks: [
        OfficialLink(label: 'Documentation', url: 'https://docs.litellm.ai'),
        OfficialLink(label: 'GitHub', url: 'https://github.com/BerriAI/litellm'),
      ],
      source: IntelligenceSource.curatedOfficial,
      catalogVersion: IntelligenceCatalog.catalogVersion,
    ),
  ),

  // ── Portkey ───────────────────────────────────────────────────────────────

  ProviderIntelligence(
    providerId: 'portkey',
    displayName: 'Portkey',
    tagline: 'AI gateway with observability and routing',
    guide: ProviderGuide(
      description:
          'Portkey is a managed AI gateway that adds observability, caching, '
          'fallbacks, and routing on top of LLM providers.',
      strengths: [
        'Managed gateway — no self-hosting required',
        'Observability dashboard for prompt and usage monitoring',
        'Automatic fallback and load balancing',
      ],
      limitations: [
        'No model discovery — models must be added manually',
        'Adds a layer of abstraction that may affect debugging',
      ],
      recommendedFor: [
        'Teams needing observability over LLM usage',
        'Production applications with fallback requirements',
      ],
      hasFreeTier: true,
      freeTierDescription: 'Free tier available with limited requests.',
      setupSteps: [
        'Create an account at portkey.ai',
        'Create a Virtual Key for your backend provider',
        'Copy your Portkey API key',
        'Add it in ChattyBot → Settings → Providers → Portkey',
        'Add models manually (Portkey does not expose a model list)',
      ],
      credentialGuide: CredentialGuide(
        credentialType: 'Portkey API key (not the underlying provider key)',
        steps: [
          'Sign in at portkey.ai',
          'Go to Virtual Keys → Create a virtual key for your provider',
          'Copy your Portkey API key from the dashboard',
          'Add it in ChattyBot → Settings → Providers → Portkey → Add Credential',
        ],
        whereToFind: 'app.portkey.ai → API Keys',
        commonErrors: ['401: Invalid Portkey API key'],
        officialLink: OfficialLink(label: 'Portkey App', url: 'https://app.portkey.ai'),
      ),
      officialLinks: [
        OfficialLink(label: 'Portkey', url: 'https://portkey.ai'),
        OfficialLink(label: 'Documentation', url: 'https://portkey.ai/docs'),
      ],
      source: IntelligenceSource.curatedOfficial,
      catalogVersion: IntelligenceCatalog.catalogVersion,
    ),
  ),

  // ── Azure OpenAI ──────────────────────────────────────────────────────────

  ProviderIntelligence(
    providerId: 'azure_openai',
    displayName: 'Azure OpenAI',
    tagline: 'OpenAI models hosted on Microsoft Azure infrastructure',
    guide: ProviderGuide(
      description:
          'Azure OpenAI Service provides OpenAI models deployed within '
          'Microsoft\'s Azure cloud infrastructure, with enterprise SLAs.',
      strengths: [
        'Enterprise SLAs and compliance (SOC 2, HIPAA, EU data residency options)',
        'Data does not leave your Azure region',
        'Integrates with Azure Active Directory',
        'Same models as OpenAI with Azure-level reliability',
      ],
      limitations: [
        'Requires an Azure subscription and manual deployment',
        'No automatic model discovery — deployments are named by you',
        'More complex setup than direct OpenAI',
        'Base URL must be configured per-deployment',
      ],
      recommendedFor: [
        'Enterprise environments requiring data residency',
        'Applications already in Azure',
        'Compliance-heavy industries (healthcare, finance, government)',
      ],
      hasFreeTier: false,
      billingModel: 'Pay-per-token, billed through your Azure subscription.',
      setupSteps: [
        'Create an Azure account and subscription at portal.azure.com',
        'Create an "Azure OpenAI" resource in your desired region',
        'In the resource, go to Azure OpenAI Studio → Deployments → Create',
        'Deploy a model (e.g. gpt-4o) and note the deployment name',
        'The base URL format is: '
            'https://YOUR-RESOURCE.openai.azure.com/openai/deployments/YOUR-DEPLOYMENT',
        'In ChattyBot → Settings → Providers → Azure OpenAI, tap Edit (pencil icon) '
            'next to Base URL and enter your deployment URL',
        'Get your API key from Azure portal → Your OpenAI resource → Keys and Endpoint',
        'Add the key in ChattyBot and test the connection',
      ],
      testingTip: 'If the test fails, confirm the Base URL includes your '
          'resource name and deployment name correctly.',
      credentialGuide: CredentialGuide(
        credentialType: 'Azure API key (from Keys and Endpoint in the Azure portal)',
        steps: [
          'Open the Azure portal at portal.azure.com',
          'Navigate to your Azure OpenAI resource',
          'Go to Keys and Endpoint (under Resource Management)',
          'Copy KEY 1 or KEY 2',
          'In ChattyBot → Settings → Providers → Azure OpenAI: '
              '1. Tap the edit icon next to Base URL and enter your deployment URL, '
              '2. Add a credential with the copied key',
        ],
        whereToFind: 'portal.azure.com → Your OpenAI resource → Keys and Endpoint',
        permissionsNote: 'No additional permissions needed for the key itself. '
            'Ensure the deployment name in the Base URL matches your actual deployment.',
        commonErrors: [
          '401: Invalid API key or the key does not match the resource',
          '404: Deployment not found — check the Base URL format',
          'Connection refused: The resource name or deployment name is incorrect',
        ],
        officialLink: OfficialLink(label: 'Azure Portal', url: 'https://portal.azure.com'),
      ),
      troubleshooting: [
        'The Base URL must follow this exact format: '
            'https://YOUR-RESOURCE.openai.azure.com/openai/deployments/YOUR-DEPLOYMENT',
        'After updating the Base URL, restart the app for the change to take effect.',
        'The deployment name is the name you chose in Azure OpenAI Studio, '
            'not the model name.',
      ],
      officialLinks: [
        OfficialLink(label: 'Azure Portal', url: 'https://portal.azure.com'),
        OfficialLink(label: 'Azure OpenAI Documentation', url: 'https://learn.microsoft.com/en-us/azure/ai-services/openai/'),
        OfficialLink(label: 'Azure OpenAI Studio', url: 'https://oai.azure.com'),
      ],
      source: IntelligenceSource.curatedOfficial,
      catalogVersion: IntelligenceCatalog.catalogVersion,
    ),
  ),

  // ── AWS Bedrock ───────────────────────────────────────────────────────────

  ProviderIntelligence(
    providerId: 'bedrock',
    displayName: 'AWS Bedrock',
    tagline: 'Managed AI models via AWS — requires SigV4 auth',
    guide: ProviderGuide(
      description:
          'AWS Bedrock provides managed access to models from Anthropic, '
          'Meta, Amazon, and others within AWS infrastructure.',
      strengths: [
        'Enterprise AWS integration',
        'Access to multiple model families (Anthropic Claude, Meta Llama, Amazon Titan)',
        'AWS compliance and data residency',
      ],
      limitations: [
        'Currently blocked in ChattyBot — requires aws_signature_v4 package',
        'Complex setup: requires AWS account, IAM roles, and region configuration',
        'SigV4 signing adds implementation complexity',
      ],
      recommendedFor: [
        'AWS-native applications',
        'Enterprise requiring AWS-only infrastructure',
      ],
      hasFreeTier: false,
      setupSteps: [
        'Note: AWS Bedrock support in ChattyBot is currently limited '
            '(SigV4 auth not yet fully implemented).',
        'When available: Create an AWS account at aws.amazon.com',
        'Enable Bedrock in your region and request model access',
        'Create an IAM user with Bedrock permissions and generate access keys',
      ],
      credentialGuide: CredentialGuide(
        credentialType: 'AWS Access Key ID and Secret Access Key',
        steps: [
          'This provider is currently not fully functional in ChattyBot.',
          'Full AWS Bedrock support will be added in a future update.',
        ],
        whereToFind: 'AWS Console → IAM → Users → Security credentials',
        commonErrors: [
          'ChattyBot: Not yet supported — SigV4 authentication required',
          'AccessDeniedException: IAM user lacks Bedrock permissions',
        ],
        officialLink: OfficialLink(label: 'AWS Bedrock', url: 'https://aws.amazon.com/bedrock/'),
      ),
      officialLinks: [
        OfficialLink(label: 'AWS Bedrock', url: 'https://aws.amazon.com/bedrock/'),
        OfficialLink(label: 'Documentation', url: 'https://docs.aws.amazon.com/bedrock/'),
      ],
      source: IntelligenceSource.curatedOfficial,
      catalogVersion: IntelligenceCatalog.catalogVersion,
    ),
  ),

  // ── Google Vertex AI ──────────────────────────────────────────────────────

  ProviderIntelligence(
    providerId: 'vertex_ai',
    displayName: 'Google Vertex AI',
    tagline: 'Enterprise Gemini and open models via Google Cloud',
    guide: ProviderGuide(
      description:
          'Google Vertex AI is the enterprise GCP platform offering Gemini '
          'and open-source models with Google Cloud compliance.',
      strengths: [
        'Enterprise Google Cloud integration',
        'Gemini models with GCP compliance',
        'Access to many models via a single platform',
      ],
      limitations: [
        'Currently blocked in ChattyBot — requires OAuth2 service account auth',
        'Complex GCP setup required',
        'For Gemini via API key, use the Google Gemini provider instead',
      ],
      recommendedFor: [
        'GCP-native applications',
        'Enterprise with Google Cloud infrastructure',
      ],
      hasFreeTier: false,
      setupSteps: [
        'Note: Vertex AI support in ChattyBot is currently limited '
            '(OAuth2 service account auth not yet fully implemented).',
        'For Gemini models, use the Google Gemini provider instead '
            '(uses AI Studio API key — much simpler setup).',
        'When available: Set up a GCP project, enable the Vertex AI API, '
            'and create a service account with Vertex AI User role.',
      ],
      credentialGuide: CredentialGuide(
        credentialType: 'Google Cloud service account JSON key',
        steps: [
          'This provider is currently not fully functional in ChattyBot.',
          'Use the Google Gemini provider for Gemini models with API key access.',
          'Full Vertex AI support will be added in a future update.',
        ],
        whereToFind: 'GCP Console → IAM → Service Accounts',
        commonErrors: [
          'ChattyBot: Not yet supported — OAuth2 service account auth required',
          'Use Google Gemini provider for Gemini models instead',
        ],
        officialLink: OfficialLink(label: 'Vertex AI', url: 'https://cloud.google.com/vertex-ai'),
      ),
      officialLinks: [
        OfficialLink(label: 'Vertex AI', url: 'https://cloud.google.com/vertex-ai'),
        OfficialLink(label: 'Documentation', url: 'https://cloud.google.com/vertex-ai/docs'),
      ],
      source: IntelligenceSource.curatedOfficial,
      catalogVersion: IntelligenceCatalog.catalogVersion,
    ),
  ),

  // ── Ollama ────────────────────────────────────────────────────────────────

  ProviderIntelligence(
    providerId: 'ollama',
    displayName: 'Ollama',
    tagline: 'Run AI models locally — private, free, no API key needed',
    guide: ProviderGuide(
      description:
          'Ollama lets you run open-source AI models locally on your own '
          'hardware. No API key required. Completely private.',
      strengths: [
        'Completely private — no data leaves your machine',
        'Free to use (no API costs)',
        'Works offline once models are downloaded',
        'Easy model management via ollama pull',
        'Supports many models: Llama 3, Mistral, Phi, Gemma, etc.',
      ],
      limitations: [
        'Requires a reasonably powerful computer (8GB+ RAM recommended)',
        'Model quality depends on what you can run locally',
        'Slower than cloud providers on consumer hardware',
        'Ollama server must be running on the same network',
      ],
      recommendedFor: [
        'Privacy-sensitive tasks',
        'Offline use',
        'Cost-free inference',
        'Experimenting with open-source models',
      ],
      hasFreeTier: true,
      freeTierDescription: 'Completely free — you provide the compute.',
      setupSteps: [
        'Download and install Ollama from ollama.ai',
        'Open a terminal and run: ollama pull llama3 (or another model)',
        'Ollama starts automatically on http://localhost:11434',
        'In ChattyBot, go to Settings → Providers → Ollama',
        'Since Ollama requires no API key, just tap the Refresh button '
            'to discover your installed models',
      ],
      testingTip: 'Use "Test connection" to check that Ollama is running. '
          'If it fails, make sure Ollama is open.',
      credentialGuide: CredentialGuide(
        credentialType: 'No credential required',
        steps: [
          'Ollama does not require an API key.',
          'Make sure the Ollama app is running on your device.',
          'In ChattyBot, go to Settings → Providers → Ollama.',
          'Tap Refresh to discover your installed models.',
          'No credential needs to be added.',
        ],
        whereToFind: 'No credential needed',
        commonErrors: [
          'Connection refused: Ollama is not running. Open the Ollama app first.',
          'No models: Run "ollama pull <model>" in a terminal to download models.',
        ],
      ),
      troubleshooting: [
        'If models are not appearing, make sure you have pulled at least one model: '
            'ollama pull llama3',
        'If connecting from a different device, set the Base URL to your '
            'computer\'s IP address instead of localhost.',
        'Ollama must be running before you open ChattyBot.',
      ],
      officialLinks: [
        OfficialLink(label: 'Ollama', url: 'https://ollama.ai'),
        OfficialLink(label: 'Model Library', url: 'https://ollama.ai/library'),
        OfficialLink(label: 'GitHub', url: 'https://github.com/ollama/ollama'),
      ],
      source: IntelligenceSource.curatedOfficial,
      catalogVersion: IntelligenceCatalog.catalogVersion,
    ),
  ),

  // ── LM Studio ────────────────────────────────────────────────────────────

  ProviderIntelligence(
    providerId: 'lmstudio',
    displayName: 'LM Studio',
    tagline: 'GUI app for running local models — beginner-friendly',
    guide: ProviderGuide(
      description:
          'LM Studio is a desktop application for discovering, downloading, '
          'and running open-source models with a GUI, plus a local server.',
      strengths: [
        'Beginner-friendly GUI for model management',
        'Built-in model library browser',
        'Private — no data leaves your computer',
        'OpenAI-compatible local server',
        'Free to use',
      ],
      limitations: [
        'Requires a capable computer',
        'LM Studio must be open and server enabled',
      ],
      recommendedFor: [
        'Users new to local AI',
        'Privacy-sensitive tasks',
        'Experimenting with open-source models',
      ],
      hasFreeTier: true,
      freeTierDescription: 'Free desktop application.',
      setupSteps: [
        'Download LM Studio from lmstudio.ai',
        'Open LM Studio and download a model from the Discover tab',
        'Go to the Local Server tab (↔ icon) and click Start Server',
        'LM Studio runs on http://localhost:1234 by default',
        'In ChattyBot, Settings → Providers → LM Studio → Refresh models',
      ],
      credentialGuide: CredentialGuide(
        credentialType: 'No credential required (optional token if configured)',
        steps: [
          'LM Studio does not require an API key by default.',
          'Make sure LM Studio is open and the Local Server is started.',
          'In ChattyBot, go to Settings → Providers → LM Studio.',
          'Tap Refresh to discover available models.',
        ],
        whereToFind: 'No credential needed by default',
        commonErrors: [
          'Connection refused: LM Studio server is not running. '
              'Open LM Studio and start the Local Server.',
        ],
      ),
      officialLinks: [
        OfficialLink(label: 'LM Studio', url: 'https://lmstudio.ai'),
      ],
      source: IntelligenceSource.curatedOfficial,
      catalogVersion: IntelligenceCatalog.catalogVersion,
    ),
  ),

  // ── vLLM ─────────────────────────────────────────────────────────────────

  ProviderIntelligence(
    providerId: 'vllm',
    displayName: 'vLLM',
    tagline: 'High-throughput open-source inference server',
    guide: ProviderGuide(
      description:
          'vLLM is a high-performance open-source inference server for '
          'running large language models with PagedAttention.',
      strengths: [
        'Extremely high throughput for concurrent requests',
        'Supports a wide range of open-source models',
        'Optimised memory usage with PagedAttention',
        'OpenAI-compatible API',
      ],
      limitations: [
        'Requires significant GPU resources to run',
        'Python-based server — more technical setup',
        'Best suited for server-grade hardware',
      ],
      recommendedFor: [
        'High-throughput inference workloads',
        'Self-hosted deployment on GPU servers',
        'Production open-source model serving',
      ],
      hasFreeTier: true,
      freeTierDescription: 'Open-source — free to self-host.',
      setupSteps: [
        'Install vLLM: pip install vllm',
        'Start the server: python -m vllm.entrypoints.openai.api_server '
            '--model your-model-name',
        'vLLM runs on http://localhost:8000 by default',
        'In ChattyBot, Settings → Providers → vLLM → Refresh models',
      ],
      credentialGuide: CredentialGuide(
        credentialType: 'API key if configured, or none',
        steps: [
          'vLLM does not require an API key by default.',
          'If your vLLM instance has authentication enabled, add the key.',
          'In ChattyBot, Settings → Providers → vLLM → Refresh models.',
        ],
        whereToFind: 'Your vLLM server configuration',
        commonErrors: [
          'Connection refused: vLLM server is not running',
          '401: Authentication is enabled on this vLLM instance',
        ],
      ),
      officialLinks: [
        OfficialLink(label: 'vLLM', url: 'https://vllm.ai'),
        OfficialLink(label: 'Documentation', url: 'https://docs.vllm.ai'),
        OfficialLink(label: 'GitHub', url: 'https://github.com/vllm-project/vllm'),
      ],
      source: IntelligenceSource.curatedOfficial,
      catalogVersion: IntelligenceCatalog.catalogVersion,
    ),
  ),
];

// ═══════════════════════════════════════════════════════════════════════════
// MODEL PROFILES
// ═══════════════════════════════════════════════════════════════════════════

final List<ModelProfile> _modelList = [

  // ── OpenAI — GPT-4o ──────────────────────────────────────────────────────

  ModelProfile(
    providerId: 'openai',
    modelId: 'gpt-4o',
    description: 'OpenAI\'s flagship multimodal model. Handles text, images, '
        'and tool calls with strong reasoning.',
    strengths: const [
      'Strong overall quality on diverse tasks',
      'Vision support',
      'Reliable function calling',
      'Good coding performance',
    ],
    limitations: const ['Higher cost than smaller models'],
    primaryUseCases: const [UseCase.coding, UseCase.reasoning, UseCase.vision],
    secondaryUseCases: const [UseCase.writing, UseCase.generalChat, UseCase.toolUse, UseCase.structuredOutput],
    quality: ModelQuality(
      coding: _qi(_excellent, 'Strong on HumanEval and SWE-bench'),
      reasoning: _qi(_excellent, 'Flagship OpenAI reasoning model'),
      writing: _qi(_good),
      research: _qi(_good),
      math: _qi(_good),
      vision: _qi(_excellent, 'Strong multimodal understanding'),
      toolUse: _qi(_excellent, 'Highly reliable function calling'),
      generalChat: _qi(_excellent),
      speed: SpeedTier.moderate,
      cost: CostTier.expensive,
    ),
    contextTier: ContextTier.large,
    source: _src,
    catalogVersion: IntelligenceCatalog.catalogVersion,
  ),

  ModelProfile(
    providerId: 'openai',
    modelId: 'gpt-4o-mini',
    description: 'A smaller, faster, cheaper version of GPT-4o. '
        'Good for most everyday tasks.',
    strengths: const ['Very fast', 'Low cost', 'Good quality for common tasks'],
    limitations: const ['Less capable than GPT-4o on complex reasoning'],
    primaryUseCases: const [UseCase.generalChat, UseCase.fastResponse, UseCase.costEfficient],
    secondaryUseCases: const [UseCase.coding, UseCase.writing, UseCase.summarization],
    quality: ModelQuality(
      coding: _qi(_good),
      reasoning: _qi(_adequate),
      writing: _qi(_good),
      generalChat: _qi(_good),
      speed: SpeedTier.fast,
      cost: CostTier.cheap,
    ),
    contextTier: ContextTier.large,
    source: _src,
    catalogVersion: IntelligenceCatalog.catalogVersion,
  ),

  // ── OpenAI — o3/o-series reasoning ────────────────────────────────────────

  ModelProfile(
    providerId: 'openai',
    modelId: 'o3',
    description: 'OpenAI\'s most capable reasoning model. Uses chain-of-thought '
        'to solve complex problems in math, science, and coding.',
    strengths: const [
      'Top-tier complex reasoning and problem solving',
      'Excellent at math and science',
      'Best for tasks requiring deep analysis',
    ],
    limitations: const [
      'Slower due to thinking process',
      'More expensive than GPT-4o',
      'Overkill for simple tasks',
    ],
    primaryUseCases: const [UseCase.reasoning, UseCase.math, UseCase.coding],
    secondaryUseCases: const [UseCase.research],
    quality: ModelQuality(
      coding: _qi(_excellent, 'State-of-the-art on coding benchmarks'),
      reasoning: _qi(_excellent, 'Best available reasoning model from OpenAI'),
      math: _qi(_excellent),
      research: _qi(_good),
      speed: SpeedTier.slow,
      cost: CostTier.expensive,
    ),
    contextTier: ContextTier.large,
    source: _src,
    catalogVersion: IntelligenceCatalog.catalogVersion,
  ),

  ModelProfile(
    providerId: 'openai',
    modelId: 'o3-mini',
    description: 'Compact reasoning model from OpenAI. '
        'Fast and affordable with strong math and coding performance.',
    strengths: const ['Fast reasoning', 'Lower cost than o3', 'Good math/coding'],
    limitations: const ['Less capable than o3 on the hardest problems'],
    primaryUseCases: const [UseCase.reasoning, UseCase.math, UseCase.coding, UseCase.fastResponse],
    secondaryUseCases: const [UseCase.costEfficient],
    quality: ModelQuality(
      coding: _qi(_good),
      reasoning: _qi(_good),
      math: _qi(_good),
      speed: SpeedTier.fast,
      cost: CostTier.moderate,
    ),
    contextTier: ContextTier.large,
    source: _src,
    catalogVersion: IntelligenceCatalog.catalogVersion,
  ),

  // ── Anthropic — Claude ────────────────────────────────────────────────────

  ModelProfile(
    providerId: 'anthropic',
    modelId: 'claude-opus-4-5',
    description: 'Anthropic\'s most powerful model. '
        'Exceptional at complex reasoning, analysis, and nuanced writing.',
    strengths: const [
      'Best overall quality from Anthropic',
      'Excellent at long documents and nuanced analysis',
      'Very precise instruction following',
      '200k context window',
    ],
    limitations: const ['Most expensive Anthropic model', 'Slower than Haiku/Sonnet'],
    primaryUseCases: const [UseCase.reasoning, UseCase.research, UseCase.writing, UseCase.coding],
    secondaryUseCases: const [UseCase.longContext, UseCase.vision, UseCase.toolUse],
    quality: ModelQuality(
      coding: _qi(_excellent),
      reasoning: _qi(_excellent, 'Top reasoning capability from Anthropic'),
      writing: _qi(_excellent, 'Nuanced, precise writing'),
      research: _qi(_excellent),
      math: _qi(_good),
      vision: _qi(_good),
      toolUse: _qi(_good),
      generalChat: _qi(_excellent),
      speed: SpeedTier.slow,
      cost: CostTier.expensive,
    ),
    contextTier: ContextTier.large,
    source: _src,
    catalogVersion: IntelligenceCatalog.catalogVersion,
  ),

  ModelProfile(
    providerId: 'anthropic',
    modelId: 'claude-sonnet-4-5',
    description: 'The best balance of intelligence and speed from Anthropic. '
        'Great for everyday use.',
    strengths: const [
      'Excellent quality/speed balance',
      '200k context',
      'Strong coding and analysis',
    ],
    limitations: const ['More expensive than Haiku'],
    primaryUseCases: const [UseCase.coding, UseCase.writing, UseCase.research, UseCase.generalChat],
    secondaryUseCases: const [UseCase.reasoning, UseCase.longContext, UseCase.vision],
    quality: ModelQuality(
      coding: _qi(_excellent),
      reasoning: _qi(_good),
      writing: _qi(_excellent),
      research: _qi(_good),
      vision: _qi(_good),
      toolUse: _qi(_good),
      generalChat: _qi(_excellent),
      speed: SpeedTier.moderate,
      cost: CostTier.moderate,
    ),
    contextTier: ContextTier.large,
    source: _src,
    catalogVersion: IntelligenceCatalog.catalogVersion,
  ),

  ModelProfile(
    providerId: 'anthropic',
    modelId: 'claude-3-5-haiku-20241022',
    description: 'Anthropic\'s fastest and most affordable model. '
        'Great for quick tasks and high-volume use.',
    strengths: const ['Very fast', 'Low cost', '200k context', 'Good everyday quality'],
    limitations: const ['Less capable than Sonnet on complex tasks'],
    primaryUseCases: const [UseCase.fastResponse, UseCase.costEfficient, UseCase.generalChat],
    secondaryUseCases: const [UseCase.coding, UseCase.summarization],
    quality: ModelQuality(
      coding: _qi(_good),
      writing: _qi(_good),
      generalChat: _qi(_good),
      speed: SpeedTier.fast,
      cost: CostTier.cheap,
    ),
    contextTier: ContextTier.large,
    source: _src,
    catalogVersion: IntelligenceCatalog.catalogVersion,
  ),

  // ── Google Gemini ─────────────────────────────────────────────────────────

  ModelProfile(
    providerId: 'google',
    modelId: 'gemini-2.0-flash',
    description: 'Google\'s fast multimodal model. '
        'Quick responses with vision support and a generous free tier.',
    strengths: const [
      'Fast inference',
      'Vision support',
      'Free tier available',
      'Good for everyday tasks',
    ],
    limitations: const ['Less capable than Gemini Pro on complex reasoning'],
    primaryUseCases: const [UseCase.fastResponse, UseCase.vision, UseCase.generalChat, UseCase.costEfficient],
    secondaryUseCases: const [UseCase.coding, UseCase.summarization],
    quality: ModelQuality(
      coding: _qi(_good),
      reasoning: _qi(_adequate),
      writing: _qi(_good),
      vision: _qi(_good),
      generalChat: _qi(_good),
      speed: SpeedTier.fast,
      cost: CostTier.cheap,
    ),
    contextTier: ContextTier.large,
    source: _src,
    catalogVersion: IntelligenceCatalog.catalogVersion,
  ),

  ModelProfile(
    providerId: 'google',
    modelId: 'gemini-1.5-pro',
    description: 'Google\'s high-capability model with a huge context window. '
        'Handles very long documents and complex reasoning.',
    strengths: const [
      'Massive context window (1M+ tokens)',
      'Strong vision and multimodal',
      'Good reasoning quality',
    ],
    limitations: const ['Slower than Flash models', 'Higher cost per token'],
    primaryUseCases: const [UseCase.longContext, UseCase.research, UseCase.vision],
    secondaryUseCases: const [UseCase.reasoning, UseCase.coding, UseCase.summarization],
    quality: ModelQuality(
      coding: _qi(_good),
      reasoning: _qi(_good),
      research: _qi(_good),
      vision: _qi(_excellent, 'Strong multimodal understanding'),
      speed: SpeedTier.moderate,
      cost: CostTier.moderate,
    ),
    contextTier: ContextTier.extraLarge,
    source: _src,
    catalogVersion: IntelligenceCatalog.catalogVersion,
  ),

  // ── DeepSeek ──────────────────────────────────────────────────────────────

  ModelProfile(
    providerId: 'deepseek',
    modelId: 'deepseek-reasoner',
    description: 'DeepSeek\'s R1-based reasoning model. '
        'Excellent at complex reasoning, math, and coding at a fraction of the cost.',
    strengths: const [
      'State-of-the-art reasoning for the price',
      'Excellent math and coding',
      'Chain-of-thought transparency',
    ],
    limitations: const [
      'Slower due to reasoning steps',
      'Data processed in China',
    ],
    primaryUseCases: const [UseCase.reasoning, UseCase.math, UseCase.coding],
    secondaryUseCases: const [UseCase.research, UseCase.costEfficient],
    quality: ModelQuality(
      coding: _qi(_excellent, 'Competitive with o3-mini on coding'),
      reasoning: _qi(_excellent),
      math: _qi(_excellent),
      speed: SpeedTier.slow,
      cost: CostTier.cheap,
    ),
    contextTier: ContextTier.large,
    source: _src,
    catalogVersion: IntelligenceCatalog.catalogVersion,
  ),

  ModelProfile(
    providerId: 'deepseek',
    modelId: 'deepseek-chat',
    description: 'DeepSeek\'s general-purpose chat model. '
        'Very capable for the price.',
    strengths: const ['Strong general quality', 'Very low cost'],
    limitations: const ['Data processed in China'],
    primaryUseCases: const [UseCase.generalChat, UseCase.coding, UseCase.costEfficient],
    secondaryUseCases: const [UseCase.writing, UseCase.research],
    quality: ModelQuality(
      coding: _qi(_good),
      reasoning: _qi(_good),
      writing: _qi(_good),
      generalChat: _qi(_good),
      speed: SpeedTier.moderate,
      cost: CostTier.cheap,
    ),
    contextTier: ContextTier.large,
    source: _src,
    catalogVersion: IntelligenceCatalog.catalogVersion,
  ),

  // ── Groq — Llama 3 ────────────────────────────────────────────────────────

  ModelProfile(
    providerId: 'groq',
    modelId: 'llama-3.3-70b-versatile',
    description: 'Meta\'s Llama 3.3 70B running on Groq hardware. '
        'Very fast inference with strong overall quality.',
    strengths: const ['Extremely fast (Groq LPU)', 'Strong quality for an open model', 'Free tier'],
    limitations: const ['Shorter context window on Groq', 'Rate limits on free tier'],
    primaryUseCases: const [UseCase.fastResponse, UseCase.generalChat, UseCase.coding],
    secondaryUseCases: const [UseCase.writing, UseCase.costEfficient],
    quality: ModelQuality(
      coding: _qi(_good),
      reasoning: _qi(_good),
      writing: _qi(_good),
      generalChat: _qi(_good),
      speed: SpeedTier.fast,
      cost: CostTier.cheap,
    ),
    contextTier: ContextTier.medium,
    source: _src,
    catalogVersion: IntelligenceCatalog.catalogVersion,
  ),

  // ── Perplexity ────────────────────────────────────────────────────────────

  ModelProfile(
    providerId: 'perplexity',
    modelId: 'llama-3.1-sonar-large-128k-online',
    description: 'A fast web-search enabled model from Perplexity. '
        'Answers questions with up-to-date information and citations.',
    strengths: const [
      'Real-time web search',
      'Cited sources',
      'Up-to-date information',
    ],
    limitations: const ['Not suitable for tasks not requiring current information'],
    primaryUseCases: const [UseCase.research, UseCase.generalChat],
    secondaryUseCases: const [UseCase.summarization],
    quality: ModelQuality(
      research: _qi(_good, 'Built-in web search with citations'),
      generalChat: _qi(_good),
      speed: SpeedTier.moderate,
      cost: CostTier.moderate,
    ),
    contextTier: ContextTier.large,
    source: _src,
    catalogVersion: IntelligenceCatalog.catalogVersion,
  ),

  // ── Ollama (generic local) ────────────────────────────────────────────────

  ModelProfile(
    providerId: 'ollama',
    modelId: 'llama3.2',
    description: 'Meta\'s Llama 3.2 running locally via Ollama. '
        'Private, free, and surprisingly capable.',
    strengths: const [
      'Completely private',
      'Free to run',
      'Works offline',
      'Good general-purpose quality',
    ],
    limitations: const [
      'Speed depends on your hardware',
      'Less capable than frontier cloud models',
    ],
    primaryUseCases: const [UseCase.localPrivacy, UseCase.generalChat, UseCase.costEfficient],
    secondaryUseCases: const [UseCase.coding, UseCase.writing],
    quality: ModelQuality(
      coding: _qi(_adequate),
      reasoning: _qi(_adequate),
      writing: _qi(_good),
      generalChat: _qi(_good),
      speed: SpeedTier.moderate,
      cost: CostTier.free,
    ),
    contextTier: ContextTier.medium,
    source: _src,
    catalogVersion: IntelligenceCatalog.catalogVersion,
  ),

  ModelProfile(
    providerId: 'ollama',
    modelId: 'llama3.1',
    description: 'Meta\'s Llama 3.1 running locally via Ollama. Excellent open-source model.',
    strengths: const ['Private', 'Free', 'Strong quality for an open model'],
    limitations: const ['Requires good hardware for the 70B version'],
    primaryUseCases: const [UseCase.localPrivacy, UseCase.generalChat, UseCase.costEfficient],
    secondaryUseCases: const [UseCase.coding, UseCase.writing, UseCase.reasoning],
    quality: ModelQuality(
      coding: _qi(_good),
      reasoning: _qi(_good),
      writing: _qi(_good),
      generalChat: _qi(_good),
      speed: SpeedTier.moderate,
      cost: CostTier.free,
    ),
    contextTier: ContextTier.large,
    source: _src,
    catalogVersion: IntelligenceCatalog.catalogVersion,
  ),

  // ── Mistral ───────────────────────────────────────────────────────────────

  ModelProfile(
    providerId: 'mistral',
    modelId: 'mistral-large-latest',
    description: 'Mistral\'s flagship model. Strong multilingual support and reliable tool calling.',
    strengths: const ['Excellent multilingual', 'Reliable tool calling', 'Good coding'],
    limitations: const ['Less strong on purely English reasoning vs GPT-4o'],
    primaryUseCases: const [UseCase.writing, UseCase.coding, UseCase.toolUse, UseCase.translation],
    secondaryUseCases: const [UseCase.generalChat, UseCase.reasoning],
    quality: ModelQuality(
      coding: _qi(_good),
      reasoning: _qi(_good),
      writing: _qi(_excellent, 'Very strong multilingual writing'),
      toolUse: _qi(_good),
      generalChat: _qi(_good),
      speed: SpeedTier.moderate,
      cost: CostTier.moderate,
    ),
    contextTier: ContextTier.large,
    source: _src,
    catalogVersion: IntelligenceCatalog.catalogVersion,
  ),
];
