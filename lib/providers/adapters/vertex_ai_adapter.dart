import '../../errors.dart';
import '../../models/model_info.dart';
import '../ai_provider.dart';

/// Google Vertex AI adapter — STRUCTURALLY IMPLEMENTED, AUTHENTICATION BLOCKED.
///
/// Vertex AI is the enterprise GCP API and is distinct from the existing
/// Gemini (AI Studio) adapter:
///   - AI Studio: `https://generativelanguage.googleapis.com/v1beta`
///     Auth: API key as a query parameter.
///   - Vertex AI: `https://<location>-aiplatform.googleapis.com/v1`
///     Auth: OAuth2 service-account Bearer token.
///
/// Vertex AI requires OAuth2 service-account authentication:
///   service account JSON key → JWT → short-lived access token.
///
/// The private key signing step requires an RSA library not currently in the
/// project. To enable Vertex AI fully, add `googleapis_auth: ^1.6.0` to
/// `pubspec.yaml`.
///
/// Until that package is added, every request throws a clear
/// [ProviderUnavailableError] explaining the required next step.
///
/// Credential format (stored in flutter_secure_storage):
///   The full service account JSON key file contents as a string.
///   NEVER persisted in SQLite, exports, or logs.
///
/// Models must be added manually; discovery requires IAM auth (same blocker).
///
/// If the user's GCP project has API-key access enabled, they can use the
/// existing Google Gemini provider pointed at the Vertex AI endpoint instead.
class VertexAIAdapter extends AIProvider {
  static const _authLimitationMessage =
      'Google Vertex AI requires OAuth2 service-account authentication. '
      'Add googleapis_auth: ^1.6.0 to pubspec.yaml to enable Vertex AI support. '
      'For Gemini models via API key, use the Google Gemini provider instead.';

  @override
  String get providerId => 'vertex_ai';

  @override
  Set<String> get providerCapabilities => {
    ProviderCapability.text,
    ProviderCapability.streaming,
    ProviderCapability.vision,
    ProviderCapability.tools,
  };

  @override
  Future<List<ModelInfo>> fetchModels(String credentialSecret) async => [];

  @override
  Stream<ChatStreamChunk> streamChat(
    ChatRequest request,
    String credentialSecret, {
    void Function()? onCancel,
  }) async* {
    throw const ProviderUnavailableError(_authLimitationMessage);
  }

  @override
  Future<ProviderHealthResult> validateCredential(
    String credentialSecret,
  ) async {
    return ProviderHealthResult.fail(
      _authLimitationMessage,
      const ProviderUnavailableError(_authLimitationMessage),
    );
  }

  @override
  AppError normalizeError(Object error, StackTrace stackTrace) {
    if (error is AppError) return error;
    return ProviderUnavailableError('Google Vertex AI: $error');
  }
}
