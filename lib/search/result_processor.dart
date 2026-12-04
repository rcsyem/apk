import 'network_policy.dart';
import 'search_models.dart';

/// Validates and de-duplicates connector results (spec §5 ResultProcessor).
class ResultProcessor {
  const ResultProcessor._();

  static List<SearchResult> process(List<SearchResult> input,
      {required NetworkPolicy policy, required int maxResults}) {
    final seen = <String>{};
    final out = <SearchResult>[];
    for (final r in input) {
      if (policy.check(r.url) != null) continue;
      if (r.title.trim().isEmpty) continue;
      final key = normalizeUrl(r.url);
      if (!seen.add(key)) continue;
      out.add(r);
      if (out.length >= maxResults) break;
    }
    return out;
  }

  /// Keeps only evidence whose URL passes [policy]; de-duplicates by URL.
  static List<Evidence> processEvidence(List<Evidence> input,
      {required NetworkPolicy policy}) {
    final seen = <String>{};
    return [
      for (final e in input)
        if (policy.check(e.url) == null &&
            e.snippet.isNotEmpty &&
            seen.add(normalizeUrl(e.url)))
          e
    ];
  }

  /// Conservative normalisation: lower-case host, drop fragment and default
  /// port, decode the path so %D9%85 and م compare equal, `_` == space.
  static String normalizeUrl(Uri u) {
    String path;
    try {
      path = Uri.decodeComponent(u.path);
    } catch (_) {
      path = u.path;
    }
    path = path.replaceAll(' ', '_');
    return '${u.scheme.toLowerCase()}://${u.host.toLowerCase()}$path${u.hasQuery ? '?${u.query}' : ''}';
  }
}
