import 'dart:convert';

/// Immutable record of what was actually used for a single assistant generation.
///
/// Once created (before the network request begins), this must never be
/// mutated. Changing defaults later must not alter historical messages.
class RequestSnapshot {
  final String providerId;
  final String providerDisplayName;
  final String modelId;
  final String modelDisplayName;
  final String credentialId;

  /// Generation parameters (temperature, max_tokens, etc.) at the time of the
  /// request. Separate from [RequestSnapshot] itself so the UI can display
  /// them independently.
  final Map<String, dynamic> params;

  final DateTime requestedAt;

  const RequestSnapshot({
    required this.providerId,
    required this.providerDisplayName,
    required this.modelId,
    required this.modelDisplayName,
    required this.credentialId,
    required this.params,
    required this.requestedAt,
  });

  Map<String, dynamic> toJson() => {
        'providerId': providerId,
        'providerDisplayName': providerDisplayName,
        'modelId': modelId,
        'modelDisplayName': modelDisplayName,
        'credentialId': credentialId,
        'params': params,
        'requestedAt': requestedAt.toIso8601String(),
      };

  factory RequestSnapshot.fromJson(Map<String, dynamic> json) =>
      RequestSnapshot(
        providerId: json['providerId'] as String? ?? '',
        providerDisplayName: json['providerDisplayName'] as String? ?? '',
        modelId: json['modelId'] as String? ?? '',
        modelDisplayName: json['modelDisplayName'] as String? ?? '',
        credentialId: json['credentialId'] as String? ?? '',
        params: json['params'] is Map
            ? Map<String, dynamic>.from(json['params'] as Map)
            : {},
        requestedAt: json['requestedAt'] != null
            ? DateTime.tryParse(json['requestedAt'] as String) ??
                DateTime.now()
            : DateTime.now(),
      );

  /// Serialise to a JSON string for SQLite storage.
  String toDbString() => jsonEncode(toJson());

  /// Deserialise from a SQLite string. Returns null on parse failure.
  static RequestSnapshot? fromDbString(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    try {
      return RequestSnapshot.fromJson(
          jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      return null;
    }
  }
}
