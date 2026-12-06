import 'package:flutter_test/flutter_test.dart';
import 'package:local_ai_assistant/engine/inference_engine.dart';
import 'package:local_ai_assistant/search/query_analyzer.dart';

void main() {
  group('sanitize', () {
    test('one line, no punctuation, no URLs/e-mails/long numbers, capped', () {
      expect(QueryAnalyzer.sanitize('«الثورة الصناعية»\nشرح إضافي'),
          'الثورة الصناعية');
      expect(QueryAnalyzer.sanitize('الاستعلام: نهر النيل.'), 'نهر النيل');
      expect(QueryAnalyzer.sanitize('اتصل 0555123456 أو a@b.com https://x.y/z'),
          'اتصل أو');
      expect(
          QueryAnalyzer.sanitize('واحد اثنان ثلاثة أربعة خمسة ستة سبعة ثمانية')
              .split(' ')
              .length,
          QueryAnalyzer.maxWords);
      expect(QueryAnalyzer.sanitize('ا' * 200).length,
          lessThanOrEqualTo(QueryAnalyzer.maxChars));
      expect(QueryAnalyzer.sanitize('   \n  '), '');
      expect(
          QueryAnalyzer.sanitize('حرب 1948'), 'حرب 1948'); // short years stay
    });
  });

  group('looksSensitive', () {
    test('flags personal data, not ordinary topics', () {
      expect(QueryAnalyzer.looksSensitive('رقمي 0555 123 456'), isTrue);
      expect(QueryAnalyzer.looksSensitive('a@b.com'), isTrue);
      expect(QueryAnalyzer.looksSensitive('اسمي أحمد'), isTrue);
      expect(QueryAnalyzer.looksSensitive('https://site.example'), isTrue);
      expect(QueryAnalyzer.looksSensitive('تاريخ القاهرة'), isFalse);
      expect(QueryAnalyzer.looksSensitive('حرب 1948'), isFalse);
    });
  });

  group('fallback', () {
    test('keywords come only from the question, without question words', () {
      expect(QueryAnalyzer.fallback('ما هي عاصمة اليابان؟'), 'عاصمة اليابان');
      expect(QueryAnalyzer.fallback('من هو ابن سينا'), 'ابن سينا');
      expect(QueryAnalyzer.fallback('؟؟'), '');
    });
  });

  group('analyze (local model only)', () {
    test('uses the local model output, sends it nowhere, no tools', () async {
      final calls = <List<ChatTurn>>[];
      GenerationParams? used;
      final a = QueryAnalyzer((turns, p) {
        calls.add(turns);
        used = p;
        return Stream.fromIterable(['الأهرامات', ' المصرية', '\nشرح']);
      });
      final q = await a.analyze('متى بُنيت أهرامات الجيزة؟',
          previousTurn: 'سياق سابق');
      expect(q!.text, 'الأهرامات المصرية');
      expect(q.usedFallback, isFalse);
      expect(q.needsReview, isFalse);
      expect(calls.single.first.role, ChatRole.system);
      expect(calls.single.last.content, contains('متى بُنيت أهرامات الجيزة؟'));
      expect(used!.maxNewTokens, 24);
    });

    test('unusable model output falls back to question keywords', () async {
      final a = QueryAnalyzer((_, __) => Stream.fromIterable(['...', '؟']));
      final q = await a.analyze('ما هي عاصمة اليابان؟');
      expect(q!.text, 'عاصمة اليابان');
      expect(q.usedFallback, isTrue);
      expect(q.needsReview, isTrue); // never auto-sent
    });

    test('sensitive model output is flagged for confirmation', () async {
      final a = QueryAnalyzer(
          (_, __) => Stream.fromIterable(['هاتف 0555123456 أحمد']));
      final q = await a.analyze('ابحث عن رقم 0555123456');
      expect(q!.needsReview, isTrue);
      expect(q.text, isNot(contains('0555')));
    });
  });
}
