/// Availability checking for recommendation filtering.
///
/// A model is only recommendable when:
///   1. The model record exists and is not marked unavailable.
///   2. The provider exists and is enabled.
///   3. A usable credential exists (or the provider requires no auth).
///
/// This is pure business logic — no Flutter dependencies.
/// [AvailabilityChecker] is injected into [RecommendationEngine].

library;

import '../models/model_info.dart';
import '../models/provider_definition.dart';
import '../providers/credential_provider.dart';
import '../providers/model_catalog_provider.dart';

// ═══════════════════════════════════════════════════════════════════════════
// AVAILABILITY RESULT
// ═══════════════════════════════════════════════════════════════════════════

enum AvailabilityStatus {
  /// Model is fully usable.
  available,

  /// Model is in the catalog but its provider is disabled.
  providerDisabled,

  /// Provider has no credential configured.
  noCredential,

  /// Model is marked unavailable in the catalog.
  modelUnavailable,

  /// Provider is configured but the only credential is disabled.
  credentialDisabled,
}

class ModelAvailabilityResult {
  final ModelInfo model;
  final AvailabilityStatus status;

  const ModelAvailabilityResult({required this.model, required this.status});

  bool get isAvailable => status == AvailabilityStatus.available;

  /// Human-readable explanation of why the model is not available.
  String? get unavailableReason {
    switch (status) {
      case AvailabilityStatus.available:
        return null;
      case AvailabilityStatus.providerDisabled:
        return 'Provider is disabled in Settings.';
      case AvailabilityStatus.noCredential:
        return 'No credential configured for this provider.';
      case AvailabilityStatus.credentialDisabled:
        return 'The credential for this provider is disabled.';
      case AvailabilityStatus.modelUnavailable:
        return 'This model is no longer available from the provider.';
    }
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// AVAILABILITY CHECKER
// ═══════════════════════════════════════════════════════════════════════════

/// Checks whether a model is usable given current provider and credential state.
class AvailabilityChecker {
  final CredentialProvider _credProvider;
  final ModelCatalogProvider _catalogProvider;

  AvailabilityChecker({
    required CredentialProvider credProvider,
    required ModelCatalogProvider catalogProvider,
  }) : _credProvider = credProvider,
       _catalogProvider = catalogProvider;

  /// Checks a single model and returns its [ModelAvailabilityResult].
  ModelAvailabilityResult check(ModelInfo model) {
    // 1. Model itself must not be marked unavailable.
    if (model.availability == ModelAvailability.unavailable) {
      return ModelAvailabilityResult(
        model: model,
        status: AvailabilityStatus.modelUnavailable,
      );
    }

    // 2. Provider must be enabled.
    final credState = _credProvider.stateFor(model.providerId);
    if (credState == null || !credState.definition.isEnabled) {
      return ModelAvailabilityResult(
        model: model,
        status: AvailabilityStatus.providerDisabled,
      );
    }

    final def = credState.definition;

    // 3. No-auth providers are always usable (Ollama, LM Studio, vLLM).
    if (def.authType == AuthType.none) {
      return ModelAvailabilityResult(
        model: model,
        status: AvailabilityStatus.available,
      );
    }

    // 4. Cloud/API providers need at least one enabled credential.
    if (credState.credentials.isEmpty) {
      return ModelAvailabilityResult(
        model: model,
        status: AvailabilityStatus.noCredential,
      );
    }

    final hasEnabledCred = credState.credentials.any((c) => c.isEnabled);
    if (!hasEnabledCred) {
      return ModelAvailabilityResult(
        model: model,
        status: AvailabilityStatus.credentialDisabled,
      );
    }

    return ModelAvailabilityResult(
      model: model,
      status: AvailabilityStatus.available,
    );
  }

  /// Filters a list of models to only those that are available.
  List<ModelInfo> filterAvailable(List<ModelInfo> models) =>
      models.where((m) => check(m).isAvailable).toList();

  /// Returns all currently available models from the catalog.
  List<ModelInfo> allAvailableModels() =>
      filterAvailable(_catalogProvider.allModels);
}
