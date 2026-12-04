import '../search_connector.dart';

/// Describes a provider that works with a key the user brings (BYOK, spec §8).
/// A provider may be listed here ONLY after its terms were reviewed and
/// explicitly allow using the key from a public Android client app.
class ByokProvider {
  const ByokProvider({
    required this.id,
    required this.nameAr,
    required this.termsUrl,
    required this.costNoteAr,
    required this.dataSentNoteAr,
    required this.createConnector,
    this.testConnection,
  });

  final String id;
  final String nameAr;
  final Uri termsUrl;

  /// Cost/quota borne by the user, shown next to the key field.
  final String costNoteAr;

  /// What the provider receives (query, IP, User-Agent, the key itself).
  final String dataSentNoteAr;
  final SearchConnector Function(String apiKey) createConnector;

  /// Runs ONLY after the user explicitly asks for a connection test.
  final Future<bool> Function(String apiKey)? testConnection;
}

/// A provider that was reviewed and NOT approved for direct client-side use.
class DeferredByokProvider {
  const DeferredByokProvider(this.nameAr, this.reasonAr);
  final String nameAr;
  final String reasonAr;
}

class ByokRegistry {
  const ByokRegistry._();

  /// Interface only in this release: no provider has passed the client-side
  /// review yet, so nothing can be enabled.
  static const List<ByokProvider> eligible = [];

  static const List<DeferredByokProvider> deferred = [
    DeferredByokProvider(
      'Brave Search',
      'وثائق Brave تصف المفتاح بأنه سري وتطلب عدم كشفه في كود يعمل على جهاز العميل، لذلك لا يُفعَّل مباشرة من التطبيق.',
    ),
  ];
}
