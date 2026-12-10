import 'guarded_http.dart';
import 'network_policy.dart';
import 'search_connector.dart';
import 'search_models.dart';

/// Arabic Wikipedia via the official MediaWiki Action API (OpenSearch) and the
/// REST page summary endpoint. No HTML, no scraping, no other language wikis.
///
/// OpenSearch is called with `redirects=resolve` so returned titles are
/// canonical and the summary request needs no redirect (the client follows
/// none; a 3xx is treated as a failure for that page).
class WikipediaArConnector implements SearchConnector {
  WikipediaArConnector(
      {GuardedJsonClient? client, Uri? baseUri, this.clock = DateTime.now})
      : baseUri = baseUri ?? defaultBase,
        _client = client ??
            GuardedJsonClient(
                policy: const NetworkPolicy({host}), userAgent: userAgent);

  static const host = 'ar.wikipedia.org';
  static final defaultBase = Uri.parse('https://$host');

  /// Descriptive, non-personal (spec §3): app name, version, platform, package id.
  static const userAgent =
      'Basit/0.4.10 (Android; app.localai.assistant; on-device assistant) dart-io';

  /// Wikipedia text is dual-licensed CC BY-SA 4.0 + GFDL (Wikimedia Terms of
  /// Use §7); reusers may pick either. Basit uses CC BY-SA 4.0. The URL is the
  /// license's canonical URI, the one Wikipedia's reuse policy names
  /// (CC BY-SA 4.0 §3(a)(1)(C) needs the license text or its URI).
  static const licenseId = 'CC BY-SA 4.0';
  static final licenseUrl =
      Uri.parse('https://creativecommons.org/licenses/by-sa/4.0/');

  /// Conservative per-snippet character cap (not a token budget; spec §10).
  static const maxSnippetChars = 700;

  final Uri baseUri;
  final GuardedJsonClient _client;
  final DateTime Function() clock;

  @override
  String get id => 'wikipedia_ar';
  @override
  String get nameAr => 'ويكيبيديا العربية';
  @override
  Set<String> get allowedHosts => {baseUri.host};

  /// Canonical article URL built from the title (never taken from page text).
  Uri articleUrl(String title) => Uri.parse(
      '${_origin()}/wiki/${Uri.encodeComponent(title.replaceAll(' ', '_'))}');

  /// Page history: lists every contributor (Terms of Use §7 attribution).
  Uri historyUrl(String title) => Uri.parse(
      '${_origin()}/w/index.php?title=${Uri.encodeComponent(title.replaceAll(' ', '_'))}&action=history');

  /// Permanent link to the exact revision the summary came from. Only a
  /// plain positive decimal id is accepted; anything else gives null.
  Uri? revisionUrl(String? revision) {
    if (revision == null || !RegExp(r'^[1-9][0-9]{0,11}$').hasMatch(revision)) {
      return null;
    }
    return Uri.parse('${_origin()}/w/index.php?oldid=$revision');
  }

  Uri summaryUrl(String title) => Uri.parse(
      '${_origin()}/api/rest_v1/page/summary/${Uri.encodeComponent(title.replaceAll(' ', '_'))}');

  Uri searchUrl(SearchQuery q) =>
      baseUri.replace(path: '/w/api.php', queryParameters: {
        'action': 'opensearch',
        'search': q.text,
        'limit': '${q.maxResults.clamp(1, 3)}',
        'namespace': '0',
        'format': 'json',
        'redirects': 'resolve',
      });

  String _origin() =>
      baseUri.hasPort && baseUri.port != 443 && baseUri.port != 80
          ? '${baseUri.scheme}://${baseUri.host}:${baseUri.port}'
          : '${baseUri.scheme}://${baseUri.host}';

  @override
  Future<SearchResponse> search(SearchQuery query,
      {required DateTime deadline, SearchCancelToken? cancel}) async {
    final json = await _client.getJson(searchUrl(query),
        deadline: deadline, cancel: cancel);
    return SearchResponse(parseOpenSearch(json, query.maxResults.clamp(1, 3)));
  }

  /// OpenSearch format: [query, [titles], [descriptions], [urls]].
  List<SearchResult> parseOpenSearch(Object? json, int limit) {
    if (json is! List || json.length < 2 || json[1] is! List) {
      throw SearchException(
          SearchFailureKind.invalidResponse, 'opensearch-shape');
    }
    final out = <SearchResult>[];
    for (final t in json[1] as List) {
      if (t is! String) continue;
      final title = t.trim();
      if (title.isEmpty || title.length > 255) continue;
      out.add(SearchResult(
          sourceId: '$id:$title', title: title, url: articleUrl(title)));
      if (out.length >= limit) break;
    }
    return out;
  }

  @override
  Future<Evidence?> fetchDocument(SearchResult result,
      {required DateTime deadline, SearchCancelToken? cancel}) async {
    final json = await _client.getJson(summaryUrl(result.title),
        deadline: deadline, cancel: cancel);
    return parseSummary(json, result);
  }

  Evidence? parseSummary(Object? json, SearchResult result) {
    if (json is! Map) {
      throw SearchException(SearchFailureKind.invalidResponse, 'summary-shape');
    }
    final type = json['type'];
    if (type is String && type != 'standard') {
      return null; // disambiguation, no-extract, …
    }
    final lang = json['lang'];
    if (lang is String && lang != 'ar') return null;
    final extract = json['extract'];
    if (extract is! String || extract.trim().isEmpty) return null;
    final title =
        (json['title'] is String && (json['title'] as String).trim().isNotEmpty)
            ? (json['title'] as String).trim()
            : result.title;
    final ts = json['timestamp'];
    final rawRev = json['revision'];
    final rev = rawRev is int ? '$rawRev' : (rawRev is String ? rawRev.trim() : null);
    final revUrl = revisionUrl(rev);
    return Evidence(
      sourceId: result.sourceId,
      title: title,
      url: articleUrl(title),
      snippet: clip(extract, maxSnippetChars),
      retrievedAt: clock().toUtc(),
      publishedAt: ts is String ? DateTime.tryParse(ts)?.toUtc() : null,
      licenseId: licenseId,
      licenseUrl: licenseUrl,
      sourceType: SourceType.encyclopedia,
      providerNameAr: nameAr,
      revisionId: revUrl == null ? null : rev,
      revisionUrl: revUrl,
      historyUrl: historyUrl(title),
    );
  }

  /// Collapses whitespace and clips at a word boundary.
  static String clip(String s, int max) {
    final t = s.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (t.length <= max) return t;
    final cut = t.substring(0, max);
    final sp = cut.lastIndexOf(' ');
    return '${(sp > max ~/ 2 ? cut.substring(0, sp) : cut).trim()}…';
  }
}
