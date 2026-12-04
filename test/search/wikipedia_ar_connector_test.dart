import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:local_ai_assistant/search/guarded_http.dart';
import 'package:local_ai_assistant/search/network_policy.dart';
import 'package:local_ai_assistant/search/search_models.dart';
import 'package:local_ai_assistant/search/wikipedia_ar_connector.dart';

void main() {
  final fixed = DateTime.utc(2026, 12, 4, 13);
  final w = WikipediaArConnector(clock: () => fixed);
  final r = SearchResult(
      sourceId: 'wikipedia_ar:القاهرة',
      title: 'القاهرة',
      url: Uri.parse('https://ar.wikipedia.org/wiki/x'));

  group('URLs', () {
    test(
        'search URL: official OpenSearch, Arabic encoded, at most 3, redirects resolved',
        () {
      final u =
          w.searchUrl(const SearchQuery('الذكاء الاصطناعي', maxResults: 10));
      expect(u.scheme, 'https');
      expect(u.host, 'ar.wikipedia.org');
      expect(u.path, '/w/api.php');
      expect(u.queryParameters['action'], 'opensearch');
      expect(u.queryParameters['search'], 'الذكاء الاصطناعي');
      expect(u.queryParameters['limit'], '3');
      expect(u.queryParameters['namespace'], '0');
      expect(u.queryParameters['format'], 'json');
      expect(u.queryParameters['redirects'], 'resolve');
      expect(u.toString(), contains('%D8%A7%D9%84%D8%B0%D9%83%D8%A7%D8%A1'));
      expect(u.toString(), isNot(contains('en.wikipedia')));
    });

    test('summary/article URLs encode "/" and spaces', () {
      expect(w.summaryUrl('TCP/IP').toString(),
          'https://ar.wikipedia.org/api/rest_v1/page/summary/TCP%2FIP');
      expect(w.articleUrl('مصر القديمة').toString(),
          'https://ar.wikipedia.org/wiki/${Uri.encodeComponent('مصر_القديمة')}');
    });

    test('User-Agent is descriptive and contains no personal data', () {
      expect(WikipediaArConnector.userAgent, contains('Basit/'));
      expect(WikipediaArConnector.userAgent, contains('app.localai.assistant'));
      expect(WikipediaArConnector.userAgent, isNot(contains('@')));
    });
  });

  group('parsing', () {
    test(
        'OpenSearch: up to 3 titles; URLs built locally, not taken from the response',
        () {
      final res = w.parseOpenSearch([
        'q',
        ['أ', 'ب', 'ج', 'د'],
        ['', '', '', ''],
        ['https://evil.example/a', 'x', 'y', 'z'],
      ], 3);
      expect(res.map((e) => e.title), ['أ', 'ب', 'ج']);
      expect(res.first.url.host, 'ar.wikipedia.org');
    });

    test('OpenSearch schema change is an invalid response, not a crash', () {
      for (final bad in [
        null,
        {},
        'x',
        ['q'],
        ['q', 'not-a-list']
      ]) {
        expect(() => w.parseOpenSearch(bad, 3), throwsA(isA<SearchException>()),
            reason: '$bad');
      }
      expect(
          w
              .parseOpenSearch([
                'q',
                [1, null, '', 'صحيح']
              ], 3)
              .single
              .title,
          'صحيح');
    });

    test(
        'summary: keeps source, license, retrieval date; rejects disambiguation/empty/other language',
        () {
      final e = w.parseSummary({
        'type': 'standard',
        'title': 'القاهرة',
        'lang': 'ar',
        'timestamp': '2026-12-01T15:27:18Z',
        'extract': 'القاهرة   هي عاصمة\nمصر.',
      }, r)!;
      expect(e.title, 'القاهرة');
      expect(e.url.toString(),
          'https://ar.wikipedia.org/wiki/${Uri.encodeComponent('القاهرة')}');
      expect(e.snippet, 'القاهرة هي عاصمة مصر.');
      expect(e.retrievedAt, fixed);
      expect(e.publishedAt, DateTime.utc(2026, 12, 1, 15, 27, 18));
      expect(e.licenseId, 'CC BY-SA 4.0');
      expect(e.providerNameAr, 'ويكيبيديا العربية');

      expect(w.parseSummary({'type': 'disambiguation', 'extract': 'x'}, r),
          isNull);
      expect(w.parseSummary({'type': 'standard', 'extract': '  '}, r), isNull);
      expect(
          w.parseSummary({'type': 'standard', 'lang': 'en', 'extract': 'x'}, r),
          isNull);
      expect(() => w.parseSummary(['x'], r), throwsA(isA<SearchException>()));
    });

    test('long extracts are clipped at a word boundary', () {
      final long = List.filled(400, 'كلمة').join(' ');
      final c =
          WikipediaArConnector.clip(long, WikipediaArConnector.maxSnippetChars);
      expect(c.length,
          lessThanOrEqualTo(WikipediaArConnector.maxSnippetChars + 1));
      expect(c.endsWith('…'), isTrue);
    });
  });

  group('against a local fake of the two endpoints', () {
    late HttpServer server;
    final paths = <String>[];
    setUp(() async {
      paths.clear();
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((req) async {
        paths.add(req.uri.toString());
        final res = req.response..headers.contentType = ContentType.json;
        if (req.uri.path == '/w/api.php') {
          res.write(jsonEncode([
            req.uri.queryParameters['search'],
            ['القاهرة', 'TCP/IP'],
            ['', ''],
            ['', '']
          ]));
        } else if (req.uri.path.startsWith('/api/rest_v1/page/summary/')) {
          final t = req.uri.pathSegments.last; // already decoded
          res.write(jsonEncode({
            'type': 'standard',
            'title': t.replaceAll('_', ' '),
            'lang': 'ar',
            'extract': 'نص $t'
          }));
        } else {
          res.statusCode = 404;
        }
        await res.close();
      });
    });
    tearDown(() => server.close(force: true));

    test('search + fetchDocument use only the two official paths', () async {
      final base = Uri.parse('http://localhost:${server.port}');
      final conn = WikipediaArConnector(
        baseUri: base,
        client: GuardedJsonClient(
          policy: NetworkPolicy({'localhost'},
              requireHttps: false, allowedPorts: {server.port}),
          userAgent: WikipediaArConnector.userAgent,
          checkPeerAddress: false,
        ),
      );
      final deadline = DateTime.now().add(const Duration(seconds: 5));
      final resp =
          await conn.search(const SearchQuery('القاهرة'), deadline: deadline);
      expect(resp.results.length, 2);
      final docs = [
        for (final x in resp.results)
          await conn.fetchDocument(x, deadline: deadline)
      ];
      expect(docs.map((d) => d!.snippet), ['نص القاهرة', 'نص TCP/IP']);
      expect(paths[0], startsWith('/w/api.php?action=opensearch'));
      expect(paths[2], '/api/rest_v1/page/summary/TCP%2FIP');
    });
  });
}
