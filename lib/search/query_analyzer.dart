import '../engine/inference_engine.dart';
import 'query_privacy.dart';

typedef LocalGenerate = Stream<String> Function(
    List<ChatTurn> turns, GenerationParams params);

class AnalyzedQuery {
  const AnalyzedQuery(this.text,
      {required this.privacy, required this.usedFallback});

  /// The ONLY text that may leave the device (after the privacy gate).
  final String text;

  /// Deterministic + conservative assessment of [text] (query_privacy.dart).
  final PrivacyAssessment privacy;

  /// True when the local model output was unusable or the analysis failed and
  /// the keyword fallback produced [text]. Such a query is never auto-sent.
  final bool usedFallback;

  /// Fail-closed: the user must review (and may edit) before anything is sent.
  bool get needsReview => usedFallback || privacy.needsReview;
}

/// Turns the current question into a short standalone search query using the
/// already-loaded local model (spec §5 QueryAnalyzer). No network, no tools.
///
/// The model output is never trusted as-is: it is reduced to one line, stripped
/// of URLs/e-mails/long numbers and punctuation, and capped in words/chars.
class QueryAnalyzer {
  QueryAnalyzer(this._generate);
  final LocalGenerate _generate;

  static const maxWords = 6;
  static const maxChars = 80;

  /// Kept tiny on purpose; 24 new tokens bound the extra latency. Temperature 0
  /// is a per-call value within the existing 0–1.5 range; sampler config is untouched.
  static const params = GenerationParams(temperature: 0.0, maxNewTokens: 24);

  static const systemPrompt =
      'أنت أداة لاستخراج كلمات البحث فقط ولا تجيب عن الأسئلة. '
      'اكتب استعلام بحث قصيراً من كلمة إلى ست كلمات يصلح للبحث في ويكيبيديا العربية '
      'عن موضوع السؤال الأخير. لا تكتب أسماء أشخاص عاديين أو أرقام هواتف أو عناوين بريد '
      'أو أي معلومة شخصية. اكتب الاستعلام فقط في سطر واحد دون شرح أو علامات تنصيص.';

  Future<AnalyzedQuery?> analyze(String question,
      {String? previousTurn,
      Iterable<String> earlierUserTexts = const []}) async {
    final q = question.trim();
    if (q.isEmpty) return null;
    final ctx = previousTurn == null ? '' : _clipContext(previousTurn);
    final user = StringBuffer();
    if (ctx.isNotEmpty) user.writeln('سياق سابق للفهم فقط: $ctx');
    user.write('السؤال: $q');

    String raw = '';
    try {
      await for (final piece in _generate([
        const ChatTurn(ChatRole.system, systemPrompt),
        ChatTurn(ChatRole.user, user.toString())
      ], params)) {
        if (raw.length < 400) {
          raw += piece; // keep consuming so the engine ends cleanly
        }
      }
    } on EngineException {
      rethrow; // engine problems are real errors for the caller
    }

    final fromModel = sanitize(raw);
    if (fromModel.isNotEmpty) {
      return AnalyzedQuery(fromModel,
          privacy: QueryPrivacy.assess(fromModel,
              question: q,
              previousTurn: ctx,
              rawModelOutput: raw,
              earlierUserTexts: earlierUserTexts),
          usedFallback: false);
    }
    return fallbackQuery(q,
        earlierUserTexts: earlierUserTexts, analysisFailed: false);
  }

  /// Keyword fallback, always marked for review. Used when the model output is
  /// unusable ([analysisFailed] false) or the engine refused the call (true).
  static AnalyzedQuery? fallbackQuery(String question,
      {Iterable<String> earlierUserTexts = const [],
      required bool analysisFailed}) {
    final fb = fallback(question);
    if (fb.isEmpty) return null;
    return AnalyzedQuery(fb,
        privacy: QueryPrivacy.assess(fb,
            question: question,
            earlierUserTexts: earlierUserTexts,
            usedFallback: true,
            analysisFailed: analysisFailed),
        usedFallback: true);
  }

  static String _clipContext(String s) {
    final t = s.replaceAll(RegExp(r'\s+'), ' ').trim();
    return t.length <= 240 ? t : t.substring(t.length - 240);
  }

  /// Pattern-level check kept for callers/tests; the full gate is
  /// [QueryPrivacy.assess].
  static bool looksSensitive(String s) =>
      QueryPrivacy.patternSignals(s).isNotEmpty;

  /// One line, no URLs/e-mails/long numbers, letters/digits/spaces only,
  /// at most [maxWords] words and [maxChars] characters.
  static String sanitize(String raw) {
    var line = raw
        .split(RegExp(r'[\r\n]'))
        .map((l) => l.trim())
        .firstWhere((l) => l.isNotEmpty, orElse: () => '');
    line = line.replaceFirst(
        RegExp(r'^(الاستعلام|استعلام البحث|كلمات البحث|query)\s*[:：]\s*',
            caseSensitive: false),
        '');
    line = QueryPrivacy.redact(line);
    // Keep letters (any script), combining marks, digits and spaces.
    line = line.replaceAll(RegExp(r'[^\p{L}\p{M}\p{N}\s]', unicode: true), ' ');
    final words = line
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty)
        .take(maxWords)
        .toList();
    var out = words.join(' ');
    if (out.length > maxChars) {
      out = out.substring(0, maxChars);
      final sp = out.lastIndexOf(' ');
      if (sp > 0) out = out.substring(0, sp);
    }
    return out.trim();
  }

  static const _stop = {
    'ما',
    'ماذا',
    'من',
    'متى',
    'أين',
    'اين',
    'كيف',
    'لماذا',
    'هل',
    'كم',
    'أي',
    'اي',
    'ماهي',
    'ماهو',
    'هو',
    'هي',
    'عن',
    'في',
    'على',
    'إلى',
    'الى',
    'و',
    'أو',
    'او',
    'ثم',
    'لي',
    'لنا',
    'أن',
    'ان',
    'إن',
    'هذا',
    'هذه',
    'ذلك',
    'تلك',
    'الذي',
    'التي',
    'كان',
    'كانت',
    'يكون',
    'قد',
    'لقد',
    'مع',
    'بين',
    'اشرح',
    'أشرح',
    'اخبرني',
    'أخبرني',
    'عرف',
    'عرّف',
    'معلومات',
    'تحدث',
    'حدثني',
    'ابحث',
    'أريد',
    'اريد',
    'من فضلك',
    'رجاء',
    'لو',
    'سمحت',
    'بعض',
    'كل',
    'شيء',
    'يعني',
    'معنى',
  };

  /// Conservative keyword fallback built ONLY from the current question.
  static String fallback(String question) {
    final stripped = QueryPrivacy.redact(question).replaceAll(RegExp(r'[^\p{L}\p{M}\p{N}\s]', unicode: true), ' ');
    final words = stripped
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty && !_stop.contains(w) && w.length > 1)
        .take(maxWords)
        .toList();
    return sanitize(words.join(' '));
  }
}
