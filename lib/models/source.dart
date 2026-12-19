/// Sources and citations for web search results.
library;

/// A web page, document, or other resource retrieved during tool execution.
class Source {
  /// Stable ID, unique within a message. Typically the URL or a UUID.
  final String id;

  /// The canonical URL of this source.
  final String url;

  /// Page or document title (may be empty for raw fetch results).
  final String title;

  /// A short excerpt relevant to the query.
  final String snippet;

  /// The domain name extracted from [url] for display.
  final String domain;

  /// When this source was retrieved (UTC).
  final DateTime retrievedAt;

  /// Publication date of the source content, if known.
  final DateTime? publishedAt;

  const Source({
    required this.id,
    required this.url,
    required this.title,
    required this.snippet,
    required this.domain,
    required this.retrievedAt,
    this.publishedAt,
  });

  /// Extracts [domain] from [url] automatically.
  factory Source.fromUrl({
    required String id,
    required String url,
    required String title,
    required String snippet,
    DateTime? retrievedAt,
    DateTime? publishedAt,
  }) {
    final uri = Uri.tryParse(url);
    final domain = uri?.host ?? url;
    return Source(
      id: id,
      url: url,
      title: title,
      snippet: snippet,
      domain: domain,
      retrievedAt: retrievedAt ?? DateTime.now().toUtc(),
      publishedAt: publishedAt,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'url': url,
    'title': title,
    'snippet': snippet,
    'domain': domain,
    'retrievedAt': retrievedAt.toIso8601String(),
    if (publishedAt != null) 'publishedAt': publishedAt!.toIso8601String(),
  };

  factory Source.fromJson(Map<String, dynamic> json) => Source(
    id: json['id'] as String,
    url: json['url'] as String,
    title: json['title'] as String? ?? '',
    snippet: json['snippet'] as String? ?? '',
    domain: json['domain'] as String? ?? '',
    retrievedAt:
        DateTime.tryParse(json['retrievedAt'] as String? ?? '') ??
        DateTime.now().toUtc(),
    publishedAt: json['publishedAt'] != null
        ? DateTime.tryParse(json['publishedAt'] as String)
        : null,
  );

  @override
  String toString() => 'Source(id=$id, domain=$domain, title=$title)';
}

/// A reference from a message response back to a [Source].
///
/// Citations are created by the tool result post-processor when it detects
/// source references in the assistant response. They are displayed as
/// inline badges in the message bubble.
///
/// Design: citations are matched to sources by [sourceId]. The [quotedText]
/// field optionally highlights which portion of the response came from the
/// source. Citations are never invented — they are only created when a real
/// [Source] with that ID exists on the same message.
class Citation {
  /// Matches [Source.id] on the same message.
  final String sourceId;

  /// A short quoted portion of the source that supported this statement.
  /// Null when the citation is to the source as a whole.
  final String? quotedText;

  const Citation({required this.sourceId, this.quotedText});

  Map<String, dynamic> toJson() => {
    'sourceId': sourceId,
    if (quotedText != null) 'quotedText': quotedText,
  };

  factory Citation.fromJson(Map<String, dynamic> json) => Citation(
    sourceId: json['sourceId'] as String,
    quotedText: json['quotedText'] as String?,
  );
}
