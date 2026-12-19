import 'package:flutter/foundation.dart';

import '../errors.dart';
import '../models/credential.dart';
import '../models/provider_definition.dart';
import '../providers/ai_provider.dart';
import '../services/credential_manager.dart';
import '../services/database_service.dart';

/// View-state for a single provider's credential list.
class ProviderCredentialState {
  final ProviderDefinition definition;
  final List<CredentialMetadata> credentials;

  const ProviderCredentialState({
    required this.definition,
    required this.credentials,
  });

  bool get isConfigured => credentials.any((c) => c.isEnabled);

  CredentialMetadata? get defaultCredential =>
      credentials.where((c) => c.isDefault && c.isEnabled).firstOrNull ??
      credentials.where((c) => c.isEnabled).firstOrNull;

  int get credentialCount => credentials.length;
}

/// ChangeNotifier that drives all credential-related UI.
class CredentialProvider extends ChangeNotifier {
  final _manager = CredentialManager.instance;
  final _db = DatabaseService.instance;

  /// Map of providerId → state.
  final Map<String, ProviderCredentialState> _states = {};
  bool _isLoading = false;
  String? _errorMessage;

  // ── Getters ───────────────────────────────────────────────────────────────

  bool get isLoading => _isLoading;
  String? get errorMessage => _errorMessage;

  ProviderCredentialState? stateFor(String providerId) => _states[providerId];

  List<ProviderCredentialState> get allStates => _states.values.toList()
    ..sort(
      (a, b) => a.definition.displayName.compareTo(b.definition.displayName),
    );

  /// Returns only providers that should appear on the main Providers page:
  ///   - has at least one credential (even if disabled)
  ///   - is a no-auth provider whose isEnabled flag was explicitly set by the
  ///     user (i.e., it has a DB record with isEnabled = true and is local/custom)
  ///   - is a user-defined custom provider
  ///
  /// Built-in providers with zero credentials and no explicit activation are
  /// excluded — they live in the discovery catalog only.
  List<ProviderCredentialState> get configuredStates {
    final result =
        _states.values.where((s) {
          // User-created custom providers always appear.
          if (s.definition.isUserDefined) return true;
          // Providers with at least one credential always appear.
          if (s.credentials.isNotEmpty) return true;
          // No-auth local providers appear once they've been explicitly enabled.
          if (s.definition.authType == AuthType.none &&
              s.definition.isEnabled) {
            return true;
          }
          return false;
        }).toList()..sort(
          (a, b) =>
              a.definition.displayName.compareTo(b.definition.displayName),
        );
    return result;
  }

  bool isProviderConfigured(String providerId) =>
      _states[providerId]?.isConfigured ?? false;

  CredentialMetadata? defaultCredentialFor(String providerId) =>
      _states[providerId]?.defaultCredential;

  // ── Init / reload ─────────────────────────────────────────────────────────

  Future<void> init() async {
    _isLoading = true;
    notifyListeners();

    try {
      await _manager.migrateLegacyOpenRouterKey();
      await _reload();
    } catch (e) {
      _errorMessage = 'Failed to load credentials: $e';
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<void> _reload() async {
    final providers = await _db.getAllProviders();
    _states.clear();
    for (final def in providers) {
      final creds = await _manager.getCredentialsForProvider(def.id);
      _states[def.id] = ProviderCredentialState(
        definition: def,
        credentials: creds,
      );
    }
  }

  Future<void> reload() async {
    await _reload();
    notifyListeners();
  }

  // ── Add credential ────────────────────────────────────────────────────────

  Future<void> addCredential({
    required String providerId,
    required String displayName,
    required String secret,
    AuthType credentialType = AuthType.apiKey,
  }) async {
    _errorMessage = null;
    try {
      await _manager.addCredential(
        providerId: providerId,
        displayName: displayName,
        secret: secret,
        credentialType: credentialType,
      );
      await reload();
    } catch (e) {
      _errorMessage = e is AppError ? e.userMessage : '$e';
      notifyListeners();
    }
  }

  // ── Delete credential ─────────────────────────────────────────────────────

  Future<void> deleteCredential(String credentialId) async {
    _errorMessage = null;
    try {
      await _manager.deleteCredential(credentialId);
      await reload();
    } catch (e) {
      _errorMessage = e is AppError ? e.userMessage : '$e';
      notifyListeners();
    }
  }

  // ── Enable / disable ──────────────────────────────────────────────────────

  Future<void> setEnabled(String credentialId, bool enabled) async {
    try {
      await _manager.setEnabled(credentialId, enabled);
      await reload();
    } catch (e) {
      _errorMessage = '$e';
      notifyListeners();
    }
  }

  // ── Set default ───────────────────────────────────────────────────────────

  Future<void> setDefault(String providerId, String credentialId) async {
    try {
      await _manager.setDefault(providerId, credentialId);
      await reload();
    } catch (e) {
      _errorMessage = '$e';
      notifyListeners();
    }
  }

  // ── Update display name ───────────────────────────────────────────────────

  Future<void> updateDisplayName(
    String credentialId,
    String displayName,
  ) async {
    try {
      await _manager.updateDisplayName(credentialId, displayName);
      await reload();
    } catch (e) {
      _errorMessage = '$e';
      notifyListeners();
    }
  }

  // ── Update secret ─────────────────────────────────────────────────────────

  Future<void> updateSecret(String credentialId, String newSecret) async {
    try {
      await _manager.updateSecret(credentialId, newSecret);
      // No DB change — no need to reload.
    } catch (e) {
      _errorMessage = '$e';
      notifyListeners();
    }
  }

  // ── Test connection ───────────────────────────────────────────────────────

  /// Tests the credential and returns the [ProviderHealthResult].
  Future<ProviderHealthResult> testCredential(String credentialId) async {
    _errorMessage = null;
    try {
      return await _manager.testCredential(credentialId);
    } catch (e) {
      final msg = e is AppError ? e.userMessage : '$e';
      return ProviderHealthResult.fail(msg);
    }
  }

  // ── Provider enable/disable ───────────────────────────────────────────────

  Future<void> setProviderEnabled(String providerId, bool enabled) async {
    final def = await _db.getProvider(providerId);
    if (def == null) return;
    await _db.updateProvider(def.copyWith(isEnabled: enabled));
    await reload();
  }
}
