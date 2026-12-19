import '../../models/provider_capability.dart';
import 'openai_compatible_adapter.dart';

/// Groq adapter — OpenAI-compatible API with fast inference.
///
/// Groq supports function calling (tool use) on its Llama 3.x and
/// Gemma models. This is verified in Groq's API documentation.
/// [supportsTools] is enabled explicitly.
class GroqAdapter extends OpenAICompatibleAdapter {
  GroqAdapter()
    : super(baseUrl: 'https://api.groq.com/openai/v1', providerName: 'Groq');

  @override
  String get providerId => 'groq';

  @override
  bool get supportsTools => true;

  @override
  Set<String> get providerCapabilities => {
    ProviderCapability.text,
    ProviderCapability.streaming,
    ProviderCapability.tools,
  };
}
