import '../../models/provider_capability.dart';
import 'openai_compatible_adapter.dart';

/// xAI (Grok) adapter — OpenAI-compatible API.
class XAIAdapter extends OpenAICompatibleAdapter {
  XAIAdapter() : super(baseUrl: 'https://api.x.ai/v1', providerName: 'xAI');

  @override
  String get providerId => 'xai';

  @override
  Set<String> get providerCapabilities => {
    ProviderCapability.text,
    ProviderCapability.streaming,
    ProviderCapability.vision,
  };
}
