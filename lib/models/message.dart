import 'dart:convert';

import 'content_part.dart';
import 'request_snapshot.dart';
import 'source.dart';
import 'usage_info.dart';

/// Valid values for [status]:
///   idle | sending | streaming | completed | failed | cancelled | interrupted
class Message {
  final String id;
  final String conversationId;
  final String role; // 'user' | 'assistant' | 'system'
  String content;
  String status;
  final DateTime createdAt;

  // ── Legacy snapshot fields (kept for backward compatibility) ──────────────

  final String? modelIdSnapshot;
  final Map<String, dynamic>? paramsSnapshot;

  // ── New per-message provider/credential identity ───────────────────────────

  final String? providerId;
  final String? credentialId;

  // ── Immutable request snapshot ────────────────────────────────────────────

  RequestSnapshot? requestSnapshot;

  // ── Usage / cost ──────────────────────────────────────────────────────────

  UsageInfo? usageInfo;

  // ── Attachments (Phase 2) ─────────────────────────────────────────────────

  /// IDs of [Attachment] records associated with this message.
  /// User messages carry attachment IDs; assistant messages do not.
  final List<String> attachmentIds;

  // ── Tool calls / results (Phase 3B) ─────────────────────────────────────

  /// Tool call and result parts embedded in this message.
  ///
  /// For assistant messages: [ToolCallPart]s requested by the model.
  /// For tool-result messages: [ToolResultPart]s produced by execution.
  /// Stored as JSON-encoded list in the DB [toolCallsJson] column.
  final List<ContentPart> toolParts;

  // ── Sources / citations (Phase 3B) ────────────────────────────────────────

  /// Sources retrieved by tool execution (web search, URL fetch).
  /// Stored as JSON-encoded list in the DB [sourcesJson] column.
  final List<Source> sources;

  /// Citations linking parts of the response to specific [sources].
  final List<Citation> citations;

  Message({
    required this.id,
    required this.conversationId,
    required this.role,
    required this.content,
    required this.status,
    required this.createdAt,
    this.modelIdSnapshot,
    this.paramsSnapshot,
    this.providerId,
    this.credentialId,
    this.requestSnapshot,
    this.usageInfo,
    this.attachmentIds = const [],
    this.toolParts = const [],
    this.sources = const [],
    this.citations = const [],
  });

  Message copyWith({
    String? id,
    String? conversationId,
    String? role,
    String? content,
    String? status,
    DateTime? createdAt,
    String? modelIdSnapshot,
    Map<String, dynamic>? paramsSnapshot,
    String? providerId,
    String? credentialId,
    RequestSnapshot? requestSnapshot,
    UsageInfo? usageInfo,
    List<String>? attachmentIds,
    List<ContentPart>? toolParts,
    List<Source>? sources,
    List<Citation>? citations,
  }) {
    return Message(
      id: id ?? this.id,
      conversationId: conversationId ?? this.conversationId,
      role: role ?? this.role,
      content: content ?? this.content,
      status: status ?? this.status,
      createdAt: createdAt ?? this.createdAt,
      modelIdSnapshot: modelIdSnapshot ?? this.modelIdSnapshot,
      paramsSnapshot: paramsSnapshot ?? this.paramsSnapshot,
      providerId: providerId ?? this.providerId,
      credentialId: credentialId ?? this.credentialId,
      requestSnapshot: requestSnapshot ?? this.requestSnapshot,
      usageInfo: usageInfo ?? this.usageInfo,
      attachmentIds: attachmentIds ?? this.attachmentIds,
      toolParts: toolParts ?? this.toolParts,
      sources: sources ?? this.sources,
      citations: citations ?? this.citations,
    );
  }

  // ── JSON (export) ─────────────────────────────────────────────────────────

  Map<String, dynamic> toJson() => {
    'id': id,
    'conversationId': conversationId,
    'role': role,
    'content': content,
    'status': status,
    'createdAt': createdAt.toIso8601String(),
    'modelIdSnapshot': modelIdSnapshot,
    'paramsSnapshot': paramsSnapshot,
    'providerId': providerId,
    'credentialId': credentialId,
    'requestSnapshot': requestSnapshot?.toJson(),
    'usageInfo': usageInfo?.toJson(),
    if (attachmentIds.isNotEmpty) 'attachmentIds': attachmentIds,
    if (toolParts.isNotEmpty)
      'toolParts': toolParts.map((p) => _toolPartToJson(p)).toList(),
    if (sources.isNotEmpty) 'sources': sources.map((s) => s.toJson()).toList(),
    if (citations.isNotEmpty)
      'citations': citations.map((c) => c.toJson()).toList(),
  };

  factory Message.fromJson(Map<String, dynamic> json) {
    RequestSnapshot? rs;
    final rsRaw = json['requestSnapshot'];
    if (rsRaw is Map<String, dynamic>) {
      try {
        rs = RequestSnapshot.fromJson(rsRaw);
      } catch (_) {}
    }

    UsageInfo? ui;
    final uiRaw = json['usageInfo'];
    if (uiRaw is Map<String, dynamic>) {
      try {
        ui = UsageInfo.fromJson(uiRaw);
      } catch (_) {}
    }

    List<String> ids = const [];
    final idsRaw = json['attachmentIds'];
    if (idsRaw is List) {
      ids = idsRaw.cast<String>();
    }

    final toolParts = _parseToolPartsFromList(json['toolParts']);
    final sources = _parseSourcesFromList(json['sources']);
    final citations = _parseCitationsFromList(json['citations']);

    return Message(
      id: json['id'] as String,
      conversationId: json['conversationId'] as String,
      role: json['role'] as String,
      content: json['content'] as String,
      status: json['status'] as String,
      createdAt: DateTime.parse(json['createdAt'] as String),
      modelIdSnapshot: json['modelIdSnapshot'] as String?,
      paramsSnapshot: json['paramsSnapshot'] != null
          ? Map<String, dynamic>.from(json['paramsSnapshot'] as Map)
          : null,
      providerId: json['providerId'] as String?,
      credentialId: json['credentialId'] as String?,
      requestSnapshot: rs,
      usageInfo: ui,
      attachmentIds: ids,
      toolParts: toolParts,
      sources: sources,
      citations: citations,
    );
  }

  // ── SQLite serialisation ──────────────────────────────────────────────────

  factory Message.fromDb(Map<String, dynamic> row) {
    final rawParams = row['paramsSnapshot'] as String?;
    Map<String, dynamic>? params;
    if (rawParams != null && rawParams.isNotEmpty) {
      try {
        params = Map<String, dynamic>.from(jsonDecode(rawParams) as Map);
      } catch (_) {}
    }

    final rs = RequestSnapshot.fromDbString(row['requestSnapshot'] as String?);

    UsageInfo? ui;
    final uiRaw = row['usageInfo'] as String?;
    if (uiRaw != null && uiRaw.isNotEmpty) {
      try {
        ui = UsageInfo.fromJson(jsonDecode(uiRaw) as Map<String, dynamic>);
      } catch (_) {}
    }

    List<String> ids = const [];
    final idsRaw = row['attachmentIds'] as String?;
    if (idsRaw != null && idsRaw.isNotEmpty) {
      try {
        ids = (jsonDecode(idsRaw) as List).cast<String>();
      } catch (_) {}
    }

    // Phase 3B columns (may be absent on older rows).
    List<ContentPart> toolParts = const [];
    final toolPartsRaw = row['toolCallsJson'] as String?;
    if (toolPartsRaw != null && toolPartsRaw.isNotEmpty) {
      try {
        final list = jsonDecode(toolPartsRaw) as List;
        toolParts = _parseToolPartsFromList(list);
      } catch (_) {}
    }

    List<Source> sources = const [];
    List<Citation> citations = const [];
    final sourcesRaw = row['sourcesJson'] as String?;
    if (sourcesRaw != null && sourcesRaw.isNotEmpty) {
      try {
        final map = jsonDecode(sourcesRaw) as Map<String, dynamic>;
        sources = _parseSourcesFromList(map['sources']);
        citations = _parseCitationsFromList(map['citations']);
      } catch (_) {}
    }

    return Message(
      id: row['id'] as String,
      conversationId: row['conversationId'] as String,
      role: row['role'] as String,
      content: row['content'] as String,
      status: row['status'] as String,
      createdAt: DateTime.parse(row['createdAt'] as String),
      modelIdSnapshot: row['modelIdSnapshot'] as String?,
      paramsSnapshot: params,
      providerId: row['providerId'] as String?,
      credentialId: row['credentialId'] as String?,
      requestSnapshot: rs,
      usageInfo: ui,
      attachmentIds: ids,
      toolParts: toolParts,
      sources: sources,
      citations: citations,
    );
  }

  Map<String, dynamic> toDb() {
    String? toolCallsJson;
    if (toolParts.isNotEmpty) {
      toolCallsJson = jsonEncode(
        toolParts.map((p) => _toolPartToJson(p)).toList(),
      );
    }

    String? sourcesJson;
    if (sources.isNotEmpty || citations.isNotEmpty) {
      sourcesJson = jsonEncode({
        'sources': sources.map((s) => s.toJson()).toList(),
        'citations': citations.map((c) => c.toJson()).toList(),
      });
    }

    return {
      'id': id,
      'conversationId': conversationId,
      'role': role,
      'content': content,
      'status': status,
      'createdAt': createdAt.toIso8601String(),
      'modelIdSnapshot': modelIdSnapshot,
      'paramsSnapshot': paramsSnapshot != null
          ? jsonEncode(paramsSnapshot)
          : null,
      'providerId': providerId,
      'credentialId': credentialId,
      'requestSnapshot': requestSnapshot?.toDbString(),
      'usageInfo': usageInfo != null ? jsonEncode(usageInfo!.toJson()) : null,
      'attachmentIds': attachmentIds.isNotEmpty
          ? jsonEncode(attachmentIds)
          : null,
      'toolCallsJson': toolCallsJson,
      'sourcesJson': sourcesJson,
    };
  }

  // ── Private helpers ───────────────────────────────────────────────────────

  static Map<String, dynamic> _toolPartToJson(ContentPart p) {
    if (p is ToolCallPart) return p.toJson();
    if (p is ToolResultPart) return p.toJson();
    return {'type': 'unknown'};
  }

  static List<ContentPart> _parseToolPartsFromList(dynamic raw) {
    if (raw is! List) return const [];
    final result = <ContentPart>[];
    for (final item in raw) {
      if (item is Map<String, dynamic>) {
        final type = item['type'] as String?;
        if (type == 'tool_call') {
          try {
            result.add(ToolCallPart.fromJson(item));
          } catch (_) {}
        } else if (type == 'tool_result') {
          try {
            result.add(ToolResultPart.fromJson(item));
          } catch (_) {}
        }
      }
    }
    return result;
  }

  static List<Source> _parseSourcesFromList(dynamic raw) {
    if (raw is! List) return const [];
    final result = <Source>[];
    for (final item in raw) {
      if (item is Map<String, dynamic>) {
        try {
          result.add(Source.fromJson(item));
        } catch (_) {}
      }
    }
    return result;
  }

  static List<Citation> _parseCitationsFromList(dynamic raw) {
    if (raw is! List) return const [];
    final result = <Citation>[];
    for (final item in raw) {
      if (item is Map<String, dynamic>) {
        try {
          result.add(Citation.fromJson(item));
        } catch (_) {}
      }
    }
    return result;
  }
}
