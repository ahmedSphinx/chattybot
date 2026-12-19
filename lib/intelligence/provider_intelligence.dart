/// Provider Intelligence — static metadata describing what each provider is,
/// how to set it up, and when to use it.
///
/// Design rules:
///   - No secrets, credentials, or API keys ever live here.
///   - These are descriptive facts, not operational state.
///   - All fields are optional — unknown data is represented as null.
///   - Provenance is tracked so stale or uncurated data is identifiable.
///   - The catalog (in intelligence_catalog.dart) is the only place these
///     records are constructed. UI code reads them; it never creates them.

library;

// ═══════════════════════════════════════════════════════════════════════════
// ENUMS
// ═══════════════════════════════════════════════════════════════════════════

/// Where a piece of provider/model intelligence data came from.
enum IntelligenceSource {
  /// Curated by the ChattyBot team from official provider documentation.
  curatedOfficial,

  /// Derived from official pricing/limit pages (may lag actual values).
  officialPricingPage,

  /// Based on general knowledge of the provider ecosystem.
  curated,

  /// Not yet determined — data in this record has not been verified.
  unknown,
}

// ═══════════════════════════════════════════════════════════════════════════
// OFFICIAL LINK
// ═══════════════════════════════════════════════════════════════════════════

/// A labelled hyperlink to an official resource.
///
/// All URLs must be verified official provider URLs.
/// Do NOT invent or guess URLs — leave [url] null if unverified.
class OfficialLink {
  /// Human-readable label, e.g. 'API Keys Dashboard'.
  final String label;

  /// Fully-qualified URL. Null when unverified.
  final String? url;

  const OfficialLink({required this.label, this.url});
}

// ═══════════════════════════════════════════════════════════════════════════
// CREDENTIAL GUIDE
// ═══════════════════════════════════════════════════════════════════════════

/// Step-by-step instructions for obtaining and configuring a credential.
///
/// Instructions differ significantly between cloud providers (create API key
/// in a dashboard) and local providers (install + start a server).
class CredentialGuide {
  /// What kind of credential this provider uses, in plain language.
  /// Example: 'API key from the OpenAI platform dashboard'
  final String credentialType;

  /// Ordered list of steps the user must follow.
  final List<String> steps;

  /// Where to find the credential (UI location or URL label).
  /// Example: 'platform.openai.com → API keys → Create new key'
  final String? whereToFind;

  /// What permissions or settings are recommended when creating the key.
  final String? permissionsNote;

  /// Common errors and their fixes.
  final List<String> commonErrors;

  /// Link to the official credential/API-key page.
  final OfficialLink? officialLink;

  const CredentialGuide({
    required this.credentialType,
    required this.steps,
    this.whereToFind,
    this.permissionsNote,
    this.commonErrors = const [],
    this.officialLink,
  });
}

// ═══════════════════════════════════════════════════════════════════════════
// PROVIDER GUIDE
// ═══════════════════════════════════════════════════════════════════════════

/// Human-friendly guide for a provider.
///
/// Covers account creation, setup, limits, billing, and troubleshooting.
/// Everything here is descriptive — no operational state.
class ProviderGuide {
  // ── Description ───────────────────────────────────────────────────────────

  /// One-sentence description of what this provider is.
  final String description;

  /// What this provider is particularly good at.
  final List<String> strengths;

  /// Known limitations or weaknesses.
  final List<String> limitations;

  /// Situations where this provider is the right choice.
  final List<String> recommendedFor;

  // ── Account & billing ────────────────────────────────────────────────────

  /// Whether a free tier exists (true/false/null = unknown).
  final bool? hasFreeTier;

  /// Description of the free tier, if any.
  final String? freeTierDescription;

  /// How billing works, in plain language.
  final String? billingModel;

  /// Relevant limits (rate limits, model limits, context limits, etc.)
  final List<String> limits;

  // ── Setup instructions ────────────────────────────────────────────────────

  /// Ordered steps to get from zero to a working connection.
  final List<String> setupSteps;

  /// How to test that the connection is working.
  final String? testingTip;

  // ── Credential guide ──────────────────────────────────────────────────────

  /// Instructions for obtaining and entering credentials.
  /// Null for no-auth providers (Ollama, LM Studio, vLLM).
  final CredentialGuide? credentialGuide;

  // ── Troubleshooting ───────────────────────────────────────────────────────

  /// Common problems and their solutions.
  final List<String> troubleshooting;

  // ── Official links ────────────────────────────────────────────────────────

  /// Official documentation, dashboard, pricing, and other resources.
  final List<OfficialLink> officialLinks;

  // ── Provenance ────────────────────────────────────────────────────────────

  final IntelligenceSource source;
  final String? catalogVersion;

  const ProviderGuide({
    required this.description,
    this.strengths = const [],
    this.limitations = const [],
    this.recommendedFor = const [],
    this.hasFreeTier,
    this.freeTierDescription,
    this.billingModel,
    this.limits = const [],
    this.setupSteps = const [],
    this.testingTip,
    this.credentialGuide,
    this.troubleshooting = const [],
    this.officialLinks = const [],
    this.source = IntelligenceSource.curated,
    this.catalogVersion,
  });
}

// ═══════════════════════════════════════════════════════════════════════════
// PROVIDER INTELLIGENCE
// ═══════════════════════════════════════════════════════════════════════════

/// The complete intelligence record for a single provider.
///
/// Keyed by [providerId] which matches [ProviderDefinition.id].
class ProviderIntelligence {
  /// Matches [ProviderDefinition.id] exactly.
  final String providerId;

  /// Human-readable name (may differ from ProviderDefinition.displayName for
  /// cases like 'xAI' vs 'xAI (Grok)').
  final String displayName;

  /// Short tagline shown in provider cards.
  final String tagline;

  /// Full guide for setup, credentials, and troubleshooting.
  final ProviderGuide guide;
  
  const ProviderIntelligence({
    required this.providerId,
    required this.displayName,
    required this.tagline,
    required this.guide,
  });
}
