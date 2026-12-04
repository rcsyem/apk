import 'dart:async';
import 'package:local_ai_assistant/search/search_connector.dart';
import 'package:local_ai_assistant/search/search_models.dart';

/// Scripted connector (no network) for coordinator and chat tests.
class FakeConnector implements SearchConnector {
  List<String> titles = ['أ', 'ب', 'ج'];
  SearchException? searchError;
  Map<String, SearchException> docErrors = {};
  Set<String> emptyDocs = {};
  final queries = <String>[];
  int docCalls = 0;
  Completer<void>? hold;
  String? snippetOverride;

  @override
  String get id => 'fake';
  @override
  String get nameAr => 'مصدر تجريبي';
  @override
  Set<String> get allowedHosts => {'ar.wikipedia.org'};

  Uri url(String t) =>
      Uri.parse('https://ar.wikipedia.org/wiki/${Uri.encodeComponent(t)}');

  @override
  Future<SearchResponse> search(SearchQuery query,
      {required DateTime deadline, SearchCancelToken? cancel}) async {
    queries.add(query.text);
    if (hold != null) await hold!.future;
    cancel?.throwIfCancelled();
    if (searchError != null) throw searchError!;
    return SearchResponse([
      for (final t in titles)
        SearchResult(sourceId: 'fake:$t', title: t, url: url(t))
    ]);
  }

  @override
  Future<Evidence?> fetchDocument(SearchResult r,
      {required DateTime deadline, SearchCancelToken? cancel}) async {
    docCalls++;
    final err = docErrors[r.title];
    if (err != null) throw err;
    if (emptyDocs.contains(r.title)) return null;
    return Evidence(
      sourceId: r.sourceId,
      title: r.title,
      url: r.url,
      snippet: snippetOverride ?? 'نص ${r.title}',
      retrievedAt: DateTime.utc(2026, 12, 4),
      licenseId: 'CC BY-SA 4.0',
      licenseUrl: Uri.parse('https://creativecommons.org/licenses/by-sa/4.0/'),
      sourceType: SourceType.encyclopedia,
      providerNameAr: nameAr,
    );
  }
}
