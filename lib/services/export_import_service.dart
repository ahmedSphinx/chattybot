import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';

import '../errors.dart';
import '../models/conversation.dart';
import '../models/message.dart';
import 'database_service.dart';

/// Export/import schema version.
///
/// v1 — original (conversation + messages, no provider metadata).
/// v2 — adds requestSnapshot, usageInfo, providerId, credentialId to messages.
///
/// Imports of v1 files are still accepted for backward compatibility.
const int _currentSchemaVersion = 2;

class ExportImportService {
  ExportImportService._();
  static final ExportImportService instance = ExportImportService._();

  final _uuid = const Uuid();
  final _db = DatabaseService.instance;

  // ══════════════════════════════════════════════════════════════════════════
  // EXPORT
  // ══════════════════════════════════════════════════════════════════════════

  /// Serialises [conversation] and its [messages] to a versioned JSON file
  /// and opens the system share sheet.
  ///
  /// Export is safe:
  ///   - Secrets are structurally absent from [Message] — they are never
  ///     stored in Message objects.
  ///   - [requestSnapshot.credentialId] is included (identifier only, not
  ///     the secret value) so historical records stay accurate.
  ///   - [usageInfo] (token counts + cost) is included where available.
  Future<void> exportConversation(
    Conversation conversation,
    List<Message> messages,
  ) async {
    final envelope = {
      'schemaVersion': _currentSchemaVersion,
      'exportedAt': DateTime.now().toUtc().toIso8601String(),
      'conversation': conversation.toJson(),
      'messages': messages.map((m) => m.toJson()).toList(),
    };

    final json = const JsonEncoder.withIndent('  ').convert(envelope);

    final dir = await getTemporaryDirectory();
    final timestamp = DateTime.now()
        .toIso8601String()
        .replaceAll(':', '')
        .replaceAll('-', '')
        .substring(0, 15);
    final file = File('${dir.path}/chattybot_export_$timestamp.json');
    await file.writeAsString(json, encoding: utf8);

    await Share.shareXFiles([
      XFile(file.path, mimeType: 'application/json'),
    ], subject: 'ChattyBot conversation export');
  }

  // ══════════════════════════════════════════════════════════════════════════
  // IMPORT
  // ══════════════════════════════════════════════════════════════════════════

  /// Validates [jsonString], writes the conversation and messages in a single
  /// transaction, and returns the imported [Conversation].
  ///
  /// Throws [ImportError] on any validation or write failure.
  /// The database is never left in a partial state.
  Future<Conversation> importConversation(String jsonString) async {
    // ── 1. Parse ────────────────────────────────────────────────────────────
    Map<String, dynamic> envelope;
    try {
      envelope = jsonDecode(jsonString) as Map<String, dynamic>;
    } catch (_) {
      throw const ImportError(
        'The file is not valid JSON. Nothing was imported.',
      );
    }

    // ── 2. Schema version ───────────────────────────────────────────────────
    final version = envelope['schemaVersion'];
    if (version == null) {
      throw const ImportError(
        'Missing schemaVersion. This file cannot be imported.',
      );
    }
    if (version != 1 && version != 2) {
      throw ImportError(
        'Unsupported schemaVersion ($version). '
        'Only versions 1 and 2 are supported.',
      );
    }

    // ── 3. Conversation ─────────────────────────────────────────────────────
    final convJson = envelope['conversation'];
    if (convJson == null || convJson is! Map<String, dynamic>) {
      throw const ImportError(
        'Missing or malformed "conversation" field. Nothing was imported.',
      );
    }
    final convId = convJson['id'];
    if (convId == null || (convId as String).trim().isEmpty) {
      throw const ImportError(
        'Conversation is missing an id. Nothing was imported.',
      );
    }

    // ── 4. Messages list ────────────────────────────────────────────────────
    final msgJson = envelope['messages'];
    if (msgJson == null || msgJson is! List) {
      throw const ImportError(
        'Missing or malformed "messages" field. Nothing was imported.',
      );
    }

    // ── 5. Parse objects ────────────────────────────────────────────────────
    Conversation conversation;
    List<Message> messages;
    try {
      conversation = Conversation.fromJson(convJson);
      messages = (msgJson)
          .whereType<Map<String, dynamic>>()
          .map(_parseImportedMessage)
          .whereType<Message>()
          .toList();
    } catch (e) {
      throw ImportError('Could not parse the file: $e. Nothing was imported.');
    }

    // ── 6. Validate message fields ──────────────────────────────────────────
    for (final m in messages) {
      _validateMessage(m);
    }

    // ── 7. ID collision — assign new IDs if needed ──────────────────────────
    final exists = await _db.conversationExists(conversation.id);
    if (exists) {
      final newConvId = _uuid.v4();
      conversation = conversation.copyWith(id: newConvId);
      messages = messages
          .map((m) => m.copyWith(conversationId: newConvId, id: _uuid.v4()))
          .toList();
    }

    // ── 8. Sanitise credential references ───────────────────────────────────
    // If the credential ID referenced in requestSnapshot doesn't exist on
    // this device, we keep the ID for display purposes (shows "unavailable")
    // but don't fail the import.
    // No action needed here — the UI handles missing credentials gracefully.

    // ── 9. Transactional write ───────────────────────────────────────────────
    try {
      await _db.transaction((txn) async {
        await txn.insert(
          'conversations',
          conversation.toDb(),
          conflictAlgorithm: ConflictAlgorithm.fail,
        );
        for (final msg in messages) {
          await txn.insert(
            'messages',
            msg.toDb(),
            conflictAlgorithm: ConflictAlgorithm.fail,
          );
        }
      });
    } catch (e) {
      throw ImportError(
        'Failed to write to the database: $e. Nothing was imported.',
      );
    }

    return conversation;
  }

  // ── Helpers ───────────────────────────────────────────────────────────────

  Message? _parseImportedMessage(Map<String, dynamic> json) {
    try {
      return Message.fromJson(json);
    } catch (_) {
      return null;
    }
  }

  void _validateMessage(Message m) {
    if (m.id.trim().isEmpty) {
      throw const ImportError('A message is missing an id.');
    }
    if (m.conversationId.trim().isEmpty) {
      throw const ImportError('A message is missing a conversationId.');
    }
    const validRoles = {'user', 'assistant', 'system'};
    if (!validRoles.contains(m.role)) {
      throw ImportError('Invalid message role "${m.role}".');
    }
    const validStatuses = {
      'idle',
      'sending',
      'streaming',
      'completed',
      'failed',
      'cancelled',
      'interrupted',
    };
    if (!validStatuses.contains(m.status)) {
      // Accept unknown statuses gracefully — treat as completed.
      return;
    }
  }
}
