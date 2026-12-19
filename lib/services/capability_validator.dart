import '../errors.dart';
import '../models/model_info.dart';
import '../providers/ai_provider.dart';

/// Describes the capabilities required by an outgoing [ChatRequest].
///
/// Phase 0 fix: [fromChatRequest] now reads the actual fields on [ChatRequest]
/// instead of returning hardcoded `const RequestRequirements(needsStreaming: true)`.
/// This means capability validation is live for every request and will correctly
/// reject — for example — a vision request sent to a text-only model, once the
/// UI starts populating [ChatRequest.requiresVision].
class RequestRequirements {
  final bool needsVision;
  final bool needsAudio;
  final bool needsTools;
  final bool needsImageGeneration;
  final bool needsStreaming;

  const RequestRequirements({
    this.needsVision = false,
    this.needsAudio = false,
    this.needsTools = false,
    this.needsImageGeneration = false,
    this.needsStreaming = true, // streaming is the default path
  });

  /// Derives requirements directly from the [ChatRequest].
  ///
  /// Previously this always returned `const RequestRequirements(needsStreaming: true)`,
  /// permanently bypassing vision / audio / tool validation. Now it reflects
  /// the actual flags set on the request so that validation is accurate.
  factory RequestRequirements.fromChatRequest(ChatRequest request) {
    return RequestRequirements(
      needsStreaming: true, // streaming is always required on the current path
      needsVision: request.requiresVision,
      needsAudio: request.requiresAudio,
      needsTools: request.requiresTools,
      // imageGeneration is not yet a ChatRequest field; remains false until
      // a dedicated image-generation request type is introduced in Phase 3.
      needsImageGeneration: false,
    );
  }
}

/// Validates that a model supports the capabilities required by a request.
/// Throws a typed [AppError] on the first unsatisfied requirement.
/// Never throws for capabilities that are not explicitly required.
class CapabilityValidator {
  const CapabilityValidator._();

  /// Validates [model] against [requirements].
  ///
  /// Throws [UnsupportedCapabilityError] if a required capability is absent.
  /// Throws [ModelUnavailableError] if the model is marked unavailable.
  static void validate(ModelInfo model, RequestRequirements requirements) {
    if (model.availability == ModelAvailability.unavailable) {
      throw ModelUnavailableError(
        '"${model.displayName}" is no longer available from '
        '${model.providerId}. Please select a different model.',
      );
    }

    if (requirements.needsVision && !model.capabilities.vision) {
      throw UnsupportedCapabilityError(
        '"${model.displayName}" does not support vision input. '
        'Select a model with vision capability.',
      );
    }

    if (requirements.needsAudio && !model.capabilities.audio) {
      throw UnsupportedCapabilityError(
        '"${model.displayName}" does not support audio input. '
        'Select a model with audio capability.',
      );
    }

    if (requirements.needsTools && !model.capabilities.tools) {
      throw UnsupportedCapabilityError(
        '"${model.displayName}" does not support function calling / tools. '
        'Select a model that supports tool use.',
      );
    }

    if (requirements.needsImageGeneration &&
        !model.capabilities.imageGeneration) {
      throw UnsupportedCapabilityError(
        '"${model.displayName}" does not support image generation.',
      );
    }

    // Streaming: the app always prefers streaming but gracefully falls back
    // to sendChat() for non-streaming models, so this is not a hard failure.
  }
}
