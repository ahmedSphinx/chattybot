import 'package:shared_preferences/shared_preferences.dart';

/// Configuration for optional automatic provider fallback.
///
/// When enabled, if the primary provider fails the request is retried on
/// the fallback provider. The actual provider that generated the response
/// is always recorded in the [RequestSnapshot].
///
/// Fallback is opt-in and disabled by default.
class FallbackConfig {
  /// Whether automatic fallback is active.
  final bool enabled;

  /// Primary provider id.
  final String? primaryProviderId;

  /// Primary model id within the primary provider.
  final String? primaryModelId;

  /// Fallback provider id.
  final String? fallbackProviderId;

  /// Fallback model id within the fallback provider.
  final String? fallbackModelId;

  const FallbackConfig({
    this.enabled = false,
    this.primaryProviderId,
    this.primaryModelId,
    this.fallbackProviderId,
    this.fallbackModelId,
  });

  bool get isComplete =>
      primaryProviderId != null &&
      primaryModelId != null &&
      fallbackProviderId != null &&
      fallbackModelId != null;

  FallbackConfig copyWith({
    bool? enabled,
    String? primaryProviderId,
    String? primaryModelId,
    String? fallbackProviderId,
    String? fallbackModelId,
  }) =>
      FallbackConfig(
        enabled: enabled ?? this.enabled,
        primaryProviderId: primaryProviderId ?? this.primaryProviderId,
        primaryModelId: primaryModelId ?? this.primaryModelId,
        fallbackProviderId: fallbackProviderId ?? this.fallbackProviderId,
        fallbackModelId: fallbackModelId ?? this.fallbackModelId,
      );
}

/// Persists and loads the [FallbackConfig].
class FallbackService {
  FallbackService._();
  static final FallbackService instance = FallbackService._();

  static const _keyEnabled = 'fallback_enabled';
  static const _keyPrimaryProvider = 'fallback_primary_provider';
  static const _keyPrimaryModel = 'fallback_primary_model';
  static const _keyFallbackProvider = 'fallback_fallback_provider';
  static const _keyFallbackModel = 'fallback_fallback_model';

  Future<FallbackConfig> load() async {
    final prefs = await SharedPreferences.getInstance();
    return FallbackConfig(
      enabled: prefs.getBool(_keyEnabled) ?? false,
      primaryProviderId: prefs.getString(_keyPrimaryProvider),
      primaryModelId: prefs.getString(_keyPrimaryModel),
      fallbackProviderId: prefs.getString(_keyFallbackProvider),
      fallbackModelId: prefs.getString(_keyFallbackModel),
    );
  }

  Future<void> save(FallbackConfig config) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_keyEnabled, config.enabled);
    if (config.primaryProviderId != null) {
      await prefs.setString(_keyPrimaryProvider, config.primaryProviderId!);
    }
    if (config.primaryModelId != null) {
      await prefs.setString(_keyPrimaryModel, config.primaryModelId!);
    }
    if (config.fallbackProviderId != null) {
      await prefs.setString(_keyFallbackProvider, config.fallbackProviderId!);
    }
    if (config.fallbackModelId != null) {
      await prefs.setString(_keyFallbackModel, config.fallbackModelId!);
    }
  }

  Future<void> setEnabled(bool enabled) async {
    final current = await load();
    await save(current.copyWith(enabled: enabled));
  }
}
