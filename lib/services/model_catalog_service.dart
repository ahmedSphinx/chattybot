import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../errors.dart';
import '../models/model_info.dart';
import '../models/provider_definition.dart';
import '../providers/provider_registry.dart';
import '../services/credential_manager.dart';
import '../services/database_service.dart';

/// Maximum age of a per-provider model cache before a background refresh
/// is triggered automatically.
const _cacheMaxAge = Duration(hours: 6);

/// Key for storing the last-selected model compound key in SharedPreferences.
const _keyLastSelected = 'selected_model_compound_key';

/// Manages the model catalog across all providers.
///
/// Responsibilities:
///   - Dynamic discovery from provider APIs (via registered adapters).
///   - Per-provider SQLite cache.
///   - Cache staleness detection and background refresh.
///   - Manual model entry for providers that don't support discovery.
///   - Favorites and recent model tracking.
///   - Graceful handling of unavailable models.
class ModelCatalogService {
  ModelCatalogService._();
  static final ModelCatalogService instance = ModelCatalogService._();

  final _db = DatabaseService.instance;
  final _credMgr = CredentialManager.instance;
  final _registry = ProviderRegistry.instance;

  // ── Selected model ────────────────────────────────────────────────────────

  String? _selectedProviderId;
  String? _selectedModelId;

  String? get selectedProviderId => _selectedProviderId;
  String? get selectedModelId => _selectedModelId;

  Future<void> loadLastSelection() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_keyLastSelected);
    if (raw != null && raw.contains('::')) {
      final parts = raw.split('::');
      _selectedProviderId = parts[0];
      _selectedModelId = parts.sublist(1).join('::');
    }
  }

  Future<void> setSelection(String providerId, String modelId) async {
    _selectedProviderId = providerId;
    _selectedModelId = modelId;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keyLastSelected, '$providerId::$modelId');
    await _db.recordRecentModel(providerId, modelId);
  }

  Future<ModelInfo?> getSelectedModel() async {
    if (_selectedProviderId == null || _selectedModelId == null) return null;
    return _db.getModel(_selectedProviderId!, _selectedModelId!);
  }

  // ── Fetch models for a single provider ───────────────────────────────────

  /// Discovers models from the provider API and stores them in the DB.
  /// Returns the list on success.
  /// Returns cached list + throws [ModelDiscoveryError] if discovery fails.
  Future<List<ModelInfo>> refreshProvider(String providerId) async {
    if (!_registry.hasAdapter(providerId)) {
      return _db.getModelsForProvider(providerId);
    }

    // Check if the provider definition requires authentication.
    final providerDef = await _db.getProvider(providerId);
    final requiresAuth =
        providerDef != null && providerDef.authType != AuthType.none;

    final secret = await _credMgr.getDefaultSecret(providerId) ?? '';

    // Surface a clear error instead of silently firing an unauthenticated
    // request that will always return a 401 and be swallowed.
    if (requiresAuth && secret.isEmpty) {
      debugPrint(
        'ModelCatalog: skipping discovery for $providerId — no credential configured',
      );
      throw ModelDiscoveryError(
        'No credential configured for ${providerDef.displayName}. '
        'Add an API key in Settings → Providers.',
      );
    }

    final adapter = _registry.getAdapter(providerId);

    List<ModelInfo> fresh;
    try {
      fresh = await adapter.fetchModels(secret);
    } catch (e) {
      debugPrint('ModelCatalog: discovery failed for $providerId: $e');
      // Per the contract: "Returns cached list + throws on failure."
      // Callers that want cached results catch this and read from DB themselves.
      // ModelCatalogProvider.refreshProvider catches and calls _setGroupError.
      final msg = e is ModelDiscoveryError
          ? e.userMessage
          : e is AppError
          ? e.userMessage
          : '$e';
      throw ModelDiscoveryError(msg);
    }

    // Preserve isFavorite from the existing DB rows.
    final existing = await _db.getModelsForProvider(providerId);
    final favSet = existing
        .where((m) => m.isFavorite)
        .map((m) => m.modelId)
        .toSet();

    final updated = fresh
        .map(
          (m) => m.copyWith(
            isFavorite: favSet.contains(m.modelId),
            lastDiscoveredAt: DateTime.now(),
          ),
        )
        .toList();

    await _db.upsertModels(updated);

    // Mark models that disappeared from the API as unavailable.
    final freshIds = fresh.map((m) => m.modelId).toSet();
    for (final old in existing) {
      if (!freshIds.contains(old.modelId)) {
        final marked = old.copyWith(
          availability: ModelAvailability.unavailable,
        );
        await _db.upsertModel(marked);
      }
    }

    debugPrint(
      'ModelCatalog: refreshed ${fresh.length} models for $providerId',
    );
    return updated;
  }

  /// Refreshes all enabled providers in sequence.
  Future<void> refreshAll() async {
    final providers = await _db.getAllProviders();
    for (final p in providers) {
      if (!p.isEnabled) continue;
      await refreshProvider(p.id);
    }
  }

  // ── Cache access ──────────────────────────────────────────────────────────

  /// Returns true when an adapter is registered for [providerId].
  /// Used by the background refresh loop to skip providers that have no
  /// adapter (e.g. manually-seeded entries with no discovery support).
  bool hasAdapterFor(String providerId) => _registry.hasAdapter(providerId);

  Future<List<ModelInfo>> getModelsForProvider(String providerId) =>
      _db.getModelsForProvider(providerId);

  Future<List<ModelInfo>> getAllModels() => _db.getAllModels();

  Future<List<ModelInfo>> getAvailableModels() async {
    final all = await _db.getAllModels();
    return all
        .where((m) => m.availability != ModelAvailability.unavailable)
        .toList();
  }

  // ── Staleness check ───────────────────────────────────────────────────────

  /// Returns true if the cache for [providerId] is older than [_cacheMaxAge]
  /// or empty.
  Future<bool> isStale(String providerId) async {
    final models = await _db.getModelsForProvider(providerId);
    if (models.isEmpty) return true;

    final newest = models
        .where((m) => m.lastDiscoveredAt != null)
        .map((m) => m.lastDiscoveredAt!)
        .fold<DateTime?>(
          null,
          (best, d) => best == null || d.isAfter(best) ? d : best,
        );

    if (newest == null) return true;
    return DateTime.now().difference(newest) > _cacheMaxAge;
  }

  // ── Remote fetch without persisting ──────────────────────────────────────

  /// Calls the adapter's [fetchModels] directly and returns the raw list.
  /// Nothing is written to the database — the caller decides what to keep.
  ///
  /// Used by the AgentRouter selection sheet so the user can browse the full
  /// catalog and cherry-pick models before committing them.
  ///
  /// Throws [ModelDiscoveryError] on any failure.
  Future<List<ModelInfo>> fetchRemoteModels(String providerId) async {
    if (!_registry.hasAdapter(providerId)) {
      throw ModelDiscoveryError(
        'No adapter registered for provider "$providerId".',
      );
    }

    final providerDef = await _db.getProvider(providerId);
    final requiresAuth =
        providerDef != null && providerDef.authType != AuthType.none;
    final secret = await _credMgr.getDefaultSecret(providerId) ?? '';

    if (requiresAuth && secret.isEmpty) {
      throw ModelDiscoveryError(
        'No credential configured for ${providerDef.displayName}. '
        'Add an API key in Settings → Providers.',
      );
    }

    final adapter = _registry.getAdapter(providerId);
    try {
      return await adapter.fetchModels(secret);
    } catch (e) {
      final msg = e is ModelDiscoveryError
          ? e.userMessage
          : e is AppError
          ? e.userMessage
          : '$e';
      throw ModelDiscoveryError(msg);
    }
  }

  // ── Manual model entry ────────────────────────────────────────────────────

  Future<ModelInfo> addManualModel({
    required String providerId,
    required String modelId,
    required String displayName,
    int? contextWindow,
  }) async {
    final model = ModelInfo(
      providerId: providerId,
      modelId: modelId,
      displayName: displayName,
      contextWindow: contextWindow,
      discoverySource: ModelDiscoverySource.manual,
      lastDiscoveredAt: DateTime.now(),
      availability: ModelAvailability.available,
    );
    await _db.upsertModel(model);
    debugPrint('ModelCatalog: added manual model $modelId for $providerId');
    return model;
  }

  Future<void> deleteManualModel(String providerId, String modelId) async {
    final model = await _db.getModel(providerId, modelId);
    if (model == null) return;
    if (model.discoverySource != ModelDiscoverySource.manual) {
      throw ArgumentError('Cannot delete non-manual model $modelId');
    }
    await _db.upsertModel(
      model.copyWith(availability: ModelAvailability.unavailable),
    );
  }

  // ── Favorites ─────────────────────────────────────────────────────────────

  Future<void> setFavorite(
    String providerId,
    String modelId,
    bool favorite,
  ) async {
    await _db.setModelFavorite(providerId, modelId, favorite);
  }

  Future<List<ModelInfo>> getFavorites() => _db.getFavoriteModels();

  // ── Recent ────────────────────────────────────────────────────────────────

  Future<List<ModelInfo>> getRecentModels() => _db.getRecentModels();

  // ── Model lookup ──────────────────────────────────────────────────────────

  Future<ModelInfo?> getModel(String providerId, String modelId) =>
      _db.getModel(providerId, modelId);

  /// Returns a stub [ModelInfo] for use when the real record no longer exists
  /// (e.g., historical message from a deleted provider/model).
  ModelInfo historicalStub({
    required String providerId,
    required String modelId,
    String? displayName,
  }) => ModelInfo(
    providerId: providerId,
    modelId: modelId,
    displayName: displayName ?? modelId,
    availability: ModelAvailability.unavailable,
    discoverySource: ModelDiscoverySource.static_,
  );
}
