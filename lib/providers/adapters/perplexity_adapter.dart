import '../../models/provider_capability.dart';
import '../../models/model_info.dart';
import 'openai_compatible_adapter.dart';

/// Perplexity adapter — OpenAI-compatible chat completions.
///
/// Perplexity does not expose a model list endpoint.
/// We return a static list of known sonar models.
class PerplexityAdapter extends OpenAICompatibleAdapter {
  PerplexityAdapter()
    : super(baseUrl: 'https://api.perplexity.ai', providerName: 'Perplexity');

  @override
  String get providerId => 'perplexity';

  @override
  Set<String> get providerCapabilities => {
    ProviderCapability.text,
    ProviderCapability.streaming,
    ProviderCapability.webSearch,
  };

  static final _staticModels = [
    ModelInfo(
      providerId: 'perplexity',
      modelId: 'llama-3.1-sonar-huge-128k-online',
      displayName: 'Sonar Huge (online)',
      contextWindow: 127072,
      discoverySource: ModelDiscoverySource.static_,
    ),
    ModelInfo(
      providerId: 'perplexity',
      modelId: 'llama-3.1-sonar-large-128k-online',
      displayName: 'Sonar Large (online)',
      contextWindow: 127072,
      discoverySource: ModelDiscoverySource.static_,
    ),
    ModelInfo(
      providerId: 'perplexity',
      modelId: 'llama-3.1-sonar-small-128k-online',
      displayName: 'Sonar Small (online)',
      contextWindow: 127072,
      discoverySource: ModelDiscoverySource.static_,
    ),
    ModelInfo(
      providerId: 'perplexity',
      modelId: 'llama-3.1-sonar-large-128k-chat',
      displayName: 'Sonar Large Chat',
      contextWindow: 127072,
      discoverySource: ModelDiscoverySource.static_,
    ),
    ModelInfo(
      providerId: 'perplexity',
      modelId: 'llama-3.1-sonar-small-128k-chat',
      displayName: 'Sonar Small Chat',
      contextWindow: 127072,
      discoverySource: ModelDiscoverySource.static_,
    ),
  ];

  @override
  Future<List<ModelInfo>> fetchModels(String credentialSecret) async =>
      _staticModels
          .map((m) => m.copyWith(lastDiscoveredAt: DateTime.now()))
          .toList();
}
