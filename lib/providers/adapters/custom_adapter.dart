import 'package:dio/dio.dart';

import '../../errors.dart';
import '../../models/model_info.dart';
import '../../models/provider_capability.dart';
import '../../models/provider_definition.dart';
import 'dio_error_mapper.dart';
import 'openai_compatible_adapter.dart';

/// Hostname that identifies an AgentRouter instance.
/// Any custom provider whose baseUrl contains this host uses the
/// non-standard catalog endpoint instead of the OpenAI /models path.
const _agentRouterHost = 'agentrouter.org';

/// Custom OpenAI-compatible provider adapter.
///
/// Created dynamically when a user adds a custom provider. The base URL,
/// auth type, and provider name are read from the [ProviderDefinition].
class CustomAdapter extends OpenAICompatibleAdapter {
  final ProviderDefinition _definition;

  // Separate Dio instance used only for the AgentRouter catalog endpoint.
  // Kept lazy so non-AgentRouter providers pay zero cost.
  Dio? _catalogDio;

  CustomAdapter(ProviderDefinition definition)
    : _definition = definition,
      super(baseUrl: definition.baseUrl, providerName: definition.displayName);

  @override
  String get providerId => _definition.id;

  @override
  Set<String> get providerCapabilities => {
    ProviderCapability.text,
    ProviderCapability.streaming,
  };

  /// True when this provider is an AgentRouter instance.
  bool get isAgentRouter => _definition.baseUrl.contains(_agentRouterHost);

  @override
  Map<String, String> buildAuthHeaders(String credentialSecret) {
    switch (_definition.authType) {
      case AuthType.apiKey:
      case AuthType.bearerToken:
        if (credentialSecret.isEmpty) return {};
        return {'Authorization': 'Bearer $credentialSecret'};
      case AuthType.none:
        return {};
      case AuthType.basicAuth:
        if (credentialSecret.isEmpty) return {};
        return {'Authorization': 'Basic $credentialSecret'};
      case AuthType.oauth:
        throw UnimplementedError();
    }
  }

  /// Returns empty list when the provider does not support model discovery.
  ///
  /// For AgentRouter providers, hits `GET /api/models` and parses the
  /// catalog response shape. All other custom providers fall through to
  /// the standard OpenAI `GET /models` implementation.
  @override
  Future<List<ModelInfo>> fetchModels(String credentialSecret) async {
    if (!_definition.supportsModelDiscovery) return [];
    if (isAgentRouter) return _fetchAgentRouterModels(credentialSecret);
    return super.fetchModels(credentialSecret);
  }

  // ── AgentRouter catalog fetch ─────────────────────────────────────────────

  Future<List<ModelInfo>> _fetchAgentRouterModels(
    String credentialSecret,
  ) async {
    _catalogDio ??= Dio(
      BaseOptions(
        // Always use the canonical AgentRouter root — ignore any sub-path
        // the user may have typed in the baseUrl field.
        baseUrl: 'https://$_agentRouterHost',
        connectTimeout: const Duration(seconds: 30),
        receiveTimeout: const Duration(seconds: 60),
        headers: {
          'Content-Type': 'application/json',
          'Accept': 'application/json',
        },
      ),
    );

    try {
      final response = await _catalogDio!.get<dynamic>(
        '/api/models',
        options: Options(headers: buildAuthHeaders(credentialSecret)),
      );

      return _parseAgentRouterResponse(response.data);
    } on DioException catch (e) {
      throw ModelDiscoveryError(
        mapDioError(e, providerName: providerName).userMessage,
      );
    } catch (e) {
      if (e is AppError) rethrow;
      throw ModelDiscoveryError(
        '$providerName: failed to parse catalog response: $e',
      );
    }
  }

  /// Parses the AgentRouter `GET /api/models` response.
  ///
  /// Confirmed response envelope:
  ///   `{ "success": true,  "data": [ { "id": ..., "name": ... } ] }`
  ///   `{ "success": false, "message": "<reason>" }`
  ///
  /// Also handles fallback shapes defensively:
  ///   `[ { "id": ..., "name": ... } ]`  — bare array
  ///   `{ "models": [ ... ] }`           — "models" key
  List<ModelInfo> _parseAgentRouterResponse(dynamic raw) {
    // ── Envelope check ────────────────────────────────────────────────────
    if (raw is Map<String, dynamic>) {
      // Explicit failure flag — surface the server's own message.
      if (raw['success'] == false) {
        final msg = raw['message'] as String? ?? 'Access denied.';
        throw ModelDiscoveryError('$providerName: $msg');
      }

      List<dynamic>? items;
      if (raw['data'] is List) {
        items = raw['data'] as List;
      } else if (raw['models'] is List) {
        items = raw['models'] as List;
      }

      if (items != null) {
        return items
            .whereType<Map<String, dynamic>>()
            .map(_parseAgentRouterModelJson)
            .whereType<ModelInfo>()
            .toList();
      }

      throw const ModelDiscoveryError('Unexpected AgentRouter response shape.');
    }

    // Bare array
    if (raw is List) {
      return raw
          .whereType<Map<String, dynamic>>()
          .map(_parseAgentRouterModelJson)
          .whereType<ModelInfo>()
          .toList();
    }

    throw const ModelDiscoveryError(
      'AgentRouter returned an unrecognised response.',
    );
  }

  /// Parses a single model entry from the AgentRouter catalog.
  ///
  /// Tries common field names so the parser survives minor API shape changes
  /// without needing a code update.
  ModelInfo? _parseAgentRouterModelJson(Map<String, dynamic> json) {
    final id = (json['id'] ?? json['model_id'] ?? json['modelId']) as String?;
    if (id == null || id.isEmpty) return null;

    final name =
        (json['name'] ??
                json['display_name'] ??
                json['displayName'] ??
                json['title'] ??
                id)
            as String;

    final contextWindow =
        (json['context_window'] ??
                json['context_length'] ??
                json['contextWindow'] ??
                json['max_tokens'])
            as int?;

    // Pricing — AgentRouter may expose per-1M token costs.
    double? inputPrice;
    double? outputPrice;
    if (json['pricing'] is Map<String, dynamic>) {
      final p = json['pricing'] as Map<String, dynamic>;
      inputPrice =
          (p['input'] as num?)?.toDouble() ?? (p['prompt'] as num?)?.toDouble();
      outputPrice =
          (p['output'] as num?)?.toDouble() ??
          (p['completion'] as num?)?.toDouble();
    } else {
      inputPrice =
          (json['input_price'] ?? json['input_price_per_1m']) as double?;
      outputPrice =
          (json['output_price'] ?? json['output_price_per_1m']) as double?;
    }

    return ModelInfo(
      providerId: providerId,
      modelId: id,
      displayName: name,
      contextWindow: contextWindow,
      inputPricePer1M: inputPrice,
      outputPricePer1M: outputPrice,
      discoverySource: ModelDiscoverySource.dynamic,
      lastDiscoveredAt: DateTime.now(),
      availability: ModelAvailability.available,
    );
  }
}
