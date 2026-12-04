import 'package:flutter/foundation.dart';
import '../data/chat_repository.dart';

/// Settings: model choice, context length, temperature, and Basit Search
/// switches (stored in the existing key/value settings table; no schema change).
class AppSettings extends ChangeNotifier {
  AppSettings(this._repo);
  final ChatRepository _repo;

  static const int defaultContext = 2048;
  static const int minContext = 512;
  static const int maxContext = 131072;
  static const double defaultTemperature = 0.7;
  static const double minTemperature = 0.0;
  static const double maxTemperature = 1.5;

  String? activeModelId;
  int contextLength = defaultContext;
  double temperature = defaultTemperature;

  /// Global switch for external search. When false the 🌐 button is hidden and
  /// no search request can start. The per-message toggle is always off by default.
  bool webSearchEnabled = true;

  /// The first-use privacy explanation was shown and accepted once.
  bool searchNoticeAcknowledged = false;

  Future<void> load() async {
    final id = await _repo.getSetting('active_model_id');
    activeModelId = (id == null || id.isEmpty) ? null : id;
    final parsedCtx = int.tryParse(await _repo.getSetting('context_length') ?? '') ?? defaultContext;
    contextLength = parsedCtx.clamp(minContext, maxContext);
    final t = double.tryParse(await _repo.getSetting('temperature') ?? '');
    temperature = (t == null || !t.isFinite) ? defaultTemperature : t.clamp(minTemperature, maxTemperature).toDouble();
    webSearchEnabled = (await _repo.getSetting('search.enabled')) != 'false';
    searchNoticeAcknowledged = (await _repo.getSetting('search.notice_ack')) == 'true';
    notifyListeners();
  }

  Future<void> setActiveModelId(String? id) async {
    activeModelId = id;
    await _repo.setSetting('active_model_id', id ?? '');
    notifyListeners();
  }

  Future<void> setContextLength(int v) async {
    final clamped = v.clamp(minContext, maxContext);
    contextLength = clamped;
    await _repo.setSetting('context_length', '$clamped');
    notifyListeners();
  }

  Future<void> setTemperature(double v) async {
    temperature = v.clamp(minTemperature, maxTemperature).toDouble();
    await _repo.setSetting('temperature', '$temperature');
    notifyListeners();
  }

  Future<void> setWebSearchEnabled(bool v) async {
    webSearchEnabled = v;
    await _repo.setSetting('search.enabled', v ? 'true' : 'false');
    notifyListeners();
  }

  Future<void> acknowledgeSearchNotice() async {
    searchNoticeAcknowledged = true;
    await _repo.setSetting('search.notice_ack', 'true');
    notifyListeners();
  }

  /// A saved BYOK key never enables its provider by itself (spec §8).
  Future<bool> isByokProviderEnabled(String providerId) async =>
      (await _repo.getSetting('search.byok.$providerId.enabled')) == 'true';

  Future<void> setByokProviderEnabled(String providerId, bool v) async {
    await _repo.setSetting('search.byok.$providerId.enabled', v ? 'true' : 'false');
    notifyListeners();
  }

  /// Free-form measurement log (RSS deltas etc.) for later calibration. Local only.
  Future<void> recordMeasurement(String key, String value) =>
      _repo.setSetting('measure.$key', value);
}
