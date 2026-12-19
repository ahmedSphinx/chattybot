import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart';
import 'package:sqflite/sqflite.dart';

import '../models/attachment.dart';
import '../models/conversation.dart';
import '../models/credential.dart';
import '../models/message.dart';
import '../models/content_part.dart';
import '../models/model_info.dart';
import '../models/provider_definition.dart';
import '../models/source.dart';

class DatabaseService {
  DatabaseService._();
  static final DatabaseService instance = DatabaseService._();

  Database? _db;

  /// Bump this when the schema changes.
  /// v1 — original (conversations + messages).
  /// v2 — adds providers, credentials_metadata, models, recent_models tables
  ///       and extends messages with providerId, credentialId,
  ///       requestSnapshot, usageInfo columns.
  /// v3 — adds systemPrompt column to conversations (Phase 0).
  /// v4 — adds attachments table + attachmentIds column on messages (Phase 2).
  /// v5 — adds toolCallsJson + sourcesJson columns on messages (Phase 3B).
  /// v6 — adds artifacts + artifact_versions tables (Phase 4).
  /// v7 — adds projects, project_files, project_artifacts, memories tables
  ///       + projectId nullable FK column on conversations (Phase 5).
  /// v8 — adds agent_tasks + agent_steps tables (Phase 7).
  /// v9 — adds mcp_servers, connector_definitions, oauth_tokens tables (Phase 8).
  static const int _targetVersion = 9;
  static const String _dbName = 'chattybot.db';

  // ── Public init ───────────────────────────────────────────────────────────

  Future<void> init() async {
    if (_db != null) return;

    final dbPath = await getDatabasesPath();
    final path = join(dbPath, _dbName);

    _db = await openDatabase(
      path,
      version: _targetVersion,
      onCreate: _onCreate,
      onUpgrade: _onUpgrade,
      onConfigure: (db) async {
        await db.execute('PRAGMA foreign_keys = ON');
      },
    );

    debugPrint('DatabaseService: initialized at $path (v$_targetVersion)');
  }

  Database get _database {
    assert(_db != null, 'DatabaseService.init() must be called before use.');
    return _db!;
  }

  // ── Schema creation (fresh install) ───────────────────────────────────────

  Future<void> _onCreate(Database db, int version) async {
    await _createV1Tables(db);
    await _createV2Tables(db);
    await _createV3to6Tables(db);
    await _createV7Tables(db);
    await _createV8Tables(db);
    await _createV9Tables(db);
    debugPrint('DatabaseService: schema created at v$version');
  }

  Future<void> _createV1Tables(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS conversations (
        id           TEXT PRIMARY KEY,
        title        TEXT,
        createdAt    TEXT NOT NULL,
        updatedAt    TEXT NOT NULL,
        systemPrompt TEXT
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS messages (
        id               TEXT PRIMARY KEY,
        conversationId   TEXT NOT NULL,
        role             TEXT NOT NULL,
        content          TEXT NOT NULL,
        status           TEXT NOT NULL,
        createdAt        TEXT NOT NULL,
        modelIdSnapshot  TEXT,
        paramsSnapshot   TEXT,
        attachmentIds    TEXT,
        toolCallsJson    TEXT,
        sourcesJson      TEXT,
        FOREIGN KEY (conversationId) REFERENCES conversations(id)
      )
    ''');

    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_messages_conversation ON messages(conversationId)',
    );
  }

  Future<void> _createV2Tables(Database db) async {
    // Extend messages with new nullable columns.
    await _addColumnIfMissing(db, 'messages', 'providerId', 'TEXT');
    await _addColumnIfMissing(db, 'messages', 'credentialId', 'TEXT');
    await _addColumnIfMissing(db, 'messages', 'requestSnapshot', 'TEXT');
    await _addColumnIfMissing(db, 'messages', 'usageInfo', 'TEXT');

    // Provider registry.
    await db.execute('''
      CREATE TABLE IF NOT EXISTS providers (
        id                    TEXT PRIMARY KEY,
        displayName           TEXT NOT NULL,
        type                  TEXT NOT NULL,
        baseUrl               TEXT NOT NULL,
        authType              TEXT NOT NULL,
        supportsModelDiscovery INTEGER NOT NULL DEFAULT 1,
        supportsManualModels  INTEGER NOT NULL DEFAULT 0,
        isUserDefined         INTEGER NOT NULL DEFAULT 0,
        isEnabled             INTEGER NOT NULL DEFAULT 1
      )
    ''');

    // Credential metadata — secrets NEVER stored here.
    await db.execute('''
      CREATE TABLE IF NOT EXISTS credentials_metadata (
        credentialId   TEXT PRIMARY KEY,
        providerId     TEXT NOT NULL,
        displayName    TEXT NOT NULL,
        credentialType TEXT NOT NULL,
        createdAt      TEXT NOT NULL,
        lastUsedAt     TEXT,
        isEnabled      INTEGER NOT NULL DEFAULT 1,
        isDefault      INTEGER NOT NULL DEFAULT 0,
        FOREIGN KEY (providerId) REFERENCES providers(id)
      )
    ''');

    await db.execute('''
      CREATE INDEX IF NOT EXISTS idx_credentials_provider
        ON credentials_metadata(providerId)
    ''');

    // Per-provider model catalog.
    await db.execute('''
      CREATE TABLE IF NOT EXISTS models (
        providerId        TEXT NOT NULL,
        modelId           TEXT NOT NULL,
        displayName       TEXT NOT NULL,
        contextWindow     INTEGER,
        inputPricePer1M   REAL,
        outputPricePer1M  REAL,
        capabilities      TEXT,
        discoverySource   TEXT NOT NULL DEFAULT 'dynamic',
        lastDiscoveredAt  TEXT,
        lastVerifiedAt    TEXT,
        availability      TEXT NOT NULL DEFAULT 'available',
        isFavorite        INTEGER NOT NULL DEFAULT 0,
        rawMetadata       TEXT,
        PRIMARY KEY (providerId, modelId),
        FOREIGN KEY (providerId) REFERENCES providers(id)
      )
    ''');

    await db.execute('''
      CREATE INDEX IF NOT EXISTS idx_models_provider ON models(providerId)
    ''');

    // Recent model selections (most-recently-used list).
    await db.execute('''
      CREATE TABLE IF NOT EXISTS recent_models (
        id         INTEGER PRIMARY KEY AUTOINCREMENT,
        providerId TEXT NOT NULL,
        modelId    TEXT NOT NULL,
        usedAt     TEXT NOT NULL,
        UNIQUE(providerId, modelId)
      )
    ''');

    // Attachment records — created in v4 but defined here so fresh installs
    // at v4+ get the table from _onCreate without needing the migration path.
    await db.execute('''
      CREATE TABLE IF NOT EXISTS attachments (
        id            TEXT PRIMARY KEY,
        fileName      TEXT NOT NULL,
        mimeType      TEXT NOT NULL,
        type          TEXT NOT NULL,
        source        TEXT NOT NULL,
        createdAt     TEXT NOT NULL,
        fileSizeBytes INTEGER,
        imageWidth    INTEGER,
        imageHeight   INTEGER,
        stablePath    TEXT,
        extractedText TEXT,
        isScannedPdf  INTEGER NOT NULL DEFAULT 0,
        status        TEXT NOT NULL DEFAULT 'ready',
        errorMessage  TEXT
      )
    ''');
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_attachments_id ON attachments(id)',
    );
  }

  // ── Migrations ────────────────────────────────────────────────────────────

  Future<void> _onUpgrade(Database db, int oldVersion, int newVersion) async {
    debugPrint('DatabaseService: migrating v$oldVersion → v$newVersion');
    for (var v = oldVersion + 1; v <= newVersion; v++) {
      await _applyMigration(db, v);
    }
  }

  Future<void> _applyMigration(Database db, int toVersion) async {
    switch (toVersion) {
      case 2:
        await _migrateToV2(db);
      case 3:
        await _migrateToV3(db);
      case 4:
        await _migrateToV4(db);
      case 5:
        await _migrateToV5(db);
      case 6:
        await _migrateToV6(db);
      case 7:
        await _migrateToV7(db);
      case 8:
        await _migrateToV8(db);
      case 9:
        await _migrateToV9(db);
      default:
        debugPrint('DatabaseService: no migration defined for v$toVersion');
    }
  }

  Future<void> _migrateToV2(Database db) async {
    debugPrint('DatabaseService: applying v2 migration…');

    // 1. Create new tables / extend existing ones.
    await _createV2Tables(db);

    // 2. Seed the built-in OpenRouter provider so legacy messages remain
    //    associated with a valid provider record.
    await db.insert('providers', {
      'id': 'openrouter',
      'displayName': 'OpenRouter',
      'type': 'gateway',
      'baseUrl': 'https://openrouter.ai/api/v1',
      'authType': 'apiKey',
      'supportsModelDiscovery': 1,
      'supportsManualModels': 0,
      'isUserDefined': 0,
      'isEnabled': 1,
    }, conflictAlgorithm: ConflictAlgorithm.ignore);

    // 3. Back-fill providerId = 'openrouter' for existing assistant messages
    //    whose modelIdSnapshot contains a slash (OpenRouter model-ID format).
    //    This heuristic is intentionally limited to this one migration step.
    await db.execute('''
      UPDATE messages
      SET providerId = 'openrouter'
      WHERE role      = 'assistant'
        AND providerId  IS NULL
        AND modelIdSnapshot IS NOT NULL
        AND modelIdSnapshot LIKE '%/%'
    ''');

    debugPrint('DatabaseService: v2 migration complete');
  }

  Future<void> _migrateToV3(Database db) async {
    debugPrint('DatabaseService: applying v3 migration…');
    // Add systemPrompt column to conversations (nullable, default NULL).
    await _addColumnIfMissing(db, 'conversations', 'systemPrompt', 'TEXT');
    debugPrint('DatabaseService: v3 migration complete');
  }

  Future<void> _migrateToV4(Database db) async {
    debugPrint('DatabaseService: applying v4 migration…');
    // Add attachmentIds column to messages (JSON array of attachment IDs).
    await _addColumnIfMissing(db, 'messages', 'attachmentIds', 'TEXT');
    // Create attachments table.
    await db.execute('''
      CREATE TABLE IF NOT EXISTS attachments (
        id            TEXT PRIMARY KEY,
        fileName      TEXT NOT NULL,
        mimeType      TEXT NOT NULL,
        type          TEXT NOT NULL,
        source        TEXT NOT NULL,
        createdAt     TEXT NOT NULL,
        fileSizeBytes INTEGER,
        imageWidth    INTEGER,
        imageHeight   INTEGER,
        stablePath    TEXT,
        extractedText TEXT,
        isScannedPdf  INTEGER NOT NULL DEFAULT 0,
        status        TEXT NOT NULL DEFAULT 'ready',
        errorMessage  TEXT
      )
    ''');
    // Index for bulk-lookup by id list.
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_attachments_id ON attachments(id)',
    );
    debugPrint('DatabaseService: v4 migration complete');
  }

  Future<void> _migrateToV5(Database db) async {
    debugPrint('DatabaseService: applying v5 migration…');
    // Phase 3B: tool call/result parts embedded in messages.
    await _addColumnIfMissing(db, 'messages', 'toolCallsJson', 'TEXT');
    // Phase 3B: web search sources + citations embedded in messages.
    await _addColumnIfMissing(db, 'messages', 'sourcesJson', 'TEXT');
    debugPrint('DatabaseService: v5 migration complete');
  }

  Future<void> _migrateToV6(Database db) async {
    debugPrint('DatabaseService: applying v6 migration…');

    // Phase 4: artifacts table.
    await db.execute('''
      CREATE TABLE IF NOT EXISTS artifacts (
        id               TEXT PRIMARY KEY,
        conversationId   TEXT NOT NULL,
        sourceMessageId  TEXT,
        title            TEXT NOT NULL,
        type             TEXT NOT NULL,
        mimeType         TEXT NOT NULL,
        fileExtension    TEXT NOT NULL,
        status           TEXT NOT NULL,
        currentVersion   INTEGER NOT NULL DEFAULT 0,
        language         TEXT,
        metadata         TEXT,
        createdAt        TEXT NOT NULL,
        updatedAt        TEXT NOT NULL,
        errorMessage     TEXT,
        FOREIGN KEY (conversationId) REFERENCES conversations(id)
      )
    ''');

    await db.execute('''
      CREATE INDEX IF NOT EXISTS idx_artifacts_conversation
        ON artifacts(conversationId)
    ''');

    // Phase 4: artifact versions table.
    await db.execute('''
      CREATE TABLE IF NOT EXISTS artifact_versions (
        id            TEXT PRIMARY KEY,
        artifactId    TEXT NOT NULL,
        versionNumber INTEGER NOT NULL,
        content       TEXT NOT NULL,
        contentPath   TEXT,
        source        TEXT NOT NULL,
        createdAt     TEXT NOT NULL,
        metadata      TEXT,
        FOREIGN KEY (artifactId) REFERENCES artifacts(id),
        UNIQUE(artifactId, versionNumber)
      )
    ''');

    await db.execute('''
      CREATE INDEX IF NOT EXISTS idx_artifact_versions_artifact
        ON artifact_versions(artifactId)
    ''');

    debugPrint('DatabaseService: v6 migration complete');
  }

  /// Creates tables added in versions 3-6 (for fresh installs at v6).
  Future<void> _createV3to6Tables(Database db) async {
    // v3: systemPrompt already in _createV1Tables for fresh installs at v6+
    // v4: attachments already in _createV2Tables for fresh installs at v6+
    // v5: tool columns already in _createV1Tables for fresh installs at v6+

    // v6: artifacts and artifact_versions
    await db.execute('''
      CREATE TABLE IF NOT EXISTS artifacts (
        id               TEXT PRIMARY KEY,
        conversationId   TEXT NOT NULL,
        sourceMessageId  TEXT,
        title            TEXT NOT NULL,
        type             TEXT NOT NULL,
        mimeType         TEXT NOT NULL,
        fileExtension    TEXT NOT NULL,
        status           TEXT NOT NULL,
        currentVersion   INTEGER NOT NULL DEFAULT 0,
        language         TEXT,
        metadata         TEXT,
        createdAt        TEXT NOT NULL,
        updatedAt        TEXT NOT NULL,
        errorMessage     TEXT,
        FOREIGN KEY (conversationId) REFERENCES conversations(id)
      )
    ''');

    await db.execute('''
      CREATE INDEX IF NOT EXISTS idx_artifacts_conversation
        ON artifacts(conversationId)
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS artifact_versions (
        id            TEXT PRIMARY KEY,
        artifactId    TEXT NOT NULL,
        versionNumber INTEGER NOT NULL,
        content       TEXT NOT NULL,
        contentPath   TEXT,
        source        TEXT NOT NULL,
        createdAt     TEXT NOT NULL,
        metadata      TEXT,
        FOREIGN KEY (artifactId) REFERENCES artifacts(id),
        UNIQUE(artifactId, versionNumber)
      )
    ''');

    await db.execute('''
      CREATE INDEX IF NOT EXISTS idx_artifact_versions_artifact
        ON artifact_versions(artifactId)
    ''');
  }

  // ── V7 — Phase 5: Projects + Memory ──────────────────────────────────────

  Future<void> _migrateToV7(Database db) async {
    debugPrint('DatabaseService: applying v7 migration…');
    // Add nullable projectId FK column to conversations.
    await _addColumnIfMissing(db, 'conversations', 'projectId', 'TEXT');
    // Create Phase 5 tables.
    await _createV7Tables(db);
    debugPrint('DatabaseService: v7 migration complete');
  }

  /// Creates Phase 5 tables (for fresh installs and v7 migration).
  Future<void> _createV7Tables(Database db) async {
    // Also add projectId to conversations for fresh installs at v7+.
    await _addColumnIfMissing(db, 'conversations', 'projectId', 'TEXT');

    // ── projects ──────────────────────────────────────────────────────────
    await db.execute('''
      CREATE TABLE IF NOT EXISTS projects (
        id           TEXT PRIMARY KEY,
        name         TEXT NOT NULL,
        description  TEXT,
        instructions TEXT,
        status       TEXT NOT NULL DEFAULT 'active',
        createdAt    TEXT NOT NULL,
        updatedAt    TEXT NOT NULL,
        metadata     TEXT
      )
    ''');

    await db.execute('''
      CREATE INDEX IF NOT EXISTS idx_projects_status ON projects(status)
    ''');

    // ── project_files (project ↔ attachment relationship) ─────────────────
    // Removing a row here does NOT delete the underlying attachment.
    await db.execute('''
      CREATE TABLE IF NOT EXISTS project_files (
        projectId    TEXT NOT NULL,
        attachmentId TEXT NOT NULL,
        addedAt      TEXT NOT NULL,
        label        TEXT,
        PRIMARY KEY (projectId, attachmentId),
        FOREIGN KEY (projectId)    REFERENCES projects(id),
        FOREIGN KEY (attachmentId) REFERENCES attachments(id)
      )
    ''');

    await db.execute('''
      CREATE INDEX IF NOT EXISTS idx_project_files_project
        ON project_files(projectId)
    ''');

    // ── project_artifacts (project ↔ artifact relationship) ───────────────
    // Removing a row here does NOT delete the underlying artifact.
    await db.execute('''
      CREATE TABLE IF NOT EXISTS project_artifacts (
        projectId  TEXT NOT NULL,
        artifactId TEXT NOT NULL,
        addedAt    TEXT NOT NULL,
        PRIMARY KEY (projectId, artifactId),
        FOREIGN KEY (projectId)  REFERENCES projects(id),
        FOREIGN KEY (artifactId) REFERENCES artifacts(id)
      )
    ''');

    await db.execute('''
      CREATE INDEX IF NOT EXISTS idx_project_artifacts_project
        ON project_artifacts(projectId)
    ''');

    // ── memories ──────────────────────────────────────────────────────────
    await db.execute('''
      CREATE TABLE IF NOT EXISTS memories (
        id        TEXT PRIMARY KEY,
        content   TEXT NOT NULL,
        source    TEXT NOT NULL DEFAULT 'userSaved',
        createdAt TEXT NOT NULL,
        updatedAt TEXT NOT NULL,
        isEnabled INTEGER NOT NULL DEFAULT 1
      )
    ''');

    await db.execute('''
      CREATE INDEX IF NOT EXISTS idx_memories_enabled ON memories(isEnabled)
    ''');
  }

  // ── V8 — Phase 7: Agents ──────────────────────────────────────────────────

  Future<void> _migrateToV8(Database db) async {
    debugPrint('DatabaseService: applying v8 migration…');
    await _createV8Tables(db);
    debugPrint('DatabaseService: v8 migration complete');
  }

  Future<void> _createV8Tables(Database db) async {
    // Agent tasks.
    await db.execute('''
      CREATE TABLE IF NOT EXISTS agent_tasks (
        id               TEXT PRIMARY KEY,
        goal             TEXT NOT NULL,
        projectId        TEXT,
        providerId       TEXT NOT NULL,
        modelId          TEXT NOT NULL,
        credentialId     TEXT,
        status           TEXT NOT NULL DEFAULT 'pending',
        maxSteps         INTEGER NOT NULL DEFAULT 10,
        currentStepIndex INTEGER NOT NULL DEFAULT -1,
        createdAt        TEXT NOT NULL,
        updatedAt        TEXT NOT NULL,
        errorMessage     TEXT,
        params           TEXT
      )
    ''');

    await db.execute('''
      CREATE INDEX IF NOT EXISTS idx_agent_tasks_status
        ON agent_tasks(status)
    ''');

    // Agent steps.
    await db.execute('''
      CREATE TABLE IF NOT EXISTS agent_steps (
        id              TEXT PRIMARY KEY,
        taskId          TEXT NOT NULL,
        stepNumber      INTEGER NOT NULL,
        instruction     TEXT NOT NULL,
        response        TEXT NOT NULL DEFAULT '',
        toolCallsJson   TEXT,
        toolResultsJson TEXT,
        status          TEXT NOT NULL DEFAULT 'pending',
        errorMessage    TEXT,
        createdAt       TEXT NOT NULL,
        updatedAt       TEXT NOT NULL,
        FOREIGN KEY (taskId) REFERENCES agent_tasks(id),
        UNIQUE (taskId, stepNumber)
      )
    ''');

    await db.execute('''
      CREATE INDEX IF NOT EXISTS idx_agent_steps_task
        ON agent_steps(taskId)
    ''');
  }

  // ── V9 — Phase 8: MCP + Connectors ───────────────────────────────────────

  Future<void> _migrateToV9(Database db) async {
    debugPrint('DatabaseService: applying v9 migration…');
    await _createV9Tables(db);
    debugPrint('DatabaseService: v9 migration complete');
  }

  Future<void> _createV9Tables(Database db) async {
    // MCP server registrations.
    await db.execute('''
      CREATE TABLE IF NOT EXISTS mcp_servers (
        id          TEXT PRIMARY KEY,
        name        TEXT NOT NULL,
        baseUrl     TEXT NOT NULL,
        isEnabled   INTEGER NOT NULL DEFAULT 1,
        createdAt   TEXT NOT NULL,
        updatedAt   TEXT NOT NULL,
        metadata    TEXT
      )
    ''');

    await db.execute('''
      CREATE INDEX IF NOT EXISTS idx_mcp_servers_enabled
        ON mcp_servers(isEnabled)
    ''');

    // Connector definitions.
    await db.execute('''
      CREATE TABLE IF NOT EXISTS connector_definitions (
        id          TEXT PRIMARY KEY,
        name        TEXT NOT NULL,
        type        TEXT NOT NULL,
        authType    TEXT NOT NULL,
        isEnabled   INTEGER NOT NULL DEFAULT 1,
        isConnected INTEGER NOT NULL DEFAULT 0,
        metadata    TEXT,
        createdAt   TEXT NOT NULL,
        updatedAt   TEXT NOT NULL
      )
    ''');

    // OAuth token metadata (NOT the tokens themselves — those are in
    // flutter_secure_storage). This table stores which connectors have
    // tokens and when they were last refreshed, for UI display only.
    await db.execute('''
      CREATE TABLE IF NOT EXISTS oauth_token_metadata (
        connectorId    TEXT PRIMARY KEY,
        grantedScopes  TEXT,
        tokenStoredAt  TEXT NOT NULL,
        lastRefreshedAt TEXT
      )
    ''');
  }

  // ── Helpers ───────────────────────────────────────────────────────────────

  /// Adds a column to [table] if it does not already exist.
  ///
  /// SQLite does not support `ALTER TABLE … ADD COLUMN IF NOT EXISTS`, so we
  /// issue the statement and catch the specific "duplicate column name" error
  /// that SQLite raises when the column already exists. All other exceptions
  /// — disk full, permissions, schema corruption, wrong table name — are
  /// re-thrown so they surface as real failures rather than being silently
  /// swallowed.
  Future<void> _addColumnIfMissing(
    Database db,
    String table,
    String column,
    String type,
  ) async {
    try {
      await db.execute('ALTER TABLE $table ADD COLUMN $column $type');
    } catch (e) {
      // SQLite reports "duplicate column name: <column>" when the column
      // already exists. Any other error message indicates a real problem.
      final message = e.toString().toLowerCase();
      if (message.contains('duplicate column name') ||
          message.contains('duplicate column')) {
        // Column already exists — this is the expected path on re-migration.
        return;
      }
      // Real error: wrong table name, disk full, DB corruption, etc.
      rethrow;
    }
  }

  // ══════════════════════════════════════════════════════════════════════════
  // TRANSACTION HELPER
  // ══════════════════════════════════════════════════════════════════════════

  Future<T> transaction<T>(Future<T> Function(Transaction txn) action) =>
      _database.transaction(action);

  // ══════════════════════════════════════════════════════════════════════════
  // CONVERSATION CRUD
  // ══════════════════════════════════════════════════════════════════════════

  Future<void> insertConversation(Conversation c) async {
    await _database.insert(
      'conversations',
      c.toDb(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<Conversation?> getConversation(String id) async {
    final rows = await _database.query(
      'conversations',
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return Conversation.fromDb(rows.first);
  }

  Future<List<Conversation>> getAllConversations() async {
    final rows = await _database.query(
      'conversations',
      orderBy: 'updatedAt DESC',
    );
    return rows.map(Conversation.fromDb).toList();
  }

  Future<void> updateConversation(Conversation c) async {
    await _database.update(
      'conversations',
      c.toDb(),
      where: 'id = ?',
      whereArgs: [c.id],
    );
  }

  Future<void> deleteConversation(String id) async {
    await _database.transaction((txn) async {
      await txn.delete(
        'messages',
        where: 'conversationId = ?',
        whereArgs: [id],
      );
      await txn.delete('conversations', where: 'id = ?', whereArgs: [id]);
    });
  }

  Future<bool> conversationExists(String id) async {
    final rows = await _database.query(
      'conversations',
      columns: ['id'],
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    return rows.isNotEmpty;
  }

  Future<Conversation> getOrCreateDefaultConversation() async {
    final all = await getAllConversations();
    if (all.isNotEmpty) return all.first;

    final now = DateTime.now();
    final c = Conversation(id: 'default', createdAt: now, updatedAt: now);
    await insertConversation(c);
    debugPrint('DatabaseService: created default conversation');
    return c;
  }

  // ══════════════════════════════════════════════════════════════════════════
  // MESSAGE CRUD
  // ══════════════════════════════════════════════════════════════════════════

  Future<void> insertMessage(Message m) async {
    await _database.insert(
      'messages',
      m.toDb(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  /// Updates the mutable fields of an existing message row:
  /// content, status, usageInfo, toolCallsJson, and sourcesJson.
  Future<void> updateMessage(Message m) async {
    await _database.update(
      'messages',
      {
        'content': m.content,
        'status': m.status,
        'usageInfo': m.usageInfo != null
            ? jsonEncode(m.usageInfo!.toJson())
            : null,
        'toolCallsJson': m.toolParts.isNotEmpty
            ? jsonEncode(
                m.toolParts.map((p) {
                  if (p is ToolCallPart) return p.toJson();
                  if (p is ToolResultPart) return p.toJson();
                  return <String, dynamic>{'type': 'unknown'};
                }).toList(),
              )
            : null,
        'sourcesJson': (m.sources.isNotEmpty || m.citations.isNotEmpty)
            ? jsonEncode({
                'sources': m.sources.map((s) => s.toJson()).toList(),
                'citations': m.citations.map((c) => c.toJson()).toList(),
              })
            : null,
      },
      where: 'id = ?',
      whereArgs: [m.id],
    );
  }

  /// Updates only the [toolCallsJson] column for a message.
  Future<void> updateMessageToolParts(
    String messageId,
    List<ContentPart> toolParts,
  ) async {
    if (toolParts.isEmpty) return;
    final encoded = jsonEncode(
      toolParts.map((p) {
        if (p is ToolCallPart) return p.toJson();
        if (p is ToolResultPart) return p.toJson();
        return <String, dynamic>{'type': 'unknown'};
      }).toList(),
    );
    await _database.update(
      'messages',
      {'toolCallsJson': encoded},
      where: 'id = ?',
      whereArgs: [messageId],
    );
  }

  /// Updates only the [sourcesJson] column for a message.
  Future<void> updateMessageSources(
    String messageId,
    List<Source> sources,
    List<Citation> citations,
  ) async {
    if (sources.isEmpty && citations.isEmpty) return;
    final encoded = jsonEncode({
      'sources': sources.map((s) => s.toJson()).toList(),
      'citations': citations.map((c) => c.toJson()).toList(),
    });
    await _database.update(
      'messages',
      {'sourcesJson': encoded},
      where: 'id = ?',
      whereArgs: [messageId],
    );
  }

  Future<List<Message>> getMessagesForConversation(
    String conversationId,
  ) async {
    final rows = await _database.query(
      'messages',
      where: 'conversationId = ?',
      whereArgs: [conversationId],
      orderBy: 'createdAt ASC',
    );
    return rows.map(Message.fromDb).toList();
  }

  Future<void> deleteMessage(String id) async {
    await _database.delete('messages', where: 'id = ?', whereArgs: [id]);
  }

  Future<void> deleteAllMessagesForConversation(String conversationId) async {
    await _database.delete(
      'messages',
      where: 'conversationId = ?',
      whereArgs: [conversationId],
    );
  }

  /// On startup: mark any messages still in 'sending' or 'streaming' as
  /// 'interrupted'. These are requests that were abandoned because the app
  /// was killed mid-generation.
  Future<int> recoverStaleGenerations() async {
    final affected = await _database.update('messages', {
      'status': 'interrupted',
    }, where: "status = 'sending' OR status = 'streaming'");
    if (affected > 0) {
      debugPrint(
        'DatabaseService: marked $affected stale generation(s) as interrupted',
      );
    }
    return affected;
  }

  // ══════════════════════════════════════════════════════════════════════════
  // PROVIDER CRUD
  // ══════════════════════════════════════════════════════════════════════════

  Future<void> upsertProvider(ProviderDefinition p) async {
    await _database.insert(
      'providers',
      p.toDb(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<ProviderDefinition?> getProvider(String id) async {
    final rows = await _database.query(
      'providers',
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return ProviderDefinition.fromDb(rows.first);
  }

  Future<List<ProviderDefinition>> getAllProviders() async {
    final rows = await _database.query('providers', orderBy: 'displayName ASC');
    return rows.map(ProviderDefinition.fromDb).toList();
  }

  Future<void> updateProvider(ProviderDefinition p) async {
    await _database.update(
      'providers',
      p.toDb(),
      where: 'id = ?',
      whereArgs: [p.id],
    );
  }

  Future<void> deleteProvider(String id) async {
    await _database.transaction((txn) async {
      await txn.delete(
        'credentials_metadata',
        where: 'providerId = ?',
        whereArgs: [id],
      );
      await txn.delete('models', where: 'providerId = ?', whereArgs: [id]);
      await txn.delete(
        'recent_models',
        where: 'providerId = ?',
        whereArgs: [id],
      );
      await txn.delete('providers', where: 'id = ?', whereArgs: [id]);
    });
  }

  Future<bool> providerExists(String id) async {
    final rows = await _database.query(
      'providers',
      columns: ['id'],
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    return rows.isNotEmpty;
  }

  // ══════════════════════════════════════════════════════════════════════════
  // CREDENTIAL METADATA CRUD
  // ══════════════════════════════════════════════════════════════════════════

  Future<void> upsertCredential(CredentialMetadata c) async {
    await _database.insert(
      'credentials_metadata',
      c.toDb(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<CredentialMetadata?> getCredential(String credentialId) async {
    final rows = await _database.query(
      'credentials_metadata',
      where: 'credentialId = ?',
      whereArgs: [credentialId],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return CredentialMetadata.fromDb(rows.first);
  }

  Future<List<CredentialMetadata>> getCredentialsForProvider(
    String providerId,
  ) async {
    final rows = await _database.query(
      'credentials_metadata',
      where: 'providerId = ?',
      whereArgs: [providerId],
      orderBy: 'createdAt ASC',
    );
    return rows.map(CredentialMetadata.fromDb).toList();
  }

  /// Returns the default credential for a provider, or the first enabled
  /// credential if no default is set.
  Future<CredentialMetadata?> getDefaultCredentialForProvider(
    String providerId,
  ) async {
    final rows = await _database.query(
      'credentials_metadata',
      where: 'providerId = ? AND isDefault = 1 AND isEnabled = 1',
      whereArgs: [providerId],
      limit: 1,
    );
    if (rows.isNotEmpty) return CredentialMetadata.fromDb(rows.first);

    // Fallback: any enabled credential
    final fallback = await _database.query(
      'credentials_metadata',
      where: 'providerId = ? AND isEnabled = 1',
      whereArgs: [providerId],
      orderBy: 'createdAt ASC',
      limit: 1,
    );
    if (fallback.isNotEmpty) return CredentialMetadata.fromDb(fallback.first);
    return null;
  }

  Future<void> updateCredential(CredentialMetadata c) async {
    await _database.update(
      'credentials_metadata',
      c.toDb(),
      where: 'credentialId = ?',
      whereArgs: [c.credentialId],
    );
  }

  Future<void> deleteCredential(String credentialId) async {
    await _database.delete(
      'credentials_metadata',
      where: 'credentialId = ?',
      whereArgs: [credentialId],
    );
  }

  /// Sets [credentialId] as the default for its provider, clearing any
  /// previous default in the same provider.
  Future<void> setDefaultCredential(
    String providerId,
    String credentialId,
  ) async {
    await _database.transaction((txn) async {
      await txn.update(
        'credentials_metadata',
        {'isDefault': 0},
        where: 'providerId = ?',
        whereArgs: [providerId],
      );
      await txn.update(
        'credentials_metadata',
        {'isDefault': 1},
        where: 'credentialId = ?',
        whereArgs: [credentialId],
      );
    });
  }

  Future<void> touchCredential(String credentialId) async {
    await _database.update(
      'credentials_metadata',
      {'lastUsedAt': DateTime.now().toIso8601String()},
      where: 'credentialId = ?',
      whereArgs: [credentialId],
    );
  }

  // ══════════════════════════════════════════════════════════════════════════
  // MODEL CATALOG CRUD
  // ══════════════════════════════════════════════════════════════════════════

  Future<void> upsertModel(ModelInfo m) async {
    await _database.insert(
      'models',
      m.toDb(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> upsertModels(List<ModelInfo> models) async {
    if (models.isEmpty) return;
    final batch = _database.batch();
    for (final m in models) {
      batch.insert(
        'models',
        m.toDb(),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }
    await batch.commit(noResult: true);
  }

  Future<ModelInfo?> getModel(String providerId, String modelId) async {
    final rows = await _database.query(
      'models',
      where: 'providerId = ? AND modelId = ?',
      whereArgs: [providerId, modelId],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return ModelInfo.fromDb(rows.first);
  }

  Future<List<ModelInfo>> getModelsForProvider(String providerId) async {
    final rows = await _database.query(
      'models',
      where: 'providerId = ?',
      whereArgs: [providerId],
      orderBy: 'displayName ASC',
    );
    return rows.map(ModelInfo.fromDb).toList();
  }

  Future<List<ModelInfo>> getAllModels() async {
    final rows = await _database.query(
      'models',
      orderBy: 'providerId ASC, displayName ASC',
    );
    return rows.map(ModelInfo.fromDb).toList();
  }

  Future<List<ModelInfo>> getFavoriteModels() async {
    final rows = await _database.query(
      'models',
      where: 'isFavorite = 1',
      orderBy: 'displayName ASC',
    );
    return rows.map(ModelInfo.fromDb).toList();
  }

  Future<void> setModelFavorite(
    String providerId,
    String modelId,
    bool favorite,
  ) async {
    await _database.update(
      'models',
      {'isFavorite': favorite ? 1 : 0},
      where: 'providerId = ? AND modelId = ?',
      whereArgs: [providerId, modelId],
    );
  }

  Future<void> deleteModelsForProvider(String providerId) async {
    await _database.delete(
      'models',
      where: 'providerId = ?',
      whereArgs: [providerId],
    );
  }

  // ── Recent models ─────────────────────────────────────────────────────────

  static const _maxRecentModels = 10;

  Future<void> recordRecentModel(String providerId, String modelId) async {
    await _database.insert('recent_models', {
      'providerId': providerId,
      'modelId': modelId,
      'usedAt': DateTime.now().toIso8601String(),
    }, conflictAlgorithm: ConflictAlgorithm.replace);

    // Prune to keep only the most recent N entries.
    await _database.execute('''
      DELETE FROM recent_models
      WHERE id NOT IN (
        SELECT id FROM recent_models ORDER BY usedAt DESC LIMIT $_maxRecentModels
      )
    ''');
  }

  Future<List<ModelInfo>> getRecentModels() async {
    final rows = await _database.rawQuery('''
      SELECT m.*
      FROM recent_models r
      JOIN models m ON m.providerId = r.providerId AND m.modelId = r.modelId
      ORDER BY r.usedAt DESC
      LIMIT $_maxRecentModels
    ''');
    return rows.map(ModelInfo.fromDb).toList();
  }

  // ══════════════════════════════════════════════════════════════════════════
  // ATTACHMENT CRUD
  // ══════════════════════════════════════════════════════════════════════════

  Future<void> upsertAttachment(Attachment a) async {
    await _database.insert(
      'attachments',
      a.toDb(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<Attachment?> getAttachment(String id) async {
    final rows = await _database.query(
      'attachments',
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return Attachment.fromDb(rows.first);
  }

  Future<List<Attachment>> getAttachmentsByIds(List<String> ids) async {
    if (ids.isEmpty) return const [];
    final placeholders = ids.map((_) => '?').join(',');
    final rows = await _database.rawQuery(
      'SELECT * FROM attachments WHERE id IN ($placeholders)',
      ids,
    );
    return rows.map(Attachment.fromDb).toList();
  }

  Future<void> deleteAttachment(String id) async {
    await _database.delete('attachments', where: 'id = ?', whereArgs: [id]);
  }

  Future<void> deleteAttachments(List<String> ids) async {
    if (ids.isEmpty) return;
    final batch = _database.batch();
    for (final id in ids) {
      batch.delete('attachments', where: 'id = ?', whereArgs: [id]);
    }
    await batch.commit(noResult: true);
  }

  // ══════════════════════════════════════════════════════════════════════════
  // ARTIFACT CRUD
  // ══════════════════════════════════════════════════════════════════════════

  Future<void> insertArtifact(Map<String, dynamic> artifact) async {
    await _database.insert(
      'artifacts',
      artifact,
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> updateArtifact(Map<String, dynamic> artifact) async {
    final id = artifact['id'];
    await _database.update(
      'artifacts',
      artifact,
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<Map<String, dynamic>?> getArtifact(String id) async {
    final rows = await _database.query(
      'artifacts',
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return rows.first;
  }

  Future<List<Map<String, dynamic>>> getArtifactsByConversation(
    String conversationId,
  ) async {
    final rows = await _database.query(
      'artifacts',
      where: 'conversationId = ? AND status != ?',
      whereArgs: [conversationId, 'deleted'],
      orderBy: 'updatedAt DESC',
    );
    return rows;
  }

  Future<List<Map<String, dynamic>>> getAllArtifacts() async {
    final rows = await _database.query(
      'artifacts',
      where: 'status != ?',
      whereArgs: ['deleted'],
      orderBy: 'updatedAt DESC',
    );
    return rows;
  }

  Future<void> deleteArtifact(String id) async {
    await _database.transaction((txn) async {
      // Cascade delete all versions
      await txn.delete(
        'artifact_versions',
        where: 'artifactId = ?',
        whereArgs: [id],
      );
      await txn.delete('artifacts', where: 'id = ?', whereArgs: [id]);
    });
  }

  // ══════════════════════════════════════════════════════════════════════════
  // ARTIFACT VERSION CRUD
  // ══════════════════════════════════════════════════════════════════════════

  Future<void> insertArtifactVersion(Map<String, dynamic> version) async {
    await _database.insert(
      'artifact_versions',
      version,
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<Map<String, dynamic>?> getArtifactVersion(String versionId) async {
    final rows = await _database.query(
      'artifact_versions',
      where: 'id = ?',
      whereArgs: [versionId],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return rows.first;
  }

  Future<Map<String, dynamic>?> getArtifactVersionByNumber(
    String artifactId,
    int versionNumber,
  ) async {
    final rows = await _database.query(
      'artifact_versions',
      where: 'artifactId = ? AND versionNumber = ?',
      whereArgs: [artifactId, versionNumber],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return rows.first;
  }

  Future<Map<String, dynamic>?> getLatestArtifactVersion(
    String artifactId,
  ) async {
    final rows = await _database.query(
      'artifact_versions',
      where: 'artifactId = ?',
      whereArgs: [artifactId],
      orderBy: 'versionNumber DESC',
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return rows.first;
  }

  Future<List<Map<String, dynamic>>> getArtifactVersionHistory(
    String artifactId,
  ) async {
    final rows = await _database.query(
      'artifact_versions',
      where: 'artifactId = ?',
      whereArgs: [artifactId],
      orderBy: 'versionNumber DESC',
    );
    return rows;
  }

  Future<int> getArtifactVersionCount(String artifactId) async {
    final result = await _database.rawQuery(
      'SELECT COUNT(*) as count FROM artifact_versions WHERE artifactId = ?',
      [artifactId],
    );
    return result.first['count'] as int;
  }

  Future<void> deleteArtifactVersion(String versionId) async {
    await _database.delete(
      'artifact_versions',
      where: 'id = ?',
      whereArgs: [versionId],
    );
  }

  // ══════════════════════════════════════════════════════════════════════════
  // PROJECT CRUD
  // ══════════════════════════════════════════════════════════════════════════

  Future<void> insertProject(Map<String, dynamic> project) async {
    await _database.insert(
      'projects',
      project,
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> updateProject(Map<String, dynamic> project) async {
    await _database.update(
      'projects',
      project,
      where: 'id = ?',
      whereArgs: [project['id']],
    );
  }

  Future<Map<String, dynamic>?> getProject(String id) async {
    final rows = await _database.query(
      'projects',
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    return rows.isEmpty ? null : rows.first;
  }

  /// Returns all active (non-deleted) projects ordered by updatedAt DESC.
  Future<List<Map<String, dynamic>>> getActiveProjects() async {
    return _database.query(
      'projects',
      where: "status != 'deleted'",
      orderBy: 'updatedAt DESC',
    );
  }

  /// Returns active + archived projects (excludes deleted).
  Future<List<Map<String, dynamic>>> getAllVisibleProjects() async {
    return _database.query(
      'projects',
      where: "status != 'deleted'",
      orderBy: 'updatedAt DESC',
    );
  }

  Future<void> deleteProjectPermanently(String id) async {
    await _database.transaction((txn) async {
      await txn.delete(
        'project_files',
        where: 'projectId = ?',
        whereArgs: [id],
      );
      await txn.delete(
        'project_artifacts',
        where: 'projectId = ?',
        whereArgs: [id],
      );
      // Un-assign conversations from this project (do NOT delete conversations).
      await txn.execute(
        "UPDATE conversations SET projectId = NULL WHERE projectId = ?",
        [id],
      );
      await txn.delete('projects', where: 'id = ?', whereArgs: [id]);
    });
  }

  // ══════════════════════════════════════════════════════════════════════════
  // PROJECT ↔ CONVERSATION
  // ══════════════════════════════════════════════════════════════════════════

  Future<List<Map<String, dynamic>>> getConversationsForProject(
    String projectId,
  ) async {
    return _database.query(
      'conversations',
      where: 'projectId = ?',
      whereArgs: [projectId],
      orderBy: 'updatedAt DESC',
    );
  }

  Future<void> setConversationProject(
    String conversationId,
    String? projectId,
  ) async {
    await _database.execute(
      'UPDATE conversations SET projectId = ? WHERE id = ?',
      [projectId, conversationId],
    );
  }

  // ══════════════════════════════════════════════════════════════════════════
  // PROJECT FILES CRUD
  // ══════════════════════════════════════════════════════════════════════════

  Future<void> addProjectFile(Map<String, dynamic> row) async {
    await _database.insert(
      'project_files',
      row,
      conflictAlgorithm: ConflictAlgorithm.ignore,
    );
  }

  Future<void> removeProjectFile(String projectId, String attachmentId) async {
    await _database.delete(
      'project_files',
      where: 'projectId = ? AND attachmentId = ?',
      whereArgs: [projectId, attachmentId],
    );
  }

  Future<List<Map<String, dynamic>>> getProjectFiles(String projectId) async {
    return _database.rawQuery(
      '''
      SELECT a.*, pf.addedAt AS _pf_addedAt, pf.label AS _pf_label
      FROM project_files pf
      JOIN attachments a ON a.id = pf.attachmentId
      WHERE pf.projectId = ?
      ORDER BY pf.addedAt DESC
    ''',
      [projectId],
    );
  }

  Future<List<String>> getProjectFileIds(String projectId) async {
    final rows = await _database.query(
      'project_files',
      columns: ['attachmentId'],
      where: 'projectId = ?',
      whereArgs: [projectId],
    );
    return rows.map((r) => r['attachmentId'] as String).toList();
  }

  // ══════════════════════════════════════════════════════════════════════════
  // PROJECT ARTIFACTS CRUD
  // ══════════════════════════════════════════════════════════════════════════

  Future<void> addProjectArtifact(Map<String, dynamic> row) async {
    await _database.insert(
      'project_artifacts',
      row,
      conflictAlgorithm: ConflictAlgorithm.ignore,
    );
  }

  Future<void> removeProjectArtifact(
    String projectId,
    String artifactId,
  ) async {
    await _database.delete(
      'project_artifacts',
      where: 'projectId = ? AND artifactId = ?',
      whereArgs: [projectId, artifactId],
    );
  }

  Future<List<Map<String, dynamic>>> getProjectArtifacts(
    String projectId,
  ) async {
    return _database.rawQuery(
      '''
      SELECT a.*
      FROM project_artifacts pa
      JOIN artifacts a ON a.id = pa.artifactId
      WHERE pa.projectId = ? AND a.status != 'deleted'
      ORDER BY pa.addedAt DESC
    ''',
      [projectId],
    );
  }

  // ══════════════════════════════════════════════════════════════════════════
  // MEMORY CRUD
  // ══════════════════════════════════════════════════════════════════════════

  Future<void> insertMemory(Map<String, dynamic> memory) async {
    await _database.insert(
      'memories',
      memory,
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> updateMemory(Map<String, dynamic> memory) async {
    await _database.update(
      'memories',
      memory,
      where: 'id = ?',
      whereArgs: [memory['id']],
    );
  }

  Future<Map<String, dynamic>?> getMemory(String id) async {
    final rows = await _database.query(
      'memories',
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    return rows.isEmpty ? null : rows.first;
  }

  /// Returns all memories, newest first.
  Future<List<Map<String, dynamic>>> getAllMemories() async {
    return _database.query('memories', orderBy: 'updatedAt DESC');
  }

  /// Returns only enabled memories, for context injection.
  Future<List<Map<String, dynamic>>> getEnabledMemories() async {
    return _database.query(
      'memories',
      where: 'isEnabled = 1',
      orderBy: 'updatedAt DESC',
    );
  }

  Future<void> deleteMemory(String id) async {
    await _database.delete('memories', where: 'id = ?', whereArgs: [id]);
  }

  /// Permanently deletes ALL memory entries.
  Future<void> deleteAllMemories() async {
    await _database.delete('memories');
  }

  Future<int> getMemoryCount() async {
    final result = await _database.rawQuery(
      'SELECT COUNT(*) as count FROM memories',
    );
    return result.first['count'] as int;
  }

  Future<int> getEnabledMemoryCount() async {
    final result = await _database.rawQuery(
      'SELECT COUNT(*) as count FROM memories WHERE isEnabled = 1',
    );
    return result.first['count'] as int;
  }

  // ══════════════════════════════════════════════════════════════════════════
  // AGENT TASK CRUD
  // ══════════════════════════════════════════════════════════════════════════

  Future<void> insertAgentTask(Map<String, dynamic> task) async {
    await _database.insert(
      'agent_tasks',
      task,
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> updateAgentTask(Map<String, dynamic> task) async {
    await _database.update(
      'agent_tasks',
      task,
      where: 'id = ?',
      whereArgs: [task['id']],
    );
  }

  Future<Map<String, dynamic>?> getAgentTaskRow(String id) async {
    final rows = await _database.query(
      'agent_tasks',
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    return rows.isEmpty ? null : rows.first;
  }

  Future<List<Map<String, dynamic>>> getAllAgentTaskRows() async {
    return _database.query('agent_tasks', orderBy: 'updatedAt DESC');
  }

  Future<void> deleteAgentTask(String id) async {
    await _database.transaction((txn) async {
      await txn.delete('agent_steps', where: 'taskId = ?', whereArgs: [id]);
      await txn.delete('agent_tasks', where: 'id = ?', whereArgs: [id]);
    });
  }

  // ══════════════════════════════════════════════════════════════════════════
  // AGENT STEP CRUD
  // ══════════════════════════════════════════════════════════════════════════

  Future<void> insertAgentStep(Map<String, dynamic> step) async {
    await _database.insert(
      'agent_steps',
      step,
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> updateAgentStep(Map<String, dynamic> step) async {
    await _database.update(
      'agent_steps',
      step,
      where: 'id = ?',
      whereArgs: [step['id']],
    );
  }

  Future<List<Map<String, dynamic>>> getAgentStepRows(String taskId) async {
    return _database.query(
      'agent_steps',
      where: 'taskId = ?',
      whereArgs: [taskId],
      orderBy: 'stepNumber ASC',
    );
  }

  // ══════════════════════════════════════════════════════════════════════════
  // MCP SERVER CRUD
  // ══════════════════════════════════════════════════════════════════════════

  Future<void> upsertMcpServer(Map<String, dynamic> server) async {
    await _database.insert(
      'mcp_servers',
      server,
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<List<Map<String, dynamic>>> getAllMcpServers() async {
    return _database.query('mcp_servers', orderBy: 'name ASC');
  }

  Future<Map<String, dynamic>?> getMcpServer(String id) async {
    final rows = await _database.query(
      'mcp_servers',
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    return rows.isEmpty ? null : rows.first;
  }

  Future<void> deleteMcpServer(String id) async {
    await _database.delete('mcp_servers', where: 'id = ?', whereArgs: [id]);
  }

  // ══════════════════════════════════════════════════════════════════════════
  // CONNECTOR DEFINITION CRUD
  // ══════════════════════════════════════════════════════════════════════════

  Future<void> upsertConnector(Map<String, dynamic> connector) async {
    await _database.insert(
      'connector_definitions',
      connector,
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<List<Map<String, dynamic>>> getAllConnectors() async {
    return _database.query('connector_definitions', orderBy: 'name ASC');
  }

  Future<Map<String, dynamic>?> getConnector(String id) async {
    final rows = await _database.query(
      'connector_definitions',
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    return rows.isEmpty ? null : rows.first;
  }

  Future<void> deleteConnector(String id) async {
    await _database.delete(
      'connector_definitions',
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  // ══════════════════════════════════════════════════════════════════════════
  // OAUTH TOKEN METADATA CRUD
  // ══════════════════════════════════════════════════════════════════════════

  Future<void> upsertOAuthTokenMetadata(Map<String, dynamic> meta) async {
    await _database.insert(
      'oauth_token_metadata',
      meta,
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<Map<String, dynamic>?> getOAuthTokenMetadata(
    String connectorId,
  ) async {
    final rows = await _database.query(
      'oauth_token_metadata',
      where: 'connectorId = ?',
      whereArgs: [connectorId],
      limit: 1,
    );
    return rows.isEmpty ? null : rows.first;
  }

  Future<void> deleteOAuthTokenMetadata(String connectorId) async {
    await _database.delete(
      'oauth_token_metadata',
      where: 'connectorId = ?',
      whereArgs: [connectorId],
    );
  }
}
