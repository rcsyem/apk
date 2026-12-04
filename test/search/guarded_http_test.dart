import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:local_ai_assistant/search/guarded_http.dart';
import 'package:local_ai_assistant/search/network_policy.dart';
import 'package:local_ai_assistant/search/search_models.dart';

void main() {
  late HttpServer server;
  late GuardedJsonClient client;
  final seenHeaders = <HttpHeaders>[];
  var requests = 0;

  Uri u(String path) => Uri.parse('http://localhost:${server.port}$path');
  DateTime soon([int s = 5]) => DateTime.now().add(Duration(seconds: s));

  setUp(() async {
    requests = 0;
    seenHeaders.clear();
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((req) async {
      requests++;
      seenHeaders.add(req.headers);
      final res = req.response;
      switch (req.uri.path) {
        case '/ok':
          res.headers.contentType = ContentType.json;
          res.write(jsonEncode({'a': 'مرحبا'}));
        case '/redirect':
          res.statusCode = 302;
          res.headers.set('location', 'http://localhost:${server.port}/ok');
        case '/429':
          res.statusCode = 429;
          res.headers.set('retry-after', '120');
        case '/500':
          res.statusCode = 500;
        case '/html':
          res.headers.contentType = ContentType.html;
          res.write('<html></html>');
        case '/badjson':
          res.headers.contentType = ContentType.json;
          res.write('{not json');
        case '/big':
          res.headers.contentType = ContentType.json;
          res.write('"${'x' * 3000}"');
        case '/biggzip':
          // Small on the wire, large after decompression: the cap must still apply.
          res.headers.contentType = ContentType.json;
          res.headers.set('content-encoding', 'gzip');
          res.add(gzip.encode(utf8.encode('"${'y' * 5000}"')));
        case '/slow':
          await Future<void>.delayed(const Duration(seconds: 3));
          res.headers.contentType = ContentType.json;
          res.write('{}');
      }
      await res.close();
    });
    client = GuardedJsonClient(
      policy: const NetworkPolicy({'localhost'},
          requireHttps: false, allowedPorts: {}),
      userAgent: 'Basit-test',
      maxBytes: 2048,
      checkPeerAddress: false,
    );
  });

  // allowedPorts must include the ephemeral port; rebuild per test.
  GuardedJsonClient c() => GuardedJsonClient(
        policy: NetworkPolicy({'localhost'},
            requireHttps: false, allowedPorts: {server.port}),
        userAgent: 'Basit-test',
        maxBytes: 2048,
        checkPeerAddress: false,
      );

  tearDown(() async {
    client.close();
    await server.close(force: true);
  });

  Future<SearchFailureKind> failureOf(Future<Object?> f) async {
    try {
      await f;
    } on SearchException catch (e) {
      return e.kind;
    }
    fail('expected SearchException');
  }

  test(
      'decodes JSON and sends only User-Agent/Accept headers (no cookies, no auth)',
      () async {
    final j = await c().getJson(u('/ok'), deadline: soon());
    expect(j, {'a': 'مرحبا'});
    final h = seenHeaders.single;
    expect(h.value('user-agent'), 'Basit-test');
    expect(h.value('cookie'), isNull);
    expect(h.value('authorization'), isNull);
  });

  test('policy is checked before any connection', () async {
    expect(await failureOf(client.getJson(u('/ok'), deadline: soon())),
        SearchFailureKind.blockedByPolicy);
    final strict = GuardedJsonClient(
        policy: const NetworkPolicy({'ar.wikipedia.org'}), userAgent: 'x');
    expect(await failureOf(strict.getJson(u('/ok'), deadline: soon())),
        SearchFailureKind.blockedByPolicy);
    expect(
        await failureOf(
            strict.getJson(Uri.parse('https://127.0.0.1/'), deadline: soon())),
        SearchFailureKind.blockedByPolicy);
    strict.close();
    expect(requests, 0);
  });

  test('redirects are never followed', () async {
    expect(await failureOf(c().getJson(u('/redirect'), deadline: soon())),
        SearchFailureKind.blockedByPolicy);
    expect(requests, 1);
  });

  test('429 surfaces Retry-After and is not retried', () async {
    try {
      await c().getJson(u('/429'), deadline: soon());
      fail('expected');
    } on SearchException catch (e) {
      expect(e.kind, SearchFailureKind.rateLimited);
      expect(e.retryAfter, const Duration(seconds: 120));
    }
    expect(requests, 1);
  });

  test('HTTP errors, non-JSON and malformed JSON fail cleanly', () async {
    expect(await failureOf(c().getJson(u('/500'), deadline: soon())),
        SearchFailureKind.httpError);
    expect(await failureOf(c().getJson(u('/html'), deadline: soon())),
        SearchFailureKind.invalidResponse);
    expect(await failureOf(c().getJson(u('/badjson'), deadline: soon())),
        SearchFailureKind.invalidResponse);
  });

  test('size cap applies to the body, including after gzip decompression',
      () async {
    expect(await failureOf(c().getJson(u('/big'), deadline: soon())),
        SearchFailureKind.tooLarge);
    expect(await failureOf(c().getJson(u('/biggzip'), deadline: soon())),
        SearchFailureKind.tooLarge);
  });

  test('overall deadline aborts a slow response', () async {
    final sw = Stopwatch()..start();
    expect(
        await failureOf(c().getJson(u('/slow'),
            deadline: DateTime.now().add(const Duration(milliseconds: 300)))),
        SearchFailureKind.timeout);
    expect(sw.elapsed, lessThan(const Duration(seconds: 2)));
  });

  test('cancellation aborts an in-flight request', () async {
    final token = SearchCancelToken();
    final f = c().getJson(u('/slow'), deadline: soon(), cancel: token);
    Timer(const Duration(milliseconds: 100), token.cancel);
    expect(await failureOf(f), SearchFailureKind.cancelled);
  });

  test('offline / connection refused maps to offline', () async {
    final s2 = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final port = s2.port;
    await s2.close();
    final cl = GuardedJsonClient(
        policy: NetworkPolicy({'localhost'},
            requireHttps: false, allowedPorts: {port}),
        userAgent: 'x',
        checkPeerAddress: false);
    expect(
        await failureOf(
            cl.getJson(Uri.parse('http://localhost:$port/'), deadline: soon())),
        SearchFailureKind.offline);
    cl.close();
  });

  test('peer address check rejects a loopback peer', () async {
    final cl = GuardedJsonClient(
        policy: NetworkPolicy({'localhost'},
            requireHttps: false, allowedPorts: {server.port}),
        userAgent: 'x');
    expect(await failureOf(cl.getJson(u('/ok'), deadline: soon())),
        SearchFailureKind.blockedByPolicy);
    cl.close();
  });

  test('Retry-After parsing', () {
    final now = DateTime.utc(2026, 12, 4, 12);
    expect(GuardedJsonClient.parseRetryAfter('30', now),
        const Duration(seconds: 30));
    expect(GuardedJsonClient.parseRetryAfter('99999', now),
        const Duration(hours: 1));
    expect(
        GuardedJsonClient.parseRetryAfter('Fri, 04 Dec 2026 12:01:00 GMT', now),
        const Duration(minutes: 1));
    expect(GuardedJsonClient.parseRetryAfter('garbage', now), isNull);
    expect(GuardedJsonClient.parseRetryAfter(null, now), isNull);
  });
}
