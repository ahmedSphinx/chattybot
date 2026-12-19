import '../../models/provider_capability.dart';
import 'openai_compatible_adapter.dart';

/// DeepSeek adapter — OpenAI-compatible API.
class DeepSeekAdapter extends OpenAICompatibleAdapter {
  DeepSeekAdapter()
    : super(baseUrl: 'https://api.deepseek.com/v1', providerName: 'DeepSeek');

  @override
  String get providerId => 'deepseek';

  @override
  Set<String> get providerCapabilities => {
    ProviderCapability.text,
    ProviderCapability.streaming,
    ProviderCapability.reasoning,
  };
}
