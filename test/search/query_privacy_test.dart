import 'package:flutter_test/flutter_test.dart';
import 'package:local_ai_assistant/search/query_analyzer.dart';
import 'package:local_ai_assistant/search/query_privacy.dart';

void main() {
  group('redact', () {
    test('e-mail is removed before URLs, then phones and long numbers', () {
      final r = QueryPrivacy.redact(
          'راسل www.sara@example.com أو a.b@site.org https://x.y/z 0555123456 ٠٥٥٥١٢٣٤٥٦');
      expect(r, isNot(contains('@')));
      expect(r, isNot(contains('sara')));
      expect(r, isNot(contains('example')));
      expect(r, isNot(contains('http')));
      expect(r, isNot(contains('0555')));
      expect(r, isNot(contains('٠٥٥٥')));
      expect(QueryPrivacy.redact('حرب 1948'), 'حرب 1948');
    });
  });

  group('assess', () {
    PrivacyAssessment a(String q,
            {String question = '',
            String? previous,
            String raw = '',
            List<String> earlier = const [],
            bool fallback = false,
            bool failed = false}) =>
        QueryPrivacy.assess(q,
            question: question.isEmpty ? q : question,
            previousTurn: previous,
            rawModelOutput: raw,
            earlierUserTexts: earlier,
            usedFallback: fallback,
            analysisFailed: failed);

    test('ordinary topics pass without review', () {
      for (final q in [
        'عاصمة اليابان',
        'ابن سينا',
        'حرب 1948',
        'نهر النيل',
        'الثورة الصناعية',
      ]) {
        expect(a(q).needsReview, isFalse, reason: q);
      }
    });

    test('pattern signals require review', () {
      expect(a('بريد a@b.com').signals, contains(PrivacySignal.email));
      expect(a('موقع www.site.example').signals, contains(PrivacySignal.url));
      expect(a('رقم 055 512 3456').signals, contains(PrivacySignal.phone));
      expect(a('حساب 12345678').signals, contains(PrivacySignal.longNumber));
      expect(a('رقم الهوية').signals, contains(PrivacySignal.idOrAccount));
      expect(a('عنواني في الرياض').signals,
          contains(PrivacySignal.selfDisclosure));
      expect(a('مرض صديقي خالد').signals,
          contains(PrivacySignal.privatePerson));
    });

    test('raw model output that redaction cleaned still triggers review', () {
      final r = a('هاتف أحمد', raw: 'هاتف 0555123456 أحمد');
      expect(r.signals, contains(PrivacySignal.phone));
      expect(r.needsReview, isTrue);
    });

    test('a name the user disclosed earlier is caught in the query', () {
      final r = a('سارة الخطيب',
          question: 'من هي سارة الخطيب؟',
          earlier: ['مرحباً، اسمي سارة الخطيب وأعمل مهندسة']);
      expect(r.signals, contains(PrivacySignal.knownPersonalTerm));
      // Same words with no disclosure anywhere: no signal.
      expect(a('سارة الخطيب', question: 'من هي سارة الخطيب؟').needsReview,
          isFalse);
    });

    test('a private person named in the question is caught after rewriting',
        () {
      final r = a('مرض خالد', question: 'ما مرض صديقي خالد؟');
      expect(r.signals, contains(PrivacySignal.knownPersonalTerm));
    });

    test('words carried over from the previous reply need review', () {
      final r = a('عيادة الدكتور منصور',
          question: 'وما عنوانها؟',
          previous: 'موعدك في عيادة الدكتور منصور يوم الأحد');
      expect(r.signals, contains(PrivacySignal.contextCarryover));
      // Words that are in the current question are fine.
      expect(
          a('عاصمة تونس', question: 'وماذا عن عاصمة تونس؟', previous: 'عاصمة مصر القاهرة')
              .signals,
          isNot(contains(PrivacySignal.contextCarryover)));
    });

    test('Arabic normalisation matches spelling variants', () {
      expect(QueryPrivacy.norm('الأهرامات'), QueryPrivacy.norm('اهرامات'));
      expect(QueryPrivacy.norm('مدرسةٌ'), QueryPrivacy.norm('مدرسه'));
    });

    test('fallback or failed analysis is never auto-sent', () {
      expect(a('عاصمة اليابان', fallback: true).needsReview, isTrue);
      expect(a('عاصمة اليابان', fallback: true, failed: true).signals,
          containsAll([PrivacySignal.analysisFallback, PrivacySignal.analysisFailed]));
      expect(a('').needsReview, isTrue);
    });

    test('every signal has an Arabic reason', () {
      for (final s in PrivacySignal.values) {
        expect(QueryPrivacy.reasonAr(s), isNotEmpty);
      }
    });
  });

  group('QueryAnalyzer integration', () {
    test('engine failure path: fallback query marked analysisFailed', () {
      final q = QueryAnalyzer.fallbackQuery('ما هي عاصمة اليابان؟',
          analysisFailed: true)!;
      expect(q.text, 'عاصمة اليابان');
      expect(q.needsReview, isTrue);
      expect(q.privacy.signals, contains(PrivacySignal.analysisFailed));
    });

    test('model output carrying a disclosed name is flagged', () async {
      final an = QueryAnalyzer((_, __) => Stream.fromIterable(['وظيفة سارة']));
      final q = await an.analyze('ما الوظيفة المناسبة لي؟',
          earlierUserTexts: ['اسمي سارة']);
      expect(q!.needsReview, isTrue);
      expect(q.privacy.signals, contains(PrivacySignal.knownPersonalTerm));
    });
  });
}
