import '../../models/provider_capability.dart';
import 'openai_compatible_adapter.dart';

/// LM Studio local adapter — OpenAI-compatible server.
class LMStudioAdapter extends OpenAICompatibleAdapter {
  LMStudioAdapter({super.baseUrl = 'http://localhost:1234/v1'})
    : super(providerName: 'LM Studio');

  @override
  String get providerId => 'lmstudio';

  @override
  Set<String> get providerCapabilities => {
    ProviderCapability.text,
    ProviderCapability.streaming,
  };

  @override
  Map<String, String> buildAuthHeaders(String credentialSecret) {
    if (credentialSecret.isEmpty) return {};
    return {'Authorization': 'Bearer $credentialSecret'};
  }
}
