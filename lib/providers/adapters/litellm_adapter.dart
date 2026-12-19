import '../../models/provider_capability.dart';
import '../../services/database_service.dart';
import 'openai_compatible_adapter.dart';

/// LiteLLM proxy adapter — OpenAI-compatible.
/// The base URL is user-configurable (defaults to localhost:4000).
///
/// Phase 0 fix: [fromDb] reads the base URL from the database so that
/// user-configured values are respected at runtime.
class LiteLLMAdapter extends OpenAICompatibleAdapter {
  LiteLLMAdapter({super.baseUrl = 'http://localhost:4000/v1'})
    : super(providerName: 'LiteLLM');

  @override
  String get providerId => 'litellm';

  @override
  Set<String> get providerCapabilities => {
    ProviderCapability.text,
    ProviderCapability.streaming,
  };

  /// Creates an adapter using the base URL stored in the DB.
  /// Falls back to localhost:4000 if no DB record exists.
  static Future<LiteLLMAdapter> fromDb() async {
    final def = await DatabaseService.instance.getProvider('litellm');
    return LiteLLMAdapter(baseUrl: def?.baseUrl ?? 'http://localhost:4000/v1');
  }
}
