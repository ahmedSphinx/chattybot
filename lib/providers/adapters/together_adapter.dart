import '../../models/provider_capability.dart';
import 'openai_compatible_adapter.dart';

/// Together AI adapter — OpenAI-compatible API.
class TogetherAdapter extends OpenAICompatibleAdapter {
  TogetherAdapter()
    : super(
        baseUrl: 'https://api.together.xyz/v1',
        providerName: 'Together AI',
      );

  @override
  String get providerId => 'together';

  @override
  Set<String> get providerCapabilities => {
    ProviderCapability.text,
    ProviderCapability.streaming,
    ProviderCapability.vision,
  };
}
