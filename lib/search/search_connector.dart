import 'search_models.dart';

/// A search provider adapter (spec §5). Connectors never see the conversation:
/// they only receive a [SearchQuery] and a [SearchResult] they produced.
abstract interface class SearchConnector {
  /// Stable id, e.g. `wikipedia_ar`.
  String get id;

  /// Arabic display name shown in the "searching" indicator and source cards.
  String get nameAr;

  /// Exact hostnames this connector may contact or link to.
  Set<String> get allowedHosts;

  Future<SearchResponse> search(SearchQuery query,
      {required DateTime deadline, SearchCancelToken? cancel});

  /// Fetches the allowed document (summary) for one result. Returns null when
  /// the page has no usable text (e.g. disambiguation or empty extract).
  Future<Evidence?> fetchDocument(SearchResult result,
      {required DateTime deadline, SearchCancelToken? cancel});
}
