import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:local_ai_assistant/application/chat_controller.dart';
import 'package:local_ai_assistant/data/models.dart';
import '../helpers/fakes.dart';

/// Stop at every stage of a request. Every sync point is a Completer or an
/// engine hook: no Future.delayed, no fixed timings.
void main() {
  late TestEnv env;
  setUp(() async => env = await TestEnv.create());
  tearDown(() => env.dispose());

  List<ChatMessage> assistants() =>
      env.chat.messages.where((m) => m.role == MessageRole.assistant).toList();
  bool generated() => env.engine.log.any((l) => l.startsWith('generate'));

  void expectIdle() {
    expect(env.chat.generating, isFalse);
    expect(env.chat.canStop, isFalse);
    expect(env.chat.state, ChatUiState.ready);
    expect(env.chat.notice, isNull);
  }

  test('stop right after send, before generation starts: nothing is generated',
      () async {
    await env.models.ensureLoaded();
    final f = env.chat.send('سؤال');
    expect(env.chat.canStop, isTrue);
    await env.chat.stop();
    await f;
    expect(generated(), isFalse);
    expect(assistants(), isEmpty);
    expect(env.chat.messages.single.content, 'سؤال'); // the user's text is kept
    expectIdle();
  });

  test('stop while the engine is loading the model: no generation afterwards',
      () async {
    final entered = Completer<void>();
    final release = Completer<void>();
    env.engine.onLoad = () {
      entered.complete();
      return release.future;
    };
    final f = env.chat.send('سؤال أثناء التحميل');
    await entered.future;
    expect(env.chat.canStop, isTrue);
    expect(env.chat.generating, isFalse);
    await env.chat.stop();
    release.complete();
    await f;
    expect(env.models.loadedId, isNotNull); // loading itself is not aborted
    expect(generated(), isFalse);
    expect(assistants(), isEmpty);
    expectIdle();
  });

  test('stop while the prompt is being prepared (token counting): no generation',
      () async {
    await env.models.ensureLoaded();
    var stopped = false;
    env.engine.onCount = () async {
      if (stopped) return;
      stopped = true;
      await env.chat.stop();
    };
    await env.chat.send('سؤال');
    expect(stopped, isTrue);
    expect(generated(), isFalse);
    expect(assistants(), isEmpty);
    expectIdle();
  });

  test('stop the instant generate() is called, before the engine produced anything',
      () async {
    await env.models.ensureLoaded();
    env.engine.script = ['لا ', 'يجب ', 'أن ', 'يظهر'];
    env.engine.onGenerate = () {
      env.engine.onGenerate = null;
      unawaited(env.chat.stop());
    };
    await env.chat.send('سؤال');
    expect(generated(), isTrue);
    // The first stop reached an engine that had not started; the controller
    // re-sent it once the engine was generating, and showed no piece.
    final gen = env.engine.log.indexWhere((l) => l.startsWith('generate'));
    expect(env.engine.log.lastIndexOf('stop'), greaterThan(gen));
    expect(assistants(), isEmpty);
    for (final m in env.chat.messages) {
      expect(m.content, isNot(contains('يظهر')));
    }
    expectIdle();
  });

  test('stop during generation keeps exactly the pieces shown before it',
      () async {
    await env.models.ensureLoaded();
    env.engine.script = ['أ ', 'ب ', 'ج ', 'د ', 'هـ'];
    env.engine.beforePiece = (i) async {
      if (i == 2) await env.chat.stop();
    };
    await env.chat.send('سؤال');
    final a = assistants().single;
    expect(a.status, MessageStatus.interrupted);
    expect(a.content, 'أ ب ');
    expectIdle();
  });

  test('a new request after a cancelled one runs normally', () async {
    await env.models.ensureLoaded();
    final f = env.chat.send('الأول');
    await env.chat.stop();
    await f;
    expect(assistants(), isEmpty);

    env.engine.script = ['رد ', 'كامل'];
    await env.chat.send('الثاني');
    final a = assistants().single;
    expect(a.status, MessageStatus.complete);
    expect(a.content, 'رد كامل');
    expectIdle();
  });

  test('a stop pressed with nothing running does not cancel the next request',
      () async {
    await env.models.ensureLoaded();
    await env.chat.stop();
    await env.chat.stop();
    env.engine.script = ['رد ', 'سليم'];
    await env.chat.send('سؤال');
    expect(assistants().single.status, MessageStatus.complete);
    expect(assistants().single.content, 'رد سليم');
  });

  test('a late stop from a finished request cannot reach the next one',
      () async {
    await env.models.ensureLoaded();
    env.engine.script = ['أ ', 'ب ', 'ج'];
    env.engine.beforePiece = (i) async {
      if (i == 1) await env.chat.stop();
    };
    await env.chat.send('الأول');
    expect(assistants().single.status, MessageStatus.interrupted);

    env.engine.beforePiece = null;
    env.engine.script = ['رد ', 'ثانٍ ', 'كامل'];
    await env.chat.send('الثاني');
    expect(assistants().last.status, MessageStatus.complete);
    expect(assistants().last.content, 'رد ثانٍ كامل');
  });

  test('uncancelled requests are unaffected', () async {
    await env.models.ensureLoaded();
    for (var i = 0; i < 5; i++) {
      env.engine.script = ['رد ', '$i'];
      await env.chat.send('سؤال $i');
      expect(assistants().last.status, MessageStatus.complete);
      expect(assistants().last.content, 'رد $i');
      expectIdle();
    }
    expect(env.engine.log.where((l) => l == 'stop'), isEmpty);
  });
}
