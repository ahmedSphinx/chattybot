/// Recommendation Engine — deterministic scoring pipeline.
///
/// Pipeline:
///   1. [TaskClassifier] classifies the prompt into [UseCase] labels.
///   2. [AvailabilityChecker] filters to only usable models.
///   3. Capability filter removes models that cannot handle the request.
///   4. Scorer assigns a composite score to each candidate.
///   5. Sorter orders by score descending.
///   6. Top N models become the recommendation + alternatives.
///   7. [RecommendationExplainer] generates a human-readable explanation.
///
/// No LLM calls. No network requests. Pure synchronous Dart.

library;

import '../models/model_info.dart';
import 'availability_checker.dart';
import 'intelligence_catalog.dart';
import 'model_profile.dart';
import 'task_classifier.dart';

// ═══════════════════════════════════════════════════════════════════════════
// USER PREFERENCE
// ═══════════════════════════════════════════════════════════════════════════

/// What the user prioritises when choosing a model.
enum RecommendationPreference {
  /// Balanced — quality, speed, and cost equally weighted.
  balanced,

  /// Prefer the highest quality model regardless of cost.
  bestQuality,

  /// Prefer the cheapest available model.
  cheapest,

  /// Prefer the fastest model.
  fastest,

  /// Prefer local models (Ollama, LM Studio, vLLM).
  local,
}

extension RecommendationPreferenceLabel on RecommendationPreference {
  String get label {
    switch (this) {
      case RecommendationPreference.balanced:
        return 'Balanced';
      case RecommendationPreference.bestQuality:
        return 'Best Quality';
      case RecommendationPreference.cheapest:
        return 'Cheapest';
      case RecommendationPreference.fastest:
        return 'Fastest';
      case RecommendationPreference.local:
        return 'Local / Private';
    }
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// SCORE BREAKDOWN
// ═══════════════════════════════════════════════════════════════════════════

/// The individual scoring components for one candidate model.
/// Exposed so the explanation layer can cite specific reasons.
class ScoreBreakdown {
  final double qualityScore;
  final double contextScore;
  final double speedScore;
  final double costScore;
  final double availabilityBonus;
  final double total;

  const ScoreBreakdown({
    required this.qualityScore,
    required this.contextScore,
    required this.speedScore,
    required this.costScore,
    required this.availabilityBonus,
    required this.total,
  });
}

// ═══════════════════════════════════════════════════════════════════════════
// RECOMMENDATION RESULT
// ═══════════════════════════════════════════════════════════════════════════

/// A single model recommendation with explanation.
class ModelRecommendation {
  final ModelInfo model;
  final ModelProfile? profile;
  final ScoreBreakdown score;

  /// One-line summary of why this model was recommended.
  final String headline;

  /// Bullet-point reasons (2–4 items). Shown in the recommendation sheet.
  final List<String> reasons;

  const ModelRecommendation({
    required this.model,
    this.profile,
    required this.score,
    required this.headline,
    required this.reasons,
  });
}

/// The full recommendation result returned to the UI.
class RecommendationResult {
  /// The primary recommendation. Null if no suitable model was found.
  final ModelRecommendation? primary;

  /// Up to 2 alternative recommendations.
  final List<ModelRecommendation> alternatives;

  /// Task labels that drove the recommendation (for display).
  final List<UseCase> detectedUseCases;

  /// If true, no available model could satisfy the request.
  final bool noSuitableModel;

  /// If [noSuitableModel] is true, explains why.
  final String? noSuitableModelReason;

  const RecommendationResult({
    this.primary,
    this.alternatives = const [],
    this.detectedUseCases = const [],
    this.noSuitableModel = false,
    this.noSuitableModelReason,
  });

  bool get hasRecommendation => primary != null;
}

// ═══════════════════════════════════════════════════════════════════════════
// SCORING WEIGHTS
// ═══════════════════════════════════════════════════════════════════════════

/// Configurable weights for the scoring function.
/// Different [RecommendationPreference] values use different weight sets.
class _ScoringWeights {
  final double quality;
  final double context;
  final double speed;
  final double cost;

  const _ScoringWeights({
    required this.quality,
    required this.context,
    required this.speed,
    required this.cost,
  });

  static _ScoringWeights forPreference(RecommendationPreference pref) {
    switch (pref) {
      case RecommendationPreference.balanced:
        return const _ScoringWeights(
          quality: 0.50,
          context: 0.20,
          speed: 0.15,
          cost: 0.15,
        );
      case RecommendationPreference.bestQuality:
        return const _ScoringWeights(
          quality: 0.75,
          context: 0.15,
          speed: 0.05,
          cost: 0.05,
        );
      case RecommendationPreference.cheapest:
        return const _ScoringWeights(
          quality: 0.20,
          context: 0.10,
          speed: 0.10,
          cost: 0.60,
        );
      case RecommendationPreference.fastest:
        return const _ScoringWeights(
          quality: 0.25,
          context: 0.10,
          speed: 0.55,
          cost: 0.10,
        );
      case RecommendationPreference.local:
        // Local preference — cost weight replaced by a strong local bonus
        return const _ScoringWeights(
          quality: 0.30,
          context: 0.15,
          speed: 0.10,
          cost: 0.45,
        );
    }
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// RECOMMENDATION ENGINE
// ═══════════════════════════════════════════════════════════════════════════

class RecommendationEngine {
  final AvailabilityChecker _availability;

  RecommendationEngine({required AvailabilityChecker availability})
    // ignore: prefer_initializing_formals
    : _availability = availability;

  // ── Public API ─────────────────────────────────────────────────────────────

  /// Generates a recommendation for [promptText] with optional [preference].
  ///
  /// [requiresVision] can be set explicitly when the user has attached images.
  /// [requiresTools] can be set explicitly when the request needs tool calling
  /// (e.g. tools are enabled in the session). This enforces the capability
  /// filter even when the classifier does not detect a tool-use intent.
  RecommendationResult recommend({
    required String promptText,
    RecommendationPreference preference = RecommendationPreference.balanced,
    int maxAlternatives = 2,
    bool requiresVision = false,
    bool requiresTools = false,
  }) {
    // Step 1: Classify the prompt.
    final classification = TaskClassifier.classify(promptText);
    final detectedUseCases = classification.topUseCases(n: 4);

    // Step 2: Get all available models.
    final available = _availability.allAvailableModels();
    if (available.isEmpty) {
      return const RecommendationResult(
        noSuitableModel: true,
        noSuitableModelReason:
            'No models are configured. Go to Settings → Providers to add a provider.',
      );
    }

    // Step 3: Capability filter — vision requests need vision models.
    // If requiresVision is set explicitly (image attached), enforce it
    // regardless of classifier output. Similarly for tools.
    final capabilityFiltered = _filterByCapability(
      available,
      classification,
      forceVision: requiresVision,
      forceTools: requiresTools,
    );

    if (capabilityFiltered.isEmpty) {
      return RecommendationResult(
        noSuitableModel: true,
        noSuitableModelReason:
            'None of your configured models support the capabilities '
            'required for this task.',
        detectedUseCases: detectedUseCases,
      );
    }

    // Step 4: Local preference — restrict to local providers when requested.
    var candidates = capabilityFiltered;
    if (preference == RecommendationPreference.local) {
      final localCandidates = candidates
          .where((m) => _isLocalProvider(m.providerId))
          .toList();
      if (localCandidates.isNotEmpty) {
        candidates = localCandidates;
      }
      // If no local models available, fall back to all candidates.
    }

    // Step 5: Score each candidate.
    final weights = _ScoringWeights.forPreference(preference);
    final scored =
        candidates.map((m) => _scoreModel(m, classification, weights)).toList()
          ..sort((a, b) => b.score.total.compareTo(a.score.total));

    // Step 6: Build result.
    if (scored.isEmpty) {
      return RecommendationResult(
        noSuitableModel: true,
        noSuitableModelReason: 'Could not find a suitable model.',
        detectedUseCases: detectedUseCases,
      );
    }

    final primary = scored.first;
    final alts = scored.skip(1).take(maxAlternatives).toList();

    return RecommendationResult(
      primary: primary,
      alternatives: alts,
      detectedUseCases: detectedUseCases,
    );
  }

  // ── Capability filter ─────────────────────────────────────────────────────

  List<ModelInfo> _filterByCapability(
    List<ModelInfo> models,
    TaskClassification classification, {
    bool forceVision = false,
    bool forceTools = false,
  }) {
    return models.where((m) {
      // Vision task requires vision capability.
      if (forceVision ||
          classification.hasUseCase(UseCase.vision, minWeight: 0.4)) {
        if (!m.capabilities.vision) return false;
      }
      // Image generation requires imageGeneration capability.
      if (classification.hasUseCase(UseCase.imageGeneration, minWeight: 0.35)) {
        if (!m.capabilities.imageGeneration) return false;
      }
      // Tool use requires tools capability.
      // forceTools = true when tools are enabled in the session.
      if (forceTools ||
          classification.hasUseCase(UseCase.toolUse, minWeight: 0.5) ||
          classification.hasUseCase(UseCase.structuredOutput, minWeight: 0.5)) {
        if (!m.capabilities.tools) return false;
      }
      return true;
    }).toList();
  }

  // ── Scoring ───────────────────────────────────────────────────────────────

  ModelRecommendation _scoreModel(
    ModelInfo model,
    TaskClassification classification,
    _ScoringWeights weights,
  ) {
    final profile = IntelligenceCatalog.forModel(
      model.providerId,
      model.modelId,
    );

    // ── Quality score ─────────────────────────────────────────────────────
    double qualityScore = 0.0;
    if (profile != null) {
      final topUseCases = classification.topUseCases(n: 3, minWeight: 0.2);
      if (topUseCases.isNotEmpty) {
        double totalQuality = 0.0;
        for (final uc in topUseCases) {
          final qi = profile.quality.forUseCase(uc);
          totalQuality += qi.level.score;
        }
        qualityScore = totalQuality / topUseCases.length;
      } else {
        // No specific task detected — use general chat quality.
        qualityScore = profile.quality.generalChat.level.score;
      }
      // Slight boost if the model explicitly lists the use case.
      final primaryUc = classification.primaryUseCase;
      if (primaryUc != null && profile.primaryUseCases.contains(primaryUc)) {
        qualityScore = (qualityScore * 1.15).clamp(0.0, 1.0);
      }
    } else {
      // No profile data — give a neutral quality score so unknown models
      // still appear but don't outrank profiled models.
      qualityScore = 0.4;
    }

    // ── Context score ─────────────────────────────────────────────────────
    double contextScore = 0.5; // neutral default
    if (model.contextWindow != null) {
      final tier = contextTierFromTokens(model.contextWindow);
      contextScore = tier.score;
    } else if (profile != null && profile.contextTier != ContextTier.unknown) {
      contextScore = profile.contextTier.score;
    }

    // Boost context score heavily when task requires long context.
    if (classification.hasUseCase(UseCase.longContext, minWeight: 0.3)) {
      contextScore = (contextScore * 1.5).clamp(0.0, 1.0);
    }

    // ── Speed score ───────────────────────────────────────────────────────
    double speedScore = 0.5; // neutral default
    if (profile != null && profile.quality.speed != SpeedTier.unknown) {
      speedScore = profile.quality.speed.score;
    }

    // ── Cost score (efficiency) ───────────────────────────────────────────
    double costScore = 0.5; // neutral default
    if (profile != null && profile.quality.cost != CostTier.unknown) {
      costScore = profile.quality.cost.efficiencyScore;
    } else if (model.inputPricePer1M != null) {
      // Derive from known pricing: cheaper = higher efficiency score.
      final price = model.inputPricePer1M!;
      if (price == 0) {
        costScore = 1.0;
      } else if (price < 0.5) {
        costScore = 0.9;
      } else if (price < 2.0) {
        costScore = 0.7;
      } else if (price < 8.0) {
        costScore = 0.5;
      } else if (price < 20.0) {
        costScore = 0.3;
      } else {
        costScore = 0.1;
      }
    }

    // ── Local bonus ───────────────────────────────────────────────────────
    final double localBonus = _isLocalProvider(model.providerId) ? 0.1 : 0.0;

    // ── Composite score ───────────────────────────────────────────────────
    final total =
        (qualityScore * weights.quality +
                contextScore * weights.context +
                speedScore * weights.speed +
                costScore * weights.cost +
                localBonus)
            .clamp(0.0, 1.0);

    final breakdown = ScoreBreakdown(
      qualityScore: qualityScore,
      contextScore: contextScore,
      speedScore: speedScore,
      costScore: costScore,
      availabilityBonus: localBonus,
      total: total,
    );

    final explanation = _RecommendationExplainer.explain(
      model: model,
      profile: profile,
      classification: classification,
      breakdown: breakdown,
    );

    return ModelRecommendation(
      model: model,
      profile: profile,
      score: breakdown,
      headline: explanation.headline,
      reasons: explanation.reasons,
    );
  }

  // ── Helpers ───────────────────────────────────────────────────────────────

  static bool _isLocalProvider(String providerId) =>
      const {'ollama', 'lmstudio', 'vllm'}.contains(providerId);
}

// ═══════════════════════════════════════════════════════════════════════════
// EXPLAINER
// ═══════════════════════════════════════════════════════════════════════════

class _Explanation {
  final String headline;
  final List<String> reasons;
  const _Explanation({required this.headline, required this.reasons});
}

/// Internal — generates human-readable explanations for recommendations.
class _RecommendationExplainer {
  const _RecommendationExplainer._();

  static _Explanation explain({
    required ModelInfo model,
    required ModelProfile? profile,
    required TaskClassification classification,
    required ScoreBreakdown breakdown,
  }) {
    final reasons = <String>[];
    final primaryUc = classification.primaryUseCase;

    // Quality reason
    if (profile != null && primaryUc != null) {
      final qi = profile.quality.forUseCase(primaryUc);
      if (qi.level == QualityLevel.excellent) {
        reasons.add('Excellent at ${primaryUc.label.toLowerCase()} tasks');
      } else if (qi.level == QualityLevel.good) {
        reasons.add('Good at ${primaryUc.label.toLowerCase()} tasks');
      }
    }

    // Context reason
    if (classification.hasUseCase(UseCase.longContext, minWeight: 0.3)) {
      if (model.contextWindow != null && model.contextWindow! >= 64000) {
        final k = model.contextWindow! ~/ 1000;
        reasons.add(
          'Large context window (${k}k tokens) — good for long documents',
        );
      }
    }

    // Speed reason
    if (profile != null && profile.quality.speed == SpeedTier.fast) {
      reasons.add('Fast response times');
    }

    // Cost reason
    if (profile != null && profile.quality.cost == CostTier.free) {
      reasons.add('Free to use (local model)');
    } else if (profile != null && profile.quality.cost == CostTier.cheap) {
      reasons.add('Low cost');
    }

    // Vision reason
    if (classification.hasUseCase(UseCase.vision, minWeight: 0.4) &&
        model.capabilities.vision) {
      reasons.add('Supports image and vision input');
    }

    // Tools reason
    if (classification.hasUseCase(UseCase.toolUse, minWeight: 0.4) &&
        model.capabilities.tools) {
      reasons.add('Supports function calling and tool use');
    }

    // Provider reason (local)
    if (const {'ollama', 'lmstudio', 'vllm'}.contains(model.providerId)) {
      reasons.add('Runs locally — your data stays on your device');
    }

    // Use profile strengths if we still have few reasons
    if (reasons.length < 2 && profile != null && profile.strengths.isNotEmpty) {
      reasons.add(profile.strengths.first);
    }

    // Fallback
    if (reasons.isEmpty) {
      reasons.add('Available and capable for this task');
    }

    // Headline
    final String headline;
    if (primaryUc != null) {
      headline = 'Good fit for ${primaryUc.label.toLowerCase()}';
    } else if (profile?.description != null) {
      // Take first sentence of description
      final desc = profile!.description!;
      final dot = desc.indexOf('.');
      headline = dot > 0 ? desc.substring(0, dot) : desc;
    } else {
      headline = 'Capable model for this request';
    }

    return _Explanation(headline: headline, reasons: reasons.take(4).toList());
  }
}
