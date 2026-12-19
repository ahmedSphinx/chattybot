import 'package:flutter/foundation.dart';

import '../errors.dart';
import '../models/model_info.dart';
import '../models/provider_definition.dart';
import '../services/database_service.dart';
import '../services/model_catalog_service.dart';

/// View-state for a single provider's model section in the picker.
class ProviderModelGroup {
  final ProviderDefinition definition;
  final List<ModelInfo> models;
  final bool isLoading;
  final bool isStale;
  final String? errorMessage;

  const ProviderModelGroup({
    required this.definition,
    this.models = const [],
    this.isLoading = false,
    this.isStale = false,
    this.errorMessage,
  });

  bool get hasModels => models.isNotEmpty;
}

/// ChangeNotifier that backs the model picker and any widget needing the
/// current model selection.
///
/// Replaces the old [ModelProvider].
class ModelCatalogProvider extends ChangeNotifier {
  final _catalog = ModelCatalogService.instance;
  final _db = DatabaseService.instance;

  // ── State ─────────────────────────────────────────────────────────────────

  List<ProviderModelGroup> _groups = [];
  List<ModelInfo> _favorites = [];
  List<ModelInfo> _recent = [];

  String? _selectedProviderId;
  String? _selectedModelId;

  bool _isLoading = false;
  String? _errorMessage;

  // ── Getters ───────────────────────────────────────────────────────────────

  List<ProviderModelGroup> get groups => List.unmodifiable(_groups);
  List<ModelInfo> get favorites => List.unmodifiable(_favorites);
  List<ModelInfo> get recent => List.unmodifiable(_recent);

  String? get selectedProviderId => _selectedProviderId;
  String? get selectedModelId => _selectedModelId;
  bool get isLoading => _isLoading;
  String? get errorMessage => _errorMessage;

  /// Per-provider group error (e.g. why a refresh failed), if any.
  String? groupErrorMessage(String providerId) => _groups
      .where((g) => g.definition.id == providerId)
      .firstOrNull
      ?.errorMessage;

  ModelInfo? get selectedModel {
    if (_selectedProviderId == null || _selectedModelId == null) return null;
    for (final g in _groups) {
      if (g.definition.id != _selectedProviderId) continue;
      return g.models.where((m) => m.modelId == _selectedModelId).firstOrNull;
    }
    return null;
  }

  /// Flat list of all available models across all providers.
  List<ModelInfo> get allModels => _groups
      .expand((g) => g.models)
      .where((m) => m.availability != ModelAvailability.unavailable)
      .toList();

  // ── Init ──────────────────────────────────────────────────────────────────

  Future<void> init() async {
    _isLoading = true;
    notifyListeners();

    try {
      await _catalog.loadLastSelection();
      _selectedProviderId = _catalog.selectedProviderId;
      _selectedModelId = _catalog.selectedModelId;

      await _loadFromCache();

      // Fire background refresh for stale providers without blocking.
      _backgroundRefresh();
    } catch (e) {
      _errorMessage = e is AppError ? e.userMessage : '$e';
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  // ── Model selection ───────────────────────────────────────────────────────

  Future<void> selectModel(String providerId, String modelId) async {
    _selectedProviderId = providerId;
    _selectedModelId = modelId;
    await _catalog.setSelection(providerId, modelId);
    await _loadRecent();
    notifyListeners();
  }

  // ── Refresh ───────────────────────────────────────────────────────────────

  /// Refreshes a single provider and updates the UI.
  Future<void> refreshProvider(String providerId) async {
    _setGroupLoading(providerId, true);
    notifyListeners();

    try {
      final models = await _catalog.refreshProvider(providerId);
      _updateGroup(providerId, models, isLoading: false, isStale: false);
    } catch (e) {
      _setGroupError(providerId, e is AppError ? e.userMessage : '$e');
    }

    notifyListeners();
  }

  /// Refreshes all providers.
  Future<void> refreshAll() async {
    _isLoading = true;
    notifyListeners();
    try {
      await _catalog.refreshAll();
      await _loadFromCache();
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  // ── Favorites ─────────────────────────────────────────────────────────────

  Future<void> toggleFavorite(String providerId, String modelId) async {
    final model = await _db.getModel(providerId, modelId);
    if (model == null) return;
    await _catalog.setFavorite(providerId, modelId, !model.isFavorite);
    await _loadFromCache();
    notifyListeners();
  }

  // ── Manual model ─────────────────────────────────────────────────────────

  Future<ModelInfo> addManualModel({
    required String providerId,
    required String modelId,
    required String displayName,
    int? contextWindow,
  }) async {
    final m = await _catalog.addManualModel(
      providerId: providerId,
      modelId: modelId,
      displayName: displayName,
      contextWindow: contextWindow,
    );
    await _loadFromCache();
    notifyListeners();
    return m;
  }

  // ── Remote fetch (no persist) ─────────────────────────────────────────────

  /// Calls the provider's adapter directly and returns whatever the remote
  /// endpoint responds with — **without** writing anything to the database.
  ///
  /// Used by the AgentRouter selection sheet so the user can browse and
  /// cherry-pick models before committing them via [addManualModel].
  ///
  /// Throws [ModelDiscoveryError] on failure.
  Future<List<ModelInfo>> fetchRemoteModels(String providerId) async {
    return _catalog.fetchRemoteModels(providerId);
  }

  // ── Private helpers ───────────────────────────────────────────────────────

  Future<void> _loadFromCache() async {
    final providers = await _db.getAllProviders();
    final newGroups = <ProviderModelGroup>[];

    for (final def in providers) {
      if (!def.isEnabled) continue;
      final models = await _catalog.getModelsForProvider(def.id);
      final stale = await _catalog.isStale(def.id);
      newGroups.add(
        ProviderModelGroup(definition: def, models: models, isStale: stale),
      );
    }

    _groups = newGroups;
    _favorites = await _catalog.getFavorites();
    _recent = await _catalog.getRecentModels();

    // Validate current selection — clear it if the model is gone.
    if (_selectedProviderId != null && _selectedModelId != null) {
      final stillExists = _groups
          .where((g) => g.definition.id == _selectedProviderId)
          .expand((g) => g.models)
          .any((m) => m.modelId == _selectedModelId);
      if (!stillExists) {
        // Keep the IDs (for display purposes in historical messages) but
        // don't crash — the user will need to select a new model.
        debugPrint(
          'ModelCatalogProvider: selected model $_selectedModelId '
          'is no longer in catalog',
        );
      }
    }
  }

  Future<void> _loadRecent() async {
    _recent = await _catalog.getRecentModels();
  }

  Future<void> _backgroundRefresh() async {
    final providers = await _db.getAllProviders();
    for (final p in providers) {
      // Skip disabled providers and those with no registered adapter
      // (e.g. providers whose discovery is handled externally).
      if (!p.isEnabled) continue;
      if (!_catalog.hasAdapterFor(p.id)) continue;

      final stale = await _catalog.isStale(p.id);
      if (!stale) continue;

      try {
        await refreshProvider(p.id);
      } catch (e) {
        // One provider failing must not abort the rest of the refresh loop.
        debugPrint(
          'ModelCatalogProvider: background refresh failed for ${p.id}: $e',
        );
      }
    }
  }

  void _setGroupLoading(String providerId, bool loading) {
    _groups = _groups.map((g) {
      if (g.definition.id != providerId) return g;
      return ProviderModelGroup(
        definition: g.definition,
        models: g.models,
        isLoading: loading,
        isStale: g.isStale,
        errorMessage: g.errorMessage,
      );
    }).toList();
  }

  void _updateGroup(
    String providerId,
    List<ModelInfo> models, {
    bool isLoading = false,
    bool isStale = false,
    String? errorMessage,
  }) {
    _groups = _groups.map((g) {
      if (g.definition.id != providerId) return g;
      return ProviderModelGroup(
        definition: g.definition,
        models: models,
        isLoading: isLoading,
        isStale: isStale,
        errorMessage: errorMessage,
      );
    }).toList();
  }

  void _setGroupError(String providerId, String message) {
    _groups = _groups.map((g) {
      if (g.definition.id != providerId) return g;
      return ProviderModelGroup(
        definition: g.definition,
        models: g.models,
        isLoading: false,
        isStale: true,
        errorMessage: message,
      );
    }).toList();
  }
}
