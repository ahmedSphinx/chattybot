import '../../models/model_info.dart';
import '../ai_provider.dart';
import 'openai_compatible_adapter.dart';

/// OpenAI direct API adapter.
/// Overrides [buildRequestBody] to add stream_options.include_usage so that
/// token counts arrive on the final streaming chunk.
class OpenAIAdapter extends OpenAICompatibleAdapter {
  OpenAIAdapter()
    : super(baseUrl: 'https://api.openai.com/v1', providerName: 'OpenAI');

  @override
  String get providerId => 'openai';

  @override
  bool get supportsTools => true;

  @override
  Set<String> get providerCapabilities => {
    ProviderCapability.text,
    ProviderCapability.streaming,
    ProviderCapability.vision,
    ProviderCapability.tools,
    ProviderCapability.structuredOutput,
  };

  /// Include stream_options so OpenAI returns usage data at end of stream.
  @override
  Map<String, dynamic> buildRequestBody(
    ChatRequest request, {
    required bool stream,
  }) {
    final base = super.buildRequestBody(request, stream: stream);
    if (stream) {
      return {
        ...base,
        'stream_options': const {'include_usage': true},
      };
    }
    return base;
  }

  @override
  ModelInfo? parseModelJson(Map<String, dynamic> json) {
    final id = json['id'] as String?;
    if (id == null) return null;

    if (id.startsWith('text-embedding') ||
        id.startsWith('whisper') ||
        id.startsWith('tts') ||
        id.startsWith('dall-e') ||
        id.contains('instruct') ||
        id.startsWith('davinci') ||
        id.startsWith('babbage') ||
        id.startsWith('curie') ||
        id.startsWith('ada')) {
      return null;
    }

    final name = id
        .replaceAll('-', ' ')
        .split(' ')
        .map((w) => w.isEmpty ? '' : w[0].toUpperCase() + w.substring(1))
        .join(' ');

    return ModelInfo(
      providerId: providerId,
      modelId: id,
      displayName: name,
      discoverySource: ModelDiscoverySource.dynamic,
      lastDiscoveredAt: DateTime.now(),
    );
  }
}
