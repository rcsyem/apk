import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/widgets.dart' show AppLifecycleState;
import 'package:flutter/foundation.dart';
import '../data/chat_repository.dart';
import '../data/models.dart';
import '../engine/inference_engine.dart';
import '../models/model_manager.dart';
import '../presentation/strings_ar.dart';
import '../search/evidence_guard.dart';
import '../search/evidence_prompt.dart';
import '../search/query_analyzer.dart';
import '../search/query_privacy.dart';
import '../search/search_coordinator.dart';
import '../search/search_models.dart';
import 'app_settings.dart';
import 'context_builder.dart';
import 'error_messages.dart';

/// Five distinct UI states as required by spec v0.4.7:
///  - noModel: no model selected or installed
///  - loading: model is currently being loaded into memory
///  - ready: active model loaded/ready to receive prompts
///  - generating: engine is streaming a response
///  - error: latest operation encountered an error
enum ChatUiState {
  noModel,
  loading,
  ready,
  generating,
  error,
}

/// Visible phases of an on-demand search for the current message.
enum SearchPhase { idle, analyzing, awaitingConfirmation, searching, answering }

/// Conversations + streaming generation. Invariants:
///  - the user's message is saved only when processing can proceed;
///  - partial assistant text is persisted while streaming;
///  - a failure never corrupts or deletes earlier messages;
///  - deletion is blocked during generation.
class ChatController extends ChangeNotifier {
  ChatController(this._repo, this._engine, this._models, this._settings, {SearchCoordinator? search})
      : _search = search;
  final ChatRepository _repo;
  final InferenceEngine _engine;
  final ModelManager _models;
  final AppSettings _settings;
  final SearchCoordinator? _search;

  // ---- Basit Search (On-Demand, one-shot) ----
  bool _searchArmed = false;
  SearchPhase searchPhase = SearchPhase.idle;
  String? searchQuery; // the derived query, shown to the user while searching
  SearchCancelToken? _searchCancel;

  /// Asked before a doubtful query leaves the device (possible personal data,
  /// words carried over from an earlier reply, or a failed/unusable local
  /// analysis). Returns the approved (possibly edited) query, or null to keep
  /// the answer local. Fail-closed: with no reviewer, nothing is sent.
  Future<String?> Function(QueryReviewRequest request)? reviewQuery;

  /// External search can be offered at all (connector wired + global switch on).
  bool get searchAvailable => _search != null && _settings.webSearchEnabled;

  /// 🌐 is on for the NEXT message only.
  bool get searchArmed => _searchArmed && searchAvailable;
  String? get searchProviderNameAr => _search?.connector.nameAr;
  bool get searchNoticeAcknowledged => _settings.searchNoticeAcknowledged;
  Future<void> acknowledgeSearchNotice() => _settings.acknowledgeSearchNotice();

  /// Drops cached search results from memory (settings action / disabling search).
  void clearSearchCache() => _search?.cache.clear();

  void setSearchArmed(bool value) {
    if (_generating || _sending) return;
    _searchArmed = value && searchAvailable;
    notifyListeners();
  }

  List<Conversation> conversations = [];
  List<ChatMessage> messages = [];
  Conversation? current;
  String? notice;

  bool _generating = false;

  /// The request currently being prepared or generated, from the moment
  /// [send] accepts it until it is finalised. A stop marks this object, so it
  /// survives every async step before the engine starts, and it can never
  /// carry over to the next request (each [send] creates a new one).
  _Request? _active;
  bool get _stopRequested => _active?.cancelled ?? false;
  bool _sending = false;
  bool _lastFailed = false;
  bool _disposed = false;
  Future<void>? _generationDone;

  bool _isPaused = false;
  AppLifecycleState _lifecycleState = AppLifecycleState.resumed;

  AppLifecycleState get lifecycleState => _lifecycleState;
  bool get isPaused => _isPaused;

  bool get generating => _generating;

  /// A request is in flight (model loading, preparing or generating), so a
  /// stop has something to act on.
  bool get canStop => _active != null;

  @visibleForTesting
  void setGeneratingForTesting(bool value) {
    _generating = value;
    notifyListeners();
  }
  bool get canSend => state == ChatUiState.ready && !_sending;

  ChatUiState get state {
    if (_generating) return ChatUiState.generating;
    if (_models.loading || _models.state == ModelLifecycleState.unloading) return ChatUiState.loading;
    if (_models.active == null) return ChatUiState.noModel;
    if (notice != null && _lastFailed) return ChatUiState.error;
    return ChatUiState.ready;
  }

  static const Duration _persistEvery = Duration(milliseconds: 400);

  Future<void> init() async {
    _models.addListener(_onModelsChanged);
    await _repo.recoverDanglingMessages();
    conversations = await _repo.listConversations();
    if (conversations.isNotEmpty) await open(conversations.first);
    notifyListeners();
  }

  void _onModelsChanged() {
    if (!_disposed) notifyListeners();
  }

  @override
  void notifyListeners() {
    if (!_disposed) {
      super.notifyListeners();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _models.removeListener(_onModelsChanged);
    super.dispose();
  }

  Future<void> open(Conversation c) async {
    if (_generating) return; // do not switch conversations mid-generation
    current = c;
    await _repo.recoverDanglingMessages(conversationId: c.id);
    messages = await _repo.messages(c.id);
    notice = null;
    _lastFailed = false;
    notifyListeners();
  }

  Future<void> newConversation() async {
    if (_generating) return;
    final c = await _repo.createConversation(title: S.defaultConversationTitle);
    conversations = await _repo.listConversations();
    await open(c);
  }

  Future<bool> delete(Conversation c) async {
    if (_generating) {
      notice = S.cannotDeleteWhileGenerating;
      notifyListeners();
      return false;
    }
    await _repo.deleteConversation(c.id);
    conversations = await _repo.listConversations();
    if (current?.id == c.id) {
      current = null;
      messages = [];
      if (conversations.isNotEmpty) await open(conversations.first);
    }
    notifyListeners();
    return true;
  }

  Future<bool> deleteAll() async {
    if (_generating) {
      notice = S.cannotDeleteWhileGenerating;
      notifyListeners();
      return false;
    }
    await _repo.deleteAllConversations();
    conversations = [];
    messages = [];
    current = null;
    notifyListeners();
    return true;
  }

  void _replace(int id, String content, {MessageStatus? status}) {
    final i = messages.indexWhere((m) => m.id == id);
    if (i >= 0) {
      messages[i] = messages[i].copyWith(
        content: content,
        status: status ?? messages[i].status,
      );
    }
  }

  static String generateTitle(String text) {
    final clean = text.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (clean.isEmpty) return S.defaultConversationTitle;
    if (clean.length <= 40) return clean;
    final sub = clean.substring(0, 40);
    final lastSpace = sub.lastIndexOf(' ');
    if (lastSpace > 20) {
      return sub.substring(0, lastSpace).trim();
    }
    return sub.trim();
  }

  Future<void> send(String text) async {
    final t = text.trim();
    if (t.isEmpty || _generating || _sending) return;
    // One-shot: the toggle applies to this message and never carries over.
    final useSearch = searchArmed;
    _searchArmed = false;

    if (_models.active == null) {
      notice = S.noModelBannerDesc;
      _lastFailed = true;
      notifyListeners();
      return;
    }

    _sending = true;
    final req = _active = _Request();
    _lastFailed = false;
    notice = null;
    notifyListeners();

    // Invariant: verify the model is loaded BEFORE inserting a new message.
    // If loading fails, do not record a message as successfully sent.
    try {
      await _models.ensureLoaded();
    } on ModelLoadException catch (e) {
      _lastFailed = true;
      notice = e.messageAr;
      _sending = false;
      _active = null;
      notifyListeners();
      return;
    } on EngineException catch (e) {
      _lastFailed = true;
      notice = ErrorMessages.engine(e);
      _sending = false;
      _active = null;
      notifyListeners();
      return;
    } catch (e, st) {
      debugPrint('Unexpected error loading model: $e\n$st');
      _lastFailed = true;
      notice = 'تعذّر تحميل النموذج إلى الذاكرة. تأكد من توفر مساحة كافية.';
      _sending = false;
      _active = null;
      notifyListeners();
      return;
    }

    if (current == null) await newConversation();
    final c = current!;
    final first = messages.isEmpty;

    await _repo.addMessage(conversationId: c.id, role: MessageRole.user, content: t);
    if (first || c.title == S.defaultConversationTitle || c.title.trim().isEmpty) {
      final safeTitle = generateTitle(t);
      await _repo.renameConversation(c.id, safeTitle);
    }

    final placeholder = await _repo.addMessage(
        conversationId: c.id,
        role: MessageRole.assistant,
        content: '',
        status: MessageStatus.generating);

    conversations = await _repo.listConversations();
    current = conversations.firstWhere((x) => x.id == c.id, orElse: () => c);
    messages = await _repo.messages(c.id);

    _generating = true;
    final finished = Completer<void>();
    _generationDone = finished.future;
    notifyListeners();

    var content = '';
    var status = MessageStatus.complete;
    String? failure;

    String? sourceBlock;
    var usedEvidence = const <Evidence>[];

    try {
      // Stopped while the model was loading or the messages were being saved.
      if (req.cancelled) throw const _StoppedBeforeAnswer();
      final history = messages
          .where((m) => m.id != placeholder.id && m.content.isNotEmpty)
          .map((m) => ChatTurn(m.role == MessageRole.user ? ChatRole.user : ChatRole.assistant,
              EvidencePrompt.strip(m.content)))
          .toList();
      final nCtx = _settings.contextLength;
      final maxNew = math.min(512, nCtx ~/ 2);
      final budget = nCtx - maxNew - 16;

      SearchOutcome? outcome;
      final search = _search;
      if (useSearch && search != null) {
        final r = await _runSearch(search, t, history);
        outcome = r.outcome;
        sourceBlock = r.block;
      }
      if (req.cancelled) throw const _StoppedBeforeAnswer();

      var evidence = outcome?.evidence ?? const <Evidence>[];
      late List<ChatTurn> turns;
      while (true) {
        final ev = evidence;
        List<ChatTurn> build(List<ChatTurn> ts) => ev.isEmpty
            ? ts
            : EvidencePrompt.withEvidence(ts, ev, outcome!.providerNameAr);
        try {
          final fitted = await ContextBuilder.fit(history,
              budgetTokens: budget,
              count: ev.isEmpty ? _engine.countPromptTokens : (ts) => _engine.countPromptTokens(build(ts)));
          turns = build(fitted);
          break;
        } on ContextTooSmallException {
          if (evidence.isEmpty) rethrow;
          // Drop the lowest-ranked source until the evidence fits the existing context.
          evidence = evidence.sublist(0, evidence.length - 1);
          sourceBlock = evidence.isEmpty
              ? EvidencePrompt.failedBlock(outcome!.providerNameAr, S.searchContextTooSmall)
              : EvidencePrompt.resultsBlock(
                  SearchOutcome.results(outcome!.query!, evidence, outcome.providerNameAr));
        }
      }
      usedEvidence = evidence;
      searchPhase = useSearch ? SearchPhase.answering : SearchPhase.idle;
      notifyListeners();
      final params = GenerationParams(temperature: _settings.temperature, maxNewTokens: maxNew);

      // Last check, with no await before generate(): a stop that arrived while
      // the prompt was being prepared (token counting, search) prevents the
      // generation instead of being dropped by an engine that is not
      // generating yet.
      if (req.cancelled) throw const _StoppedBeforeAnswer();
      var lastWrite = DateTime.now();
      var stopSent = false;
      await for (final piece in _engine.generate(turns, params)) {
        if (req.cancelled) {
          // Cancelled after generate() was called: nothing more is shown or
          // saved, and the stop is (re)sent now that the engine is generating,
          // in case the first one reached it before it started.
          if (!stopSent) {
            stopSent = true;
            await _engine.stop();
          }
          continue;
        }
        content += piece;
        _replace(placeholder.id, content);
        final now = DateTime.now();
        if (now.difference(lastWrite) >= _persistEvery) {
          lastWrite = now;
          await _repo.updateMessage(placeholder.id, content: content, status: MessageStatus.generating);
        }
        notifyListeners();
      }
      status = req.cancelled ? MessageStatus.interrupted : MessageStatus.complete;
    } on _StoppedBeforeAnswer {
      status = MessageStatus.interrupted;
    } on ContextTooSmallException {
      status = MessageStatus.failed;
      failure = ErrorMessages.engine(EngineException(EngineErrorCode.contextExceeded));
      _lastFailed = true;
    } on EngineException catch (e) {
      status = MessageStatus.failed;
      failure = ErrorMessages.engine(e);
      _lastFailed = true;
    } catch (e, st) {
      debugPrint('Unexpected error during generation: $e\n$st');
      status = MessageStatus.failed;
      failure = 'حدث خطأ غير متوقع. رسائلك السابقة محفوظة.';
      _lastFailed = true;
    } finally {
      _searchCancel = null;
      searchPhase = SearchPhase.idle;
      searchQuery = null;
      if (content.isNotEmpty && usedEvidence.isNotEmpty) {
        // Post-check: drop echoed evidence framing and links that are not
        // one of the cited sources before the answer is saved.
        content = EvidenceGuard.checkAnswer(content,
            allowed: [for (final e in usedEvidence) e.url]);
        _replace(placeholder.id, content);
      }
      if (content.isNotEmpty && sourceBlock != null) {
        content = EvidencePrompt.append(content, sourceBlock);
        _replace(placeholder.id, content);
      }
      try {
        if (content.isEmpty) {
          await _repo.deleteMessage(placeholder.id); // nothing worth keeping
          if (status == MessageStatus.complete) failure = 'لم يولّد النموذج أي رد. جرّب صياغة أخرى.';
        } else {
          await _repo.updateMessage(placeholder.id, content: content, status: status);
        }
        messages = await _repo.messages(c.id);
      } catch (e, st) {
        debugPrint('Error finalizing message in DB: $e\n$st');
        failure ??= 'تعذّر حفظ آخر رد.';
      }
      notice = failure;
      _generating = false;
      _sending = false;
      if (identical(_active, req)) _active = null;
      if (!finished.isCompleted) finished.complete();
      notifyListeners();

      if (_isPaused) {
        await _models.unload();
      }
    }
  }

  /// Stops the current request at whatever stage it is in: before the model
  /// is loaded, while the prompt is prepared or searched, or while generating.
  /// With no request in flight it changes nothing for the next one.
  Future<void> stop() async {
    _active?.cancelled = true;
    _searchCancel?.cancel();
    await _engine.stop();
  }

  /// Analyse locally -> privacy gate (review if doubtful) -> search. Never throws; any
  /// failure yields a note and the local answer proceeds (spec §11).
  Future<({SearchOutcome? outcome, String block})> _runSearch(
      SearchCoordinator search, String question, List<ChatTurn> history) async {
    final provider = search.connector.nameAr;
    String failed(String reasonAr) => EvidencePrompt.failedBlock(provider, reasonAr);
    try {
      searchPhase = SearchPhase.analyzing;
      notifyListeners();
      // Only the previous assistant turn may help resolve a follow-up question;
      // it is input to the local model, never sent anywhere.
      String? previous;
      for (var i = history.length - 2; i >= 0; i--) {
        if (history[i].role == ChatRole.assistant) {
          previous = history[i].content;
          break;
        }
      }
      // Earlier user messages are read locally only to recognise personal terms
      // the user disclosed (e.g. «اسمي ...»); they are never sent.
      final earlierUser = [
        for (var i = 0; i < history.length - 1; i++)
          if (history[i].role == ChatRole.user) history[i].content
      ];
      final analyzed = await search.analyze(question,
          previousTurn: previous, earlierUserTexts: earlierUser);
      if (_stopRequested) {
        return (outcome: null, block: failed(SearchCoordinator.reasonAr(SearchException(SearchFailureKind.cancelled))));
      }
      if (analyzed == null) return (outcome: null, block: failed(S.searchNoQuery));
      var query = analyzed.text;
      searchQuery = query;
      if (analyzed.needsReview) {
        final cb = reviewQuery;
        if (cb == null) return (outcome: null, block: EvidencePrompt.notSentBlock());
        searchPhase = SearchPhase.awaitingConfirmation;
        notifyListeners();
        final approved = await cb(QueryReviewRequest(
            query: query, reasonsAr: analyzed.privacy.reasonsAr, providerNameAr: provider));
        if (_stopRequested) {
          return (outcome: null, block: failed(SearchCoordinator.reasonAr(SearchException(SearchFailureKind.cancelled))));
        }
        if (approved == null) return (outcome: null, block: EvidencePrompt.skippedBlock());
        // The user's edit is still redacted (e-mails, URLs, long numbers).
        query = QueryAnalyzer.sanitize(approved);
        if (query.isEmpty) return (outcome: null, block: EvidencePrompt.skippedBlock());
        searchQuery = query;
      }
      searchPhase = SearchPhase.searching;
      notifyListeners();
      final token = SearchCancelToken();
      _searchCancel = token;
      final outcome = await search.run(query, cancel: token);
      switch (outcome.kind) {
        case SearchOutcomeKind.results:
          return (outcome: outcome, block: EvidencePrompt.resultsBlock(outcome));
        case SearchOutcomeKind.noResults:
          return (outcome: outcome, block: EvidencePrompt.noResultsBlock(outcome));
        case SearchOutcomeKind.failed:
          return (outcome: outcome, block: failed(SearchCoordinator.reasonAr(outcome.failure)));
      }
    } catch (e) {
      debugPrint('Search step failed: ${e.runtimeType}'); // never log queries or keys
      return (outcome: null, block: failed(SearchCoordinator.reasonAr(null)));
    }
  }

  /// Dispatched when Flutter's AppLifecycleState changes.
  /// Policies:
  /// 1. inactive: do not stop generation, do not unload model.
  /// 2. paused:
  ///    - if generating: do NOT stop generation automatically; allow it to finish and persist.
  ///      Once finished (in send()'s finally), it unloads if still paused.
  ///    - if not generating: unload model immediately to free memory.
  /// 3. detached:
  ///    - emergency stop if generating, wait for persistence, then unload model.
  /// 4. resumed:
  ///    - reset _isPaused to false.
  Future<void> onLifecycleState(AppLifecycleState state) async {
    _lifecycleState = state;
    switch (state) {
      case AppLifecycleState.resumed:
        _isPaused = false;
        break;
      case AppLifecycleState.inactive:
        // Policy: Do not stop generation, do not unload model.
        break;
      case AppLifecycleState.hidden:
        // Policy: Intermediate state; do not stop generation.
        break;
      case AppLifecycleState.paused:
        _isPaused = true;
        if (!_generating) {
          await _models.unload();
        }
        break;
      case AppLifecycleState.detached:
        _isPaused = true;
        if (_generating) {
          await stop();
          if (_generationDone != null) {
            await _generationDone;
          }
        }
        await _models.unload();
        break;
    }
  }

  /// Backward-compatible background / detached handler.
  Future<void> onBackground() => onLifecycleState(AppLifecycleState.detached);

  /// Memory pressure notifications from Android.
  /// Policies:
  /// - Operational levels (5, 10, 15, 20): do NOT stop generation.
  /// - Level 60+ when idle: unload model to free memory.
  /// - Level 80 (TRIM_MEMORY_COMPLETE) during generation: emergency stop, await persist, then unload.
  Future<void> onTrimMemory(int level) async {
    if (level >= 80) {
      if (_generating) {
        await stop();
        if (_generationDone != null) {
          await _generationDone;
        }
      }
      await _models.unload();
      return;
    }
    if (level >= 60 && !_generating) {
      await _models.unload();
    }
  }
}

class _Request {
  bool cancelled = false;
}

class _StoppedBeforeAnswer implements Exception {
  const _StoppedBeforeAnswer();
}
