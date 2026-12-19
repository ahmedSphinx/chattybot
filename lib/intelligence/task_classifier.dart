/// Deterministic, rule-based task classifier.
///
/// Classifies a user's prompt text into one or more [UseCase] labels
/// using keyword matching and structural pattern detection.
///
/// Design decisions:
///   - No network call, no LLM, no latency. All logic is pure Dart.
///   - Multiple labels may be returned — prompts often involve several tasks.
///   - Classification is probabilistic via weights, not binary flags.
///   - The classifier is the first layer of a multi-layer recommendation
///     pipeline; it does not need to be perfect.
///   - The [TaskClassification] result includes which patterns triggered
///     each label, enabling transparent explanations.

library;

import 'model_profile.dart';

// ═══════════════════════════════════════════════════════════════════════════
// CLASSIFICATION RESULT
// ═══════════════════════════════════════════════════════════════════════════

/// A single use-case label with a confidence weight.
class LabeledUseCase {
  final UseCase useCase;

  /// Confidence weight 0.0–1.0. Higher = stronger match.
  final double weight;

  /// Which pattern(s) triggered this label (for explanation).
  final List<String> triggers;

  const LabeledUseCase({
    required this.useCase,
    required this.weight,
    this.triggers = const [],
  });
}

/// The result of classifying a prompt.
class TaskClassification {
  /// All detected use-case labels, sorted by weight descending.
  final List<LabeledUseCase> labels;

  /// The original prompt text.
  final String prompt;

  const TaskClassification({required this.labels, required this.prompt});

  /// Returns the primary (highest-weight) use case, or null if nothing
  /// was detected above a minimum threshold.
  UseCase? get primaryUseCase => labels.isEmpty ? null : labels.first.useCase;

  /// Returns the top N use cases by weight.
  List<UseCase> topUseCases({int n = 3, double minWeight = 0.2}) => labels
      .where((l) => l.weight >= minWeight)
      .take(n)
      .map((l) => l.useCase)
      .toList();

  /// True when [useCase] appears in the labels above [minWeight].
  bool hasUseCase(UseCase useCase, {double minWeight = 0.2}) =>
      labels.any((l) => l.useCase == useCase && l.weight >= minWeight);

  /// True when no use case was detected with meaningful confidence.
  bool get isAmbiguous => labels.isEmpty || labels.first.weight < 0.3;
}

// ═══════════════════════════════════════════════════════════════════════════
// CLASSIFIER
// ═══════════════════════════════════════════════════════════════════════════

/// Rule-based, deterministic task classifier.
///
/// All logic is synchronous and runs in <1ms on typical prompt lengths.
class TaskClassifier {
  const TaskClassifier._();

  /// Classifies [prompt] and returns a [TaskClassification].
  static TaskClassification classify(String prompt) {
    final lower = prompt.toLowerCase().trim();
    if (lower.isEmpty) {
      return const TaskClassification(labels: [], prompt: '');
    }

    final scores = <UseCase, _ScoreAccumulator>{};

    void add(UseCase uc, double weight, String trigger) {
      scores.putIfAbsent(uc, _ScoreAccumulator.new).add(weight, trigger);
    }

    // ── Coding ──────────────────────────────────────────────────────────────
    const codingKeywords = [
      'code',
      'coding',
      'program',
      'programming',
      'function',
      'class',
      'method',
      'bug',
      'debug',
      'fix',
      'error',
      'exception',
      'compile',
      'syntax',
      'algorithm',
      'data structure',
      'implement',
      'refactor',
      'test',
      'unit test',
      'api',
      'endpoint',
      'sql',
      'database query',
      'script',
      'bash',
      'python',
      'dart',
      'flutter',
      'javascript',
      'typescript',
      'react',
      'swift',
      'kotlin',
      'java',
      'c++',
      'rust',
      'git',
      'commit',
      'pull request',
      'deploy',
      'docker',
      'kubernetes',
    ];
    final codingHits = _matchKeywords(lower, codingKeywords);
    if (codingHits.isNotEmpty) {
      add(UseCase.coding, _weightedScore(codingHits, 0.9), codingHits.first);
    }

    // Code fence detection — very strong coding signal
    if (_containsCodeFence(prompt)) {
      add(UseCase.coding, 0.9, 'code block detected');
    }

    // ── Reasoning ────────────────────────────────────────────────────────────
    const reasoningKeywords = [
      'analyze',
      'analyse',
      'reason',
      'reasoning',
      'logic',
      'logical',
      'think through',
      'step by step',
      'explain why',
      'how does',
      'what happens if',
      'pros and cons',
      'compare',
      'evaluate',
      'assess',
      'critique',
      'argument',
      'debate',
      'hypothesis',
      'conclusion',
      'infer',
      'deduce',
      'implications',
    ];
    final reasoningHits = _matchKeywords(lower, reasoningKeywords);
    if (reasoningHits.isNotEmpty) {
      add(
        UseCase.reasoning,
        _weightedScore(reasoningHits, 0.8),
        reasoningHits.first,
      );
    }

    // ── Writing ───────────────────────────────────────────────────────────────
    const writingKeywords = [
      'write',
      'draft',
      'essay',
      'article',
      'blog',
      'story',
      'narrative',
      'creative',
      'poem',
      'poetry',
      'email',
      'letter',
      'cover letter',
      'proposal',
      'report',
      'document',
      'copywriting',
      'marketing',
      'social media',
      'caption',
      'paragraph',
      'rewrite',
      'edit my',
      'proofread',
      'grammar',
      'tone',
      'style',
      'compelling',
      'persuasive',
    ];
    final writingHits = _matchKeywords(lower, writingKeywords);
    if (writingHits.isNotEmpty) {
      add(
        UseCase.writing,
        _weightedScore(writingHits, 0.85),
        writingHits.first,
      );
    }

    // ── Research ───────────────────────────────────────────────────────────
    const researchKeywords = [
      'research',
      'find information',
      'what is',
      'who is',
      'history of',
      'overview of',
      'explain',
      'tell me about',
      'summarize',
      'summary',
      'review',
      'literature',
      'study',
      'paper',
      'survey',
      'report on',
      'facts about',
      'learn about',
      'sources',
      'reference',
    ];
    final researchHits = _matchKeywords(lower, researchKeywords);
    if (researchHits.isNotEmpty) {
      add(
        UseCase.research,
        _weightedScore(researchHits, 0.7),
        researchHits.first,
      );
    }

    // ── Math ──────────────────────────────────────────────────────────────
    const mathKeywords = [
      'calculate',
      'calculation',
      'compute',
      'math',
      'mathematics',
      'equation',
      'formula',
      'solve',
      'algebra',
      'calculus',
      'geometry',
      'statistics',
      'probability',
      'integral',
      'derivative',
      'matrix',
      'linear algebra',
      'arithmetic',
      'percentage',
      'ratio',
      'number',
      '×',
      '÷',
      '∫',
      '√',
      'sum',
      'product',
    ];
    final mathHits = _matchKeywords(lower, mathKeywords);
    if (mathHits.isNotEmpty) {
      add(UseCase.math, _weightedScore(mathHits, 0.9), mathHits.first);
    }

    // ── Image Generation ──────────────────────────────────────────────────
    const imageGenKeywords = [
      'generate image',
      'create image',
      'draw',
      'illustration',
      'artwork',
      'paint',
      'render',
      'visual',
      'picture of',
      'photo of',
      'image of',
      'dall-e',
      'stable diffusion',
      'midjourney',
      'image generation',
      'generate a',
      'create a picture',
      'make an image',
    ];
    final imageGenHits = _matchKeywords(lower, imageGenKeywords);
    if (imageGenHits.isNotEmpty) {
      add(
        UseCase.imageGeneration,
        _weightedScore(imageGenHits, 0.95),
        imageGenHits.first,
      );
    }

    // ── Vision / Image Understanding ─────────────────────────────────────
    const visionKeywords = [
      'this image',
      'in this photo',
      'in this picture',
      'what do you see',
      'describe the image',
      'ocr',
      'text in image',
      'screenshot',
      'attached image',
      'look at',
      'chart',
      'graph',
      'diagram',
      'analyze this image',
      'identify',
      'object in',
    ];
    final visionHits = _matchKeywords(lower, visionKeywords);
    if (visionHits.isNotEmpty) {
      add(UseCase.vision, _weightedScore(visionHits, 0.95), visionHits.first);
    }

    // ── Summarization ────────────────────────────────────────────────────
    const summarizationKeywords = [
      'summarize',
      'summarise',
      'summary',
      'tldr',
      'tl;dr',
      'shorten',
      'condense',
      'brief',
      'key points',
      'main points',
      'highlights',
      'abstract',
      'synopsis',
      'gist',
      'recap',
    ];
    final summHits = _matchKeywords(lower, summarizationKeywords);
    if (summHits.isNotEmpty) {
      add(UseCase.summarization, _weightedScore(summHits, 0.9), summHits.first);
    }

    // ── Translation ───────────────────────────────────────────────────────
    const translationKeywords = [
      'translate',
      'translation',
      'in french',
      'in spanish',
      'in german',
      'in japanese',
      'in chinese',
      'in arabic',
      'in portuguese',
      'in italian',
      'in korean',
      'in russian',
      'into english',
      'from english',
      'what does',
      'how do you say',
    ];
    final transHits = _matchKeywords(lower, translationKeywords);
    if (transHits.isNotEmpty) {
      add(
        UseCase.translation,
        _weightedScore(transHits, 0.95),
        transHits.first,
      );
    }

    // ── Long Context ─────────────────────────────────────────────────────
    const longContextKeywords = [
      'entire document',
      'whole book',
      'all the files',
      'entire codebase',
      'long document',
      'many pages',
      'transcript',
      'entire conversation',
      'full text',
      'all chapters',
      'big file',
      'entire pdf',
      'whole report',
    ];
    final longCtxHits = _matchKeywords(lower, longContextKeywords);
    if (longCtxHits.isNotEmpty) {
      add(
        UseCase.longContext,
        _weightedScore(longCtxHits, 0.9),
        longCtxHits.first,
      );
    }

    // Very long prompt itself is a signal for long-context task
    if (prompt.length > 3000) {
      add(UseCase.longContext, 0.5, 'long prompt (${prompt.length} chars)');
    }

    // ── Tool Use / Structured Output ────────────────────────────────────
    const toolKeywords = [
      'call a function',
      'use a tool',
      'json output',
      'structured',
      'return json',
      'as json',
      'in json format',
      'xml output',
      'csv',
      'function calling',
      'tool call',
      'extract',
      'parse',
      'schema',
      'fill in',
      'populate',
      'format the output',
    ];
    final toolHits = _matchKeywords(lower, toolKeywords);
    if (toolHits.isNotEmpty) {
      final isStructured = toolHits.any(
        (h) =>
            h.contains('json') ||
            h.contains('xml') ||
            h.contains('csv') ||
            h.contains('structured') ||
            h.contains('schema'),
      );
      if (isStructured) {
        add(
          UseCase.structuredOutput,
          _weightedScore(toolHits, 0.9),
          toolHits.first,
        );
      } else {
        add(UseCase.toolUse, _weightedScore(toolHits, 0.85), toolHits.first);
      }
    }

    // ── Local / Privacy ───────────────────────────────────────────────────
    const privacyKeywords = [
      'private',
      'confidential',
      'sensitive',
      'offline',
      'local',
      'on-device',
      'not the cloud',
      'no cloud',
      'gdpr',
      'hipaa',
      'personal data',
      'medical',
      'financial data',
      'credentials',
    ];
    final privacyHits = _matchKeywords(lower, privacyKeywords);
    if (privacyHits.isNotEmpty) {
      add(
        UseCase.localPrivacy,
        _weightedScore(privacyHits, 0.8),
        privacyHits.first,
      );
    }

    // ── Fallback: General Chat ────────────────────────────────────────────
    // If nothing strong was detected, it's probably general chat
    if (scores.isEmpty || scores.values.every((s) => s.totalWeight < 0.3)) {
      add(UseCase.generalChat, 0.4, 'general conversation');
    }

    // Build sorted results
    final labeled =
        scores.entries
            .map(
              (e) => LabeledUseCase(
                useCase: e.key,
                weight: e.value.totalWeight.clamp(0.0, 1.0),
                triggers: e.value.triggers,
              ),
            )
            .toList()
          ..sort((a, b) => b.weight.compareTo(a.weight));

    return TaskClassification(labels: labeled, prompt: prompt);
  }

  // ── Private helpers ───────────────────────────────────────────────────────

  static List<String> _matchKeywords(String lower, List<String> keywords) {
    final hits = <String>[];
    for (final kw in keywords) {
      if (lower.contains(kw)) hits.add(kw);
    }
    return hits;
  }

  static double _weightedScore(List<String> hits, double maxScore) {
    // More hits = higher confidence, but with diminishing returns
    final n = hits.length;
    if (n == 0) return 0.0;
    if (n == 1) return maxScore * 0.6;
    if (n == 2) return maxScore * 0.8;
    return maxScore;
  }

  static bool _containsCodeFence(String text) {
    return text.contains('```') || text.contains('    '); // 4-space indent
  }
}

// ── Score accumulator (private) ───────────────────────────────────────────

class _ScoreAccumulator {
  double totalWeight = 0.0;
  final List<String> triggers = [];

  void add(double weight, String trigger) {
    // Cap at 1.0 with diminishing returns
    totalWeight = 1.0 - (1.0 - totalWeight) * (1.0 - weight * 0.5);
    if (!triggers.contains(trigger)) triggers.add(trigger);
  }
}
