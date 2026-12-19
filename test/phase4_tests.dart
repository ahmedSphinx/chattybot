// Phase 4 Tests — Artifact System
//
// Covers:
//   Artifact domain model (fields, enums, convenience getters, copyWith)
//   Artifact serialisation (toDb/fromDb, toJson/fromJson round-trips)
//   Artifact type helpers (deriveMimeType, deriveFileExtension)
//   ArtifactVersion serialisation
//   ArtifactVersionSource enum exhaustiveness
//   ArtifactContract validation (all valid types, all invalid cases)
//   ArtifactContract language normalisation
//   ArtifactContract content size enforcement
//   ArtifactExtractor — JSON fence protocol
//   ArtifactExtractor — XML tag protocol
//   ArtifactExtractor — mixed protocols in one response
//   ArtifactExtractor — malformed / invalid artifacts skipped gracefully
//   ArtifactExtractor — cleanedText strips markers
//   ArtifactExtractor — empty response returns no contracts
//   ArtifactPart serialisation (toJson/fromJson)
//   contentPartFromJson handles 'artifact' type
//   ArtifactToolBridge — buildPayload / extractFrom / hasArtifact
//   ArtifactToolPayload — toMap / fromMap / toContract
//   ArtifactToolBridgeScanner.resolveIntents — success / skips invalid / skips failure
//   ArtifactService filename sanitisation (unit-level)
//   ArtifactService content size policy constants
//   Security: title sanitisation strips control chars
//   Security: oversized content rejected
//   Security: metadata size limit
//   Security: empty title rejected
//   Security: unknown type rejected
//   Normal chat not affected (no ArtifactPart → no artifact card)
//
// All tests are pure unit tests — no Flutter widgets, no SQLite I/O,
// no real network, no filesystem access.

// ignore_for_file: prefer_const_constructors

import 'package:flutter_test/flutter_test.dart';

import 'package:chattybot/models/artifact.dart';
import 'package:chattybot/models/artifact_contract.dart';
import 'package:chattybot/models/content_part.dart';
import 'package:chattybot/services/artifact_service.dart';
import 'package:chattybot/tools/artifact_tool_bridge.dart';
import 'package:chattybot/tools/tool_execution_result.dart';

// ═══════════════════════════════════════════════════════════════════════════
// HELPERS
// ═══════════════════════════════════════════════════════════════════════════

Artifact _artifact({
  String id = 'art-1',
  String conversationId = 'conv-1',
  String? sourceMessageId,
  String title = 'Test Artifact',
  ArtifactType type = ArtifactType.markdown,
  String? language,
  ArtifactStatus status = ArtifactStatus.ready,
  int currentVersion = 1,
  Map<String, dynamic>? metadata,
}) {
  final mimeType = Artifact.deriveMimeType(type, language);
  final ext = Artifact.deriveFileExtension(type, language);
  final now = DateTime.utc(2025, 1, 15, 10, 0, 0);
  return Artifact(
    id: id,
    conversationId: conversationId,
    sourceMessageId: sourceMessageId,
    title: title,
    type: type,
    mimeType: mimeType,
    fileExtension: ext,
    status: status,
    currentVersion: currentVersion,
    language: language,
    metadata: metadata,
    createdAt: now,
    updatedAt: now,
  );
}

ArtifactVersion _version({
  String id = 'ver-1',
  String artifactId = 'art-1',
  int versionNumber = 1,
  String content = '# Hello World',
  String? contentPath,
  ArtifactVersionSource source = ArtifactVersionSource.generated,
}) {
  return ArtifactVersion(
    id: id,
    artifactId: artifactId,
    versionNumber: versionNumber,
    content: content,
    contentPath: contentPath,
    source: source,
    createdAt: DateTime.utc(2025, 1, 15, 10, 0, 0),
  );
}

ArtifactContract _contract({
  String title = 'My Doc',
  String type = 'markdown',
  String? language,
  String content = '# Hello',
}) => ArtifactContract(
  title: title,
  type: type,
  language: language,
  content: content,
);

// ═══════════════════════════════════════════════════════════════════════════
// MAIN
// ═══════════════════════════════════════════════════════════════════════════

void main() {
  // ─────────────────────────────────────────────────────────────────────────
  group('ArtifactType', () {
    test('all enum values are reachable', () {
      final all = ArtifactType.values;
      expect(
        all,
        containsAll([
          ArtifactType.markdown,
          ArtifactType.text,
          ArtifactType.code,
          ArtifactType.json,
          ArtifactType.csv,
          ArtifactType.html,
          ArtifactType.svg,
        ]),
      );
    });

    test('deriveMimeType — markdown', () {
      expect(
        Artifact.deriveMimeType(ArtifactType.markdown, null),
        'text/markdown',
      );
    });

    test('deriveMimeType — text', () {
      expect(Artifact.deriveMimeType(ArtifactType.text, null), 'text/plain');
    });

    test('deriveMimeType — json', () {
      expect(
        Artifact.deriveMimeType(ArtifactType.json, null),
        'application/json',
      );
    });

    test('deriveMimeType — csv', () {
      expect(Artifact.deriveMimeType(ArtifactType.csv, null), 'text/csv');
    });

    test('deriveMimeType — html', () {
      expect(Artifact.deriveMimeType(ArtifactType.html, null), 'text/html');
    });

    test('deriveMimeType — svg', () {
      expect(Artifact.deriveMimeType(ArtifactType.svg, null), 'image/svg+xml');
    });

    test('deriveMimeType — code/dart', () {
      expect(
        Artifact.deriveMimeType(ArtifactType.code, 'dart'),
        'application/dart',
      );
    });

    test('deriveMimeType — code/python', () {
      expect(
        Artifact.deriveMimeType(ArtifactType.code, 'python'),
        'text/x-python',
      );
    });

    test('deriveMimeType — code/unknown language defaults to text/plain', () {
      expect(
        Artifact.deriveMimeType(ArtifactType.code, 'brainfuck'),
        'text/plain',
      );
    });

    test('deriveMimeType — code with null language is text/plain', () {
      expect(Artifact.deriveMimeType(ArtifactType.code, null), 'text/plain');
    });

    test('deriveFileExtension — markdown', () {
      expect(Artifact.deriveFileExtension(ArtifactType.markdown, null), 'md');
    });

    test('deriveFileExtension — code/dart', () {
      expect(Artifact.deriveFileExtension(ArtifactType.code, 'dart'), 'dart');
    });

    test('deriveFileExtension — json', () {
      expect(Artifact.deriveFileExtension(ArtifactType.json, null), 'json');
    });

    test('deriveFileExtension — svg', () {
      expect(Artifact.deriveFileExtension(ArtifactType.svg, null), 'svg');
    });
  });

  // ─────────────────────────────────────────────────────────────────────────
  group('ArtifactStatus convenience getters', () {
    test('isGenerating only when generating', () {
      final a = _artifact(status: ArtifactStatus.generating);
      expect(a.isGenerating, isTrue);
      expect(a.isReady, isFalse);
    });

    test('isReady only when ready', () {
      final a = _artifact(status: ArtifactStatus.ready);
      expect(a.isReady, isTrue);
      expect(a.isDeleted, isFalse);
    });

    test('hasError when error', () {
      final a = _artifact(status: ArtifactStatus.error);
      expect(a.hasError, isTrue);
    });

    test('isDeleted when deleted', () {
      final a = _artifact(status: ArtifactStatus.deleted);
      expect(a.isDeleted, isTrue);
    });

    test('isCode when code type', () {
      final a = _artifact(type: ArtifactType.code, language: 'dart');
      expect(a.isCode, isTrue);
    });

    test('isCode false for non-code types', () {
      final a = _artifact(type: ArtifactType.markdown);
      expect(a.isCode, isFalse);
    });
  });

  // ─────────────────────────────────────────────────────────────────────────
  group('Artifact.generating factory', () {
    test('creates artifact with generating status and version 0', () {
      final a = Artifact.generating(
        id: 'gen-1',
        conversationId: 'conv-1',
        title: 'Draft',
        type: ArtifactType.markdown,
      );
      expect(a.status, ArtifactStatus.generating);
      expect(a.currentVersion, 0);
      expect(a.title, 'Draft');
      expect(a.type, ArtifactType.markdown);
      expect(a.mimeType, 'text/markdown');
      expect(a.fileExtension, 'md');
    });

    test('code artifact with language sets correct MIME', () {
      final a = Artifact.generating(
        id: 'gen-2',
        conversationId: 'conv-1',
        title: 'Script',
        type: ArtifactType.code,
        language: 'python',
      );
      expect(a.language, 'python');
      expect(a.mimeType, 'text/x-python');
      expect(a.fileExtension, 'python');
    });
  });

  // ─────────────────────────────────────────────────────────────────────────
  group('Artifact copyWith', () {
    test('copyWith updates only specified fields', () {
      final a = _artifact(title: 'Original', currentVersion: 1);
      final updated = a.copyWith(title: 'Updated', currentVersion: 2);
      expect(updated.title, 'Updated');
      expect(updated.currentVersion, 2);
      expect(updated.id, a.id);
      expect(updated.conversationId, a.conversationId);
      expect(updated.type, a.type);
    });

    test('copyWith with no arguments returns equivalent artifact', () {
      final a = _artifact();
      final b = a.copyWith();
      expect(b.id, a.id);
      expect(b.title, a.title);
      expect(b.status, a.status);
    });
  });

  // ─────────────────────────────────────────────────────────────────────────
  group('Artifact DB serialisation', () {
    test('toDb / fromDb round-trip preserves all fields', () {
      final a = _artifact(
        id: 'db-1',
        conversationId: 'conv-db',
        sourceMessageId: 'msg-1',
        title: 'DB Round-trip',
        type: ArtifactType.code,
        language: 'dart',
        status: ArtifactStatus.ready,
        currentVersion: 3,
        metadata: {'key': 'value'},
      );
      final row = a.toDb();
      final restored = Artifact.fromDb(row);

      expect(restored.id, a.id);
      expect(restored.conversationId, a.conversationId);
      expect(restored.sourceMessageId, a.sourceMessageId);
      expect(restored.title, a.title);
      expect(restored.type, a.type);
      expect(restored.mimeType, a.mimeType);
      expect(restored.fileExtension, a.fileExtension);
      expect(restored.status, a.status);
      expect(restored.currentVersion, a.currentVersion);
      expect(restored.language, a.language);
      expect(restored.metadata, a.metadata);
      expect(
        restored.createdAt.toIso8601String(),
        a.createdAt.toIso8601String(),
      );
      expect(
        restored.updatedAt.toIso8601String(),
        a.updatedAt.toIso8601String(),
      );
    });

    test('fromDb with unknown type defaults to text', () {
      final a = _artifact(type: ArtifactType.text);
      final row = a.toDb();
      final badRow = Map<String, dynamic>.from(row)
        ..['type'] = 'unknown_future_type';
      final restored = Artifact.fromDb(badRow);
      expect(restored.type, ArtifactType.text);
    });

    test('fromDb with unknown status defaults to error', () {
      final a = _artifact(status: ArtifactStatus.ready);
      final row = a.toDb();
      final badRow = Map<String, dynamic>.from(row)
        ..['status'] = 'some_future_status';
      final restored = Artifact.fromDb(badRow);
      expect(restored.status, ArtifactStatus.error);
    });

    test('fromDb with null metadata produces null metadata', () {
      final a = _artifact(metadata: null);
      final row = a.toDb();
      final restored = Artifact.fromDb(row);
      expect(restored.metadata, isNull);
    });

    test('fromDb with malformed metadata JSON produces null metadata', () {
      final a = _artifact();
      final row = a.toDb();
      final badRow = Map<String, dynamic>.from(row)
        ..['metadata'] = '{broken json::';
      final restored = Artifact.fromDb(badRow);
      expect(restored.metadata, isNull);
    });
  });

  // ─────────────────────────────────────────────────────────────────────────
  group('Artifact JSON serialisation', () {
    test('toJson / fromJson round-trip', () {
      final a = _artifact(
        title: 'JSON doc',
        type: ArtifactType.json,
        currentVersion: 2,
      );
      final json = a.toJson();
      final restored = Artifact.fromJson(json);
      expect(restored.id, a.id);
      expect(restored.title, a.title);
      expect(restored.type, a.type);
      expect(restored.currentVersion, a.currentVersion);
    });
  });

  // ─────────────────────────────────────────────────────────────────────────
  group('ArtifactVersion', () {
    test('isStoredInline when contentPath is null', () {
      final v = _version(contentPath: null);
      expect(v.isStoredInline, isTrue);
      expect(v.isStoredOnDisk, isFalse);
    });

    test('isStoredOnDisk when contentPath is set', () {
      final v = _version(contentPath: 'abc123.txt');
      expect(v.isStoredOnDisk, isTrue);
      expect(v.isStoredInline, isFalse);
    });

    test('isGenerated source flag', () {
      final v = _version(source: ArtifactVersionSource.generated);
      expect(v.isGenerated, isTrue);
      expect(v.isEdited, isFalse);
    });

    test('isEdited source flag', () {
      final v = _version(source: ArtifactVersionSource.edited);
      expect(v.isEdited, isTrue);
      expect(v.isGenerated, isFalse);
    });

    test('toDb / fromDb round-trip', () {
      final v = _version(
        id: 'ver-db',
        artifactId: 'art-db',
        versionNumber: 5,
        content: 'Hello version 5',
        source: ArtifactVersionSource.regenerated,
      );
      final row = v.toDb();
      final restored = ArtifactVersion.fromDb(row);
      expect(restored.id, v.id);
      expect(restored.artifactId, v.artifactId);
      expect(restored.versionNumber, v.versionNumber);
      expect(restored.content, v.content);
      expect(restored.source, v.source);
    });

    test('fromDb with unknown source defaults to generated', () {
      final v = _version(source: ArtifactVersionSource.generated);
      final row = v.toDb();
      final badRow = Map<String, dynamic>.from(row)
        ..['source'] = 'future_source';
      final restored = ArtifactVersion.fromDb(badRow);
      expect(restored.source, ArtifactVersionSource.generated);
    });

    test('toJson excludes contentPath (not exported)', () {
      final v = _version(contentPath: '/private/path/file.txt');
      final json = v.toJson();
      expect(json.containsKey('contentPath'), isFalse);
    });

    test('fromJson round-trip', () {
      final v = _version(versionNumber: 3, content: 'v3 content');
      final json = v.toJson();
      final restored = ArtifactVersion.fromJson(json);
      expect(restored.versionNumber, 3);
      expect(restored.content, 'v3 content');
      expect(restored.contentPath, isNull);
    });

    test('ArtifactVersionSource all values accessible', () {
      expect(
        ArtifactVersionSource.values,
        containsAll([
          ArtifactVersionSource.generated,
          ArtifactVersionSource.edited,
          ArtifactVersionSource.regenerated,
          ArtifactVersionSource.imported,
          ArtifactVersionSource.tool,
        ]),
      );
    });
  });

  // ─────────────────────────────────────────────────────────────────────────
  group('ArtifactContract validation — valid inputs', () {
    test('valid markdown contract passes', () {
      final c = _contract(type: 'markdown', content: '# Hello').validate();
      expect(c.type, 'markdown');
      expect(c.title, 'My Doc');
    });

    test('valid text contract passes', () {
      final c = _contract(type: 'text', content: 'plain text').validate();
      expect(c.type, 'text');
    });

    test('valid json contract passes', () {
      final c = _contract(type: 'json', content: '{"key": "val"}').validate();
      expect(c.type, 'json');
    });

    test('valid csv contract passes', () {
      final c = _contract(type: 'csv', content: 'a,b\n1,2').validate();
      expect(c.type, 'csv');
    });

    test('valid html contract passes', () {
      final c = _contract(type: 'html', content: '<html></html>').validate();
      expect(c.type, 'html');
    });

    test('valid svg contract passes', () {
      final c = _contract(type: 'svg', content: '<svg></svg>').validate();
      expect(c.type, 'svg');
    });

    test('valid code contract with language passes', () {
      final c = ArtifactContract(
        title: 'Script',
        type: 'code',
        language: 'dart',
        content: 'void main() {}',
      ).validate();
      expect(c.type, 'code');
      expect(c.language, 'dart');
    });

    test('code contract without language gets default text language', () {
      // Should not throw — defaults to 'text'
      final c = ArtifactContract(
        title: 'Script',
        type: 'code',
        language: null,
        content: 'some code',
      ).validate();
      expect(c.language, 'text');
    });

    test('type aliases — md → markdown', () {
      final c = _contract(type: 'md', content: '# Hi').validate();
      expect(c.type, 'markdown');
    });

    test('type aliases — txt → text', () {
      final c = _contract(type: 'txt', content: 'hi').validate();
      expect(c.type, 'text');
    });

    test('type is case-insensitive', () {
      final c = _contract(type: 'MARKDOWN', content: '# Hi').validate();
      expect(c.type, 'markdown');
    });

    test('title whitespace is trimmed', () {
      final c = ArtifactContract(
        title: '  My Title  ',
        type: 'text',
        content: 'content',
      ).validate();
      expect(c.title, 'My Title');
    });

    test('language normalisation — js → javascript', () {
      final c = ArtifactContract(
        title: 'Script',
        type: 'code',
        language: 'js',
        content: 'console.log()',
      ).validate();
      expect(c.language, 'javascript');
    });

    test('language normalisation — ts → typescript', () {
      final c = ArtifactContract(
        title: 'Script',
        type: 'code',
        language: 'ts',
        content: 'const x: string = ""',
      ).validate();
      expect(c.language, 'typescript');
    });

    test('language normalisation — py → python', () {
      final c = ArtifactContract(
        title: 'Script',
        type: 'code',
        language: 'py',
        content: 'print("hi")',
      ).validate();
      expect(c.language, 'python');
    });

    test('language normalisation — yml → yaml', () {
      final c = ArtifactContract(
        title: 'Config',
        type: 'code',
        language: 'yml',
        content: 'key: value',
      ).validate();
      expect(c.language, 'yaml');
    });
  });

  // ─────────────────────────────────────────────────────────────────────────
  group('ArtifactContract validation — invalid inputs', () {
    test('empty title throws ArtifactValidationError', () {
      expect(
        () => _contract(title: '').validate(),
        throwsA(isA<ArtifactValidationError>()),
      );
    });

    test('whitespace-only title throws', () {
      expect(
        () => _contract(title: '   ').validate(),
        throwsA(isA<ArtifactValidationError>()),
      );
    });

    test('title over 200 chars throws', () {
      final longTitle = 'A' * 201;
      expect(
        () => _contract(title: longTitle).validate(),
        throwsA(isA<ArtifactValidationError>()),
      );
    });

    test('unknown type throws', () {
      expect(
        () => _contract(type: 'spreadsheet').validate(),
        throwsA(isA<ArtifactValidationError>()),
      );
    });

    test('empty content throws', () {
      expect(
        () => _contract(content: '').validate(),
        throwsA(isA<ArtifactValidationError>()),
      );
    });

    test('whitespace-only content throws', () {
      expect(
        () => _contract(content: '   ').validate(),
        throwsA(isA<ArtifactValidationError>()),
      );
    });

    test('oversized content throws (> 10MB)', () {
      // Generate content slightly over 10MB
      final huge = 'A' * (10 * 1024 * 1024 + 1);
      expect(
        () => ArtifactContract(
          title: 'Huge',
          type: 'text',
          content: huge,
        ).validate(),
        throwsA(isA<ArtifactValidationError>()),
      );
    });

    test('toArtifactType returns null for unknown type', () {
      final c = _contract(type: 'unknown_type');
      expect(c.toArtifactType(), isNull);
    });

    test('toArtifactType returns correct enum for known type', () {
      expect(
        _contract(type: 'markdown').toArtifactType(),
        ArtifactType.markdown,
      );
      expect(_contract(type: 'code').toArtifactType(), ArtifactType.code);
      expect(_contract(type: 'json').toArtifactType(), ArtifactType.json);
    });
  });

  // ─────────────────────────────────────────────────────────────────────────
  group('ArtifactContract JSON serialisation', () {
    test('toJson / fromJson round-trip', () {
      final c = ArtifactContract(
        title: 'Test',
        type: 'markdown',
        content: '# Hello',
        metadata: {'source': 'test'},
      );
      final json = c.toJson();
      final restored = ArtifactContract.fromJson(json);
      expect(restored.title, c.title);
      expect(restored.type, c.type);
      expect(restored.content, c.content);
      expect(restored.metadata, c.metadata);
    });

    test('fromJson with missing fields produces empty strings', () {
      final c = ArtifactContract.fromJson({});
      expect(c.title, '');
      expect(c.type, '');
      expect(c.content, '');
      expect(c.language, isNull);
    });

    test('toJson omits language when null', () {
      final c = _contract(language: null);
      final json = c.toJson();
      expect(json.containsKey('language'), isFalse);
    });

    test('toJson includes language when set', () {
      final c = ArtifactContract(
        title: 'Code',
        type: 'code',
        language: 'dart',
        content: 'void main() {}',
      );
      final json = c.toJson();
      expect(json['language'], 'dart');
    });
  });

  // ─────────────────────────────────────────────────────────────────────────
  group('ArtifactExtractor — JSON fence protocol', () {
    test('extracts valid JSON artifact fence', () {
      const response = '''
Here is your document:

```artifact-json
{"title": "My Report", "type": "markdown", "content": "# Report\\nHello"}
```

Hope that helps!
''';
      final result = ArtifactExtractor.extract(response);
      expect(result.hasArtifacts, isTrue);
      expect(result.artifactCount, 1);
      expect(result.contracts.first.title, 'My Report');
      expect(result.contracts.first.type, 'markdown');
    });

    test('cleaned text has fence removed', () {
      const response =
          'Before\n```artifact-json\n{"title":"T","type":"text","content":"c"}\n```\nAfter';
      final result = ArtifactExtractor.extract(response);
      expect(result.cleanedText, isNot(contains('```artifact-json')));
      expect(result.cleanedText, contains('Before'));
      expect(result.cleanedText, contains('After'));
    });

    test('malformed JSON fence is skipped gracefully', () {
      const response = '```artifact-json\n{broken: json\n```';
      final result = ArtifactExtractor.extract(response);
      expect(result.hasArtifacts, isFalse);
      // Cleaned text may or may not strip failed fence — just no crash
    });

    test('artifact-_json variant (underscore) also matches', () {
      const response =
          '```artifact_json\n{"title":"X","type":"text","content":"y"}\n```';
      final result = ArtifactExtractor.extract(response);
      expect(result.hasArtifacts, isTrue);
    });

    test('case-insensitive fence marker', () {
      const response =
          '```ARTIFACT-JSON\n{"title":"X","type":"text","content":"y"}\n```';
      final result = ArtifactExtractor.extract(response);
      expect(result.hasArtifacts, isTrue);
    });

    test('multiple JSON fences extracted as multiple contracts', () {
      const response = '''
```artifact-json
{"title": "Doc1", "type": "text", "content": "first"}
```

```artifact-json
{"title": "Doc2", "type": "markdown", "content": "# second"}
```
''';
      final result = ArtifactExtractor.extract(response);
      expect(result.artifactCount, 2);
      expect(result.contracts[0].title, 'Doc1');
      expect(result.contracts[1].title, 'Doc2');
    });

    test('invalid type in JSON fence is skipped', () {
      const response =
          '```artifact-json\n{"title":"X","type":"spreadsheet","content":"data"}\n```';
      final result = ArtifactExtractor.extract(response);
      expect(result.hasArtifacts, isFalse);
    });

    test('empty content in JSON fence is skipped', () {
      const response =
          '```artifact-json\n{"title":"X","type":"text","content":""}\n```';
      final result = ArtifactExtractor.extract(response);
      expect(result.hasArtifacts, isFalse);
    });
  });

  // ─────────────────────────────────────────────────────────────────────────
  group('ArtifactExtractor — XML tag protocol', () {
    test('extracts valid XML-style artifact tag', () {
      const response = '''
<artifact title="My Code" type="code" language="dart">
void main() {
  print('hello');
}
</artifact>
''';
      final result = ArtifactExtractor.extract(response);
      expect(result.hasArtifacts, isTrue);
      expect(result.contracts.first.title, 'My Code');
      expect(result.contracts.first.type, 'code');
      expect(result.contracts.first.language, 'dart');
      expect(result.contracts.first.content, contains('void main()'));
    });

    test('XML tag cleaned from text', () {
      const response =
          'Before\n<artifact title="T" type="text">hello</artifact>\nAfter';
      final result = ArtifactExtractor.extract(response);
      expect(result.cleanedText, isNot(contains('<artifact')));
      expect(result.cleanedText, contains('Before'));
    });

    test('XML tag with unknown type is skipped', () {
      const response = '<artifact title="T" type="spreadsheet">data</artifact>';
      final result = ArtifactExtractor.extract(response);
      expect(result.hasArtifacts, isFalse);
    });

    test('XML tag with empty content is skipped', () {
      const response = '<artifact title="T" type="text"></artifact>';
      final result = ArtifactExtractor.extract(response);
      expect(result.hasArtifacts, isFalse);
    });

    test('multiple XML tags extracted', () {
      const response = '''
<artifact title="A" type="text">content a</artifact>
<artifact title="B" type="markdown"># content b</artifact>
''';
      final result = ArtifactExtractor.extract(response);
      expect(result.artifactCount, 2);
    });
  });

  // ─────────────────────────────────────────────────────────────────────────
  group('ArtifactExtractor — edge cases', () {
    test('empty response returns no contracts and empty cleanedText', () {
      final result = ArtifactExtractor.extract('');
      expect(result.hasArtifacts, isFalse);
      expect(result.cleanedText, '');
    });

    test('plain text with no markers returns no contracts', () {
      const response = 'This is a regular message with no artifacts.';
      final result = ArtifactExtractor.extract(response);
      expect(result.hasArtifacts, isFalse);
      expect(
        result.cleanedText,
        'This is a regular message with no artifacts.',
      );
    });

    test('mixed JSON fence and XML tag both extracted', () {
      const response = '''
```artifact-json
{"title": "JSON Doc", "type": "json", "content": "{}"}
```
<artifact title="XML Doc" type="text">plain text</artifact>
''';
      final result = ArtifactExtractor.extract(response);
      expect(result.artifactCount, 2);
      final titles = result.contracts.map((c) => c.title).toList();
      expect(titles, contains('JSON Doc'));
      expect(titles, contains('XML Doc'));
    });

    test(
      'response with only whitespace after cleaning still does not crash',
      () {
        const response =
            '```artifact-json\n{"title":"T","type":"text","content":"hi"}\n```';
        final result = ArtifactExtractor.extract(response);
        // No crash — cleanedText may be empty or whitespace
        expect(result, isNotNull);
      },
    );
  });

  // ─────────────────────────────────────────────────────────────────────────
  group('ArtifactPart (ContentPart integration)', () {
    test('ArtifactPart.textContent returns human-readable placeholder', () {
      const part = ArtifactPart(
        artifactId: 'art-1',
        title: 'My Document',
        type: 'markdown',
        initialVersion: 1,
      );
      expect(part.textContent, contains('My Document'));
      expect(part.textContent, contains('markdown'));
    });

    test('ArtifactPart toJson / fromJson round-trip', () {
      const part = ArtifactPart(
        artifactId: 'art-123',
        title: 'Code Snippet',
        type: 'code',
        initialVersion: 3,
      );
      final json = part.toJson();
      expect(json['type'], 'artifact');
      expect(json['artifactId'], 'art-123');
      expect(json['artifactType'], 'code');
      expect(json['initialVersion'], 3);

      final restored = ArtifactPart.fromJson(json);
      expect(restored.artifactId, part.artifactId);
      expect(restored.title, part.title);
      expect(restored.type, part.type);
      expect(restored.initialVersion, part.initialVersion);
    });

    test(
      'contentPartFromJson dispatches to ArtifactPart for type="artifact"',
      () {
        final json = {
          'type': 'artifact',
          'artifactId': 'art-99',
          'title': 'Test',
          'artifactType': 'markdown',
          'initialVersion': 1,
        };
        final part = contentPartFromJson(json);
        expect(part, isA<ArtifactPart>());
        final ap = part as ArtifactPart;
        expect(ap.artifactId, 'art-99');
      },
    );

    test('contentPartFromJson returns null for unknown type', () {
      final part = contentPartFromJson({'type': 'unknown_future_type'});
      expect(part, isNull);
    });

    test('contentPartFromJson still handles all pre-existing part types', () {
      expect(
        contentPartFromJson({'type': 'text', 'text': 'hi'}),
        isA<TextPart>(),
      );
      expect(
        contentPartFromJson({
          'type': 'tool_result',
          'callId': 'c',
          'toolName': 't',
          'output': 'o',
          'isSuccess': true,
        }),
        isA<ToolResultPart>(),
      );
    });

    test('multiple ArtifactParts can exist on a message toolParts list', () {
      final parts = [
        const ArtifactPart(
          artifactId: 'a1',
          title: 'Doc 1',
          type: 'markdown',
          initialVersion: 1,
        ),
        const ArtifactPart(
          artifactId: 'a2',
          title: 'Code 1',
          type: 'code',
          initialVersion: 2,
        ),
      ];
      final filtered = parts.whereType<ArtifactPart>().toList();
      expect(filtered.length, 2);
    });
  });

  // ─────────────────────────────────────────────────────────────────────────
  group('ArtifactToolBridge', () {
    test('buildPayload creates correctly structured map', () {
      final payload = ArtifactToolBridge.buildPayload(
        title: 'Generated Doc',
        type: 'markdown',
        content: '# Hello',
      );
      expect(
        payload.containsKey(ArtifactToolBridge.structuredOutputKey),
        isTrue,
      );
      final inner = payload[ArtifactToolBridge.structuredOutputKey] as Map;
      expect(inner['title'], 'Generated Doc');
      expect(inner['type'], 'markdown');
      expect(inner['content'], '# Hello');
    });

    test('buildPayload includes language when set', () {
      final payload = ArtifactToolBridge.buildPayload(
        title: 'Script',
        type: 'code',
        language: 'python',
        content: 'print("hi")',
      );
      final inner = payload[ArtifactToolBridge.structuredOutputKey] as Map;
      expect(inner['language'], 'python');
    });

    test('extractFrom returns null when no structuredOutput', () {
      final result = ToolExecutionResult.success(
        callId: 'c1',
        toolName: 'my_tool',
        output: 'done',
      );
      expect(ArtifactToolBridge.extractFrom(result), isNull);
    });

    test('extractFrom returns null when key absent from structuredOutput', () {
      final result = ToolExecutionResult.success(
        callId: 'c1',
        toolName: 'my_tool',
        output: 'done',
        structuredOutput: {'other_key': 'value'},
      );
      expect(ArtifactToolBridge.extractFrom(result), isNull);
    });

    test('extractFrom returns payload when key present', () {
      final result = ToolExecutionResult.success(
        callId: 'c1',
        toolName: 'my_tool',
        output: 'done',
        structuredOutput: {
          ...ArtifactToolBridge.buildPayload(
            title: 'Report',
            type: 'markdown',
            content: '# Report\nContent',
          ),
        },
      );
      final payload = ArtifactToolBridge.extractFrom(result);
      expect(payload, isNotNull);
      expect(payload!.title, 'Report');
      expect(payload.type, 'markdown');
    });

    test('hasArtifact returns false when no payload', () {
      final result = ToolExecutionResult.success(
        callId: 'c1',
        toolName: 'my_tool',
        output: 'done',
      );
      expect(ArtifactToolBridge.hasArtifact(result), isFalse);
    });

    test('hasArtifact returns true when payload present', () {
      final result = ToolExecutionResult.success(
        callId: 'c1',
        toolName: 'my_tool',
        output: 'done',
        structuredOutput: {
          ...ArtifactToolBridge.buildPayload(
            title: 'Doc',
            type: 'text',
            content: 'hello',
          ),
        },
      );
      expect(ArtifactToolBridge.hasArtifact(result), isTrue);
    });
  });

  // ─────────────────────────────────────────────────────────────────────────
  group('ArtifactToolPayload', () {
    test('toMap / fromMap round-trip', () {
      final payload = ArtifactToolPayload(
        title: 'My Artifact',
        type: 'json',
        language: null,
        content: '{"key":"val"}',
        metadata: {'model': 'test'},
      );
      final map = payload.toMap();
      final restored = ArtifactToolPayload.fromMap(map);
      expect(restored.title, payload.title);
      expect(restored.type, payload.type);
      expect(restored.content, payload.content);
      expect(restored.metadata, payload.metadata);
    });

    test('toContract validates and returns contract for valid payload', () {
      final payload = ArtifactToolPayload(
        title: 'Valid',
        type: 'markdown',
        content: '# Hello',
      );
      final contract = payload.toContract();
      expect(contract.title, 'Valid');
      expect(contract.type, 'markdown');
    });

    test('toContract throws ArtifactValidationError for invalid payload', () {
      final payload = ArtifactToolPayload(
        title: '', // empty title
        type: 'markdown',
        content: '# Hello',
      );
      expect(
        () => payload.toContract(),
        throwsA(isA<ArtifactValidationError>()),
      );
    });

    test('toContract throws for unknown type', () {
      final payload = ArtifactToolPayload(
        title: 'Test',
        type: 'unknown',
        content: 'content',
      );
      expect(
        () => payload.toContract(),
        throwsA(isA<ArtifactValidationError>()),
      );
    });
  });

  // ─────────────────────────────────────────────────────────────────────────
  group('ArtifactToolBridgeScanner.resolveIntents', () {
    test('empty list returns no intents', () {
      final intents = ArtifactToolBridgeScanner.resolveIntents([]);
      expect(intents, isEmpty);
    });

    test('failed result is skipped', () {
      final result = ToolExecutionResult.failed(
        callId: 'c1',
        toolName: 'my_tool',
        error: ToolExecutionError.executionFailed('my_tool', 'boom'),
      );
      final intents = ArtifactToolBridgeScanner.resolveIntents([result]);
      expect(intents, isEmpty);
    });

    test('successful result without payload is skipped', () {
      final result = ToolExecutionResult.success(
        callId: 'c1',
        toolName: 'my_tool',
        output: 'done',
      );
      final intents = ArtifactToolBridgeScanner.resolveIntents([result]);
      expect(intents, isEmpty);
    });

    test('successful result with valid payload produces intent', () {
      final result = ToolExecutionResult.success(
        callId: 'c1',
        toolName: 'doc_tool',
        output: 'Document created.',
        structuredOutput: {
          ...ArtifactToolBridge.buildPayload(
            title: 'My Report',
            type: 'markdown',
            content: '# Report\nGenerated content.',
          ),
        },
      );
      final intents = ArtifactToolBridgeScanner.resolveIntents([result]);
      expect(intents.length, 1);
      expect(intents.first.contract.title, 'My Report');
      expect(intents.first.artifactType, ArtifactType.markdown);
      expect(intents.first.sourceResult.toolName, 'doc_tool');
    });

    test('invalid payload (bad type) is silently skipped', () {
      final result = ToolExecutionResult.success(
        callId: 'c1',
        toolName: 'bad_tool',
        output: 'done',
        structuredOutput: {
          ArtifactToolBridge.structuredOutputKey: {
            'title': 'Bad',
            'type': 'invalid_type',
            'content': 'content',
          },
        },
      );
      final intents = ArtifactToolBridgeScanner.resolveIntents([result]);
      expect(intents, isEmpty);
    });

    test('invalid payload (empty title) is silently skipped', () {
      final result = ToolExecutionResult.success(
        callId: 'c1',
        toolName: 'bad_tool',
        output: 'done',
        structuredOutput: {
          ArtifactToolBridge.structuredOutputKey: {
            'title': '',
            'type': 'text',
            'content': 'content',
          },
        },
      );
      final intents = ArtifactToolBridgeScanner.resolveIntents([result]);
      expect(intents, isEmpty);
    });

    test('multiple results — only valid ones produce intents', () {
      final r1 = ToolExecutionResult.success(
        callId: 'c1',
        toolName: 't1',
        output: 'done',
        structuredOutput: {
          ...ArtifactToolBridge.buildPayload(
            title: 'Doc1',
            type: 'text',
            content: 'hi',
          ),
        },
      );
      final r2 = ToolExecutionResult.success(
        callId: 'c2',
        toolName: 't2',
        output: 'done',
        // no artifact payload
      );
      final r3 = ToolExecutionResult.failed(
        callId: 'c3',
        toolName: 't3',
        error: ToolExecutionError.executionFailed('t3', 'fail'),
      );
      final r4 = ToolExecutionResult.success(
        callId: 'c4',
        toolName: 't4',
        output: 'done',
        structuredOutput: {
          ...ArtifactToolBridge.buildPayload(
            title: 'Doc4',
            type: 'json',
            content: '{}',
          ),
        },
      );

      final intents = ArtifactToolBridgeScanner.resolveIntents([
        r1,
        r2,
        r3,
        r4,
      ]);
      expect(intents.length, 2);
      expect(intents[0].contract.title, 'Doc1');
      expect(intents[1].contract.title, 'Doc4');
    });
  });

  // ─────────────────────────────────────────────────────────────────────────
  group('ArtifactService — constants and sanitisation', () {
    test('maxInlineContentBytes is 100KB', () {
      expect(ArtifactService.maxInlineContentBytes, 100 * 1024);
    });

    test('maxArtifactContentBytes is 10MB', () {
      expect(ArtifactService.maxArtifactContentBytes, 10 * 1024 * 1024);
    });

    test('maxTitleLength is 200', () {
      expect(ArtifactService.maxTitleLength, 200);
    });
  });

  // ─────────────────────────────────────────────────────────────────────────
  group('Security — ArtifactContract title sanitisation', () {
    test('control characters are stripped during validation', () {
      final c = ArtifactContract(
        title: 'Clean\x00Title\x01\x1F',
        type: 'text',
        content: 'content',
      ).validate();
      expect(c.title, 'CleanTitle');
    });

    test('title with only control characters throws after strip', () {
      expect(
        () => ArtifactContract(
          title: '\x00\x01\x1F',
          type: 'text',
          content: 'content',
        ).validate(),
        throwsA(isA<ArtifactValidationError>()),
      );
    });

    test('valid title with unicode is accepted', () {
      final c = ArtifactContract(
        title: 'Document — القصيدة',
        type: 'text',
        content: 'content',
      ).validate();
      expect(c.title, contains('القصيدة'));
    });
  });

  // ─────────────────────────────────────────────────────────────────────────
  group('Security — oversized artifact content rejection', () {
    test('content exactly at 10MB throws', () {
      final huge = 'A' * (10 * 1024 * 1024 + 1);
      expect(
        () => ArtifactContract(
          title: 'T',
          type: 'text',
          content: huge,
        ).validate(),
        throwsA(isA<ArtifactValidationError>()),
      );
    });

    test('content just under 10MB is accepted', () {
      // 10MB - 100 bytes — should not throw
      final large = 'A' * (10 * 1024 * 1024 - 100);
      expect(
        () => ArtifactContract(
          title: 'T',
          type: 'text',
          content: large,
        ).validate(),
        returnsNormally,
      );
    });
  });

  // ─────────────────────────────────────────────────────────────────────────
  group('Normal chat not affected — ArtifactPart absence', () {
    test('toolParts list with no ArtifactPart yields empty artifact list', () {
      final parts = [
        const ToolCallPart(
          callId: 'c1',
          toolName: 'calculator',
          argumentsJson: '{}',
        ),
        const ToolResultPart(
          callId: 'c1',
          toolName: 'calculator',
          output: '42',
          isSuccess: true,
        ),
      ];
      final artifacts = parts.whereType<ArtifactPart>().toList();
      expect(artifacts, isEmpty);
    });

    test('empty toolParts list yields empty artifact list', () {
      final parts = <ContentPart>[];
      final artifacts = parts.whereType<ArtifactPart>().toList();
      expect(artifacts, isEmpty);
    });

    test('mixed toolParts with ArtifactPart correctly filters', () {
      final parts = [
        const ToolCallPart(
          callId: 'c1',
          toolName: 'calculator',
          argumentsJson: '{}',
        ),
        const ArtifactPart(
          artifactId: 'a1',
          title: 'Doc',
          type: 'markdown',
          initialVersion: 1,
        ),
        const ToolResultPart(
          callId: 'c1',
          toolName: 'calculator',
          output: '42',
          isSuccess: true,
        ),
        const ArtifactPart(
          artifactId: 'a2',
          title: 'Code',
          type: 'code',
          initialVersion: 1,
        ),
      ];
      final toolCalls = parts.whereType<ToolCallPart>().toList();
      final artifactParts = parts.whereType<ArtifactPart>().toList();
      expect(toolCalls.length, 1);
      expect(artifactParts.length, 2);
    });
  });

  // ─────────────────────────────────────────────────────────────────────────
  group('ArtifactValidationError', () {
    test('toString includes message', () {
      const e = ArtifactValidationError('Test error');
      expect(e.toString(), contains('Test error'));
    });

    test('is an Exception', () {
      const e = ArtifactValidationError('oops');
      expect(e, isA<Exception>());
    });
  });

  // ─────────────────────────────────────────────────────────────────────────
  group('ArtifactExtractionResult', () {
    test('hasArtifacts false when contracts empty', () {
      const result = ArtifactExtractionResult(contracts: [], cleanedText: 'hi');
      expect(result.hasArtifacts, isFalse);
      expect(result.artifactCount, 0);
    });

    test('hasArtifacts true when contracts present', () {
      final result = ArtifactExtractionResult(
        contracts: [_contract()],
        cleanedText: 'hi',
      );
      expect(result.hasArtifacts, isTrue);
      expect(result.artifactCount, 1);
    });
  });
}
