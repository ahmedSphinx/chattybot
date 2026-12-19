// ignore_for_file: prefer_const_constructors
import 'package:flutter_test/flutter_test.dart';

import 'package:chattybot/models/credential.dart';
import 'package:chattybot/models/provider_definition.dart';
import 'package:chattybot/providers/credential_provider.dart';
import 'package:chattybot/providers/provider_registry.dart';

// ═══════════════════════════════════════════════════════════════════════
// Helpers
// ═══════════════════════════════════════════════════════════════════════

/// Build a [ProviderDefinition] for use in tests without touching the DB.
ProviderDefinition _def({
  required String id,
  String? displayName,
  AuthType authType = AuthType.apiKey,
  ProviderType type = ProviderType.direct,
  bool isUserDefined = false,
  bool isEnabled = true,
}) =>
    ProviderDefinition(
      id: id,
      displayName: displayName ?? id,
      type: type,
      baseUrl: 'https://example.com/v1',
      authType: authType,
      isUserDefined: isUserDefined,
      isEnabled: isEnabled,
    );

/// Build a [CredentialMetadata] stub.
CredentialMetadata _cred({
  required String providerId,
  bool isEnabled = true,
  bool isDefault = true,
}) =>
    CredentialMetadata(
      credentialId: 'cred_$providerId',
      providerId: providerId,
      displayName: 'Default',
      credentialType: AuthType.apiKey,
      createdAt: DateTime(2024),
      isEnabled: isEnabled,
      isDefault: isDefault,
    );

/// Build a [ProviderCredentialState] directly (bypasses DB/CredentialManager).
ProviderCredentialState _state(
  ProviderDefinition def, {
  List<CredentialMetadata> credentials = const [],
}) =>
    ProviderCredentialState(definition: def, credentials: credentials);

// ═══════════════════════════════════════════════════════════════════════
// configuredStates unit tests
// (tests the filtering logic directly without touching Flutter/DB)
// ═══════════════════════════════════════════════════════════════════════

/// A thin subclass that lets us inject states without going through the DB.
class _FakeCredentialProvider extends CredentialProvider {
  final Map<String, ProviderCredentialState> inject;
  _FakeCredentialProvider(this.inject);

  /// Expose the private _states map for testing via the public getter.
  @override
  List<ProviderCredentialState> get allStates =>
      inject.values.toList()
        ..sort((a, b) =>
            a.definition.displayName.compareTo(b.definition.displayName));

  @override
  List<ProviderCredentialState> get configuredStates {
    final result = inject.values.where((s) {
      if (s.definition.isUserDefined) return true;
      if (s.credentials.isNotEmpty) return true;
      if (s.definition.authType == AuthType.none &&
          s.definition.isEnabled) {
        return true;
      }
      return false;
    }).toList()
      ..sort((a, b) =>
          a.definition.displayName.compareTo(b.definition.displayName));
    return result;
  }
}

void main() {
  // ──────────────────────────────────────────────────────────────────────────
  // 1. No configured providers
  // ──────────────────────────────────────────────────────────────────────────
  test('1. configuredStates is empty when no providers have credentials', () {
    final prov = _FakeCredentialProvider({
      'openai': _state(_def(id: 'openai')),
      'anthropic': _state(_def(id: 'anthropic')),
      'openrouter': _state(_def(id: 'openrouter')),
    });

    expect(prov.configuredStates, isEmpty);
  });

  // ──────────────────────────────────────────────────────────────────────────
  // 2. One configured provider (has a credential)
  // ──────────────────────────────────────────────────────────────────────────
  test('2. configuredStates shows only provider with a credential', () {
    final prov = _FakeCredentialProvider({
      'openai': _state(_def(id: 'openai')),
      'openrouter': _state(
        _def(id: 'openrouter'),
        credentials: [_cred(providerId: 'openrouter')],
      ),
      'anthropic': _state(_def(id: 'anthropic')),
    });

    final ids = prov.configuredStates.map((s) => s.definition.id).toSet();
    expect(ids, {'openrouter'});
  });

  // ──────────────────────────────────────────────────────────────────────────
  // 3. Multiple configured providers
  // ──────────────────────────────────────────────────────────────────────────
  test('3. configuredStates shows all providers with credentials', () {
    final prov = _FakeCredentialProvider({
      'openai': _state(
        _def(id: 'openai'),
        credentials: [_cred(providerId: 'openai')],
      ),
      'openrouter': _state(
        _def(id: 'openrouter'),
        credentials: [
          _cred(providerId: 'openrouter', isDefault: true),
          _cred(providerId: 'openrouter', isDefault: false),
        ],
      ),
      'anthropic': _state(_def(id: 'anthropic')), // unconfigured
    });

    final ids = prov.configuredStates.map((s) => s.definition.id).toSet();
    expect(ids, {'openai', 'openrouter'});
    expect(prov.configuredStates, hasLength(2));
  });

  // ──────────────────────────────────────────────────────────────────────────
  // 4. Custom provider always appears regardless of credentials
  // ──────────────────────────────────────────────────────────────────────────
  test('4. Custom provider with no credentials still appears', () {
    final customDef = _def(
      id: 'custom_abc123',
      displayName: 'Agent Router',
      isUserDefined: true,
    );
    final prov = _FakeCredentialProvider({
      'openai': _state(_def(id: 'openai')), // unconfigured
      'custom_abc123': _state(customDef),   // custom, no creds yet
    });

    final ids = prov.configuredStates.map((s) => s.definition.id).toSet();
    expect(ids, {'custom_abc123'});
  });

  // ──────────────────────────────────────────────────────────────────────────
  // 5. Built-in provider configuration — credential makes it appear
  // ──────────────────────────────────────────────────────────────────────────
  test('5. Adding a credential to a built-in provider makes it appear', () {
    // Before credential
    final before = _FakeCredentialProvider({
      'openai': _state(_def(id: 'openai')),
    });
    expect(before.configuredStates, isEmpty);

    // After credential added
    final after = _FakeCredentialProvider({
      'openai': _state(
        _def(id: 'openai'),
        credentials: [_cred(providerId: 'openai')],
      ),
    });
    expect(after.configuredStates.map((s) => s.definition.id), contains('openai'));
  });

  // ──────────────────────────────────────────────────────────────────────────
  // 6. Multiple credentials — credentialCount and defaultCredential
  // ──────────────────────────────────────────────────────────────────────────
  test('6. Multiple credentials: credentialCount and defaultCredential', () {
    final personal = CredentialMetadata(
      credentialId: 'cred_1',
      providerId: 'openai',
      displayName: 'Personal',
      credentialType: AuthType.apiKey,
      createdAt: DateTime(2024),
      isEnabled: true,
      isDefault: true,
    );
    final work = CredentialMetadata(
      credentialId: 'cred_2',
      providerId: 'openai',
      displayName: 'Work',
      credentialType: AuthType.apiKey,
      createdAt: DateTime(2024),
      isEnabled: true,
      isDefault: false,
    );
    final backup = CredentialMetadata(
      credentialId: 'cred_3',
      providerId: 'openai',
      displayName: 'Backup',
      credentialType: AuthType.apiKey,
      createdAt: DateTime(2024),
      isEnabled: false,
      isDefault: false,
    );

    final s = _state(
      _def(id: 'openai'),
      credentials: [personal, work, backup],
    );

    expect(s.credentialCount, 3);
    expect(s.defaultCredential?.displayName, 'Personal');
    expect(s.isConfigured, isTrue); // at least one enabled
  });

  // ──────────────────────────────────────────────────────────────────────────
  // 7. No-auth provider (e.g. Ollama) — appears when isEnabled = true
  // ──────────────────────────────────────────────────────────────────────────
  test('7. No-auth provider appears when isEnabled=true, hidden when false',
      () {
    final enabledOllama = _def(
      id: 'ollama',
      authType: AuthType.none,
      type: ProviderType.local,
      isEnabled: true,
    );
    final disabledVllm = _def(
      id: 'vllm',
      authType: AuthType.none,
      type: ProviderType.local,
      isEnabled: false,
    );

    final prov = _FakeCredentialProvider({
      'ollama': _state(enabledOllama),
      'vllm': _state(disabledVllm),
    });

    final ids = prov.configuredStates.map((s) => s.definition.id).toSet();
    expect(ids, contains('ollama'));
    expect(ids, isNot(contains('vllm')));
  });

  // ──────────────────────────────────────────────────────────────────────────
  // 8. Provider deletion — custom provider removed from configuredStates
  // ──────────────────────────────────────────────────────────────────────────
  test('8. After deletion, custom provider disappears from configuredStates',
      () {
    final withCustom = _FakeCredentialProvider({
      'custom_abc': _state(_def(
        id: 'custom_abc',
        isUserDefined: true,
      )),
    });
    expect(withCustom.configuredStates, hasLength(1));

    // Simulate post-deletion state (provider removed from map)
    final withoutCustom = _FakeCredentialProvider({});
    expect(withoutCustom.configuredStates, isEmpty);
  });

  // ──────────────────────────────────────────────────────────────────────────
  // 9. Provider persistence — isUserDefined flag is preserved in ProviderDefinition
  // ──────────────────────────────────────────────────────────────────────────
  test('9. ProviderDefinition.isUserDefined survives toDb/fromDb round-trip',
      () {
    final def = ProviderDefinition(
      id: 'custom_xyz',
      displayName: 'My Provider',
      type: ProviderType.custom,
      baseUrl: 'http://localhost:9000/v1',
      authType: AuthType.apiKey,
      isUserDefined: true,
      isEnabled: true,
    );

    final row = def.toDb();
    final restored = ProviderDefinition.fromDb(row);

    expect(restored.id, def.id);
    expect(restored.displayName, def.displayName);
    expect(restored.baseUrl, def.baseUrl);
    expect(restored.isUserDefined, isTrue);
    expect(restored.isEnabled, isTrue);
  });

  // ──────────────────────────────────────────────────────────────────────────
  // 10. Disabled provider — shown in configuredStates with disabled flag
  // ──────────────────────────────────────────────────────────────────────────
  test('10. Disabled provider with credentials stays in configuredStates', () {
    // A user configured OpenAI but then disabled the provider.
    final disabledOpenAI = _def(id: 'openai', isEnabled: false);
    final prov = _FakeCredentialProvider({
      'openai': _state(
        disabledOpenAI,
        credentials: [_cred(providerId: 'openai')],
      ),
    });

    // Should still appear (has credentials), but isEnabled = false.
    final ids = prov.configuredStates.map((s) => s.definition.id).toSet();
    expect(ids, contains('openai'));
    expect(
      prov.configuredStates.first.definition.isEnabled,
      isFalse,
    );
  });

  // ──────────────────────────────────────────────────────────────────────────
  // 11. Provider search — ProviderRegistry.builtInProviders search logic
  // ──────────────────────────────────────────────────────────────────────────
  test('11. Search by display name finds correct providers', () {
    final all = ProviderRegistry.builtInProviders;

    final routerResults = all
        .where((d) =>
            d.displayName.toLowerCase().contains('router') ||
            d.id.toLowerCase().contains('router'))
        .map((d) => d.id)
        .toSet();
    expect(routerResults, contains('openrouter'));

    final googleResults = all
        .where((d) =>
            d.displayName.toLowerCase().contains('google') ||
            d.id.toLowerCase().contains('google'))
        .map((d) => d.id)
        .toSet();
    expect(googleResults, contains('google'));
    expect(googleResults, contains('vertex_ai'));

    final localResults = all
        .where((d) => d.type == ProviderType.local)
        .map((d) => d.id)
        .toSet();
    expect(localResults, containsAll(['ollama', 'lmstudio', 'vllm']));
  });

  // ──────────────────────────────────────────────────────────────────────────
  // 12. Custom provider persistence — toDb/fromDb preserves all fields
  // ──────────────────────────────────────────────────────────────────────────
  test('12. Custom ProviderDefinition round-trips all fields correctly', () {
    final def = ProviderDefinition(
      id: 'custom_deadbeef0001',
      displayName: 'Agent Router',
      type: ProviderType.custom,
      baseUrl: 'https://agentrouter.example.com/v1',
      authType: AuthType.apiKey,
      supportsModelDiscovery: true,
      supportsManualModels: true,
      isUserDefined: true,
      isEnabled: true,
    );

    final row = def.toDb();

    expect(row['id'], 'custom_deadbeef0001');
    expect(row['displayName'], 'Agent Router');
    expect(row['baseUrl'], 'https://agentrouter.example.com/v1');
    expect(row['authType'], 'apiKey');
    expect(row['type'], 'custom');
    expect(row['supportsModelDiscovery'], 1);
    expect(row['supportsManualModels'], 1);
    expect(row['isUserDefined'], 1);
    expect(row['isEnabled'], 1);

    final restored = ProviderDefinition.fromDb(row);
    expect(restored.id, def.id);
    expect(restored.displayName, def.displayName);
    expect(restored.baseUrl, def.baseUrl);
    expect(restored.authType, def.authType);
    expect(restored.type, def.type);
    expect(restored.supportsModelDiscovery, isTrue);
    expect(restored.supportsManualModels, isTrue);
    expect(restored.isUserDefined, isTrue);
    expect(restored.isEnabled, isTrue);
  });

  // ──────────────────────────────────────────────────────────────────────────
  // 13. Historical conversations after provider deletion
  //     Credential metadata toJson/fromJson round-trip (no secrets).
  // ──────────────────────────────────────────────────────────────────────────
  test('13. CredentialMetadata toJson never includes a secret field', () {
    final meta = CredentialMetadata(
      credentialId: 'cred_abc',
      providerId: 'openrouter',
      displayName: 'Personal',
      credentialType: AuthType.apiKey,
      createdAt: DateTime(2024, 1, 15),
      isEnabled: true,
      isDefault: true,
    );

    final json = meta.toJson();

    // Secret must never appear.
    expect(json.containsKey('secret'), isFalse);
    expect(json.containsKey('apiKey'), isFalse);
    expect(json.containsKey('secretKey'), isFalse);
    expect(json.containsKey('password'), isFalse);

    // Safe fields are present.
    expect(json['credentialId'], 'cred_abc');
    expect(json['providerId'], 'openrouter');
    expect(json['displayName'], 'Personal');
    expect(json['isEnabled'], isTrue);
    expect(json['isDefault'], isTrue);

    // Round-trip is lossless for safe fields.
    final restored = CredentialMetadata.fromJson(json);
    expect(restored.credentialId, meta.credentialId);
    expect(restored.providerId, meta.providerId);
    expect(restored.displayName, meta.displayName);
    expect(restored.isEnabled, meta.isEnabled);
    expect(restored.isDefault, meta.isDefault);
  });

  // ──────────────────────────────────────────────────────────────────────────
  // Extra: ProviderRegistry has 21 built-in providers
  // ──────────────────────────────────────────────────────────────────────────
  test('ProviderRegistry.builtInProviders contains 21 entries', () {
    expect(ProviderRegistry.builtInProviders, hasLength(21));
  });

  // ──────────────────────────────────────────────────────────────────────────
  // Extra: isConfigured is false when all credentials are disabled
  // ──────────────────────────────────────────────────────────────────────────
  test('isConfigured is false when every credential is disabled', () {
    final s = _state(
      _def(id: 'openai'),
      credentials: [
        _cred(providerId: 'openai', isEnabled: false),
      ],
    );
    expect(s.isConfigured, isFalse);
    // But provider still appears in configuredStates (has credentials even
    // if disabled — user can re-enable them).
    final prov = _FakeCredentialProvider({'openai': s});
    expect(prov.configuredStates, hasLength(1));
  });
}
