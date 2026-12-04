import 'search_models.dart';

/// In-memory, short-lived cache (spec §7 MVP): no disk, no SQLite, cleared on
/// process exit, TTL-bounded and size-bounded. Keyed by connector + sanitised
/// query only (never the original question).
class SearchMemoryCache {
  SearchMemoryCache({
    this.ttl = const Duration(minutes: 10),
    this.maxEntries = 16,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  final Duration ttl;
  final int maxEntries;
  final DateTime Function() _clock;
  final _entries = <String, _Entry>{}; // insertion order == LRU order

  static String key(String connectorId, String query) =>
      '$connectorId\u0000${query.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ')}';

  List<Evidence>? get(String connectorId, String query) {
    final k = key(connectorId, query);
    final e = _entries.remove(k);
    if (e == null) return null;
    if (_clock().difference(e.at) > ttl) return null;
    _entries[k] = e; // touch
    return e.value;
  }

  void put(String connectorId, String query, List<Evidence> value) {
    final now = _clock();
    _entries.removeWhere((_, e) => now.difference(e.at) > ttl);
    final k = key(connectorId, query);
    _entries.remove(k);
    _entries[k] = _Entry(List.unmodifiable(value), now);
    while (_entries.length > maxEntries) {
      _entries.remove(_entries.keys.first);
    }
  }

  int get length => _entries.length;
  void clear() => _entries.clear();
}

class _Entry {
  _Entry(this.value, this.at);
  final List<Evidence> value;
  final DateTime at;
}
