import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:uuid/uuid.dart';

import '../errors.dart';
import '../models/credential.dart';
import '../models/provider_definition.dart';
import '../providers/ai_provider.dart';
import '../providers/provider_registry.dart';
import 'database_service.dart';

/// Manages all credential metadata (in SQLite) and secrets (in secure storage).
///
/// Secrets are stored under the key:
// ignore: unintended_html_in_doc_comment
///   credential_secret_<credentialId>
///
/// The SQLite table [credentials_metadata] stores everything except the secret.
/// Secrets are NEVER written to SQLite, logs, exports, or error messages.
class CredentialManager {
  CredentialManager._();
  static final CredentialManager instance = CredentialManager._();

  final _storage = const FlutterSecureStorage(
    aOptions: AndroidOptions(),
  );
  final _db = DatabaseService.instance;
  final _uuid = const Uuid();

  // ── Key scheme ────────────────────────────────────────────────────────────

  String _secretKey(String credentialId) =>
      'credential_secret_$credentialId';

  // ── Create credential ─────────────────────────────────────────────────────

  /// Creates a new credential for [providerId] and stores the secret in
  /// secure storage. Returns the new [CredentialMetadata].
  ///
  /// If this is the first credential for the provider, it is automatically
  /// set as the default.
  Future<CredentialMetadata> addCredential({
    required String providerId,
    required String displayName,
    required String secret,
    AuthType credentialType = AuthType.apiKey,
  }) async {
    final existing = await _db.getCredentialsForProvider(providerId);
    final isFirst = existing.isEmpty;

    final id = _uuid.v4();
    final now = DateTime.now();

    final meta = CredentialMetadata(
      credentialId: id,
      providerId: providerId,
      displayName: displayName,
      credentialType: credentialType,
      createdAt: now,
      isEnabled: true,
      isDefault: isFirst, // first credential is default automatically
    );

    // Write metadata to DB first (no secret in DB).
    await _db.upsertCredential(meta);

    // Write secret to secure storage.
    await _storage.write(key: _secretKey(id), value: secret);

    debugPrint('CredentialManager: added credential "$displayName" for $providerId');
    return meta;
  }

  // ── Read credential metadata ──────────────────────────────────────────────

  Future<CredentialMetadata?> getCredential(String credentialId) =>
      _db.getCredential(credentialId);

  Future<List<CredentialMetadata>> getCredentialsForProvider(
      String providerId) =>
      _db.getCredentialsForProvider(providerId);

  Future<CredentialMetadata?> getDefaultCredential(String providerId) =>
      _db.getDefaultCredentialForProvider(providerId);

  // ── Read secret ───────────────────────────────────────────────────────────

  /// Returns the secret for [credentialId], or null if it was never stored.
  /// Callers must treat this value as sensitive — never log or expose it.
  Future<String?> getSecret(String credentialId) =>
      _storage.read(key: _secretKey(credentialId));

  /// Resolves the secret for the default credential of [providerId].
  /// Returns null when no credential is configured for the provider,
  /// or when the provider requires no authentication.
  Future<String?> getDefaultSecret(String providerId) async {
    final meta = await getDefaultCredential(providerId);
    if (meta == null) return null;
    return getSecret(meta.credentialId);
  }

  /// Resolves the credential+secret for [credentialId].
  /// Throws [MissingCredentialError] if either metadata or secret is absent.
  Future<({CredentialMetadata meta, String secret})> resolveCredential(
      String credentialId) async {
    final meta = await _db.getCredential(credentialId);
    if (meta == null) {
      throw MissingCredentialError(
          'Credential $credentialId not found.');
    }
    if (!meta.isEnabled) {
      throw MissingCredentialError(
          'Credential "${meta.displayName}" is disabled.');
    }
    final secret = await getSecret(credentialId);
    if (secret == null || secret.isEmpty) {
      // Provider may require no authentication — allow empty secret only
      // for AuthType.none.
      if (meta.credentialType != AuthType.none) {
        throw MissingCredentialError(
            'No secret found for credential "${meta.displayName}".');
      }
    }
    return (meta: meta, secret: secret ?? '');
  }

  /// Resolves the default credential+secret for [providerId].
  /// For [AuthType.none] providers, returns a synthetic empty credential.
  Future<({CredentialMetadata meta, String secret})>
      resolveDefaultCredential(String providerId) async {
    final meta = await getDefaultCredential(providerId);
    if (meta == null) {
      // Check if the provider needs no auth at all.
      final def = await _db.getProvider(providerId);
      if (def != null && def.authType == AuthType.none) {
        // Return a synthetic no-auth credential.
        return (
          meta: _noAuthCredential(providerId),
          secret: '',
        );
      }
      throw MissingCredentialError(
          'No credential configured for provider "$providerId". '
          'Go to Settings → Providers to add one.');
    }
    if (!meta.isEnabled) {
      throw MissingCredentialError(
          'The default credential for "$providerId" is disabled.');
    }
    final secret = await getSecret(meta.credentialId);
    if ((secret == null || secret.isEmpty) &&
        meta.credentialType != AuthType.none) {
      throw MissingCredentialError(
          'No secret stored for credential "${meta.displayName}".');
    }
    return (meta: meta, secret: secret ?? '');
  }

  // ── Update credential ─────────────────────────────────────────────────────

  Future<void> updateDisplayName(
      String credentialId, String displayName) async {
    final meta = await _db.getCredential(credentialId);
    if (meta == null) return;
    await _db.updateCredential(meta.copyWith(displayName: displayName));
  }

  Future<void> updateSecret(String credentialId, String newSecret) async {
    await _storage.write(key: _secretKey(credentialId), value: newSecret);
  }

  Future<void> setEnabled(String credentialId, bool enabled) async {
    final meta = await _db.getCredential(credentialId);
    if (meta == null) return;
    await _db.updateCredential(meta.copyWith(isEnabled: enabled));
  }

  Future<void> setDefault(String providerId, String credentialId) =>
      _db.setDefaultCredential(providerId, credentialId);

  Future<void> touchCredential(String credentialId) =>
      _db.touchCredential(credentialId);

  // ── Delete credential ─────────────────────────────────────────────────────

  Future<void> deleteCredential(String credentialId) async {
    await _db.deleteCredential(credentialId);
    try {
      await _storage.delete(key: _secretKey(credentialId));
    } catch (_) {
      // Secure storage delete failure is non-fatal.
    }
    debugPrint('CredentialManager: deleted credential $credentialId');
  }

  // ── Connection test ───────────────────────────────────────────────────────

  /// Tests the credential by delegating to the provider's adapter.
  Future<ProviderHealthResult> testCredential(String credentialId) async {
    final meta = await _db.getCredential(credentialId);
    if (meta == null) {
      return ProviderHealthResult.fail(
          'Credential not found.', const MissingCredentialError());
    }

    if (!ProviderRegistry.instance.hasAdapter(meta.providerId)) {
      return ProviderHealthResult.fail(
          'No adapter registered for provider "${meta.providerId}".');
    }

    final secret = await getSecret(credentialId) ?? '';
    if (secret.isEmpty && meta.credentialType != AuthType.none) {
      return ProviderHealthResult.fail(
          'No secret stored for this credential.');
    }

    final adapter = ProviderRegistry.instance.getAdapter(meta.providerId);
    final result = await adapter.validateCredential(secret);

    if (result.success) {
      await touchCredential(credentialId);
    }

    return result;
  }

  // ── Migration from legacy single-key storage ──────────────────────────────

  /// Migrates a legacy `openrouter_api_key` entry (from the old
  /// SecureStorageService) into the new credential system if it exists and
  /// no OpenRouter credential has been created yet.
  Future<void> migrateLegacyOpenRouterKey() async {
    const legacyKey = 'openrouter_api_key';
    final legacySecret = await _storage.read(key: legacyKey);
    if (legacySecret == null || legacySecret.isEmpty) return;

    final existing = await _db.getCredentialsForProvider('openrouter');
    if (existing.isNotEmpty) return; // already migrated

    await addCredential(
      providerId: 'openrouter',
      displayName: 'Default',
      secret: legacySecret,
      credentialType: AuthType.apiKey,
    );

    // Remove the old key after successful migration.
    try {
      await _storage.delete(key: legacyKey);
    } catch (_) {}

    debugPrint('CredentialManager: migrated legacy OpenRouter API key');
  }

  // ── Private helpers ───────────────────────────────────────────────────────

  CredentialMetadata _noAuthCredential(String providerId) => CredentialMetadata(
        credentialId: 'noauth_$providerId',
        providerId: providerId,
        displayName: 'No Auth',
        credentialType: AuthType.none,
        createdAt: DateTime.fromMillisecondsSinceEpoch(0),
        isEnabled: true,
        isDefault: true,
      );
}
