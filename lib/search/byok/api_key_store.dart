import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Storage for API keys the USER enters (BYOK, spec §8). Keys are never put in
/// SQLite, SharedPreferences, JSON, logs, crash output or backups, never shown
/// again after saving (only the last 4 characters), and never synced.
///
/// Local protection does not stop a capable device owner or a rooted device
/// from extracting a key while it is in use; the settings UI says so.
abstract interface class ApiKeyStore {
  Future<bool> hasKey(String providerId);

  /// Last 4 characters for display, or null when no key is saved.
  Future<String?> last4(String providerId);
  Future<void> save(String providerId, String key);
  Future<void> delete(String providerId);

  /// Only for building a request to that provider. Never log the result.
  Future<String?> readForRequest(String providerId);
}

class ApiKeyRules {
  const ApiKeyRules._();
  static const minLength = 8;
  static const maxLength = 512;

  /// Arabic validation message, or null when [key] is acceptable.
  static String? validate(String key) {
    final k = key.trim();
    if (k.isEmpty) return 'أدخل المفتاح أولاً.';
    if (k.length < minLength) return 'المفتاح أقصر من المتوقع.';
    if (k.length > maxLength) return 'المفتاح أطول من المسموح.';
    if (RegExp(r'[\s\x00-\x1F\x7F]').hasMatch(k)) {
      return 'المفتاح يحتوي مسافات أو رموزاً غير مسموحة.';
    }
    return null;
  }

  static String tail(String key) {
    final k = key.trim();
    return k.length <= 4 ? k : k.substring(k.length - 4);
  }

  static String storageKey(String providerId) => 'basit.byok.$providerId';
}

/// Android Keystore-backed implementation (flutter_secure_storage, encrypted
/// shared preferences). android:allowBackup="false" keeps it out of backups.
class SecureApiKeyStore implements ApiKeyStore {
  SecureApiKeyStore([FlutterSecureStorage? storage])
      : _s = storage ??
            const FlutterSecureStorage(
              aOptions: AndroidOptions(
                  encryptedSharedPreferences: true, resetOnError: true),
            );
  final FlutterSecureStorage _s;

  @override
  Future<bool> hasKey(String providerId) async =>
      (await _s.read(key: ApiKeyRules.storageKey(providerId)))?.isNotEmpty ??
      false;

  @override
  Future<String?> last4(String providerId) async {
    final k = await _s.read(key: ApiKeyRules.storageKey(providerId));
    return (k == null || k.isEmpty) ? null : ApiKeyRules.tail(k);
  }

  @override
  Future<void> save(String providerId, String key) async {
    final err = ApiKeyRules.validate(key);
    if (err != null) throw ArgumentError(err); // message never contains the key
    await _s.write(key: ApiKeyRules.storageKey(providerId), value: key.trim());
  }

  @override
  Future<void> delete(String providerId) =>
      _s.delete(key: ApiKeyRules.storageKey(providerId));

  @override
  Future<String?> readForRequest(String providerId) =>
      _s.read(key: ApiKeyRules.storageKey(providerId));
}

/// Process-memory store used by tests (and never persisted).
class MemoryApiKeyStore implements ApiKeyStore {
  final Map<String, String> _m = {};
  @override
  Future<bool> hasKey(String providerId) async =>
      _m[providerId]?.isNotEmpty ?? false;
  @override
  Future<String?> last4(String providerId) async =>
      _m[providerId] == null ? null : ApiKeyRules.tail(_m[providerId]!);
  @override
  Future<void> save(String providerId, String key) async {
    final err = ApiKeyRules.validate(key);
    if (err != null) throw ArgumentError(err);
    _m[providerId] = key.trim();
  }

  @override
  Future<void> delete(String providerId) async => _m.remove(providerId);
  @override
  Future<String?> readForRequest(String providerId) async => _m[providerId];
}
