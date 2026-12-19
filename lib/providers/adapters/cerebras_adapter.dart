import '../../models/provider_capability.dart';
import 'openai_compatible_adapter.dart';

/// Cerebras adapter — OpenAI-compatible API.
class CerebrasAdapter extends OpenAICompatibleAdapter {
  CerebrasAdapter()
    : super(baseUrl: 'https://api.cerebras.ai/v1', providerName: 'Cerebras');

  @override
  String get providerId => 'cerebras';

  @override
  Set<String> get providerCapabilities => {
    ProviderCapability.text,
    ProviderCapability.streaming,
  };
}
