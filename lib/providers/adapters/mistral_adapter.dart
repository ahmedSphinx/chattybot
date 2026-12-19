import '../../models/provider_capability.dart';
import 'openai_compatible_adapter.dart';

/// Mistral AI adapter — OpenAI-compatible API.
class MistralAdapter extends OpenAICompatibleAdapter {
  MistralAdapter()
    : super(baseUrl: 'https://api.mistral.ai/v1', providerName: 'Mistral');

  @override
  String get providerId => 'mistral';

  @override
  Set<String> get providerCapabilities => {
    ProviderCapability.text,
    ProviderCapability.streaming,
    ProviderCapability.tools,
  };
}
