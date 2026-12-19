import '../../models/provider_capability.dart';
import 'openai_compatible_adapter.dart';

/// Fireworks AI adapter — OpenAI-compatible API.
class FireworksAdapter extends OpenAICompatibleAdapter {
  FireworksAdapter()
    : super(
        baseUrl: 'https://api.fireworks.ai/inference/v1',
        providerName: 'Fireworks AI',
      );

  @override
  String get providerId => 'fireworks';

  @override
  Set<String> get providerCapabilities => {
    ProviderCapability.text,
    ProviderCapability.streaming,
    ProviderCapability.vision,
  };
}
