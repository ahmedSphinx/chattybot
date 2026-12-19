import 'package:flutter/foundation.dart';

import '../intelligence/availability_checker.dart';
import '../intelligence/model_profile.dart';
import '../intelligence/recommendation_engine.dart';
import '../intelligence/task_classifier.dart';
import '../models/model_info.dart';
import '../providers/credential_provider.dart';
import '../providers/model_catalog_provider.dart';

// ═══════════════════════════════════════════════════════════════════════════
// RECOMMENDATION MODE
// ═══════════════════════════════════════════════════════════════════════════

/// How the recommendation system behaves.
enum RecommendationMode {
  /// User always selects the model manually. Recommendation is never
  /// triggered automatically. This is the default.
  manual,

  /// User explicitly requests a recommendation by tapping the
  /// "Recommend" button in the composer.
  recommend,

  /// System analyses the prompt automatically before sending.
  /// Only activated by explicit user opt-in.
  auto,
}

// ═══════════════════════════════════════════════════════════════════════════
// RECOMMENDATION PROVIDER
// ═══════════════════════════════════════════════════════════════════════════

/// ChangeNotifier that drives all recommendation-related UI.
///
/// Responsibilities:
///   - Hold the current [RecommendationMode].
///   - Run recommendations on demand (RECOMMEND mode) or on prompt change
///     (AUTO mode — opt-in only).
///   - Expose the current [RecommendationResult] to the UI.
///   - Track whether the user has accepted the recommendation.
///   - NEVER silently change the selected model without user action.
class RecommendationProvider extends ChangeNotifier {
  final CredentialProvider _credProvider;
  final ModelCatalogProvider _catalogProvider;

  // ── Mode ──────────────────────────────────────────────────────────────────

  RecommendationMode _mode = RecommendationMode.manual;
  RecommendationMode get mode => _mode;

  void setMode(RecommendationMode mode) {
    if (_mode == mode) return;
    _mode = mode;
    // Clear any pending recommendation when switching modes.
    _currentResult = null;
    _isLoading = false;
    notifyListeners();
    debugPrint('RecommendationProvider: mode → ${mode.name}');
  }

  // ── Preference ────────────────────────────────────────────────────────────

  RecommendationPreference _preference = RecommendationPreference.balanced;
  RecommendationPreference get preference => _preference;

  void setPreference(RecommendationPreference preference) {
    if (_preference == preference) return;
    _preference = preference;
    // Re-run if there is an active recommendation.
    if (_lastPrompt != null && _currentResult != null) {
      recommend(_lastPrompt!);
    } else {
      notifyListeners();
    }
  }

  // ── State ─────────────────────────────────────────────────────────────────

  RecommendationResult? _currentResult;
  bool _isLoading = false;
  String? _lastPrompt;

  RecommendationResult? get currentResult => _currentResult;
  bool get isLoading => _isLoading;
  bool get hasResult =>
      _currentResult != null && _currentResult!.hasRecommendation;

  void clear() {
    _currentResult = null;
    _isLoading = false;
    _lastPrompt = null;
    notifyListeners();
  }

  // ── Constructor ───────────────────────────────────────────────────────────

  RecommendationProvider({
    required CredentialProvider credProvider,
    required ModelCatalogProvider catalogProvider,
  }) : _credProvider = credProvider,
       _catalogProvider = catalogProvider;

  // ── Recommend ─────────────────────────────────────────────────────────────

  /// Runs the recommendation engine for [promptText].
  ///
  /// Safe to call in RECOMMEND and AUTO modes.
  /// In MANUAL mode this is a no-op (call [forceRecommend] to override).
  Future<RecommendationResult?> recommend(String promptText) async {
    if (_mode == RecommendationMode.manual) return null;
    return _run(promptText);
  }

  /// Force a recommendation regardless of mode.
  /// Used when the user explicitly taps the Recommend button.
  ///
  /// [requiresVision] should be true when the user has staged image attachments.
  Future<RecommendationResult?> forceRecommend(
    String promptText, {
    bool requiresVision = false,
  }) => _run(promptText, requiresVision: requiresVision);

  Future<RecommendationResult?> _run(
    String promptText, {
    bool requiresVision = false,
  }) async {
    final trimmed = promptText.trim();
    if (trimmed.isEmpty) return null;

    _lastPrompt = trimmed;
    _isLoading = true;
    notifyListeners();

    try {
      // The engine is synchronous — but wrapping in Future keeps the UI
      // responsive and gives room to swap in async classification later.
      final checker = AvailabilityChecker(
        credProvider: _credProvider,
        catalogProvider: _catalogProvider,
      );
      final engine = RecommendationEngine(availability: checker);

      final result = await Future.microtask(
        () => engine.recommend(
          promptText: trimmed,
          preference: _preference,
          requiresVision: requiresVision,
        ),
      );

      _currentResult = result;
      return result;
    } catch (e) {
      debugPrint('RecommendationProvider: error during recommendation: $e');
      return null;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  // ── Auto mode: prompt change handler ─────────────────────────────────────

  /// Called by the chat screen on every significant prompt change in AUTO mode.
  ///
  /// Throttled to avoid running on every keystroke — only fires when the
  /// prompt has changed meaningfully since the last run.
  void onPromptChanged(String prompt) {
    if (_mode != RecommendationMode.auto) return;
    final trimmed = prompt.trim();
    // Minimum length to trigger auto-recommendation.
    if (trimmed.length < 20) {
      if (_currentResult != null) clear();
      return;
    }
    // Debounce: only run if the prompt has changed by more than 10 chars.
    if (_lastPrompt != null &&
        (trimmed.length - _lastPrompt!.length).abs() < 10 &&
        trimmed.startsWith(
          _lastPrompt!.substring(0, (_lastPrompt!.length * 0.8).toInt()),
        )) {
      return;
    }
    _run(trimmed);
  }

  // ── Convenience ───────────────────────────────────────────────────────────

  /// Quick classification of a prompt (no recommendation — just use cases).
  List<UseCase> classifyPrompt(String prompt) {
    final c = TaskClassifier.classify(prompt);
    return c.topUseCases(n: 3);
  }

  /// Returns the recommended model if one exists and is available.
  ModelInfo? get recommendedModel => _currentResult?.primary?.model;
}
