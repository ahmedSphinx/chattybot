/// Token usage and estimated cost for a single assistant generation.
class UsageInfo {
  final int? inputTokens;
  final int? outputTokens;
  final int? totalTokens;

  /// Estimated cost in USD. Null if pricing is unavailable.
  final double? estimatedCostUsd;

  const UsageInfo({
    this.inputTokens,
    this.outputTokens,
    this.totalTokens,
    this.estimatedCostUsd,
  });

  bool get isAvailable =>
      inputTokens != null || outputTokens != null || totalTokens != null;

  UsageInfo copyWith({
    int? inputTokens,
    int? outputTokens,
    int? totalTokens,
    double? estimatedCostUsd,
  }) =>
      UsageInfo(
        inputTokens: inputTokens ?? this.inputTokens,
        outputTokens: outputTokens ?? this.outputTokens,
        totalTokens: totalTokens ?? this.totalTokens,
        estimatedCostUsd: estimatedCostUsd ?? this.estimatedCostUsd,
      );

  Map<String, dynamic> toJson() => {
        'inputTokens': inputTokens,
        'outputTokens': outputTokens,
        'totalTokens': totalTokens,
        'estimatedCostUsd': estimatedCostUsd,
      };

  factory UsageInfo.fromJson(Map<String, dynamic> json) => UsageInfo(
        inputTokens: json['inputTokens'] as int?,
        outputTokens: json['outputTokens'] as int?,
        totalTokens: json['totalTokens'] as int?,
        estimatedCostUsd: (json['estimatedCostUsd'] as num?)?.toDouble(),
      );
}
