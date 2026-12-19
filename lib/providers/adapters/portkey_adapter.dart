import '../../models/model_info.dart';
import '../../models/provider_capability.dart';
import 'openai_compatible_adapter.dart';

/// Portkey gateway adapter — OpenAI-compatible.
///
/// Portkey acts as a proxy and does not expose a model list.
/// The user must add models manually.
class PortkeyAdapter extends OpenAICompatibleAdapter {
  PortkeyAdapter()
    : super(
        baseUrl: 'https://api.portkey.ai/v1',
        providerName: 'Portkey',
        extraHeaders: {
          'x-portkey-api-key': '', // filled per-request via auth header
        },
      );

  @override
  String get providerId => 'portkey';

  @override
  Set<String> get providerCapabilities => {
    ProviderCapability.text,
    ProviderCapability.streaming,
  };

  /// Portkey does not expose a model list.
  @override
  Future<List<ModelInfo>> fetchModels(String credentialSecret) async => [];
}
