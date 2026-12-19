import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Legacy shim — kept so the migration path can read the old OpenRouter key.
/// New code must use [CredentialManager] instead of this class.
///
/// The only remaining use is in [CredentialManager.migrateLegacyOpenRouterKey]
/// which reads the 'openrouter_api_key' entry and deletes it after migration.
class SecureStorageService {
  SecureStorageService._();
  static final SecureStorageService instance = SecureStorageService._();

  static const _keyApiKey = 'openrouter_api_key';

  final _storage = const FlutterSecureStorage(aOptions: AndroidOptions());

  Future<String?> getApiKey() => _storage.read(key: _keyApiKey);
  Future<void> setApiKey(String key) =>
      _storage.write(key: _keyApiKey, value: key);
  Future<void> deleteApiKey() => _storage.delete(key: _keyApiKey);
}
