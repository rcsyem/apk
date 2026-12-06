import 'dart:io';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:local_ai_assistant/search/byok/api_key_store.dart';
import 'package:local_ai_assistant/search/byok/byok_provider.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('validation rejects empty, short, whitespace/control characters', () {
    expect(ApiKeyRules.validate(''), isNotNull);
    expect(ApiKeyRules.validate('abc'), isNotNull);
    expect(ApiKeyRules.validate('abcd efgh ijkl'), isNotNull);
    expect(ApiKeyRules.validate('abcd\u0000efghij'), isNotNull);
    expect(ApiKeyRules.validate('x' * 600), isNotNull);
    expect(ApiKeyRules.validate('  sk_live_ABCDEFGH1234  '), isNull);
    expect(ApiKeyRules.tail('sk_live_ABCDEFGH1234'), '1234');
  });

  test(
      'SecureApiKeyStore stores through flutter_secure_storage and exposes only last 4',
      () async {
    FlutterSecureStorage.setMockInitialValues({});
    final s = SecureApiKeyStore();
    expect(await s.hasKey('p'), isFalse);
    await s.save('p', '  sk_live_ABCDEFGH1234 ');
    expect(await s.hasKey('p'), isTrue);
    expect(await s.last4('p'), '1234');
    expect(await s.readForRequest('p'), 'sk_live_ABCDEFGH1234');
    await s.delete('p');
    expect(await s.hasKey('p'), isFalse);
    expect(() => s.save('p', 'bad key'), throwsArgumentError);
  });

  test('a rejected key never appears in the error message', () async {
    final s = MemoryApiKeyStore();
    try {
      await s.save('p', 'secret value with spaces');
      fail('expected');
    } on ArgumentError catch (e) {
      expect('$e', isNot(contains('secret')));
    }
  });

  test('interface only: no provider is eligible; Brave is listed as deferred',
      () {
    expect(ByokRegistry.eligible, isEmpty);
    expect(ByokRegistry.available, isFalse);
    expect(
        ByokRegistry.deferred.map((d) => d.nameAr), contains('Brave Search'));
  });

  test('no developer key or secret-looking literal is shipped in lib/search',
      () {
    final files =
        Directory('lib/search').listSync(recursive: true).whereType<File>();
    final pattern = RegExp(
        r'''(api[_-]?key|token|secret)\s*[:=]\s*['"][A-Za-z0-9_\-]{12,}['"]''',
        caseSensitive: false);
    for (final f in files) {
      expect(pattern.hasMatch(f.readAsStringSync()), isFalse, reason: f.path);
    }
  });
}
