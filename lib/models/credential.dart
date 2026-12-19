import 'provider_definition.dart';

/// Metadata for a stored credential.
/// The actual secret is NEVER stored here — it lives in secure storage.
class CredentialMetadata {
  final String credentialId;
  final String providerId;
  final String displayName;
  final AuthType credentialType;
  final DateTime createdAt;
  DateTime? lastUsedAt;
  bool isEnabled;
  bool isDefault;

  CredentialMetadata({
    required this.credentialId,
    required this.providerId,
    required this.displayName,
    required this.credentialType, 
    required this.createdAt,                
    this.lastUsedAt,
    this.isEnabled = true,
    this.isDefault = false,
  });

  CredentialMetadata copyWith({
    String? credentialId,
    String? providerId,
    String? displayName,
    AuthType? credentialType,
    DateTime? createdAt,
    DateTime? lastUsedAt,
    bool? isEnabled,
    bool? isDefault,
  }) {
    return CredentialMetadata(
      credentialId: credentialId ?? this.credentialId,
      providerId: providerId ?? this.providerId,
      displayName: displayName ?? this.displayName,
      credentialType: credentialType ?? this.credentialType,
      createdAt: createdAt ?? this.createdAt,
      lastUsedAt: lastUsedAt ?? this.lastUsedAt,
      isEnabled: isEnabled ?? this.isEnabled,
      isDefault: isDefault ?? this.isDefault,
    );
  }

  Map<String, dynamic> toDb() => {
        'credentialId': credentialId,
        'providerId': providerId,
        'displayName': displayName,
        'credentialType': credentialType.name,
        'createdAt': createdAt.toIso8601String(),
        'lastUsedAt': lastUsedAt?.toIso8601String(),
        'isEnabled': isEnabled ? 1 : 0,
        'isDefault': isDefault ? 1 : 0,
      };

  factory CredentialMetadata.fromDb(Map<String, dynamic> row) {
    return CredentialMetadata(
      credentialId: row['credentialId'] as String,
      providerId: row['providerId'] as String,
      displayName: row['displayName'] as String,
      credentialType: AuthType.values.firstWhere(
        (e) => e.name == row['credentialType'],
        orElse: () => AuthType.apiKey,
      ),
      createdAt: DateTime.parse(row['createdAt'] as String),
      lastUsedAt: row['lastUsedAt'] != null
          ? DateTime.tryParse(row['lastUsedAt'] as String)
          : null,
      isEnabled: (row['isEnabled'] as int) == 1,
      isDefault: (row['isDefault'] as int) == 1,
    );
  }

  /// Export-safe representation — no secrets.
  Map<String, dynamic> toJson() => {
        'credentialId': credentialId,
        'providerId': providerId,
        'displayName': displayName,
        'credentialType': credentialType.name,
        'createdAt': createdAt.toIso8601String(),
        'lastUsedAt': lastUsedAt?.toIso8601String(),
        'isEnabled': isEnabled,
        'isDefault': isDefault,
      };

  factory CredentialMetadata.fromJson(Map<String, dynamic> json) =>
      CredentialMetadata.fromDb({
        ...json,
        'isEnabled': json['isEnabled'] == true ? 1 : 0,
        'isDefault': json['isDefault'] == true ? 1 : 0,
      });
}
