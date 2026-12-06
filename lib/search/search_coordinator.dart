import 'dart:async';
import '../engine/inference_engine.dart';
import 'evidence_guard.dart';
import 'network_policy.dart';
import 'query_analyzer.dart';
import 'result_processor.dart';
import 'search_cache.dart';
import 'search_connector.dart';
import 'search_models.dart';

/// Chooses the connector. MVP: `wikipedia_ar` only. It never falls back to
/// another provider on failure, because that would change who receives the
/// query (spec §5 SearchRouter).
class SearchRouter {
  SearchRouter(List<SearchConnector> connectors, {String? selectedId})
      : _byId = {for (final c in connectors) c.id: c},
        _selected = selectedId ?? connectors.first.id;
  final Map<String, SearchConnector> _byId;
  String _selected;

  SearchConnector get active => _byId[_selected]!;
  Iterable<String> get ids => _byId.keys;

  void select(String id) {
    if (!_byId.containsKey(id)) {
      throw ArgumentError.value(id, 'id', 'unknown connector');
    }
    _selected = id;
  }
}

/// Orchestrates one on-demand search (spec §5). Performs no HTTP itself.
class SearchCoordinator {
  SearchCoordinator({
    required LocalGenerate generate,
    required SearchRouter router,
    SearchMemoryCache? cache,
    this.totalTimeout = const Duration(seconds: 15),
    this.maxResults = 3,
    DateTime Function()? clock,
  })  : analyzer = QueryAnalyzer(generate),
        _router = router,
        cache = cache ?? SearchMemoryCache(),
        _clock = clock ?? DateTime.now;

  final QueryAnalyzer analyzer;
  final SearchRouter _router;
  final SearchMemoryCache cache;
  final Duration totalTimeout;
  final int maxResults;
  final DateTime Function() _clock;
  final Map<String, DateTime> _blockedUntil = {};

  SearchConnector get connector => _router.active;

  /// Local analysis. When the model output is unusable or the engine refuses
  /// the extra call, keywords from the current question are proposed instead,
  /// marked [AnalyzedQuery.needsReview] so they are never sent automatically.
  Future<AnalyzedQuery?> analyze(String question,
      {String? previousTurn,
      Iterable<String> earlierUserTexts = const []}) async {
    try {
      return await analyzer.analyze(question,
          previousTurn: previousTurn, earlierUserTexts: earlierUserTexts);
    } on EngineException {
      return QueryAnalyzer.fallbackQuery(question,
          earlierUserTexts: earlierUserTexts, analysisFailed: true);
    }
  }

  /// Runs the search for an already-approved query. Never throws: every
  /// failure becomes [SearchOutcomeKind.failed] so the local answer proceeds.
  Future<SearchOutcome> run(String query, {SearchCancelToken? cancel}) async {
    final c = connector;
    final q = QueryAnalyzer.sanitize(query);
    if (q.isEmpty) {
      return SearchOutcome.failed(
          null,
          SearchException(SearchFailureKind.invalidResponse, 'empty-query'),
          c.nameAr);
    }
    final now = _clock();
    final until = _blockedUntil[c.id];
    if (until != null && now.isBefore(until)) {
      return SearchOutcome.failed(
          q,
          SearchException(
              SearchFailureKind.rateLimited, 'cooldown', until.difference(now)),
          c.nameAr);
    }
    final cached = cache.get(c.id, q);
    if (cached != null && cached.isNotEmpty) {
      return SearchOutcome.results(q, cached, c.nameAr);
    }

    final policy = NetworkPolicy(c.allowedHosts);
    final deadline = now.add(totalTimeout);
    try {
      final resp = await c.search(SearchQuery(q, maxResults: maxResults),
          deadline: deadline, cancel: cancel);
      final results = ResultProcessor.process(resp.results,
          policy: policy, maxResults: maxResults);
      if (results.isEmpty) return SearchOutcome.noResults(q, c.nameAr);

      final evidence = <Evidence>[];
      for (final r in results) {
        cancel?.throwIfCancelled();
        try {
          final e =
              await c.fetchDocument(r, deadline: deadline, cancel: cancel);
          if (e != null) evidence.add(e);
        } on SearchException catch (e) {
          // A single page failing (404, unexpected redirect, odd JSON, too big)
          // only drops that page. Anything that affects the whole search stops it.
          if (_isFatal(e.kind)) {
            if (e.kind == SearchFailureKind.timeout && evidence.isNotEmpty) {
              break;
            }
            rethrow;
          }
        }
      }
      // Untrusted page text is screened before it can reach the local model.
      final clean = EvidenceGuard.screen(
          ResultProcessor.processEvidence(evidence, policy: policy));
      if (clean.isEmpty) return SearchOutcome.noResults(q, c.nameAr);
      cache.put(c.id, q, clean);
      return SearchOutcome.results(q, clean, c.nameAr);
    } on SearchException catch (e) {
      if (e.kind == SearchFailureKind.rateLimited) {
        _blockedUntil[c.id] =
            _clock().add(e.retryAfter ?? const Duration(seconds: 60));
      }
      return SearchOutcome.failed(q, e, c.nameAr);
    } catch (_) {
      return SearchOutcome.failed(
          q, SearchException(SearchFailureKind.invalidResponse), c.nameAr);
    }
  }

  static bool _isFatal(SearchFailureKind k) =>
      k == SearchFailureKind.cancelled ||
      k == SearchFailureKind.timeout ||
      k == SearchFailureKind.offline ||
      k == SearchFailureKind.rateLimited;

  /// Arabic reason for the "search failed" note.
  static String reasonAr(SearchException? e) {
    switch (e?.kind) {
      case SearchFailureKind.offline:
        return 'لا يوجد اتصال بالإنترنت';
      case SearchFailureKind.timeout:
        return 'انتهت مهلة الاتصال';
      case SearchFailureKind.cancelled:
        return 'أُلغي البحث';
      case SearchFailureKind.rateLimited:
        return 'المصدر طلب التمهل، أعد المحاولة لاحقاً';
      case SearchFailureKind.httpError:
        return 'استجابة غير متوقعة من المصدر';
      case SearchFailureKind.invalidResponse:
        return 'بيانات غير صالحة من المصدر';
      case SearchFailureKind.tooLarge:
        return 'الاستجابة أكبر من الحد المسموح';
      case SearchFailureKind.blockedByPolicy:
        return 'رُفض الاتصال لأسباب أمنية';
      case SearchFailureKind.disabled:
        return 'البحث الخارجي معطّل';
      case null:
        return 'سبب غير معروف';
    }
  }
}
