import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';

import '../errors.dart';
import '../models/provider_definition.dart';
import '../providers/adapters/custom_adapter.dart';
import '../providers/provider_registry.dart';
import 'database_service.dart';

/// Handles creation, persistence, and registration of user-defined
/// custom OpenAI-compatible providers.
class CustomProviderService {
  CustomProviderService._();
  static final CustomProviderService instance = CustomProviderService._();

  final _db = DatabaseService.instance;
  final _registry = ProviderRegistry.instance;
  final _uuid = const Uuid();

  // ── Create a new custom provider ──────────────────────────────────────────

  /// Validates input, creates a [ProviderDefinition], persists it,
  /// registers a [CustomAdapter] in the registry, and returns the definition.
  ///
  /// Throws [InvalidRequestError] on validation failures.
  Future<ProviderDefinition> createProvider({
    required String displayName,
    required String baseUrl,
    required AuthType authType,
    bool supportsModelDiscovery = true,
    bool supportsManualModels = true,
  }) async {
    // ── Validate ────────────────────────────────────────────────────────────

    final trimmedName = displayName.trim();
    if (trimmedName.isEmpty) {
      throw const InvalidRequestError('Display name is required.');
    }

    final trimmedUrl = baseUrl.trim();
    if (trimmedUrl.isEmpty) {
      throw const InvalidRequestError('Base URL is required.');
    }
    if (!trimmedUrl.startsWith('http://') &&
        !trimmedUrl.startsWith('https://')) {
      throw const InvalidRequestError(
        'Base URL must start with http:// or https://',
      );
    }

    // ── Generate a stable, collision-safe ID ────────────────────────────────

    final id = 'custom_${_uuid.v4().replaceAll('-', '').substring(0, 12)}';

    if (await _db.providerExists(id)) {
      throw const InvalidRequestError(
        'A provider with this ID already exists. Please try again.',
      );
    }

    // ── Build definition ────────────────────────────────────────────────────

    final def = ProviderDefinition(
      id: id,
      displayName: trimmedName,
      type: ProviderType.custom,
      baseUrl: trimmedUrl,
      authType: authType,
      supportsModelDiscovery: supportsModelDiscovery,
      supportsManualModels: supportsManualModels,
      isUserDefined: true,
      isEnabled: true,
    );

    // ── Persist ─────────────────────────────────────────────────────────────

    await _db.upsertProvider(def);

    // ── Register adapter ─────────────────────────────────────────────────────

    _registry.registerAdapter(id, CustomAdapter(def));

    debugPrint('CustomProviderService: created provider "$trimmedName" ($id)');
    return def;
  }

  // ── Load all custom providers on startup ─────────────────────────────────

  /// Reads all user-defined providers from the DB and registers their
  /// adapters. Called once during app startup after the registry is initialised.
  Future<void> loadAndRegisterAll() async {
    final providers = await _db.getAllProviders();
    for (final def in providers) {
      if (!def.isUserDefined) continue;
      if (_registry.hasAdapter(def.id)) continue; // already registered
      _registry.registerAdapter(def.id, CustomAdapter(def));
      debugPrint(
        'CustomProviderService: re-registered custom provider "${def.displayName}"',
      );
    }
  }

  // ── Delete a custom provider ──────────────────────────────────────────────

  Future<void> deleteProvider(String providerId) async {
    final def = await _db.getProvider(providerId);
    if (def == null) return;
    if (!def.isUserDefined) {
      throw const InvalidRequestError('Built-in providers cannot be deleted.');
    }
    await _db.deleteProvider(providerId);
    _registry.unregisterAdapter(providerId);
    debugPrint('CustomProviderService: deleted provider $providerId');
  }

  // ── Update base URL ───────────────────────────────────────────────────────

  /// Updates the base URL for a custom provider and re-registers its adapter.
  Future<void> updateBaseUrl(String providerId, String newBaseUrl) async {
    final def = await _db.getProvider(providerId);
    if (def == null) return;
    final updated = def.copyWith(baseUrl: newBaseUrl.trim());
    await _db.updateProvider(updated);
    // Re-register adapter with new URL.
    _registry.registerAdapter(providerId, CustomAdapter(updated));
  }

  /// Updates the base URL for any provider (built-in or custom) and persists
  /// the change to the database.
  ///
  /// For custom providers the in-memory adapter is also re-registered.
  /// For built-in providers (e.g. LiteLLM, Azure) the caller is responsible
  /// for hot-swapping the adapter if needed — the change takes effect on next
  /// app restart automatically via [_buildAdapters()] in main.dart.
  ///
  /// Throws [InvalidRequestError] on validation failure.
  Future<ProviderDefinition> updateProviderBaseUrl(
    String providerId,
    String newBaseUrl,
  ) async {
    final trimmed = newBaseUrl.trim();
    if (trimmed.isEmpty) {
      throw const InvalidRequestError('Base URL is required.');
    }
    if (!trimmed.startsWith('http://') && !trimmed.startsWith('https://')) {
      throw const InvalidRequestError(
        'Base URL must start with http:// or https://',
      );
    }

    final def = await _db.getProvider(providerId);
    if (def == null) {
      throw InvalidRequestError('Provider "$providerId" not found.');
    }

    final updated = def.copyWith(baseUrl: trimmed);
    await _db.updateProvider(updated);

    // For custom providers, hot-swap the adapter immediately.
    if (def.isUserDefined) {
      _registry.registerAdapter(providerId, CustomAdapter(updated));
    }

    debugPrint(
      'CustomProviderService: updated baseUrl for "$providerId" → $trimmed',
    );
    return updated;
  }
}
