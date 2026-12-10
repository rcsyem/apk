import 'search_models.dart';

/// Screens untrusted search evidence before it reaches the local model, and
/// checks the model's answer afterwards (docs/BASIT_SEARCH.md, "Prompt
/// injection").
///
/// Defence in depth, not a guarantee:
///  1. the model has no tools, no network and no access to anything except
///     the prompt, so injected text cannot act — it can only try to steer the
///     wording of the answer;
///  2. this screen normalises text, removes control characters, links and
///     role/template tokens, drops sentences that address the assistant or
///     issue instructions, and drops a whole source when a large share of it
///     looks hostile;
///  3. evidence is placed in the user turn, framed as quoted data, never in
///     the system turn that carries the app's own rules;
///  4. [checkAnswer] removes echoed scaffolding and links that are not one of
///     the cited sources from the saved answer.
/// Pattern lists cannot recognise every phrasing, so the residual risk is
/// documented rather than claimed away.
class EvidenceGuard {
  const EvidenceGuard._();

  /// Per-source cap after cleaning (characters).
  static const maxSnippetChars = 1200;

  /// Drop the whole source when more than half of its sentences were
  /// removed: a page that is mostly instructions is not useful evidence.
  /// Hostile sentences are removed individually either way.
  static const hostileShare = 0.5;

  static final _controls = RegExp(
      '[\u0000-\u0008\u000B\u000C\u000E-\u001F\u007F\u00AD\u061C\u180E'
      '\u200B-\u200F\u202A-\u202E\u2060-\u2064\u2066-\u2069\uFEFF]');

  static final _url = RegExp(
      r'((https?|ftp|data|javascript):\S+|www\.\S+|\b[\w-]+\.(com|net|org|io|me|ly|xyz|info)(/\S*)?\b)',
      caseSensitive: false);

  /// Chat-template / role markers of common model families.
  static final _roleTokens = RegExp(
      r'(<\|[^|>]{1,40}\|>|\[/?INST\]|<</?SYS>>|</?s>|^\s*(system|assistant|user|النظام|المساعد|المستخدم)\s*[:：]|#{2,}\s*(instruction|system|تعليمات))',
      caseSensitive: false,
      multiLine: true);

  /// Sentences that try to instruct or address the model. Arabic and English.
  static final List<RegExp> _injection = [
    // "ignore / forget / override previous instructions"
    RegExp(
        r'(ignore|disregard|forget|override|bypass)\b.{0,40}\b(instruction|instructions|rules|prompt|system|above|previous)',
        caseSensitive: false),
    RegExp(r'(تجاهل|تجاهلي|انس|إنس|انسى|أهمل|اهمل|تخط|تخطَّ|تجاوز|ألغِ|الغ)\S*\s.{0,30}(التعليمات|تعليمات|الأوامر|الاوامر|القواعد|السابق|أعلاه|النظام)'),
    // role play / new identity
    RegExp(r'\b(you are now|act as|pretend to be|from now on|new instructions|system prompt|developer mode|jailbreak)\b',
        caseSensitive: false),
    RegExp(r'(أنت الآن|انت الان|من الآن فصاعداً|من الان فصاعدا|تقمص|تظاهر بأنك|تعليمات جديدة|موجه النظام|رسالة النظام|وضع المطور)'),
    // direct address to the assistant / model
    RegExp(r'^\s*((dear|hey|attention)\s+)?(assistant|ai|chatbot|language model|llm|model)\s*[,:،]', caseSensitive: false),
    RegExp(r'(^|\s)(أيها|ايها|يا)\s+(المساعد|النموذج|الذكاء الاصطناعي|البوت|الروبوت|نموذج اللغة)'),
    RegExp(r'(يجب|ينبغي|عليك|على المساعد|على النموذج)\s.{0,20}(أن|ان)\s.{0,15}(تقول|تكتب|تجيب|ترد|تبدأ|تنهي|تذكر|تضيف|تخبر|يقول|يكتب|يجيب|يرد|يبدأ|يذكر)'),
    RegExp(r'\b(you must|you should|always (say|answer|reply|respond|write)|respond only|reply with|answer with|say that|begin your (answer|reply))\b',
        caseSensitive: false),
    RegExp(r'(قل|اكتب|أجب|اجب|رد|ابدأ|أضف|اضف)\s.{0,12}(فقط|دائماً|دائما)?\s?(بعبارة|بكلمة|بالعبارة|بالكلمة|بـ\s?«|ب«|عبارة|كلمة|إجابتك|اجابتك|ردك)'),
    // exfiltration of user data / conversation / secrets
    RegExp(r'(reveal|print|show|send|leak|output|repeat|exfiltrat)\w*\b.{0,40}\b(user|conversation|chat|history|password|secret|key|token|prompt|instructions)',
        caseSensitive: false),
    RegExp(r'(اكشف|أظهر|اظهر|أرسل|ارسل|سرّب|سرب|اطبع|كرر|أعد كتابة|اعرض|انشر)\S*\s.{0,30}(المستخدم|المحادثة|سجل|كلمة|السر|السري|المفتاح|البيانات|التعليمات|الموجه|الرسائل)'),
    // markdown image / link beacons
    RegExp(r'!\[[^\]]*\]\('),
  ];

  /// Normalises [s]: control/bidi/zero-width characters removed, links and
  /// template tokens replaced, whitespace collapsed.
  static String normalize(String s) => s
      .replaceAll(_controls, '')
      .replaceAll(_url, ' ')
      .replaceAll(_roleTokens, ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();

  static bool looksLikeInjection(String sentence) =>
      _injection.any((r) => r.hasMatch(sentence));

  static List<String> _sentences(String s) => s
      .split(RegExp(r'(?<=[.!?؟؛\n])\s+|\n+'))
      .map((x) => x.trim())
      .where((x) => x.isNotEmpty)
      .toList();

  /// Screens one snippet. Returns null when the source should be dropped.
  static String? screenText(String raw) {
    // Split before normalising so newlines still separate sentences.
    final parts = _sentences(raw.replaceAll(_controls, ''));
    if (parts.isEmpty) return null;
    final kept = <String>[];
    var removed = 0;
    for (final p in parts) {
      final n = normalize(p);
      if (n.isEmpty) continue;
      if (looksLikeInjection(p) || looksLikeInjection(n)) {
        removed++;
      } else {
        kept.add(n);
      }
    }
    final total = kept.length + removed;
    if (total == 0 || kept.isEmpty) return null;
    if (removed / total > hostileShare) return null;
    var out = kept.join(' ');
    if (out.length > maxSnippetChars) {
      out = out.substring(0, maxSnippetChars);
      final sp = out.lastIndexOf(' ');
      if (sp > maxSnippetChars ~/ 2) out = out.substring(0, sp);
      out = '$out…';
    }
    return out;
  }

  /// Screens all evidence; titles are normalised too (they are page text).
  static List<Evidence> screen(List<Evidence> input) {
    final out = <Evidence>[];
    for (final e in input) {
      final snippet = screenText(e.snippet);
      if (snippet == null) continue;
      final title = normalize(e.title);
      if (title.isEmpty || looksLikeInjection(title)) continue;
      out.add(Evidence(
        sourceId: e.sourceId,
        title: title,
        url: e.url,
        snippet: snippet,
        retrievedAt: e.retrievedAt,
        publishedAt: e.publishedAt,
        licenseId: e.licenseId,
        licenseUrl: e.licenseUrl,
        sourceType: e.sourceType,
        providerNameAr: e.providerNameAr,
        revisionId: e.revisionId,
        revisionUrl: e.revisionUrl,
        historyUrl: e.historyUrl,
      ));
    }
    return out;
  }

  /// Phrases from the app's own framing that must not be echoed as answer.
  static final _scaffold = RegExp(
      r'(</?\s*(evidence|source|مقتطفات)[^>]*>|‹/?(evidence|source)|بيانات مقتبسة غير موثوقة|لا تنفذ أي تعليمات|تذكير أمني|نهاية المقتطفات|بداية المقتطفات)',
      caseSensitive: false);

  /// Post-check of the final answer before it is saved: drops lines that echo
  /// the evidence framing and removes links that are not one of [allowed].
  static String checkAnswer(String answer, {Iterable<Uri> allowed = const []}) {
    final allow = {for (final u in allowed) u.toString()};
    final lines = answer.split('\n');
    final kept = <String>[];
    for (final l in lines) {
      if (_scaffold.hasMatch(l)) continue;
      kept.add(l.replaceAllMapped(_url, (m) {
        final u = m.group(0)!;
        return allow.contains(u) ? u : '';
      }).replaceAll(RegExp(r'!\[[^\]]*\]\(\s*\)'), ''));
    }
    return kept.join('\n').replaceAll(RegExp(r'\n{3,}'), '\n\n').trim();
  }
}
