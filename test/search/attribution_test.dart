import 'package:flutter_test/flutter_test.dart';
import 'package:local_ai_assistant/search/evidence_guard.dart';
import 'package:local_ai_assistant/search/evidence_prompt.dart';
import 'package:local_ai_assistant/search/search_models.dart';
import 'package:local_ai_assistant/search/wikipedia_ar_connector.dart';

/// Attribution checks for Wikipedia content (see
/// docs/WIKIPEDIA_LICENSE_REVIEW.md). These test that the app carries the
/// data the review lists; they do not establish legal compliance.
void main() {
  final fixed = DateTime.utc(2026, 12, 4, 13);
  final w = WikipediaArConnector(clock: () => fixed);
  SearchResult res(String t) =>
      SearchResult(sourceId: 'wikipedia_ar:$t', title: t, url: w.articleUrl(t));

  Evidence summary(String title, Object? revision) => w.parseSummary({
        'type': 'standard',
        'title': title,
        'lang': 'ar',
        'revision': revision,
        'extract': 'نص المقال.',
      }, res(title))!;

  group('connector: attribution data', () {
    test('license is CC BY-SA 4.0 with its canonical URI', () {
      final e = summary('مصر', '78277173');
      expect(e.licenseId, 'CC BY-SA 4.0');
      expect(e.licenseUrl.toString(),
          'https://creativecommons.org/licenses/by-sa/4.0/');
    });

    test('revision id gives a permanent link on the same site', () {
      final e = summary('مصر', '78277173');
      expect(e.revisionId, '78277173');
      expect(e.revisionUrl.toString(),
          'https://ar.wikipedia.org/w/index.php?oldid=78277173');
      expect(summary('مصر', 78277173).revisionUrl.toString(),
          'https://ar.wikipedia.org/w/index.php?oldid=78277173');
    });

    test('a non-numeric or odd revision gives no link (never copied as text)',
        () {
      for (final bad in [
        null,
        '',
        '0',
        '-5',
        'abc',
        '12&title=x',
        '12 34',
        'https://evil.example/',
        '1234567890123',
      ]) {
        final e = summary('مصر', bad);
        expect(e.revisionUrl, isNull, reason: '$bad');
        expect(e.revisionId, isNull, reason: '$bad');
      }
    });

    test('history link lists the authors and encodes the title safely', () {
      expect(summary('مصر', null).historyUrl.toString(),
          'https://ar.wikipedia.org/w/index.php?title=${Uri.encodeComponent('مصر')}&action=history');
      final h = summary('A&B/C D', null).historyUrl!;
      expect(h.host, 'ar.wikipedia.org');
      expect(h.queryParameters['title'], 'A&B/C_D');
      expect(h.queryParameters['action'], 'history');
    });

    test('screening keeps the attribution fields', () {
      final e = summary('القاهرة', '42');
      final out = EvidenceGuard.screen([
        Evidence(
          sourceId: e.sourceId,
          title: e.title,
          url: e.url,
          snippet: 'القاهرة عاصمة جمهورية مصر العربية وأكبر مدنها.',
          retrievedAt: e.retrievedAt,
          licenseId: e.licenseId,
          licenseUrl: e.licenseUrl,
          sourceType: e.sourceType,
          providerNameAr: e.providerNameAr,
          revisionId: e.revisionId,
          revisionUrl: e.revisionUrl,
          historyUrl: e.historyUrl,
        )
      ]);
      expect(out.single.revisionUrl, e.revisionUrl);
      expect(out.single.historyUrl, e.historyUrl);
      expect(out.single.revisionId, '42');
    });
  });

  group('saved source block', () {
    final o = SearchOutcome.results(
        'القاهرة',
        [summary('القاهرة', '111'), summary('TCP/IP', null)],
        'ويكيبيديا العربية');
    final saved = EvidencePrompt.append(
        'القاهرة عاصمة مصر [1].', EvidencePrompt.resultsBlock(o));
    final p = EvidencePrompt.parse(saved);

    test('each source keeps title, page link, revision and authors link', () {
      expect(p.block!.sources.length, 2);
      final a = p.block!.sources[0];
      expect(a.title, 'القاهرة');
      expect(a.url, w.articleUrl('القاهرة').toString());
      expect(a.revisionUrl, 'https://ar.wikipedia.org/w/index.php?oldid=111');
      expect(a.historyUrl, w.historyUrl('القاهرة').toString());
      final b = p.block!.sources[1];
      expect(b.url, 'https://ar.wikipedia.org/wiki/TCP%2FIP');
      expect(b.revisionUrl, isNull);
      expect(b.historyUrl, w.historyUrl('TCP/IP').toString());
    });

    test('footer: date, license name + URI, authors, rewrite notice, trademark',
        () {
      final f = p.block!.footer;
      expect(f, contains('تاريخ الاسترجاع: 2026-12-04'));
      expect(
          f,
          contains(
              'CC BY-SA 4.0: https://creativecommons.org/licenses/by-sa/4.0/'));
      expect(f, contains('مساهمو ويكيبيديا العربية'));
      expect(f, contains(EvidencePrompt.modifiedPrefix));
      expect(f, contains('ليست نصاً منقولاً'));
      expect(f, contains('غير مرتبط بها ولا تعتمده'));
      expect(p.block!.hasModifiedNotice, isTrue);
    });

    test('the block never reaches the model as history', () {
      expect(EvidencePrompt.strip(saved), 'القاهرة عاصمة مصر [1].');
    });

    test('attribution links on another host or not https are dropped', () {
      const m = EvidencePrompt.marker;
      final p2 = EvidencePrompt.parse('رد\n\n$mرأس\n'
          '[1] أ | https://ar.wikipedia.org/wiki/x\n'
          'نسخة [1]: https://evil.example/w/index.php?oldid=1\n'
          'المؤلفون [1]: http://ar.wikipedia.org/w/index.php?title=x&action=history\n'
          'نسخة [2]: https://ar.wikipedia.org/w/index.php?oldid=2\n'
          'المؤلفون [1]: https://user@ar.wikipedia.org/x');
      final s = p2.block!.sources.single;
      expect(s.revisionUrl, isNull);
      expect(s.historyUrl, isNull);
    });

    test('answers saved in the old format still parse, without the notice', () {
      const m = EvidencePrompt.marker;
      final old = EvidencePrompt.parse('رد [1].\n\n$mاستُخدم بحث خارجي.\n'
          'المصادر:\n[1] أ | https://ar.wikipedia.org/wiki/x\n'
          'تاريخ الاسترجاع: 2026-12-04 · النصوص من ويكيبيديا العربية متاحة بموجب CC BY-SA 4.0: '
          'https://creativecommons.org/licenses/by-sa/4.0/deed.ar');
      expect(old.block!.sources.single.title, 'أ');
      expect(old.block!.hasModifiedNotice, isFalse);
    });
  });
}
