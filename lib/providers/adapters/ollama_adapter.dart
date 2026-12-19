import 'package:dio/dio.dart';

import '../../errors.dart';
import '../../models/model_info.dart';
import '../ai_provider.dart';
import 'dio_error_mapper.dart' as base_mapper;
import 'openai_compatible_adapter.dart';

/// Ollama local adapter.
///
/// Ollama exposes an OpenAI-compatible `/v1` endpoint (since v0.1.24) and
/// also its own `/api/tags` for model listing.
/// We use the OpenAI-compatible chat endpoint and the native tags endpoint
/// for discovery.
class OllamaAdapter extends OpenAICompatibleAdapter {
  final String _ollamaBaseUrl;

  OllamaAdapter({String baseUrl = 'http://localhost:11434'})
    : _ollamaBaseUrl = baseUrl,
      super(baseUrl: '$baseUrl/v1', providerName: 'Ollama');

  @override
  String get providerId => 'ollama';

  @override
  Set<String> get providerCapabilities => {
    ProviderCapability.text,
    ProviderCapability.streaming,
    ProviderCapability.vision,
  };

  /// Ollama exposes models via GET /api/tags.
  @override
  Future<List<ModelInfo>> fetchModels(String credentialSecret) async {
    final dio = Dio(
      BaseOptions(
        baseUrl: _ollamaBaseUrl,
        connectTimeout: const Duration(seconds: 10),
        receiveTimeout: const Duration(seconds: 10),
      ),
    );

    try {
      final response = await dio.get<Map<String, dynamic>>('/api/tags');
      final models = response.data?['models'] as List?;
      if (models == null) return [];

      return models
          .whereType<Map<String, dynamic>>()
          .map((json) {
            final name = json['name'] as String? ?? '';
            if (name.isEmpty) return null;
            return ModelInfo(
              providerId: providerId,
              modelId: name,
              displayName: name,
              discoverySource: ModelDiscoverySource.dynamic,
              lastDiscoveredAt: DateTime.now(),
            );
          })
          .whereType<ModelInfo>()
          .toList();
    } on DioException catch (e) {
      throw ModelDiscoveryError(
        'Ollama: ${base_mapper.mapDioError(e, providerName: "Ollama").userMessage}',
      );
    }
  }

  /// Ollama requires no auth; credential secret is ignored.
  @override
  Map<String, String> buildAuthHeaders(String credentialSecret) => {};

  @override
  Future<ProviderHealthResult> validateCredential(
    String credentialSecret,
  ) async {
    final dio = Dio(
      BaseOptions(
        baseUrl: _ollamaBaseUrl,
        connectTimeout: const Duration(seconds: 5),
      ),
    );
    try {
      await dio.get<dynamic>('/api/tags');
      return ProviderHealthResult.ok('Ollama: server reachable.');
    } on DioException catch (e) {
      final err = base_mapper.mapDioError(e, providerName: 'Ollama');
      return ProviderHealthResult.fail(err.userMessage, err);
    } catch (e) {
      return ProviderHealthResult.fail('Ollama: $e');
    }
  }
}
