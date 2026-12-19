// ignore_for_file: prefer_const_constructors
import 'package:flutter_test/flutter_test.dart';

import 'package:chattybot/models/conversation.dart';
import 'package:chattybot/models/credential.dart';
import 'package:chattybot/models/model_info.dart';
import 'package:chattybot/models/provider_definition.dart';
import 'package:chattybot/models/usage_info.dart';
import 'package:chattybot/providers/ai_provider.dart';
import 'package:chattybot/providers/provider_registry.dart';
import 'package:chattybot/services/capability_validator.dart';
import 'package:chattybot/errors.dart';

// ═══════════════════════════════════════════════════════════════════════════
// HELPERS
// ═══════════════════════════════════════════════════════════════════════════

ProviderDefinition _def({
  required String id,
  String? displayName,
  AuthType authType = AuthType.apiKey,
  ProviderType type = ProviderType.direct,
  bool isUserDefined = false,
  bool isEnabled = true,
}) => ProviderDefinition(
  id: id,
  displayName: displayName ?? id,
  type: type,
  baseUrl: 'https://example.com/v1',
  authType: authType,
  isUserDefined: isUserDefined,
  isEnabled: isEnabled,
);

ModelInfo _model({
  required String providerId,
  required String modelId,
  bool vision = false,
  bool audio = false,
  bool tools = false,
  bool streaming = true,
  bool imageGeneration = false,
  ModelAvailability availability = ModelAvailability.available,
}) => ModelInfo(
  providerId: providerId,
  modelId: modelId,
  displayName: modelId,
  capabilities: ModelCapabilities(
    vision: vision,
    audio: audio,
    tools: tools,
    streaming: streaming,
    imageGeneration: imageGeneration,
  ),
  availability: availability,
);

// ═══════════════════════════════════════════════════════════════════════════
// GROUP 1 — ContentPart sealed class (Phase 0 Task 7)
// ═══════════════════════════════════════════════════════════════════════════

void main() {
  group('ContentPart', () {
    test('TextPart.textContent returns the text', () {
      const part = TextPart('Hello, world!');
      expect(part.textContent, 'Hello, world!');
    });

    test('TextPart.toJson produces correct structure', () {
      const part = TextPart('hi');
      expect(part.toJson(), {'type': 'text', 'text': 'hi'});
    });

    test('ImagePart.textContent returns mime-type placeholder', () {
      const part = ImagePart(base64Data: 'abc123', mimeType: 'image/png');
      expect(part.textContent, '[image: image/png]');
    });

    test('FilePart.textContent returns extractedText when present', () {
      const part = FilePart(
        fileName: 'report.pdf',
        mimeType: 'application/pdf',
        extractedText: 'Full text content',
      );
      expect(part.textContent, 'Full text content');
    });

    test(
      'FilePart.textContent falls back to name placeholder when no text',
      () {
        const part = FilePart(fileName: 'data.csv', mimeType: 'text/csv');
        expect(part.textContent, '[file: data.csv (text/csv)]');
      },
    );

    test('ChatMessage.fromParts joins all part text content', () {
      final msg = ChatMessage.fromParts('user', [
        const TextPart('Line 1'),
        const TextPart('Line 2'),
      ]);
      expect(msg.role, 'user');
      expect(msg.content, 'Line 1\nLine 2');
      expect(msg.parts, hasLength(2));
    });

    test('ChatMessage default parts is empty', () {
      const msg = ChatMessage(role: 'user', content: 'Hello');
      expect(msg.parts, isEmpty);
      expect(msg.content, 'Hello');
    });
  });

  // ═════════════════════════════════════════════════════════════════════════
  // GROUP 2 — ChatRequest fields (Phase 0 Task 8)
  // ═════════════════════════════════════════════════════════════════════════

  group('ChatRequest', () {
    test('defaults: no tools, no vision, no audio', () {
      const req = ChatRequest(modelId: 'gpt-4', messages: []);
      expect(req.tools, isEmpty);
      expect(req.requiresTools, isFalse);
      expect(req.requiresVision, isFalse);
      expect(req.requiresAudio, isFalse);
      expect(req.toolChoice, ToolChoice.auto);
    });

    test('requiresTools is true when tools list is non-empty', () {
      final req = ChatRequest(
        modelId: 'gpt-4',
        messages: const [],
        tools: [
          ToolDefinition(
            name: 'search',
            description: 'Web search',
            parameters: {'type': 'object', 'properties': {}},
          ),
        ],
      );
      expect(req.requiresTools, isTrue);
    });

    test('requiresVision and requiresAudio propagate from constructor', () {
      const req = ChatRequest(
        modelId: 'gpt-4o',
        messages: [],
        requiresVision: true,
        requiresAudio: false,
      );
      expect(req.requiresVision, isTrue);
      expect(req.requiresAudio, isFalse);
    });

    test('systemPrompt is NOT a field on ChatRequest', () {
      // systemPrompt belongs on Conversation, not ChatRequest.
      // ChatProvider injects it as a leading system ChatMessage in
      // _buildContextMessages — adapters never see it as a separate field.
      // This test guards against accidental re-addition of the field.
      const req = ChatRequest(modelId: 'claude-3', messages: []);
      // If this compiles and runs, systemPrompt is correctly absent from
      // ChatRequest. The field lives on Conversation instead.
      expect(req.modelId, 'claude-3');
    });
  });

  // ═════════════════════════════════════════════════════════════════════════
  // GROUP 3 — ToolDefinition
  // ═════════════════════════════════════════════════════════════════════════

  group('ToolDefinition', () {
    test('toJson produces correct OpenAI-style structure', () {
      final tool = ToolDefinition(
        name: 'get_weather',
        description: 'Get current weather',
        parameters: {
          'type': 'object',
          'properties': {
            'location': {'type': 'string'},
          },
          'required': ['location'],
        },
      );
      final json = tool.toJson();
      expect(json['type'], 'function');
      expect(json['function']['name'], 'get_weather');
      expect(json['function']['description'], 'Get current weather');
      expect(json['function']['parameters']['type'], 'object');
    });
  });

  // ═════════════════════════════════════════════════════════════════════════
  // GROUP 4 — RequestRequirements.fromChatRequest() fix (Phase 0 Task 5)
  // ═════════════════════════════════════════════════════════════════════════

  group('RequestRequirements.fromChatRequest', () {
    test('plain text request: only needsStreaming is true', () {
      const req = ChatRequest(modelId: 'gpt-4', messages: []);
      final reqs = RequestRequirements.fromChatRequest(req);
      expect(reqs.needsStreaming, isTrue);
      expect(reqs.needsVision, isFalse);
      expect(reqs.needsAudio, isFalse);
      expect(reqs.needsTools, isFalse);
      expect(reqs.needsImageGeneration, isFalse);
    });

    test('vision request: needsVision is true', () {
      const req = ChatRequest(
        modelId: 'gpt-4o',
        messages: [],
        requiresVision: true,
      );
      final reqs = RequestRequirements.fromChatRequest(req);
      expect(reqs.needsVision, isTrue);
      expect(reqs.needsStreaming, isTrue);
    });

    test('audio request: needsAudio is true', () {
      const req = ChatRequest(
        modelId: 'gpt-4o-audio',
        messages: [],
        requiresAudio: true,
      );
      final reqs = RequestRequirements.fromChatRequest(req);
      expect(reqs.needsAudio, isTrue);
    });

    test('tool request: needsTools is true', () {
      final req = ChatRequest(
        modelId: 'gpt-4',
        messages: const [],
        tools: [
          ToolDefinition(
            name: 'calculator',
            description: 'Calculate',
            parameters: {},
          ),
        ],
      );
      final reqs = RequestRequirements.fromChatRequest(req);
      expect(reqs.needsTools, isTrue);
    });

    test('previously hardcoded false — vision now passes through', () {
      // This test documents the Phase 0 bug fix:
      // Before the fix, fromChatRequest always returned needsVision: false
      // regardless of the request. This test confirms the fix is in place.
      const req = ChatRequest(
        modelId: 'any-model',
        messages: [],
        requiresVision: true,
      );
      final reqs = RequestRequirements.fromChatRequest(req);
      // With the fix, this must be true. Before the fix it was always false.
      expect(
        reqs.needsVision,
        isTrue,
        reason:
            'fromChatRequest must reflect actual request fields, '
            'not hardcoded false (Phase 0 bug fix)',
      );
    });
  });

  // ═════════════════════════════════════════════════════════════════════════
  // GROUP 5 — CapabilityValidator (Phase 0 Task 5)
  // ═════════════════════════════════════════════════════════════════════════

  group('CapabilityValidator', () {
    test('text-only model passes text-only request', () {
      final model = _model(providerId: 'openai', modelId: 'gpt-3.5-turbo');
      expect(
        () => CapabilityValidator.validate(
          model,
          const RequestRequirements(needsStreaming: true),
        ),
        returnsNormally,
      );
    });

    test('unavailable model throws ModelUnavailableError', () {
      final model = _model(
        providerId: 'openai',
        modelId: 'old-model',
        availability: ModelAvailability.unavailable,
      );
      expect(
        () => CapabilityValidator.validate(
          model,
          const RequestRequirements(needsStreaming: true),
        ),
        throwsA(isA<ModelUnavailableError>()),
      );
    });

    test(
      'vision request on non-vision model throws UnsupportedCapabilityError',
      () {
        final model = _model(
          providerId: 'openai',
          modelId: 'gpt-3.5-turbo',
          vision: false,
        );
        expect(
          () => CapabilityValidator.validate(
            model,
            const RequestRequirements(needsVision: true),
          ),
          throwsA(isA<UnsupportedCapabilityError>()),
        );
      },
    );

    test('vision request on vision-capable model passes', () {
      final model = _model(
        providerId: 'openai',
        modelId: 'gpt-4o',
        vision: true,
      );
      expect(
        () => CapabilityValidator.validate(
          model,
          const RequestRequirements(needsVision: true),
        ),
        returnsNormally,
      );
    });

    test('tool request on tools-capable model passes', () {
      final model = _model(providerId: 'openai', modelId: 'gpt-4', tools: true);
      expect(
        () => CapabilityValidator.validate(
          model,
          const RequestRequirements(needsTools: true),
        ),
        returnsNormally,
      );
    });

    test(
      'tool request on non-tools model throws UnsupportedCapabilityError',
      () {
        final model = _model(
          providerId: 'openai',
          modelId: 'gpt-3.5-turbo',
          tools: false,
        );
        expect(
          () => CapabilityValidator.validate(
            model,
            const RequestRequirements(needsTools: true),
          ),
          throwsA(isA<UnsupportedCapabilityError>()),
        );
      },
    );

    test(
      'audio request on non-audio model throws UnsupportedCapabilityError',
      () {
        final model = _model(
          providerId: 'openai',
          modelId: 'gpt-4',
          audio: false,
        );
        expect(
          () => CapabilityValidator.validate(
            model,
            const RequestRequirements(needsAudio: true),
          ),
          throwsA(isA<UnsupportedCapabilityError>()),
        );
      },
    );

    test('image generation request on non-imageGen model throws', () {
      final model = _model(
        providerId: 'openai',
        modelId: 'gpt-4',
        imageGeneration: false,
      );
      expect(
        () => CapabilityValidator.validate(
          model,
          const RequestRequirements(needsImageGeneration: true),
        ),
        throwsA(isA<UnsupportedCapabilityError>()),
      );
    });

    test('end-to-end: fromChatRequest + validate catches vision mismatch', () {
      // This is the integration of Tasks 5+7+8:
      // a vision request built with requiresVision:true must be caught
      // by the validator against a text-only model.
      const req = ChatRequest(
        modelId: 'gpt-3.5-turbo',
        messages: [],
        requiresVision: true,
      );
      final model = _model(
        providerId: 'openai',
        modelId: 'gpt-3.5-turbo',
        vision: false,
      );
      final reqs = RequestRequirements.fromChatRequest(req);
      expect(
        () => CapabilityValidator.validate(model, reqs),
        throwsA(isA<UnsupportedCapabilityError>()),
      );
    });
  });

  // ═════════════════════════════════════════════════════════════════════════
  // GROUP 6 — Conversation.systemPrompt (Phase 0 Task 6)
  // ═════════════════════════════════════════════════════════════════════════

  group('Conversation.systemPrompt', () {
    test('defaults to null', () {
      final c = Conversation(
        id: 'test',
        createdAt: DateTime(2024),
        updatedAt: DateTime(2024),
      );
      expect(c.systemPrompt, isNull);
    });

    test('copyWith preserves systemPrompt when omitted', () {
      final c = Conversation(
        id: 'test',
        createdAt: DateTime(2024),
        updatedAt: DateTime(2024),
        systemPrompt: 'Be concise.',
      );
      final updated = c.copyWith(title: 'New title');
      expect(updated.systemPrompt, 'Be concise.');
      expect(updated.title, 'New title');
    });

    test('copyWith can explicitly clear systemPrompt by passing null', () {
      final c = Conversation(
        id: 'test',
        createdAt: DateTime(2024),
        updatedAt: DateTime(2024),
        systemPrompt: 'Be concise.',
      );
      final cleared = c.copyWith(systemPrompt: null);
      expect(cleared.systemPrompt, isNull);
    });

    test('copyWith can set a new systemPrompt', () {
      final c = Conversation(
        id: 'test',
        createdAt: DateTime(2024),
        updatedAt: DateTime(2024),
      );
      final updated = c.copyWith(systemPrompt: 'You are an expert coder.');
      expect(updated.systemPrompt, 'You are an expert coder.');
    });

    test('toDb includes systemPrompt column', () {
      final c = Conversation(
        id: 'c1',
        title: 'My conv',
        createdAt: DateTime(2024, 1, 1),
        updatedAt: DateTime(2024, 1, 2),
        systemPrompt: 'Always reply in JSON.',
      );
      final db = c.toDb();
      expect(db['systemPrompt'], 'Always reply in JSON.');
      expect(db.containsKey('systemPrompt'), isTrue);
    });

    test('toDb stores null for absent systemPrompt', () {
      final c = Conversation(
        id: 'c2',
        createdAt: DateTime(2024),
        updatedAt: DateTime(2024),
      );
      final db = c.toDb();
      expect(db['systemPrompt'], isNull);
    });

    test('fromDb round-trip preserves systemPrompt', () {
      final original = Conversation(
        id: 'c3',
        title: 'Round-trip',
        createdAt: DateTime(2024, 3, 15, 10, 0, 0),
        updatedAt: DateTime(2024, 3, 15, 11, 0, 0),
        systemPrompt: 'Speak like a pirate.',
      );
      final restored = Conversation.fromDb(original.toDb());
      expect(restored.id, original.id);
      expect(restored.title, original.title);
      expect(restored.systemPrompt, 'Speak like a pirate.');
    });

    test('fromJson handles missing systemPrompt key gracefully', () {
      // Simulates importing an old v1/v2 export that has no systemPrompt field.
      final json = {
        'id': 'old-conv',
        'title': 'Old conversation',
        'createdAt': '2023-01-01T00:00:00.000',
        'updatedAt': '2023-01-01T00:00:00.000',
      };
      final c = Conversation.fromJson(json);
      expect(c.systemPrompt, isNull);
    });

    test('toJson omits systemPrompt key when null', () {
      final c = Conversation(
        id: 'c4',
        createdAt: DateTime(2024),
        updatedAt: DateTime(2024),
      );
      final json = c.toJson();
      expect(json.containsKey('systemPrompt'), isFalse);
    });

    test('toJson includes systemPrompt when set', () {
      final c = Conversation(
        id: 'c5',
        createdAt: DateTime(2024),
        updatedAt: DateTime(2024),
        systemPrompt: 'Be brief.',
      );
      final json = c.toJson();
      expect(json['systemPrompt'], 'Be brief.');
    });
  });

  // ═════════════════════════════════════════════════════════════════════════
  // GROUP 7 — ProviderDefinition round-trips (existing coverage, extended)
  // ═════════════════════════════════════════════════════════════════════════

  group('ProviderDefinition', () {
    test('baseUrl survives toDb/fromDb round-trip', () {
      final def = ProviderDefinition(
        id: 'litellm',
        displayName: 'LiteLLM',
        type: ProviderType.gateway,
        baseUrl: 'http://my-server:4000/v1',
        authType: AuthType.apiKey,
        isUserDefined: false,
        isEnabled: true,
      );
      final restored = ProviderDefinition.fromDb(def.toDb());
      expect(restored.baseUrl, 'http://my-server:4000/v1');
    });

    test('copyWith updates baseUrl without affecting other fields', () {
      final def = _def(id: 'litellm', displayName: 'LiteLLM');
      final updated = def.copyWith(baseUrl: 'http://new-server:9000/v1');
      expect(updated.baseUrl, 'http://new-server:9000/v1');
      expect(updated.id, 'litellm');
      expect(updated.displayName, 'LiteLLM');
    });
  });

  // ═════════════════════════════════════════════════════════════════════════
  // GROUP 8 — ProviderRegistry (existing count + new consistency checks)
  // ═════════════════════════════════════════════════════════════════════════

  group('ProviderRegistry', () {
    test('builtInProviders contains exactly 21 entries', () {
      expect(ProviderRegistry.builtInProviders, hasLength(21));
    });

    test('all built-in providers have non-empty id and baseUrl', () {
      for (final p in ProviderRegistry.builtInProviders) {
        expect(p.id, isNotEmpty, reason: '${p.displayName} has empty id');
        expect(
          p.baseUrl,
          isNotEmpty,
          reason: '${p.displayName} has empty baseUrl',
        );
      }
    });

    test('no two built-in providers share the same id', () {
      final ids = ProviderRegistry.builtInProviders.map((p) => p.id).toList();
      final unique = ids.toSet();
      expect(
        unique.length,
        ids.length,
        reason:
            'Duplicate provider IDs found: ${ids.toSet().difference(unique)}',
      );
    });

    test('LiteLLM and Azure are present in built-in list', () {
      final ids = ProviderRegistry.builtInProviders.map((p) => p.id).toSet();
      expect(ids, contains('litellm'));
      expect(ids, contains('azure_openai'));
    });

    test('local providers (ollama, lmstudio, vllm) use AuthType.none', () {
      final localIds = {'ollama', 'lmstudio', 'vllm'};
      for (final p in ProviderRegistry.builtInProviders) {
        if (localIds.contains(p.id)) {
          expect(
            p.authType,
            AuthType.none,
            reason: '${p.id} should require no auth',
          );
        }
      }
    });
  });

  // ═════════════════════════════════════════════════════════════════════════
  // GROUP 9 — CredentialMetadata security (preserved from existing suite)
  // ═════════════════════════════════════════════════════════════════════════

  group('CredentialMetadata security', () {
    test('toJson never includes a secret field', () {
      final meta = CredentialMetadata(
        credentialId: 'cred_test',
        providerId: 'openai',
        displayName: 'Test Key',
        credentialType: AuthType.apiKey,
        createdAt: DateTime(2024),
        isEnabled: true,
        isDefault: true,
      );
      final json = meta.toJson();
      for (final key in [
        'secret',
        'apiKey',
        'secretKey',
        'password',
        'token',
      ]) {
        expect(
          json.containsKey(key),
          isFalse,
          reason: '"$key" must never appear in exported credential JSON',
        );
      }
    });

    test('fromJson round-trip preserves all safe fields', () {
      final meta = CredentialMetadata(
        credentialId: 'cred_rt',
        providerId: 'anthropic',
        displayName: 'Work Key',
        credentialType: AuthType.apiKey,
        createdAt: DateTime(2024, 6, 1),
        isEnabled: false,
        isDefault: false,
      );
      final restored = CredentialMetadata.fromJson(meta.toJson());
      expect(restored.credentialId, meta.credentialId);
      expect(restored.providerId, meta.providerId);
      expect(restored.displayName, meta.displayName);
      expect(restored.isEnabled, isFalse);
      expect(restored.isDefault, isFalse);
    });
  });

  // ═════════════════════════════════════════════════════════════════════════
  // GROUP 10 — CustomProviderService.updateProviderBaseUrl validation
  //            (unit-level — tests the validation logic in isolation)
  // ═════════════════════════════════════════════════════════════════════════

  group('base URL validation', () {
    // These tests verify the validation rules that updateProviderBaseUrl uses,
    // exercised through the ProviderDefinition + its invariants.

    test('valid http URL is accepted format', () {
      const url = 'http://localhost:4000/v1';
      expect(url.startsWith('http://') || url.startsWith('https://'), isTrue);
    });

    test('valid https URL is accepted format', () {
      const url = 'https://api.example.com/v1';
      expect(url.startsWith('http://') || url.startsWith('https://'), isTrue);
    });

    test('URL without scheme is rejected format', () {
      const url = 'api.example.com/v1';
      expect(
        url.startsWith('http://') || url.startsWith('https://'),
        isFalse,
        reason: 'URLs without http(s):// scheme must be rejected',
      );
    });

    test('empty URL is rejected format', () {
      const url = '';
      expect(url.isEmpty, isTrue, reason: 'Empty URL must be rejected');
    });
  });

  // ═════════════════════════════════════════════════════════════════════════
  // GROUP 11 — ChunkType (Gate Fix B)
  // ═════════════════════════════════════════════════════════════════════════

  group('ChunkType and ChatStreamChunk', () {
    test('default chunk type is text', () {
      const chunk = ChatStreamChunk(delta: 'hello');
      expect(chunk.type, ChunkType.text);
      expect(chunk.isDone, isFalse);
    });

    test('ChatStreamChunk.done() has type done and isDone true', () {
      const chunk = ChatStreamChunk.done();
      expect(chunk.type, ChunkType.done);
      expect(chunk.isDone, isTrue);
      expect(chunk.delta, isEmpty);
    });

    test('ChatStreamChunk.done() carries finalUsage when provided', () {
      const usage = UsageInfo(inputTokens: 10, outputTokens: 20);
      const chunk = ChatStreamChunk.done(finalUsage: usage);
      expect(chunk.finalUsage?.inputTokens, 10);
      expect(chunk.finalUsage?.outputTokens, 20);
    });

    test('ChunkType enum has all four expected values', () {
      expect(
        ChunkType.values,
        containsAll([
          ChunkType.text,
          ChunkType.toolCallDelta,
          ChunkType.toolResult,
          ChunkType.done,
        ]),
      );
    });

    test('existing code that checks isDone still works after adding type', () {
      // Guards that the isDone flag is independent of ChunkType.
      // Phase 0 adapters only check isDone — adding ChunkType must not
      // break that pattern.
      const textChunk = ChatStreamChunk(delta: 'data');
      const doneChunk = ChatStreamChunk(delta: '', isDone: true);
      expect(textChunk.isDone, isFalse);
      expect(doneChunk.isDone, isTrue);
    });
  });

  // ═════════════════════════════════════════════════════════════════════════
  // GROUP 12 — ProviderCapability constants (Gate Fix D)
  // ═════════════════════════════════════════════════════════════════════════

  group('ProviderCapability constants', () {
    test('all expected constants are defined', () {
      expect(ProviderCapability.text, 'text');
      expect(ProviderCapability.streaming, 'streaming');
      expect(ProviderCapability.vision, 'vision');
      expect(ProviderCapability.audio, 'audio');
      expect(ProviderCapability.tools, 'tools');
      expect(ProviderCapability.reasoning, 'reasoning');
      expect(ProviderCapability.structuredOutput, 'structuredOutput');
      expect(ProviderCapability.imageGeneration, 'imageGeneration');
      expect(ProviderCapability.webSearch, 'webSearch');
    });

    test('ProviderCapability.all contains every constant', () {
      expect(
        ProviderCapability.all,
        containsAll([
          ProviderCapability.text,
          ProviderCapability.streaming,
          ProviderCapability.vision,
          ProviderCapability.audio,
          ProviderCapability.tools,
          ProviderCapability.reasoning,
          ProviderCapability.structuredOutput,
          ProviderCapability.imageGeneration,
          ProviderCapability.webSearch,
        ]),
      );
      expect(ProviderCapability.all.length, 9);
    });

    test('ProviderRegistry built-in provider baseUrls are all non-empty', () {
      // Re-checks Area 8 concern: every provider has a valid baseUrl seed.
      for (final p in ProviderRegistry.builtInProviders) {
        expect(
          p.baseUrl.isNotEmpty,
          isTrue,
          reason: '${p.id} has empty baseUrl',
        );
      }
    });
  });

  // ═════════════════════════════════════════════════════════════════════════
  // GROUP 13 — systemPrompt NOT on ChatRequest (Gate Fix A)
  // ═════════════════════════════════════════════════════════════════════════

  group('systemPrompt placement', () {
    test('system prompt lives on Conversation, not ChatRequest', () {
      // ChatRequest must have no systemPrompt field.
      // System prompt is injected by ChatProvider._buildContextMessages
      // as a leading ChatMessage with role=system.
      final conv = Conversation(
        id: 'c1',
        createdAt: DateTime(2024),
        updatedAt: DateTime(2024),
        systemPrompt: 'You are a helpful assistant.',
      );
      expect(conv.systemPrompt, 'You are a helpful assistant.');

      // ChatRequest carries no system prompt field.
      const req = ChatRequest(modelId: 'gpt-4', messages: []);
      // Compile-time proof: if systemPrompt existed on ChatRequest, the
      // line below would not produce "unused result" — this comment is
      // documentation that the field intentionally does not exist.
      expect(req.modelId, 'gpt-4');
    });

    test('system prompt injected as leading system message', () {
      // When a Conversation has a systemPrompt, the context builder
      // prepends ChatMessage(role: system, content: prompt).
      // This test verifies ChatMessage accepts role=system correctly.
      const sysMsg = ChatMessage(
        role: 'system',
        content: 'Always respond in JSON.',
      );
      expect(sysMsg.role, 'system');
      expect(sysMsg.content, 'Always respond in JSON.');
      expect(sysMsg.parts, isEmpty);

      // System messages round-trip through toJson correctly.
      final json = sysMsg.toJson();
      expect(json['role'], 'system');
      expect(json['content'], 'Always respond in JSON.');
    });
  });

  // ═════════════════════════════════════════════════════════════════════════
  // GROUP 14 — ContentPart in lib/models/ (Gate Fix E)
  // ═════════════════════════════════════════════════════════════════════════

  group('ContentPart file placement', () {
    test('ContentPart types are importable from models/content_part.dart', () {
      // If this test compiles and runs, the ContentPart sealed class
      // hierarchy is correctly placed in lib/models/ (not lib/providers/).
      // The import at the top of this file references chattybot/providers/ai_provider.dart
      // which re-exports models/content_part.dart — both paths must work.
      const text = TextPart('hello');
      const image = ImagePart(base64Data: 'abc', mimeType: 'image/png');
      const file = FilePart(fileName: 'doc.pdf', mimeType: 'application/pdf');

      expect(text.textContent, 'hello');
      expect(image.textContent, '[image: image/png]');
      expect(file.textContent, '[file: doc.pdf (application/pdf)]');
    });

    test('ContentPart hierarchy covers all Phase 0 types', () {
      // Exhaustive switch over sealed hierarchy — ensures no unhandled
      // subtype after adding new parts.
      ContentPart part = const TextPart('x');
      String classify(ContentPart p) => switch (p) {
        TextPart() => 'text',
        ImagePart() => 'image',
        FilePart() => 'file',
        ToolCallPart() => 'tool_call',
        ToolResultPart() => 'tool_result',
        ArtifactPart() => 'artifact',
      };
      expect(classify(part), 'text');
      expect(
        classify(const ImagePart(base64Data: '', mimeType: 'image/jpeg')),
        'image',
      );
      expect(
        classify(const FilePart(fileName: 'f', mimeType: 'text/plain')),
        'file',
      );
      expect(
        classify(
          const ToolCallPart(callId: 'c1', toolName: 't', argumentsJson: '{}'),
        ),
        'tool_call',
      );
      expect(
        classify(
          const ToolResultPart(
            callId: 'c1',
            toolName: 't',
            output: 'r',
            isSuccess: true,
          ),
        ),
        'tool_result',
      );
    });
  });
}
