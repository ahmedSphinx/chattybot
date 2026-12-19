import '../../errors.dart';
import '../../models/model_info.dart';
import '../ai_provider.dart';

/// AWS Bedrock adapter — STRUCTURALLY IMPLEMENTED, AUTHENTICATION BLOCKED.
///
/// AWS Bedrock requires AWS Signature Version 4 (SigV4) request signing.
/// SigV4 cannot be implemented with the current project dependencies.
/// A correct implementation requires adding `aws_signature_v4: ^0.6.0`
/// to `pubspec.yaml`.
///
/// Until that package is added, every request throws a clear
/// [ProviderUnavailableError] explaining the required next step.
///
/// Credential format (stored in flutter_secure_storage):
///   JSON string: `{"accessKeyId":"AKIA...","secretAccessKey":"..."}`
///
/// Model IDs use Bedrock ARN format, e.g.:
///   `anthropic.claude-3-5-sonnet-20241022-v2:0`
///   `amazon.titan-text-express-v1`
///
/// Models must be added manually — discovery also requires SigV4.
class BedrockAdapter extends AIProvider {
  static const _authLimitationMessage =
      'AWS Bedrock requires SigV4 authentication. '
      'Add aws_signature_v4: ^0.6.0 to pubspec.yaml to enable Bedrock support.';

  @override
  String get providerId => 'bedrock';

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
    return ProviderUnavailableError('AWS Bedrock: $error');
  }
}
