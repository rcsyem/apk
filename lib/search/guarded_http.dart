import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'network_policy.dart';
import 'search_models.dart';

/// Minimal JSON-over-HTTPS client with the Basit Search limits (spec §6, §12):
/// allowlisted hosts only, zero redirects, connect timeout, an overall
/// deadline, cancellation, a decoded-size cap, JSON content only, and
/// 429/Retry-After surfaced to the caller (never retried automatically).
///
/// It never logs request headers, URLs or bodies.
class GuardedJsonClient {
  GuardedJsonClient({
    required this.policy,
    required this.userAgent,
    HttpClient? client,
    this.maxBytes = 256 * 1024,
    this.connectTimeout = const Duration(seconds: 8),
    this.checkPeerAddress = true,
  }) : _client = (client ?? HttpClient())
          ..connectionTimeout = connectTimeout
          ..autoUncompress = true // the size cap applies AFTER decompression
          ..idleTimeout = const Duration(seconds: 5)
          ..findProxy = HttpClient.findProxyFromEnvironment;

  final NetworkPolicy policy;
  final String userAgent;
  final int maxBytes;
  final Duration connectTimeout;

  /// Rejects the response if the socket's peer is not a public address.
  /// Tests that talk to a loopback fake disable it.
  final bool checkPeerAddress;
  final HttpClient _client;

  Future<Object?> getJson(Uri uri,
      {required DateTime deadline, SearchCancelToken? cancel}) async {
    final reason = policy.check(uri);
    if (reason != null) {
      throw SearchException(SearchFailureKind.blockedByPolicy, reason);
    }
    cancel?.throwIfCancelled();
    final remaining = deadline.difference(DateTime.now());
    if (remaining <= Duration.zero) {
      throw SearchException(SearchFailureKind.timeout);
    }

    HttpClientRequest? req;
    final abort = Completer<Object?>();
    void fail(SearchException e) {
      req?.abort(e);
      if (!abort.isCompleted) abort.completeError(e);
    }

    void onCancel() => fail(SearchException(SearchFailureKind.cancelled));
    cancel?.onCancel(onCancel);
    final timer = Timer(
        remaining, () => fail(SearchException(SearchFailureKind.timeout)));

    Future<Object?> work() async {
      final r = await _client.getUrl(uri);
      req = r;
      if (abort.isCompleted) {
        r.abort();
        throw SearchException(SearchFailureKind.cancelled);
      }
      r.followRedirects = false;
      r.persistentConnection = true;
      r.headers
        ..set(HttpHeaders.userAgentHeader, userAgent)
        ..set(HttpHeaders.acceptHeader, 'application/json')
        ..set(HttpHeaders.acceptEncodingHeader, 'gzip');
      final res = await r.close();

      if (checkPeerAddress) {
        final peer = res.connectionInfo?.remoteAddress;
        if (peer == null || !NetworkPolicy.isPublicAddress(peer)) {
          await res.detachSocket().then((s) => s.destroy()).catchError((_) {});
          throw SearchException(
              SearchFailureKind.blockedByPolicy, 'peer-address');
        }
      }

      final status = res.statusCode;
      if (status >= 300 && status < 400) {
        await res.drain<void>().catchError((_) {});
        throw SearchException(SearchFailureKind.blockedByPolicy, 'redirect');
      }
      if (status == 429) {
        final ra = parseRetryAfter(
            res.headers.value(HttpHeaders.retryAfterHeader), DateTime.now());
        await res.drain<void>().catchError((_) {});
        throw SearchException(SearchFailureKind.rateLimited, '429', ra);
      }
      if (status != 200) {
        await res.drain<void>().catchError((_) {});
        throw SearchException(SearchFailureKind.httpError, '$status');
      }
      final ct = res.headers.contentType;
      if (ct == null ||
          !(ct.subType == 'json' || ct.subType.endsWith('+json'))) {
        await res.drain<void>().catchError((_) {});
        throw SearchException(
            SearchFailureKind.invalidResponse, 'content-type');
      }
      // Content-Length describes the compressed body; it is only an early hint.
      if (res.headers.value(HttpHeaders.contentEncodingHeader) == null &&
          res.contentLength > maxBytes) {
        await res.drain<void>().catchError((_) {});
        throw SearchException(SearchFailureKind.tooLarge);
      }
      final bytes = BytesBuilder(copy: false);
      await for (final chunk in res) {
        if (bytes.length + chunk.length > maxBytes) {
          throw SearchException(SearchFailureKind.tooLarge);
        }
        bytes.add(chunk);
      }
      try {
        return jsonDecode(utf8.decode(bytes.takeBytes()));
      } on FormatException {
        throw SearchException(SearchFailureKind.invalidResponse, 'json');
      }
    }

    final w = work();
    w.ignore(); // its error is consumed through the race below
    try {
      return await Future.any<Object?>([w, abort.future]);
    } on SearchException {
      rethrow;
    } on SocketException {
      throw SearchException(SearchFailureKind.offline);
    } on HandshakeException {
      throw SearchException(SearchFailureKind.blockedByPolicy, 'tls');
    } on TlsException {
      throw SearchException(SearchFailureKind.blockedByPolicy, 'tls');
    } on HttpException {
      throw SearchException(SearchFailureKind.offline, 'http');
    } on TimeoutException {
      throw SearchException(SearchFailureKind.timeout);
    } finally {
      timer.cancel();
      cancel?.removeListener(onCancel);
      if (!abort.isCompleted) abort.complete(null);
      abort.future.ignore();
    }
  }

  void close() => _client.close(force: true);

  /// Retry-After as delta-seconds or HTTP-date; clamped to [0, 1h]. null if absent/invalid.
  static Duration? parseRetryAfter(String? v, DateTime now) {
    if (v == null) return null;
    final t = v.trim();
    final secs = int.tryParse(t);
    Duration? d;
    if (secs != null) {
      d = Duration(seconds: secs);
    } else {
      try {
        d = HttpDate.parse(t).difference(now.toUtc());
      } catch (_) {
        return null;
      }
    }
    if (d.isNegative) return Duration.zero;
    const cap = Duration(hours: 1);
    return d > cap ? cap : d;
  }
}
