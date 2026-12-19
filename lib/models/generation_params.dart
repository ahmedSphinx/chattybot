/// Generation parameters for a chat request.
/// All fields are optional — only non-null values are sent to the provider.
class GenerationParams {
  final double? temperature;
  final double? topP;
  final int? maxTokens;

  const GenerationParams({
    this.temperature,
    this.topP,
    this.maxTokens,
  });

  static const GenerationParams defaults = GenerationParams();

  Map<String, dynamic> toMap() => {
        if (temperature != null) 'temperature': temperature,
        if (topP != null) 'top_p': topP,
        if (maxTokens != null) 'max_tokens': maxTokens,
      };

  GenerationParams copyWith({
    double? temperature,
    double? topP,
    int? maxTokens,
    bool clearTemperature = false,
    bool clearTopP = false,
    bool clearMaxTokens = false,
  }) =>
      GenerationParams(
        temperature: clearTemperature ? null : temperature ?? this.temperature,
        topP: clearTopP ? null : topP ?? this.topP,
        maxTokens: clearMaxTokens ? null : maxTokens ?? this.maxTokens,
      );

  bool get isDefault =>
      temperature == null && topP == null && maxTokens == null;
}
