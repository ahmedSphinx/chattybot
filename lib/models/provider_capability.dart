/// Canonical string keys used in [AIProvider.providerCapabilities].
///
/// All adapters MUST reference these constants instead of raw string literals.
/// This gives compile-time safety: a typo becomes a compile error, not a
/// silent wrong capability declaration.
///
/// Usage:
/// ```dart
/// @override
/// Set<String> get providerCapabilities => {
///   ProviderCapability.text,
///   ProviderCapability.streaming,
///   ProviderCapability.vision,
/// };
/// ```
///
/// Future capability-filtering code (e.g., "find all configured providers
/// that support vision") relies on every adapter using identical strings.
abstract final class ProviderCapability {
  ProviderCapability._();

  /// Basic text generation.
  static const String text = 'text';

  /// Server-sent event streaming.
  static const String streaming = 'streaming';

  /// Image input / vision understanding.
  static const String vision = 'vision';

  /// Audio input processing.
  static const String audio = 'audio';

  /// Function calling / tool use.
  static const String tools = 'tools';

  /// Extended reasoning / chain-of-thought (e.g. o1, Sonnet extended thinking).
  static const String reasoning = 'reasoning';

  /// Structured JSON output mode.
  static const String structuredOutput = 'structuredOutput';

  /// Image generation (text → image).
  static const String imageGeneration = 'imageGeneration';

  /// Built-in web search capability (e.g. Perplexity, Cohere).
  static const String webSearch = 'webSearch';

  /// All known capability keys — useful for validation.
  static const Set<String> all = {
    text,
    streaming,
    vision,
    audio,
    tools,
    reasoning,
    structuredOutput,
    imageGeneration,
    webSearch,
  };
}
