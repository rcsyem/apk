import 'package:flutter_test/flutter_test.dart';
import 'package:local_ai_assistant/application/context_builder.dart';
import 'package:local_ai_assistant/engine/inference_engine.dart';

Future<int> _count(List<ChatTurn> t) async => t.fold<int>(0, (a, x) => a + x.content.length);

List<ChatTurn> _hist(List<String> texts) => [
      for (var i = 0; i < texts.length; i++)
        ChatTurn(i.isEven ? ChatRole.user : ChatRole.assistant, texts[i])
    ];

void main() {
  test('keeps everything when it fits', () async {
    final h = _hist(['aaaa', 'bbbb', 'cccc']);
    final r = await ContextBuilder.fit(h, budgetTokens: 100, count: _count);
    expect(r.length, 3);
  });

  test('drops the OLDEST messages first and keeps the newest', () async {
    final h = _hist(['11111', '22222', '33333', '44444', '55555']); // u a u a u
    final r = await ContextBuilder.fit(h, budgetTokens: 10, count: _count);
    expect(r.last.content, '55555');
    expect(r.every((t) => h.contains(t)), isTrue);
    expect(await _count(r) <= 10, isTrue);
  });

  test('never starts with a dangling assistant reply', () async {
    final h = _hist(['11111', '22222', '33333', '44444', '55555']);
    // budget fits exactly the last 3 messages (a u? -> indices 2..4 = u a u)
    final r = await ContextBuilder.fit(h, budgetTokens: 15, count: _count);
    expect(r.first.role, ChatRole.user);
  });

  test('throws when the newest message alone does not fit', () async {
    final h = _hist(['x', 'y' * 50]);
    expect(() => ContextBuilder.fit(h, budgetTokens: 10, count: _count),
        throwsA(isA<ContextTooSmallException>()));
  });

  test('counts the whole history only once when it fits (fast path)', () async {
    var calls = 0;
    Future<int> counting(List<ChatTurn> t) async {
      calls++;
      return _count(t);
    }

    final h = _hist(['aaaa', 'bbbb', 'cccc']);
    final r = await ContextBuilder.fit(h, budgetTokens: 100, count: counting);
    expect(r.length, 3);
    expect(calls, 1);
  });

  test('never counts the same suffix twice during the search', () async {
    for (var len = 2; len <= 40; len++) {
      for (var budget = 5; budget <= 60; budget += 5) {
        final seen = <int>[];
        Future<int> counting(List<ChatTurn> t) async {
          seen.add(t.length);
          return _count(t);
        }

        final h = _hist([for (var i = 0; i < len; i++) '${i % 10}' * 5]);
        try {
          await ContextBuilder.fit(h, budgetTokens: budget, count: counting);
        } on ContextTooSmallException {
          // fine for this property
        }
        expect(seen.toSet().length, seen.length, reason: 'len=$len budget=$budget counts=$seen');
      }
    }
  });

  test('memoised search returns the same suffix as a plain linear scan', () async {
    for (var len = 1; len <= 30; len++) {
      for (var budget = 5; budget <= 80; budget += 7) {
        final h = _hist([for (var i = 0; i < len; i++) 'x' * (3 + i % 4)]);
        List<ChatTurn>? expected;
        for (var s = 0; s < len; s++) {
          if (await _count(h.sublist(s)) <= budget) {
            var start = s;
            if (start < len - 1 && h[start].role == ChatRole.assistant) start++;
            expected = h.sublist(start);
            break;
          }
        }
        if (expected == null) {
          expect(() => ContextBuilder.fit(h, budgetTokens: budget, count: _count),
              throwsA(isA<ContextTooSmallException>()));
        } else {
          final r = await ContextBuilder.fit(h, budgetTokens: budget, count: _count);
          expect(r, expected, reason: 'len=$len budget=$budget');
        }
      }
    }
  });

  test('empty history is returned as is', () async {
    expect(await ContextBuilder.fit(const [], budgetTokens: 1, count: _count), isEmpty);
  });
}
