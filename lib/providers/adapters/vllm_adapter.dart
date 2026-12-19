import '../../models/provider_capability.dart';
import 'openai_compatible_adapter.dart';

/// vLLM local adapter — OpenAI-compatible server.
///
/// vLLM supports function calling when the served model supports it.
/// [supportsTools] is enabled. Models that don't support tools will
/// simply ignore the tool definitions sent in the request.
class VLLMAdapter extends OpenAICompatibleAdapter {
  VLLMAdapter({super.baseUrl = 'http://localhost:8000/v1'})
    : super(providerName: 'vLLM');

  @override
  String get providerId => 'vllm';

  @override
  bool get supportsTools => true;

  @override
  Set<String> get providerCapabilities => {
    ProviderCapability.text,
    ProviderCapability.streaming,
    ProviderCapability.tools,
  };

  @override
  Map<String, String> buildAuthHeaders(String credentialSecret) {
    if (credentialSecret.isEmpty) return {};
    return {'Authorization': 'Bearer $credentialSecret'};
  }
}
