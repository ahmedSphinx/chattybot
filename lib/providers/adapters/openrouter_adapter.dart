import '../../models/model_info.dart';
import '../../models/provider_capability.dart';
import 'openai_compatible_adapter.dart';

/// OpenRouter gateway adapter.
///
/// OpenRouter is OpenAI-compatible at the API level, with the addition of
/// HTTP-Referer and X-Title headers for routing, and richer model metadata
/// in the /models response (pricing, context_length).
class OpenRouterAdapter extends OpenAICompatibleAdapter {
  OpenRouterAdapter()
    : super(
        baseUrl: 'https://openrouter.ai/api/v1',
        providerName: 'OpenRouter',
        extraHeaders: {
          'HTTP-Referer': 'https://github.com/chattybot',
          'X-Title': 'ChattyBot',
        },
      );

  @override
  String get providerId => 'openrouter';

  @override
  Set<String> get providerCapabilities => {
    ProviderCapability.text,
    ProviderCapability.streaming,
    ProviderCapability.vision,
    ProviderCapability.tools,
  };

  /// OpenRouter /models returns rich metadata including pricing and context.
  @override
  ModelInfo? parseModelJson(Map<String, dynamic> json) {
    final id = json['id'] as String?;
    if (id == null || id.isEmpty) return null;

    final name = json['name'] as String? ?? id;
    final contextLength = json['context_length'] as int?;

    // Pricing is per-token; convert to per-1M.
    double? inputPrice;
    double? outputPrice;
    final pricing = json['pricing'] as Map<String, dynamic>?;
    if (pricing != null) {
      final promptStr = pricing['prompt'] as String?;
      final completionStr = pricing['completion'] as String?;
      if (promptStr != null) {
        final v = double.tryParse(promptStr);
        if (v != null) inputPrice = v * 1e6;
      }
      if (completionStr != null) {
        final v = double.tryParse(completionStr);
        if (v != null) outputPrice = v * 1e6;
      }
    }

    // Capability flags from OpenRouter metadata.
    final arch = json['architecture'] as Map<String, dynamic>?;
    final modality = arch?['modality'] as String? ?? '';
    final supportsVision = modality.contains('image');

    final caps = ModelCapabilities(vision: supportsVision, streaming: true);

    return ModelInfo(
      providerId: providerId,
      modelId: id,
      displayName: name,
      contextWindow: contextLength,
      inputPricePer1M: inputPrice,
      outputPricePer1M: outputPrice,
      capabilities: caps,
      discoverySource: ModelDiscoverySource.dynamic,
      lastDiscoveredAt: DateTime.now(),
    );
  }
}
