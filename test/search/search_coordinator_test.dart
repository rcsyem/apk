import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:local_ai_assistant/search/search_cache.dart';
import 'package:local_ai_assistant/search/search_coordinator.dart';
import 'package:local_ai_assistant/search/search_models.dart';
import '../helpers/fake_search.dart';

void main() {
  late FakeConnector conn;
  late DateTime now;
  late SearchCoordinator co;

  setUp(() {
    conn = FakeConnector();
    now = DateTime.utc(2026, 12, 4, 12);
    co = SearchCoordinator(
      generate: (_, __) => const Stream.empty(),
      router: SearchRouter([conn]),
      cache: SearchMemoryCache(clock: () => now),
      clock: () => now,
    );
  });

  test('results: at most 3, each snippet bound to its source', () async {
    conn.titles = ['أ', 'ب', 'ج', 'د', 'هـ'];
    final o = await co.run('موضوع');
    expect(o.kind, SearchOutcomeKind.results);
    expect(o.evidence.length, 3);
    expect(o.evidence.map((e) => e.snippet), ['نص أ', 'نص ب', 'نص ج']);
    expect(conn.queries, ['موضوع']);
  });

  test('duplicates and off-allowlist URLs are dropped', () async {
    conn.titles = ['أ', 'أ', 'ب'];
    final o = await co.run('x');
    expect(o.evidence.map((e) => e.title), ['أ', 'ب']);
  });

  test('no hits or no usable pages -> noResults (never invented sources)',
      () async {
    conn.titles = [];
    expect((await co.run('x')).kind, SearchOutcomeKind.noResults);
    conn.titles = ['أ'];
    conn.emptyDocs = {'أ'};
    expect((await co.run('y')).kind, SearchOutcomeKind.noResults);
  });

  test('one page failing drops only that page', () async {
    conn.docErrors = {'ب': SearchException(SearchFailureKind.httpError, '404')};
    final o = await co.run('x');
    expect(o.evidence.map((e) => e.title), ['أ', 'ج']);
  });

  test('search failure becomes a failed outcome, never an exception', () async {
    conn.searchError = SearchException(SearchFailureKind.offline);
    final o = await co.run('x');
    expect(o.kind, SearchOutcomeKind.failed);
    expect(o.failure!.kind, SearchFailureKind.offline);
    expect(SearchCoordinator.reasonAr(o.failure), 'لا يوجد اتصال بالإنترنت');
  });

  test('429 starts a cooldown honouring Retry-After; no request during it',
      () async {
    conn.searchError = SearchException(
        SearchFailureKind.rateLimited, '429', const Duration(seconds: 30));
    expect((await co.run('x')).kind, SearchOutcomeKind.failed);
    conn.searchError = null;
    now = now.add(const Duration(seconds: 10));
    final o = await co.run('x');
    expect(o.failure!.kind, SearchFailureKind.rateLimited);
    expect(conn.queries.length, 1);
    now = now.add(const Duration(seconds: 25));
    expect((await co.run('x')).kind, SearchOutcomeKind.results);
    expect(conn.queries.length, 2);
  });

  test('memory cache: hit within TTL, miss after; clear() empties it',
      () async {
    await co.run('القاهرة');
    await co.run('  القاهرة ');
    expect(conn.queries.length, 1);
    now = now.add(const Duration(minutes: 11));
    await co.run('القاهرة');
    expect(conn.queries.length, 2);
    co.cache.clear();
    expect(co.cache.length, 0);
  });

  test('cancellation ends the search as failed/cancelled', () async {
    conn.hold = Completer<void>();
    final token = SearchCancelToken();
    final f = co.run('x', cancel: token);
    token.cancel();
    conn.hold!.complete();
    final o = await f;
    expect(o.failure!.kind, SearchFailureKind.cancelled);
  });

  test('the router never switches provider on failure', () {
    final r = SearchRouter([conn]);
    expect(r.active.id, 'fake');
    expect(() => r.select('other'), throwsArgumentError);
  });

  test('query is re-sanitised before it leaves the device', () async {
    await co.run('«نهر النيل» a@b.com');
    expect(conn.queries.single, 'نهر النيل');
  });
}
