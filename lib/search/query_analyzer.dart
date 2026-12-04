import '../engine/inference_engine.dart';

typedef LocalGenerate = Stream<String> Function(
    List<ChatTurn> turns, GenerationParams params);

class AnalyzedQuery {
  const AnalyzedQuery(this.text,
      {required this.sensitive, required this.usedFallback});

  /// The ONLY text that will leave the device.
  final String text;

  /// True when the query may reveal personal data; the UI must ask first.
  final bool sensitive;

  /// True when the local model output was unusable and the conservative
  /// keyword fallback produced [text].
  final bool usedFallback;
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
      {String? previousTurn}) async {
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
          sensitive: looksSensitive(raw) || looksSensitive(fromModel),
          usedFallback: false);
    }
    final fb = fallback(q);
    if (fb.isEmpty) return null;
    return AnalyzedQuery(fb, sensitive: looksSensitive(q), usedFallback: true);
  }

  static String _clipContext(String s) {
    final t = s.replaceAll(RegExp(r'\s+'), ' ').trim();
    return t.length <= 240 ? t : t.substring(t.length - 240);
  }

  static final _url = RegExp(r'(https?://|www\.)\S+', caseSensitive: false);
  static final _email = RegExp(r'\S+@\S+');
  static final _longDigits = RegExp(r'[0-9٠-٩][0-9٠-٩\s\-]{5,}[0-9٠-٩]');
  static final _phoneLike = RegExp(r'\+?[0-9٠-٩][0-9٠-٩\s\-()]{6,}');

  /// Something that may identify a person or account: e-mail, phone-like or
  /// long number sequence, URL, or an explicit "my name/number/address".
  static bool looksSensitive(String s) {
    if (_email.hasMatch(s) ||
        _url.hasMatch(s) ||
        _phoneLike.hasMatch(s) ||
        _longDigits.hasMatch(s)) {
      return true;
    }
    return RegExp(
            r'(اسمي|رقمي|رقم هاتفي|هاتفي|عنواني|بريدي|كلمة المرور|كلمة السر|رقم الحساب|حسابي|بطاقتي|رقم الهوية|my name|password)',
            caseSensitive: false)
        .hasMatch(s);
  }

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
    line = line
        .replaceAll(_url, ' ')
        .replaceAll(_email, ' ')
        .replaceAll(_longDigits, ' ')
        .replaceAll(_phoneLike, ' ');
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
    final stripped = question
        .replaceAll(_url, ' ')
        .replaceAll(_email, ' ')
        .replaceAll(_longDigits, ' ')
        .replaceAll(_phoneLike, ' ')
        .replaceAll(RegExp(r'[^\p{L}\p{M}\p{N}\s]', unicode: true), ' ');
    final words = stripped
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty && !_stop.contains(w) && w.length > 1)
        .take(maxWords)
        .toList();
    return sanitize(words.join(' '));
  }
}
