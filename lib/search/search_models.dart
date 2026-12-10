/// Basit Search (On-Demand) data types. Spec: Basit Search v1.0 (2 Dec 2026).
///
/// Only [SearchQuery.text] ever leaves the device. Everything else here is local.
library;

/// The only payload sent to a search provider: a short, standalone query
/// derived locally from the current question. Never the conversation.
class SearchQuery {
  const SearchQuery(this.text, {this.language = 'ar', this.maxResults = 3});
  final String text;
  final String language;
  final int maxResults;
}

enum SourceType { encyclopedia, web }

/// One evidence item. Every snippet stays bound to its own source metadata
/// (spec §10: source_id, title, url, snippet, retrieved_at, published_at,
/// license_id/status, source_type).
class Evidence {
  const Evidence({
    required this.sourceId,
    required this.title,
    required this.url,
    required this.snippet,
    required this.retrievedAt,
    this.publishedAt,
    required this.licenseId,
    required this.licenseUrl,
    required this.sourceType,
    required this.providerNameAr,
    this.revisionId,
    this.revisionUrl,
    this.historyUrl,
  });
  final String sourceId;
  final String title;
  final Uri url;
  final String snippet;
  final DateTime retrievedAt;
  final DateTime? publishedAt;
  final String licenseId;
  final Uri licenseUrl;
  final SourceType sourceType;
  final String providerNameAr;

  /// Attribution data (CC BY-SA 4.0 §3(a); Wikimedia Terms of Use §7):
  /// the exact page revision the snippet came from, a permanent link to it,
  /// and the page history that lists its authors. Built locally from the
  /// title and a numeric revision id, never copied from page text.
  final String? revisionId;
  final Uri? revisionUrl;
  final Uri? historyUrl;
}

/// A search hit before its document (summary) has been fetched.
class SearchResult {
  const SearchResult(
      {required this.sourceId, required this.title, required this.url});
  final String sourceId;
  final String title;
  final Uri url;
}

class SearchResponse {
  const SearchResponse(this.results);
  final List<SearchResult> results;
}

enum SearchFailureKind {
  offline,
  timeout,
  cancelled,
  rateLimited,
  httpError,
  invalidResponse,
  tooLarge,
  blockedByPolicy,
  disabled,
}

class SearchException implements Exception {
  SearchException(this.kind, [this.detail, this.retryAfter]);
  final SearchFailureKind kind;
  final String? detail; // never contains keys or headers
  final Duration? retryAfter;
  @override
  String toString() =>
      'SearchException($kind${detail == null ? '' : ': $detail'})';
}

enum SearchOutcomeKind { results, noResults, failed }

/// What the coordinator hands back to the chat layer.
class SearchOutcome {
  const SearchOutcome._(
      this.kind, this.query, this.evidence, this.failure, this.providerNameAr);
  factory SearchOutcome.results(
          String query, List<Evidence> e, String provider) =>
      SearchOutcome._(SearchOutcomeKind.results, query, List.unmodifiable(e),
          null, provider);
  factory SearchOutcome.noResults(String query, String provider) =>
      SearchOutcome._(
          SearchOutcomeKind.noResults, query, const [], null, provider);
  factory SearchOutcome.failed(
          String? query, SearchException f, String provider) =>
      SearchOutcome._(SearchOutcomeKind.failed, query, const [], f, provider);

  final SearchOutcomeKind kind;
  final String? query;
  final List<Evidence> evidence;
  final SearchException? failure;
  final String providerNameAr;
}

/// Cooperative cancellation shared by the coordinator and the HTTP layer.
class SearchCancelToken {
  bool _cancelled = false;
  final List<void Function()> _listeners = [];
  bool get isCancelled => _cancelled;
  void cancel() {
    if (_cancelled) return;
    _cancelled = true;
    for (final l in List.of(_listeners)) {
      l();
    }
    _listeners.clear();
  }

  void onCancel(void Function() l) {
    if (_cancelled) {
      l();
    } else {
      _listeners.add(l);
    }
  }

  void removeListener(void Function() l) => _listeners.remove(l);

  void throwIfCancelled() {
    if (_cancelled) throw SearchException(SearchFailureKind.cancelled);
  }
}
