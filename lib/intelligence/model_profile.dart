/// Model Intelligence — quality data, use-case classification, and
/// recommendation metadata for individual models.
///
/// Design rules:
///   - ModelInfo (in lib/models/) is never modified. ModelProfile is a
///     SEPARATE, ADDITIVE record keyed by the same compoundKey
///     ('providerId::modelId').
///   - Capability ≠ Quality.
///     ModelCapabilities.vision = true answers "can it do vision?"
///     ModelQualityIndicator answers "how good is it at vision?"
///   - No quality scores are invented. Every score must have a source.
///     Unknown data is explicitly marked as such.
///   - Use-case classification is fuzzy — a model may have multiple
///     primary uses and several secondary uses.

library;

import 'provider_intelligence.dart' show IntelligenceSource;

// ═══════════════════════════════════════════════════════════════════════════
// USE CASE ENUM
// ═══════════════════════════════════════════════════════════════════════════

/// High-level task categories a model may be good at.
///
/// Used for:
///   1. Classifying user prompts (TaskClassifier output).
///   2. Filtering recommendable models.
///   3. Displaying model intent badges in the picker.
enum UseCase {
  /// General conversation and Q&A.
  generalChat,

  /// Writing, editing, reviewing code.
  coding,

  /// Multi-step reasoning, logic, math problem solving.
  reasoning,

  /// Creative writing, storytelling, marketing copy.
  writing,

  /// Research, summarisation, analysis of documents.
  research,

  /// Mathematics, calculations, data analysis.
  math,

  /// Image generation from text prompts.
  imageGeneration,

  /// Understanding, describing, or analysing images.
  vision,

  /// Summarising long documents or conversations.
  summarization,

  /// Translating between languages.
  translation,

  /// Fast responses, latency-sensitive tasks.
  fastResponse,

  /// Cost-sensitive tasks; maximise value per dollar.
  costEfficient,

  /// Long documents, long conversations, multi-file analysis.
  longContext,

  /// Tasks requiring tool/function calling.
  toolUse,

  /// Producing structured output (JSON, XML, CSV).
  structuredOutput,

  /// Privacy-sensitive tasks; prefer local/on-device models.
  localPrivacy,
}

extension UseCaseLabel on UseCase {
  /// Short human-readable label for display in the UI.
  String get label {
    switch (this) {
      case UseCase.generalChat:
        return 'Chat';
      case UseCase.coding:
        return 'Coding';
      case UseCase.reasoning:
        return 'Reasoning';
      case UseCase.writing:
        return 'Writing';
      case UseCase.research:
        return 'Research';
      case UseCase.math:
        return 'Math';
      case UseCase.imageGeneration:
        return 'Image Gen';
      case UseCase.vision:
        return 'Vision';
      case UseCase.summarization:
        return 'Summarize';
      case UseCase.translation:
        return 'Translation';
      case UseCase.fastResponse:
        return 'Fast';
      case UseCase.costEfficient:
        return 'Cheap';
      case UseCase.longContext:
        return 'Long Context';
      case UseCase.toolUse:
        return 'Tools';
      case UseCase.structuredOutput:
        return 'Structured';
      case UseCase.localPrivacy:
        return 'Local/Private';
    }
  }

  /// Icon for display alongside the label.
  String get emoji {
    switch (this) {
      case UseCase.generalChat:
        return '💬';
      case UseCase.coding:
        return '💻';
      case UseCase.reasoning:
        return '🧠';
      case UseCase.writing:
        return '✍️';
      case UseCase.research:
        return '🔬';
      case UseCase.math:
        return '🔢';
      case UseCase.imageGeneration:
        return '🎨';
      case UseCase.vision:
        return '👁';
      case UseCase.summarization:
        return '📋';
      case UseCase.translation:
        return '🌐';
      case UseCase.fastResponse:
        return '⚡';
      case UseCase.costEfficient:
        return '💰';
      case UseCase.longContext:
        return '📚';
      case UseCase.toolUse:
        return '🔧';
      case UseCase.structuredOutput:
        return '📐';
      case UseCase.localPrivacy:
        return '🔒';
    }
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// QUALITY INDICATOR
// ═══════════════════════════════════════════════════════════════════════════

/// Qualitative assessment of a model's ability at a task.
///
/// Deliberately NOT a numeric score — numeric scores imply false precision.
/// Use [QualityLevel] to express relative performance.
enum QualityLevel {
  /// No data available for this capability.
  unknown,

  /// Functional but not a strong choice for this task.
  adequate,

  /// A solid choice for this task.
  good,

  /// Among the best available models for this task.
  excellent,
}

extension QualityLevelLabel on QualityLevel {
  String get label {
    switch (this) {
      case QualityLevel.unknown:
        return 'Unknown';
      case QualityLevel.adequate:
        return 'Adequate';
      case QualityLevel.good:
        return 'Good';
      case QualityLevel.excellent:
        return 'Excellent';
    }
  }

  /// Numeric weight used in recommendation scoring.
  /// Unknown = 0 so it doesn't unfairly penalise unrated models in non-critical dimensions.
  double get score {
    switch (this) {
      case QualityLevel.unknown:
        return 0.0;
      case QualityLevel.adequate:
        return 0.4;
      case QualityLevel.good:
        return 0.7;
      case QualityLevel.excellent:
        return 1.0;
    }
  }
}

/// Quality data for a single capability dimension with provenance.
class QualityIndicator {
  final QualityLevel level;

  /// Plain-language note. Example: 'Strong on HumanEval; better than GPT-4 on code'.
  final String? note;

  final IntelligenceSource source;

  const QualityIndicator({
    required this.level,
    this.note,
    this.source = IntelligenceSource.curated,
  });

  static const QualityIndicator unknown = QualityIndicator(
    level: QualityLevel.unknown,
    source: IntelligenceSource.unknown,
  );
}

// ═══════════════════════════════════════════════════════════════════════════
// SPEED / COST INDICATORS
// ═══════════════════════════════════════════════════════════════════════════

enum SpeedTier {
  /// Very fast — typical first-token latency under 500ms (e.g. Groq inference).
  fast,

  /// Moderate latency — typical consumer-cloud response speed.
  moderate,

  /// Slow — large models or providers with higher processing overhead.
  slow,

  unknown,
}

extension SpeedTierLabel on SpeedTier {
  String get label {
    switch (this) {
      case SpeedTier.fast:
        return 'Fast';
      case SpeedTier.moderate:
        return 'Moderate';
      case SpeedTier.slow:
        return 'Slow';
      case SpeedTier.unknown:
        return 'Unknown';
    }
  }

  double get score {
    switch (this) {
      case SpeedTier.fast:
        return 1.0;
      case SpeedTier.moderate:
        return 0.6;
      case SpeedTier.slow:
        return 0.2;
      case SpeedTier.unknown:
        return 0.5; // neutral
    }
  }
}

enum CostTier {
  /// Free or negligible cost (local model, free tier).
  free,

  /// Low cost — comparable to cheap cloud inference.
  cheap,

  /// Mid-range cost.
  moderate,

  /// Expensive — premium flagship models.
  expensive,

  unknown,
}

extension CostTierLabel on CostTier {
  String get label {
    switch (this) {
      case CostTier.free:
        return 'Free';
      case CostTier.cheap:
        return 'Cheap';
      case CostTier.moderate:
        return 'Moderate';
      case CostTier.expensive:
        return 'Expensive';
      case CostTier.unknown:
        return 'Unknown';
    }
  }

  /// Score for "cost-efficiency" dimension. Higher = cheaper = better score here.
  double get efficiencyScore {
    switch (this) {
      case CostTier.free:
        return 1.0;
      case CostTier.cheap:
        return 0.85;
      case CostTier.moderate:
        return 0.5;
      case CostTier.expensive:
        return 0.15;
      case CostTier.unknown:
        return 0.5;
    }
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// CONTEXT TIER
// ═══════════════════════════════════════════════════════════════════════════

enum ContextTier {
  /// Up to ~16k tokens.
  short,

  /// ~16k–64k tokens.
  medium,

  /// ~64k–200k tokens.
  large,

  /// 200k+ tokens.
  extraLarge,

  unknown,
}

extension ContextTierLabel on ContextTier {
  String get label {
    switch (this) {
      case ContextTier.short:
        return 'Short (≤16k)';
      case ContextTier.medium:
        return 'Medium (≤64k)';
      case ContextTier.large:
        return 'Large (≤200k)';
      case ContextTier.extraLarge:
        return 'Very Large (200k+)';
      case ContextTier.unknown:
        return 'Unknown';
    }
  }

  double get score {
    switch (this) {
      case ContextTier.short:
        return 0.25;
      case ContextTier.medium:
        return 0.5;
      case ContextTier.large:
        return 0.85;
      case ContextTier.extraLarge:
        return 1.0;
      case ContextTier.unknown:
        return 0.5;
    }
  }
}

/// Derives a [ContextTier] from a raw token count.
ContextTier contextTierFromTokens(int? tokens) {
  if (tokens == null) return ContextTier.unknown;
  if (tokens >= 200000) return ContextTier.extraLarge;
  if (tokens >= 64000) return ContextTier.large;
  if (tokens >= 16000) return ContextTier.medium;
  return ContextTier.short;
}

// ═══════════════════════════════════════════════════════════════════════════
// MODEL QUALITY PROFILE
// ═══════════════════════════════════════════════════════════════════════════

/// Quality assessments across multiple task dimensions for one model.
class ModelQuality {
  final QualityIndicator coding;
  final QualityIndicator reasoning;
  final QualityIndicator writing;
  final QualityIndicator research;
  final QualityIndicator math;
  final QualityIndicator vision;
  final QualityIndicator toolUse;
  final QualityIndicator generalChat;
  final SpeedTier speed;
  final CostTier cost;

  const ModelQuality({
    this.coding = QualityIndicator.unknown,
    this.reasoning = QualityIndicator.unknown,
    this.writing = QualityIndicator.unknown,
    this.research = QualityIndicator.unknown,
    this.math = QualityIndicator.unknown,
    this.vision = QualityIndicator.unknown,
    this.toolUse = QualityIndicator.unknown,
    this.generalChat = QualityIndicator.unknown,
    this.speed = SpeedTier.unknown,
    this.cost = CostTier.unknown,
  });

  /// Returns the [QualityIndicator] most relevant to a given [UseCase].
  QualityIndicator forUseCase(UseCase useCase) {
    switch (useCase) {
      case UseCase.coding:
        return coding;
      case UseCase.reasoning:
        return reasoning;
      case UseCase.writing:
        return writing;
      case UseCase.research:
        return research;
      case UseCase.math:
        return math;
      case UseCase.vision:
        return vision;
      case UseCase.toolUse:
        return toolUse;
      case UseCase.generalChat:
        return generalChat;
      case UseCase.summarization:
        return research; // proxy
      case UseCase.translation:
        return writing; // proxy
      case UseCase.fastResponse:
        return QualityIndicator.unknown; // handled via speed
      case UseCase.costEfficient:
        return QualityIndicator.unknown; // handled via cost
      case UseCase.longContext:
        return QualityIndicator.unknown; // handled via context
      case UseCase.imageGeneration:
        return QualityIndicator.unknown; // separate model type
      case UseCase.structuredOutput:
        return toolUse; // proxy — structured output overlaps tool use
      case UseCase.localPrivacy:
        return QualityIndicator.unknown; // not a quality dimension
    }
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// MODEL PROFILE
// ═══════════════════════════════════════════════════════════════════════════

/// Complete intelligence record for a single model.
///
/// Does NOT replace [ModelInfo] — it augments it.
/// Key: compoundKey == '\$providerId::\$modelId'
class ModelProfile {
  /// Matches [ModelInfo.compoundKey] == '\$providerId::\$modelId'.
  final String providerId;
  final String modelId;

  // ── Human-friendly description ────────────────────────────────────────────

  /// One or two sentences describing what this model is.
  final String? description;

  /// What it does particularly well.
  final List<String> strengths;

  /// Where it falls short.
  final List<String> limitations;

  // ── Use-case classification ───────────────────────────────────────────────

  /// Primary use cases — highest relevance, shown first in picker.
  final List<UseCase> primaryUseCases;

  /// Secondary use cases — capable but not the top choice.
  final List<UseCase> secondaryUseCases;

  // ── Quality ───────────────────────────────────────────────────────────────

  final ModelQuality quality;
  final ContextTier contextTier;

  // ── Provenance ────────────────────────────────────────────────────────────

  final IntelligenceSource source;
  final String? catalogVersion;

  String get compoundKey => '$providerId::$modelId';

  const ModelProfile({
    required this.providerId,
    required this.modelId,
    this.description,
    this.strengths = const [],
    this.limitations = const [],
    this.primaryUseCases = const [],
    this.secondaryUseCases = const [],
    this.quality = const ModelQuality(),
    this.contextTier = ContextTier.unknown,
    this.source = IntelligenceSource.curated,
    this.catalogVersion,
  });

  /// All use cases combined (primary first).
  List<UseCase> get allUseCases => [...primaryUseCases, ...secondaryUseCases];

  bool supportsUseCase(UseCase uc) => allUseCases.contains(uc);
}
