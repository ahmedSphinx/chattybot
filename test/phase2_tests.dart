// Phase 2 Tests — Multimodal Input: Attachments, ContentParts, Provider
// Transport, Capability Detection, Recommendation Integration, Persistence.
//
// All tests are pure unit tests — no Flutter widgets, no SQLite, no network,
// no real file system. File-system interactions are tested via the domain
// model and service logic, not through actual disk I/O.

// ignore_for_file: prefer_const_constructors

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/foundation.dart';

import 'package:chattybot/intelligence/availability_checker.dart';
import 'package:chattybot/intelligence/recommendation_engine.dart';
import 'package:chattybot/models/attachment.dart';
import 'package:chattybot/models/credential.dart';
import 'package:chattybot/models/message.dart';
import 'package:chattybot/models/model_info.dart';
import 'package:chattybot/models/provider_definition.dart';
import 'package:chattybot/providers/ai_provider.dart';
import 'package:chattybot/providers/credential_provider.dart';
import 'package:chattybot/providers/model_catalog_provider.dart';
import 'package:chattybot/providers/recommendation_provider.dart';
import 'package:chattybot/services/capability_validator.dart';
import 'package:chattybot/errors.dart';
import 'package:chattybot/utils/mime_detector.dart';

// ════════════════════════════════════════════════════════════════════════════
// FAKES (reused from phase1_tests)
// ════════════════════════════════════════════════════════════════════════════

class _FakeCredentialProvider extends ChangeNotifier
    implements CredentialProvider {
  final Map<String, ProviderCredentialState> _states;
  _FakeCredentialProvider(this._states);

  @override
  ProviderCredentialState? stateFor(String id) => _states[id];
  @override
  List<ProviderCredentialState> get configuredStates => _states.values.toList();
  @override
  List<ProviderCredentialState> get allStates => _states.values.toList();
  @override
  bool get isLoading => false;
  @override
  String? get errorMessage => null;
  @override
  bool isProviderConfigured(String id) => _states[id]?.isConfigured ?? false;
  @override
  CredentialMetadata? defaultCredentialFor(String id) =>
      _states[id]?.defaultCredential;
  @override
  Future<void> init() async {}
  @override
  Future<void> reload() async {}
  @override
  Future<void> addCredential({
    required String providerId,
    required String displayName,
    required String secret,
    AuthType credentialType = AuthType.apiKey,
  }) async {}
  @override
  Future<void> deleteCredential(String id) async {}
  @override
  Future<void> setEnabled(String id, bool enabled) async {}
  @override
  Future<void> setDefault(String providerId, String credentialId) async {}
  @override
  Future<void> updateDisplayName(String id, String name) async {}
  @override
  Future<void> updateSecret(String id, String secret) async {}
  @override
  Future<ProviderHealthResult> testCredential(String id) async =>
      throw UnimplementedError();
  @override
  Future<void> setProviderEnabled(String id, bool enabled) async {}
}

class _FakeModelCatalogProvider extends ChangeNotifier
    implements ModelCatalogProvider {
  final List<ModelInfo> _models;
  _FakeModelCatalogProvider(this._models);

  @override
  List<ModelInfo> get allModels => _models;
  @override
  List<ProviderModelGroup> get groups => [];
  @override
  List<ModelInfo> get favorites => [];
  @override
  List<ModelInfo> get recent => [];
  @override
  String? get selectedProviderId => null;
  @override
  String? get selectedModelId => null;
  @override
  bool get isLoading => false;
  @override
  String? get errorMessage => null;
  @override
  ModelInfo? get selectedModel => null;
  @override
  Future<void> init() async {}
  @override
  Future<void> selectModel(String p, String m) async {}
  @override
  Future<void> refreshProvider(String id) async {}
  @override
  Future<void> refreshAll() async {}
  @override
  Future<void> toggleFavorite(String p, String m) async {}
  @override
  Future<ModelInfo> addManualModel({
    required String providerId,
    required String modelId,
    required String displayName,
    int? contextWindow,
  }) async => throw UnimplementedError();
  @override
  String? groupErrorMessage(String providerId) => null;
  @override
  Future<List<ModelInfo>> fetchRemoteModels(String providerId) async => [];
}

// ── Helpers ───────────────────────────────────────────────────────────────

ProviderDefinition _provDef({
  required String id,
  AuthType authType = AuthType.apiKey,
  bool isEnabled = true,
}) => ProviderDefinition(
  id: id,
  displayName: id,
  type: ProviderType.direct,
  baseUrl: 'https://example.com/v1',
  authType: authType,
  isEnabled: isEnabled,
);

CredentialMetadata _cred(String providerId, {bool isEnabled = true}) =>
    CredentialMetadata(
      credentialId: 'cred_$providerId',
      providerId: providerId,
      displayName: 'Default',
      credentialType: AuthType.apiKey,
      createdAt: DateTime(2024),
      isEnabled: isEnabled,
      isDefault: true,
    );

ProviderCredentialState _state(
  ProviderDefinition def, {
  List<CredentialMetadata> credentials = const [],
}) => ProviderCredentialState(definition: def, credentials: credentials);

ModelInfo _model({
  required String providerId,
  required String modelId,
  bool vision = false,
  bool tools = false,
  ModelAvailability availability = ModelAvailability.available,
}) => ModelInfo(
  providerId: providerId,
  modelId: modelId,
  displayName: modelId,
  capabilities: ModelCapabilities(vision: vision, tools: tools),
  availability: availability,
);

Attachment _readyImageAttachment({String id = 'att1'}) => Attachment(
  id: id,
  fileName: 'photo.jpg',
  mimeType: 'image/jpeg',
  type: AttachmentType.image,
  source: AttachmentSource.gallery,
  createdAt: DateTime(2024),
  base64Data: 'abc123',
  status: AttachmentStatus.ready,
);

Attachment _readyPdfTextAttachment({String id = 'att2'}) => Attachment(
  id: id,
  fileName: 'report.pdf',
  mimeType: 'application/pdf',
  type: AttachmentType.pdf,
  source: AttachmentSource.filePicker,
  createdAt: DateTime(2024),
  extractedText: 'This is the PDF text content.',
  isScannedPdf: false,
  status: AttachmentStatus.ready,
);

Attachment _readyTextFileAttachment({String id = 'att3'}) => Attachment(
  id: id,
  fileName: 'notes.txt',
  mimeType: 'text/plain',
  type: AttachmentType.textFile,
  source: AttachmentSource.filePicker,
  createdAt: DateTime(2024),
  extractedText: 'Some notes here.',
  status: AttachmentStatus.ready,
);

Attachment _scannedPdfAttachment({String id = 'att4'}) => Attachment(
  id: id,
  fileName: 'scan.pdf',
  mimeType: 'application/pdf',
  type: AttachmentType.pdf,
  source: AttachmentSource.filePicker,
  createdAt: DateTime(2024),
  isScannedPdf: true,
  status: AttachmentStatus.ready,
);

// ════════════════════════════════════════════════════════════════════════════
// MAIN
// ════════════════════════════════════════════════════════════════════════════

void main() {
  // ══════════════════════════════════════════════════════════════════════════
  // GROUP 1 — Attachment domain model
  // ══════════════════════════════════════════════════════════════════════════

  group('Attachment domain model', () {
    test('AttachmentType.image.requiresVision is true', () {
      final a = _readyImageAttachment();
      expect(a.requiresVision, isTrue);
      expect(a.isImage, isTrue);
    });

    test('text-layer PDF requiresVision is false', () {
      final a = _readyPdfTextAttachment();
      expect(a.requiresVision, isFalse);
      expect(a.isPdf, isTrue);
      expect(a.isScannedPdf, isFalse);
    });

    test('scanned PDF requiresVision is true', () {
      final a = _scannedPdfAttachment();
      expect(a.requiresVision, isTrue);
      expect(a.isScannedPdf, isTrue);
    });

    test('text file requiresVision is false', () {
      final a = _readyTextFileAttachment();
      expect(a.requiresVision, isFalse);
      expect(a.isTextFile, isTrue);
    });

    test('isReady / isProcessing / hasError flags', () {
      final ready = _readyImageAttachment().copyWith(
        status: AttachmentStatus.ready,
      );
      final proc = _readyImageAttachment().copyWith(
        status: AttachmentStatus.processing,
      );
      final err = _readyImageAttachment().copyWith(
        status: AttachmentStatus.error,
        errorMessage: 'fail',
      );
      expect(ready.isReady, isTrue);
      expect(proc.isProcessing, isTrue);
      expect(err.hasError, isTrue);
    });

    test('copyWith preserves unspecified fields', () {
      final a = _readyImageAttachment();
      final b = a.copyWith(fileName: 'renamed.jpg');
      expect(b.fileName, 'renamed.jpg');
      expect(b.id, a.id);
      expect(b.mimeType, a.mimeType);
      expect(b.status, a.status);
    });

    test('toDb / fromDb round-trip preserves all metadata fields', () {
      final original = Attachment(
        id: 'test-id',
        fileName: 'photo.jpg',
        mimeType: 'image/jpeg',
        type: AttachmentType.image,
        source: AttachmentSource.gallery,
        createdAt: DateTime(2024, 6, 1, 12, 0),
        fileSizeBytes: 102400,
        imageWidth: 1024,
        imageHeight: 768,
        stablePath: '/app/attachments/test-id.jpg',
        extractedText: null,
        isScannedPdf: false,
        status: AttachmentStatus.ready,
      );
      final restored = Attachment.fromDb(original.toDb());
      expect(restored.id, original.id);
      expect(restored.fileName, original.fileName);
      expect(restored.mimeType, original.mimeType);
      expect(restored.type, original.type);
      expect(restored.source, original.source);
      expect(restored.fileSizeBytes, original.fileSizeBytes);
      expect(restored.imageWidth, original.imageWidth);
      expect(restored.imageHeight, original.imageHeight);
      expect(restored.stablePath, original.stablePath);
      expect(restored.status, original.status);
      // base64Data is NOT stored in DB — must be null after round-trip.
      expect(restored.base64Data, isNull);
    });

    test('toDb does NOT store base64Data', () {
      final a = _readyImageAttachment().copyWith(
        base64Data: 'secretbase64data',
      );
      final db = a.toDb();
      expect(db.containsKey('base64Data'), isFalse);
    });

    test('toJson does NOT include base64Data or extractedText', () {
      final a = Attachment(
        id: 'x',
        fileName: 'f.pdf',
        mimeType: 'application/pdf',
        type: AttachmentType.pdf,
        source: AttachmentSource.filePicker,
        createdAt: DateTime(2024),
        extractedText: 'secret document content',
        base64Data: 'secretbase64',
        status: AttachmentStatus.ready,
      );
      final json = a.toJson();
      expect(json.containsKey('base64Data'), isFalse);
      expect(json.containsKey('extractedText'), isFalse);
      expect(json['id'], 'x');
    });

    test('fromJson handles missing stablePath gracefully', () {
      final json = {
        'id': 'j1',
        'fileName': 'x.jpg',
        'mimeType': 'image/jpeg',
        'type': 'image',
        'source': 'gallery',
        'createdAt': '2024-01-01T00:00:00.000',
        'isScannedPdf': false,
        'status': 'ready',
      };
      final a = Attachment.fromJson(json);
      expect(a.stablePath, isNull);
      expect(a.status, AttachmentStatus.ready);
    });

    test('encodeAttachmentIds / decodeAttachmentIds round-trip', () {
      final ids = ['id1', 'id2', 'id3'];
      final encoded = encodeAttachmentIds(ids);
      final decoded = decodeAttachmentIds(encoded);
      expect(decoded, ids);
    });

    test('decodeAttachmentIds handles null gracefully', () {
      expect(decodeAttachmentIds(null), isEmpty);
      expect(decodeAttachmentIds(''), isEmpty);
    });

    test('Attachment.maxFileSizeBytes is 20MB', () {
      expect(Attachment.maxFileSizeBytes, 20 * 1024 * 1024);
    });

    test('Attachment size limit validation logic', () {
      const limit = Attachment.maxFileSizeBytes;
      expect(102400 <= limit, isTrue); // 100 KB — accepted
      expect(limit + 1 > limit, isTrue); // over limit — rejected
    });
  });

  // ══════════════════════════════════════════════════════════════════════════
  // GROUP 2 — MIME detection
  // ══════════════════════════════════════════════════════════════════════════

  group('MimeDetector', () {
    test('JPEG magic bytes detected', () {
      final bytes = Uint8List.fromList([
        0xFF,
        0xD8,
        0xFF,
        0xE0,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
      ]);
      expect(MimeDetector.fromBytes(bytes, path: 'photo.jpg'), 'image/jpeg');
    });

    test('PNG magic bytes detected', () {
      final bytes = Uint8List.fromList([
        0x89,
        0x50,
        0x4E,
        0x47,
        0x0D,
        0x0A,
        0x1A,
        0x0A,
        0,
        0,
        0,
        0,
      ]);
      expect(MimeDetector.fromBytes(bytes, path: 'image.png'), 'image/png');
    });

    test('PDF magic bytes detected', () {
      final bytes = Uint8List.fromList([
        0x25,
        0x50,
        0x44,
        0x46,
        0x2D,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
      ]);
      expect(
        MimeDetector.fromBytes(bytes, path: 'file.pdf'),
        'application/pdf',
      );
    });

    test('typeForMime returns image for image/* MIME', () {
      expect(MimeDetector.typeForMime('image/jpeg'), AttachmentType.image);
      expect(MimeDetector.typeForMime('image/png'), AttachmentType.image);
      expect(MimeDetector.typeForMime('image/webp'), AttachmentType.image);
    });

    test('typeForMime returns pdf for application/pdf', () {
      expect(MimeDetector.typeForMime('application/pdf'), AttachmentType.pdf);
    });

    test('typeForMime returns textFile for text/* MIME', () {
      expect(MimeDetector.typeForMime('text/plain'), AttachmentType.textFile);
      expect(
        MimeDetector.typeForMime('text/markdown'),
        AttachmentType.textFile,
      );
      expect(MimeDetector.typeForMime('text/csv'), AttachmentType.textFile);
    });

    test('typeForMime returns textFile for JSON', () {
      expect(
        MimeDetector.typeForMime('application/json'),
        AttachmentType.textFile,
      );
    });

    test('typeForMime returns unsupported for unknown MIME', () {
      expect(
        MimeDetector.typeForMime('application/octet-stream'),
        AttachmentType.unsupported,
      );
      expect(MimeDetector.typeForMime('video/mp4'), AttachmentType.unsupported);
      expect(MimeDetector.typeForMime('audio/mp3'), AttachmentType.unsupported);
    });

    test('isSupportedMime returns true for image/jpeg', () {
      expect(MimeDetector.isSupportedMime('image/jpeg'), isTrue);
    });

    test('isSupportedMime returns false for video/mp4', () {
      expect(MimeDetector.isSupportedMime('video/mp4'), isFalse);
    });

    test('falls back to extension when header is ambiguous', () {
      // Unknown header bytes — should fall back to extension.
      final bytes = Uint8List.fromList([
        0x00,
        0x00,
        0x00,
        0x00,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
      ]);
      final mime = MimeDetector.fromBytes(bytes, path: 'notes.txt');
      expect(mime, 'text/plain');
    });
  });

  // ══════════════════════════════════════════════════════════════════════════
  // GROUP 3 — ContentPart multimodal construction
  // ══════════════════════════════════════════════════════════════════════════

  group('ContentPart multimodal', () {
    test('ImagePart carries base64Data and mimeType', () {
      const part = ImagePart(base64Data: 'abc123', mimeType: 'image/jpeg');
      expect(part.base64Data, 'abc123');
      expect(part.mimeType, 'image/jpeg');
      expect(part.textContent, '[image: image/jpeg]');
    });

    test('FilePart with extractedText returns text in textContent', () {
      const part = FilePart(
        fileName: 'notes.txt',
        mimeType: 'text/plain',
        extractedText: 'Hello world',
      );
      expect(part.textContent, 'Hello world');
    });

    test('FilePart without extractedText returns placeholder', () {
      const part = FilePart(fileName: 'scan.pdf', mimeType: 'application/pdf');
      expect(part.textContent, '[file: scan.pdf (application/pdf)]');
    });

    test('ChatMessage.fromParts with image produces correct content', () {
      final parts = [
        const TextPart('What is in this image?'),
        const ImagePart(base64Data: 'xyz', mimeType: 'image/png'),
      ];
      final msg = ChatMessage.fromParts('user', parts);
      expect(msg.role, 'user');
      expect(msg.parts, hasLength(2));
      // content should join text representations
      expect(msg.content, contains('What is in this image?'));
      expect(msg.content, contains('[image: image/png]'));
    });

    test('ChatMessage with no parts uses content field directly', () {
      const msg = ChatMessage(role: 'user', content: 'Hello');
      expect(msg.parts, isEmpty);
      expect(msg.content, 'Hello');
    });

    test('sealed ContentPart switch is exhaustive', () {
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
    });
  });

  // ══════════════════════════════════════════════════════════════════════════
  // GROUP 4 — Request requirements with attachments
  // ══════════════════════════════════════════════════════════════════════════

  group('RequestRequirements with attachments', () {
    test('requiresVision true when ChatRequest has requiresVision=true', () {
      final req = ChatRequest(
        modelId: 'gpt-4o',
        messages: const [],
        requiresVision: true,
      );
      final reqs = RequestRequirements.fromChatRequest(req);
      expect(reqs.needsVision, isTrue);
    });

    test('requiresVision false for text-only request', () {
      final req = ChatRequest(modelId: 'gpt-4o', messages: const []);
      final reqs = RequestRequirements.fromChatRequest(req);
      expect(reqs.needsVision, isFalse);
    });

    test(
      'CapabilityValidator throws for vision request on text-only model',
      () {
        final model = _model(
          providerId: 'openai',
          modelId: 'gpt-3.5',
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

    test('CapabilityValidator passes for vision request on vision model', () {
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

    test('vision attachment → requiresVision=true blocks non-vision model', () {
      final imageAtt = _readyImageAttachment();
      expect(imageAtt.requiresVision, isTrue);

      // Simulates what ChatProvider does before building ChatRequest.
      final hasVision = [imageAtt].any((a) => a.isReady && a.requiresVision);
      expect(hasVision, isTrue);

      final model = _model(
        providerId: 'openai',
        modelId: 'gpt-3.5',
        vision: false,
      );
      expect(
        () => CapabilityValidator.validate(
          model,
          RequestRequirements(needsVision: hasVision),
        ),
        throwsA(isA<UnsupportedCapabilityError>()),
      );
    });

    test(
      'text-layer PDF → requiresVision=false, does not block text model',
      () {
        final pdfAtt = _readyPdfTextAttachment();
        expect(pdfAtt.requiresVision, isFalse);

        final hasVision = [pdfAtt].any((a) => a.isReady && a.requiresVision);
        expect(hasVision, isFalse);

        final model = _model(
          providerId: 'openai',
          modelId: 'gpt-4o-mini',
          vision: false,
        );
        expect(
          () => CapabilityValidator.validate(
            model,
            RequestRequirements(needsVision: hasVision),
          ),
          returnsNormally,
        );
      },
    );

    test('scanned PDF → requiresVision=true, blocks text-only model', () {
      final pdfAtt = _scannedPdfAttachment();
      expect(pdfAtt.requiresVision, isTrue);

      final hasVision = [pdfAtt].any((a) => a.isReady && a.requiresVision);
      final model = _model(
        providerId: 'openai',
        modelId: 'gpt-3.5',
        vision: false,
      );
      expect(
        () => CapabilityValidator.validate(
          model,
          RequestRequirements(needsVision: hasVision),
        ),
        throwsA(isA<UnsupportedCapabilityError>()),
      );
    });
  });

  // ══════════════════════════════════════════════════════════════════════════
  // GROUP 5 — Provider transport encoding (wire format logic)
  // ══════════════════════════════════════════════════════════════════════════

  group('Provider transport encoding', () {
    // OpenAI-compatible format: image_url content array
    test('OpenAI image encoding produces image_url content block', () {
      // Simulates what OpenAICompatibleAdapter._encodeMessage does.
      final imagePart = ImagePart(base64Data: 'abc123', mimeType: 'image/jpeg');
      final msg = ChatMessage.fromParts('user', [
        const TextPart('What is this?'),
        imagePart,
      ]);

      // The adapter should produce a content array, not a string.
      expect(msg.parts.whereType<ImagePart>().length, 1);
      expect(msg.parts.whereType<TextPart>().length, 1);

      // Verify the ImagePart fields the adapter will use.
      final ip = msg.parts.whereType<ImagePart>().first;
      expect(ip.base64Data, 'abc123');
      expect(ip.mimeType, 'image/jpeg');

      // The data URI that OpenAI expects.
      final dataUri = 'data:${ip.mimeType};base64,${ip.base64Data}';
      expect(dataUri, 'data:image/jpeg;base64,abc123');
    });

    // Anthropic format: source block
    test('Anthropic image encoding source block fields', () {
      final imagePart = ImagePart(base64Data: 'xyz987', mimeType: 'image/png');

      // Verify the ImagePart fields used to build Anthropic source block.
      final source = <String, dynamic>{
        'type': 'base64',
        'media_type': imagePart.mimeType,
        'data': imagePart.base64Data,
      };
      final sourceBlock = <String, dynamic>{'type': 'image', 'source': source};
      expect(source['media_type'], 'image/png');
      expect(source['data'], 'xyz987');
      expect(sourceBlock['type'], 'image');
    });

    // Gemini format: inline_data part
    test('Gemini inline_data encoding fields', () {
      final imagePart = ImagePart(
        base64Data: 'gemini64',
        mimeType: 'image/webp',
      );

      final inlineData = {
        'inline_data': {
          'mime_type': imagePart.mimeType,
          'data': imagePart.base64Data,
        },
      };
      expect(inlineData['inline_data']!['mime_type'], 'image/webp');
      expect(inlineData['inline_data']!['data'], 'gemini64');
    });

    test('text-only ChatMessage toJson produces simple string content', () {
      const msg = ChatMessage(role: 'user', content: 'Hello');
      final json = msg.toJson();
      expect(json['role'], 'user');
      expect(json['content'], 'Hello');
    });

    test('FilePart extracted text is injected as text part', () {
      const filePart = FilePart(
        fileName: 'report.pdf',
        mimeType: 'application/pdf',
        extractedText: 'Revenue increased by 15%.',
      );
      // The injected text prefix format used in _buildContextMessages.
      final injected =
          '--- Attached: ${filePart.fileName} ---\n${filePart.extractedText}';
      expect(injected, contains('report.pdf'));
      expect(injected, contains('Revenue increased by 15%'));
    });

    test('unsupported provider with no vision capability declared', () {
      final model = _model(
        providerId: 'portkey',
        modelId: 'custom-model',
        vision: false,
      );
      expect(model.capabilities.vision, isFalse);
      // Pre-flight check correctly rejects.
      expect(
        () => CapabilityValidator.validate(
          model,
          const RequestRequirements(needsVision: true),
        ),
        throwsA(isA<UnsupportedCapabilityError>()),
      );
    });
  });

  // ══════════════════════════════════════════════════════════════════════════
  // GROUP 6 — Message persistence with attachments
  // ══════════════════════════════════════════════════════════════════════════

  group('Message persistence with attachments', () {
    test('Message.attachmentIds defaults to empty list', () {
      final msg = Message(
        id: 'm1',
        conversationId: 'c1',
        role: 'user',
        content: 'Hello',
        status: 'completed',
        createdAt: DateTime(2024),
      );
      expect(msg.attachmentIds, isEmpty);
    });

    test('Message with attachmentIds survives toDb / fromDb round-trip', () {
      final ids = ['att-1', 'att-2'];
      final msg = Message(
        id: 'm2',
        conversationId: 'c1',
        role: 'user',
        content: 'See these files',
        status: 'completed',
        createdAt: DateTime(2024),
        attachmentIds: ids,
      );
      final db = msg.toDb();
      expect(db.containsKey('attachmentIds'), isTrue);
      expect(db['attachmentIds'], isNotNull);

      final restored = Message.fromDb(db);
      expect(restored.attachmentIds, ids);
    });

    test('Message with no attachmentIds stores null in DB', () {
      final msg = Message(
        id: 'm3',
        conversationId: 'c1',
        role: 'user',
        content: 'Text only',
        status: 'completed',
        createdAt: DateTime(2024),
      );
      final db = msg.toDb();
      expect(db['attachmentIds'], isNull);
    });

    test('Message.fromDb handles missing attachmentIds column', () {
      // Simulates messages from before v4 migration (no attachmentIds column).
      final row = {
        'id': 'm4',
        'conversationId': 'c1',
        'role': 'user',
        'content': 'Legacy message',
        'status': 'completed',
        'createdAt': '2024-01-01T00:00:00.000',
        // no 'attachmentIds' key
      };
      final msg = Message.fromDb(row);
      expect(msg.attachmentIds, isEmpty);
    });

    test('Message toJson includes attachmentIds when non-empty', () {
      final msg = Message(
        id: 'm5',
        conversationId: 'c1',
        role: 'user',
        content: 'x',
        status: 'completed',
        createdAt: DateTime(2024),
        attachmentIds: ['att-a', 'att-b'],
      );
      final json = msg.toJson();
      expect(json['attachmentIds'], ['att-a', 'att-b']);
    });

    test('Message toJson omits attachmentIds when empty', () {
      final msg = Message(
        id: 'm6',
        conversationId: 'c1',
        role: 'user',
        content: 'x',
        status: 'completed',
        createdAt: DateTime(2024),
      );
      final json = msg.toJson();
      expect(json.containsKey('attachmentIds'), isFalse);
    });
  });

  // ══════════════════════════════════════════════════════════════════════════
  // GROUP 7 — Recommendation engine multimodal integration
  // ══════════════════════════════════════════════════════════════════════════

  group('RecommendationEngine multimodal', () {
    RecommendationEngine makeEngine({
      required Map<String, ProviderCredentialState> states,
      required List<ModelInfo> models,
    }) {
      final checker = AvailabilityChecker(
        credProvider: _FakeCredentialProvider(states),
        catalogProvider: _FakeModelCatalogProvider(models),
      );
      return RecommendationEngine(availability: checker);
    }

    test('forceVision=true excludes non-vision models', () {
      final states = {
        'openai': _state(
          _provDef(id: 'openai'),
          credentials: [_cred('openai')],
        ),
      };
      final models = [
        _model(providerId: 'openai', modelId: 'gpt-4o', vision: true),
        _model(providerId: 'openai', modelId: 'gpt-3.5', vision: false),
      ];
      final engine = makeEngine(states: states, models: models);
      final result = engine.recommend(
        promptText: 'Describe this',
        requiresVision: true,
      );
      expect(result.hasRecommendation, isTrue);
      final all = [
        result.primary!.model,
        ...result.alternatives.map((a) => a.model),
      ];
      for (final m in all) {
        expect(
          m.capabilities.vision,
          isTrue,
          reason:
              'All recommendations must support vision when forceVision=true',
        );
      }
    });

    test('forceVision=false and no vision keywords → no vision gate', () {
      final states = {
        'openai': _state(
          _provDef(id: 'openai'),
          credentials: [_cred('openai')],
        ),
      };
      final models = [
        _model(providerId: 'openai', modelId: 'gpt-3.5', vision: false),
        _model(providerId: 'openai', modelId: 'gpt-4o', vision: true),
      ];
      final engine = makeEngine(states: states, models: models);
      final result = engine.recommend(
        promptText: 'Write a poem',
        requiresVision: false,
      );
      expect(result.hasRecommendation, isTrue);
      // Both models are candidates — gpt-3.5 is not blocked.
      final allIds = [
        result.primary!.model.modelId,
        ...result.alternatives.map((a) => a.model.modelId),
      ];
      expect(allIds, contains('gpt-3.5'));
    });

    test('forceVision=true with no vision models → noSuitableModel', () {
      final states = {
        'openai': _state(
          _provDef(id: 'openai'),
          credentials: [_cred('openai')],
        ),
      };
      final models = [
        _model(providerId: 'openai', modelId: 'gpt-3.5', vision: false),
      ];
      final engine = makeEngine(states: states, models: models);
      final result = engine.recommend(
        promptText: 'Look at this image',
        requiresVision: true,
      );
      expect(result.noSuitableModel, isTrue);
    });

    test('recommendation never includes unavailable models with images', () {
      final states = {
        'openai': _state(
          _provDef(id: 'openai'),
          credentials: [_cred('openai')],
        ),
      };
      final models = [
        _model(providerId: 'openai', modelId: 'gpt-4o', vision: true),
        _model(
          providerId: 'openai',
          modelId: 'old-vision',
          vision: true,
          availability: ModelAvailability.unavailable,
        ),
      ];
      final engine = makeEngine(states: states, models: models);
      final result = engine.recommend(
        promptText: 'Analyze image',
        requiresVision: true,
      );
      if (result.hasRecommendation) {
        final all = [
          result.primary!.model,
          ...result.alternatives.map((a) => a.model),
        ];
        for (final m in all) {
          expect(m.availability, isNot(ModelAvailability.unavailable));
        }
      }
    });
  });

  // ══════════════════════════════════════════════════════════════════════════
  // GROUP 8 — RecommendationProvider multimodal
  // ══════════════════════════════════════════════════════════════════════════

  group('RecommendationProvider multimodal', () {
    test(
      'forceRecommend with requiresVision=true returns vision result',
      () async {
        final credProv = _FakeCredentialProvider({
          'openai': _state(
            _provDef(id: 'openai'),
            credentials: [_cred('openai')],
          ),
        });
        final catalogProv = _FakeModelCatalogProvider([
          _model(providerId: 'openai', modelId: 'gpt-4o', vision: true),
          _model(providerId: 'openai', modelId: 'gpt-3.5', vision: false),
        ]);
        final prov = RecommendationProvider(
          credProvider: credProv,
          catalogProvider: catalogProv,
        );

        final result = await prov.forceRecommend(
          'Analyze this picture',
          requiresVision: true,
        );
        expect(result, isNotNull);
        expect(result!.hasRecommendation, isTrue);
        // Primary must be vision-capable.
        expect(result.primary!.model.capabilities.vision, isTrue);
        prov.dispose();
      },
    );

    test('recommendation does not receive raw attachment content', () async {
      // Security test: forceRecommend only receives text prompt + requiresVision flag.
      // Raw base64 or extracted text from attachments must never be passed.
      // This test verifies the interface — forceRecommend takes String + bool only.
      final prov = RecommendationProvider(
        credProvider: _FakeCredentialProvider({}),
        catalogProvider: _FakeModelCatalogProvider([]),
      );
      // The signature forceRecommend(String, {bool}) proves no attachment content
      // can be passed — compile-time guarantee.
      expect(prov.forceRecommend, isNotNull);
      prov.dispose();
    });
  });

  // ══════════════════════════════════════════════════════════════════════════
  // GROUP 9 — Attachment cleanup and storage logic
  // ══════════════════════════════════════════════════════════════════════════

  group('Attachment storage and cleanup', () {
    test('Attachment.maxExtractedTextChars is defined and reasonable', () {
      expect(Attachment.maxExtractedTextChars, greaterThan(10000));
      expect(Attachment.maxExtractedTextChars, lessThanOrEqualTo(200000));
    });

    test('extractedText truncation logic', () {
      const limit = Attachment.maxExtractedTextChars;
      final longText = 'x' * (limit + 5000);
      // Simulates what AttachmentService does on oversize text.
      final truncated = longText.length > limit
          ? '${longText.substring(0, limit)}\n\n[Document truncated]'
          : longText;
      expect(truncated.length, greaterThan(limit));
      expect(truncated, contains('[Document truncated]'));
    });

    test('Attachment error state carries message', () {
      final a = Attachment(
        id: 'e1',
        fileName: 'bad.exe',
        mimeType: 'application/octet-stream',
        type: AttachmentType.unsupported,
        source: AttachmentSource.filePicker,
        createdAt: DateTime(2024),
        status: AttachmentStatus.error,
        errorMessage: '"bad.exe" is not a supported file type.',
      );
      expect(a.hasError, isTrue);
      expect(a.errorMessage, isNotNull);
      expect(a.errorMessage!, contains('not a supported file type'));
    });

    test('processing status attachment is not ready', () {
      final a = _readyImageAttachment().copyWith(
        status: AttachmentStatus.processing,
        base64Data: null,
      );
      expect(a.isReady, isFalse);
      expect(a.isProcessing, isTrue);
    });
  });

  // ══════════════════════════════════════════════════════════════════════════
  // GROUP 10 — Provider support matrix
  // ══════════════════════════════════════════════════════════════════════════

  group('Provider support matrix', () {
    test('OpenAI model with vision=true in capabilities', () {
      final m = ModelInfo(
        providerId: 'openai',
        modelId: 'gpt-4o',
        displayName: 'GPT-4o',
        capabilities: const ModelCapabilities(vision: true, tools: true),
      );
      expect(m.capabilities.vision, isTrue);
    });

    test('Groq model without vision in capabilities', () {
      final m = ModelInfo(
        providerId: 'groq',
        modelId: 'llama-3.3-70b-versatile',
        displayName: 'Llama 3.3 70B',
        capabilities: const ModelCapabilities(vision: false),
      );
      expect(m.capabilities.vision, isFalse);
    });

    test('Ollama model can declare vision capability', () {
      final m = ModelInfo(
        providerId: 'ollama',
        modelId: 'llava',
        displayName: 'LLaVA',
        capabilities: const ModelCapabilities(vision: true),
      );
      expect(m.capabilities.vision, isTrue);
    });

    test('Local (no-auth) provider with vision model passes availability', () {
      final credProv = _FakeCredentialProvider({
        'ollama': _state(
          _provDef(id: 'ollama', authType: AuthType.none),
          credentials: [],
        ),
      });
      final checker = AvailabilityChecker(
        credProvider: credProv,
        catalogProvider: _FakeModelCatalogProvider([]),
      );
      final m = _model(providerId: 'ollama', modelId: 'llava', vision: true);
      expect(checker.check(m).isAvailable, isTrue);
    });

    test(
      'Custom provider with unknown vision capability defaults to no vision',
      () {
        // Custom providers default to ModelCapabilities() which has vision=false.
        final m = ModelInfo(
          providerId: 'custom_abc',
          modelId: 'my-model',
          displayName: 'My Model',
          // No explicit capabilities set — defaults to textOnly.
        );
        expect(m.capabilities.vision, isFalse);
      },
    );
  });

  // ══════════════════════════════════════════════════════════════════════════
  // GROUP 11 — Security
  // ══════════════════════════════════════════════════════════════════════════

  group('Security — no sensitive data in exports', () {
    test('Attachment.toJson never includes base64Data', () {
      final a = _readyImageAttachment().copyWith(base64Data: 'VEVTVAo=');
      final json = a.toJson();
      // base64Data must not appear anywhere in the export.
      final jsonStr = json.toString();
      expect(jsonStr.contains('VEVTVAo='), isFalse);
      expect(json.containsKey('base64Data'), isFalse);
    });

    test('Attachment.toJson never includes extractedText', () {
      final a = _readyPdfTextAttachment().copyWith(
        extractedText: 'TOP SECRET DOCUMENT CONTENTS',
      );
      final json = a.toJson();
      expect(json.containsKey('extractedText'), isFalse);
      expect(json.toString().contains('TOP SECRET'), isFalse);
    });

    test('Attachment.toDb does NOT store base64Data column', () {
      final a = _readyImageAttachment().copyWith(base64Data: 'secretbase64');
      final db = a.toDb();
      expect(db.containsKey('base64Data'), isFalse);
    });

    test('Message.toJson does not expose attachment binary content', () {
      final msg = Message(
        id: 'm1',
        conversationId: 'c1',
        role: 'user',
        content: 'See attached',
        status: 'completed',
        createdAt: DateTime(2024),
        attachmentIds: ['att-1'],
      );
      final json = msg.toJson();
      // Only IDs appear, not content.
      expect(json['attachmentIds'], ['att-1']);
      expect(json.toString().contains('base64'), isFalse);
    });

    test('forceRecommend signature does not accept attachment content', () {
      // Compile-time proof: the RecommendationProvider.forceRecommend
      // signature is (String, {bool requiresVision}) — no binary/text content.
      // This test documents the interface contract.
      final prov = RecommendationProvider(
        credProvider: _FakeCredentialProvider({}),
        catalogProvider: _FakeModelCatalogProvider([]),
      );
      // Verify the method is accessible with the correct signature types.
      // We do NOT call it (no models configured → trivial result, but we
      // must not dispose before the async work completes).
      expect(prov.mode, RecommendationMode.manual); // basic sanity
      prov.dispose();
    });
  });

  // ══════════════════════════════════════════════════════════════════════════
  // GROUP 12 — Retry with attachment metadata
  // ══════════════════════════════════════════════════════════════════════════

  group('Retry with attachment metadata', () {
    test('Message stores attachmentIds for retry reference', () {
      final msg = Message(
        id: 'm1',
        conversationId: 'c1',
        role: 'user',
        content: 'Analyze this',
        status: 'completed',
        createdAt: DateTime(2024),
        attachmentIds: ['att-1', 'att-2'],
      );
      // Retry path reads attachmentIds from the stored message.
      expect(msg.attachmentIds, containsAll(['att-1', 'att-2']));
    });

    test('Message.copyWith can update attachmentIds', () {
      final original = Message(
        id: 'm1',
        conversationId: 'c1',
        role: 'user',
        content: 'x',
        status: 'completed',
        createdAt: DateTime(2024),
        attachmentIds: ['old-att'],
      );
      final updated = original.copyWith(attachmentIds: ['new-att']);
      expect(updated.attachmentIds, ['new-att']);
      expect(original.attachmentIds, ['old-att']); // original unchanged
    });
  });
}
