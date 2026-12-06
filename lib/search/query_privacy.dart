/// Privacy screening for the ONE string that may leave the device during an
/// on-demand search (docs/BASIT_SEARCH.md, "Query privacy").
///
/// Three layers decide whether a derived query may be sent without asking:
///  1. the local model rewrites the question into a short topic query
///     (QueryAnalyzer, no network);
///  2. deterministic rules below detect e-mails, URLs, phone-like and long
///     numbers, ID/account wording, self-disclosure and references to private
///     people, plus personal terms the user disclosed earlier in this chat;
///  3. a conservative final assessment: any signal, any word carried over from
///     an earlier reply, or a failed/unusable local analysis => the user must
///     review (and may edit) the query first. Without a reviewer nothing is
///     sent.
///
/// This is risk reduction, not a guarantee: rules and a small model cannot
/// recognise every personal detail (e.g. an unusual private name with no
/// marker). That is why doubtful cases go to the user instead of being sent.
library;

enum PrivacySignal {
  email,
  url,
  phone,
  longNumber,
  idOrAccount,
  selfDisclosure,
  privatePerson,
  knownPersonalTerm,
  contextCarryover,
  analysisFallback,
  analysisFailed,
}

class PrivacyAssessment {
  const PrivacyAssessment(this.query, this.signals);

  /// The redacted query that would be sent.
  final String query;
  final Set<PrivacySignal> signals;

  /// Fail-closed: anything doubtful needs the user's explicit review.
  bool get needsReview => signals.isNotEmpty || query.trim().isEmpty;

  /// Arabic reasons shown in the review dialog (deduplicated, stable order).
  List<String> get reasonsAr => [
        for (final s in PrivacySignal.values)
          if (signals.contains(s)) QueryPrivacy.reasonAr(s)
      ];
}

class QueryPrivacy {
  const QueryPrivacy._();

  // E-mail must be removed BEFORE URLs, otherwise `www.x@y.com` style input
  // can leave the local part behind.
  static final email = RegExp(r'[^\s@]+@[^\s@]+', unicode: true);
  static final url = RegExp(
      r'((https?|ftp)://|www\.)\S+|\b[\w-]+\.(com|net|org|io|me|sa|eg|ae|info|co)(/\S*)?\b',
      caseSensitive: false);
  static final phone = RegExp(r'\+?[0-9٠-٩][0-9٠-٩\s\-()]{6,}[0-9٠-٩]');
  static final longNumber = RegExp(r'[0-9٠-٩]{5,}');

  static final _idOrAccount = RegExp(
      r'(رقم الهوية|الهوية الوطنية|بطاقة الهوية|جواز سفر|جوازي|رقم الجواز|رقم الحساب|حساب بنكي|حسابي|آيبان|ايبان|IBAN|بطاقتي|بطاقة ائتمان|كلمة المرور|كلمة السر|الرقم السري|رمز التحقق|password|passport|ssn)',
      caseSensitive: false);

  /// "I am / my ..." phrases that make the following words about the user.
  static final _selfDisclosure = RegExp(
      r'(اسمي|إسمي|أنا اسمي|عمري|عنواني|أسكن في|اسكن في|أعيش في|اعيش في|بيتي في|رقمي|هاتفي|جوالي|بريدي|إيميلي|ايميلي|راتبي|تشخيصي|مرضي|دوائي|نتيجة تحليلي|وظيفتي في|أعمل في|اعمل في|my name|i live|my address|my phone|my email)',
      caseSensitive: false);

  /// References to a private, non-public person around the user.
  static final _privatePerson = RegExp(
      r'(صديقي|صديقتي|زميلي|زميلتي|جاري|جارتي|مديري|مديرتي|زوجي|زوجتي|خطيبي|خطيبتي|أخي|اخي|أختي|اختي|ابني|ابنتي|بنتي|أبي|ابي|أمي|امي|عمي|خالي|عمتي|خالتي|ابن عمي|ابنة عمي|موظفي|طالبي|مريضي|my friend|my wife|my husband|my boss|my son|my daughter)',
      caseSensitive: false);

  static String reasonAr(PrivacySignal s) {
    switch (s) {
      case PrivacySignal.email:
        return 'يحتوي النص على عنوان بريد إلكتروني';
      case PrivacySignal.url:
        return 'يحتوي النص على رابط';
      case PrivacySignal.phone:
        return 'يحتوي النص على رقم يشبه رقم هاتف';
      case PrivacySignal.longNumber:
        return 'يحتوي النص على رقم طويل قد يكون معرّفاً شخصياً';
      case PrivacySignal.idOrAccount:
        return 'يشير النص إلى هوية أو حساب أو كلمة سر';
      case PrivacySignal.selfDisclosure:
        return 'يتضمن النص معلومة عنك شخصياً';
      case PrivacySignal.privatePerson:
        return 'يتعلق النص بشخص من محيطك وليس بموضوع عام';
      case PrivacySignal.knownPersonalTerm:
        return 'يتضمن كلمة ذكرتها سابقاً عن نفسك أو عن شخص تعرفه';
      case PrivacySignal.contextCarryover:
        return 'يتضمن كلمات من رد سابق في المحادثة';
      case PrivacySignal.analysisFallback:
        return 'لم يستطع النموذج المحلي صياغة استعلام موثوق؛ هذه كلمات مأخوذة آلياً من سؤالك';
      case PrivacySignal.analysisFailed:
        return 'تعذّر التحليل المحلي للسؤال؛ لا يُرسل أي شيء دون مراجعتك';
    }
  }

  /// Removes e-mails (first), URLs, phone-like and long numbers.
  static String redact(String s) => s
      .replaceAll(email, ' ')
      .replaceAll(url, ' ')
      .replaceAll(phone, ' ')
      .replaceAll(longNumber, ' ');

  /// Pattern signals present in [s] (raw text, before redaction).
  static Set<PrivacySignal> patternSignals(String s) => {
        if (email.hasMatch(s)) PrivacySignal.email,
        if (url.hasMatch(s.replaceAll(email, ' '))) PrivacySignal.url,
        if (phone.hasMatch(s)) PrivacySignal.phone,
        if (longNumber.hasMatch(s)) PrivacySignal.longNumber,
        if (_idOrAccount.hasMatch(s)) PrivacySignal.idOrAccount,
        if (_selfDisclosure.hasMatch(s)) PrivacySignal.selfDisclosure,
        if (_privatePerson.hasMatch(s)) PrivacySignal.privatePerson,
      };

  /// Arabic-aware comparison form: strips diacritics/tatweel, unifies alef,
  /// ya and ta marbuta, and drops a leading definite article or conjunction.
  static String norm(String w) {
    var t = w
        .toLowerCase()
        .replaceAll(RegExp(r'[\u064B-\u0652\u0670\u0640]'), '')
        .replaceAll(RegExp('[أإآٱ]'), 'ا')
        .replaceAll('ى', 'ي')
        .replaceAll('ة', 'ه')
        .replaceAll(RegExp(r'[^\p{L}\p{N}]', unicode: true), '');
    for (final p in const ['وال', 'بال', 'كال', 'فال', 'لل', 'ال']) {
      if (t.length > p.length + 2 && t.startsWith(p)) {
        t = t.substring(p.length);
        break;
      }
    }
    return t;
  }

  static List<String> words(String s) => s
      .split(RegExp(r'[\s\p{P}\p{S}]+', unicode: true))
      .where((w) => w.isNotEmpty)
      .toList();

  /// Words that directly follow a self-disclosure or private-person marker in
  /// the user's own messages (e.g. «اسمي سارة», «صديقي خالد»). Computed on
  /// device from text the user already wrote; used only to keep those words
  /// out of outgoing queries.
  static Set<String> personalTerms(Iterable<String> userTexts) {
    final out = <String>{};
    for (final text in userTexts) {
      for (final re in [_selfDisclosure, _privatePerson]) {
        for (final m in re.allMatches(text)) {
          final after = words(text.substring(m.end)).take(2);
          for (final w in after) {
            final n = norm(w);
            if (n.length >= 2 && !_glue.contains(n)) out.add(n);
          }
        }
      }
    }
    return out;
  }

  /// Function words that may follow a marker without being personal data.
  static final _glue = {
    for (final w in const [
      'هو', 'هي', 'في', 'من', 'عن', 'على', 'الى', 'إلى', 'ان', 'أن', 'لا',
      'كان', 'كانت', 'قال', 'يقول', 'و', 'ثم', 'مع', 'لي', 'is', 'the', 'a'
    ])
      norm(w)
  };

  /// Final, conservative assessment of [query] before it may leave.
  ///
  /// [rawModelOutput] is checked too: if the model tried to emit an e-mail or
  /// number that redaction then removed, the user still reviews the result.
  static PrivacyAssessment assess(
    String query, {
    required String question,
    String? previousTurn,
    String rawModelOutput = '',
    Iterable<String> earlierUserTexts = const [],
    bool usedFallback = false,
    bool analysisFailed = false,
  }) {
    final signals = <PrivacySignal>{
      ...patternSignals(query),
      ...patternSignals(rawModelOutput),
      if (usedFallback) PrivacySignal.analysisFallback,
      if (analysisFailed) PrivacySignal.analysisFailed,
    };
    final qWords = words(query).map(norm).where((w) => w.length >= 2).toSet();

    final known = personalTerms([question, ...earlierUserTexts]);
    if (qWords.any(known.contains)) signals.add(PrivacySignal.knownPersonalTerm);

    if (previousTurn != null && previousTurn.trim().isNotEmpty) {
      final fromQuestion = words(question).map(norm).toSet();
      final fromPrevious = words(previousTurn).map(norm).toSet();
      final carried = qWords.where(
          (w) => fromPrevious.contains(w) && !fromQuestion.contains(w));
      if (carried.isNotEmpty) signals.add(PrivacySignal.contextCarryover);
    }
    return PrivacyAssessment(query, signals);
  }
}

/// What the chat UI shows when a query needs the user's review.
class QueryReviewRequest {
  const QueryReviewRequest(
      {required this.query,
      required this.reasonsAr,
      required this.providerNameAr});

  /// Proposed (already redacted) query; the user may edit it.
  final String query;
  final List<String> reasonsAr;
  final String providerNameAr;
}
