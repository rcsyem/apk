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
    required this.review,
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

  /// Documented review outcome. The settings UI shows key fields only when
  /// [ByokReview.approved] is true.
  final ByokReview review;
}

/// The written review a provider must pass before any key field, save button
/// or connector for it is shown or wired (docs/BASIT_SEARCH.md, "BYOK gate").
/// Every flag must be backed by the provider's official documentation.
class ByokReview {
  const ByokReview({
    required this.reviewedOn,
    required this.termsAllowClientSideKey,
    required this.supportsMobileApps,
    required this.costAndQuotaDocumented,
    required this.securityReviewed,
  });

  /// Date of the review (UTC). A provider without a review has no entry.
  final DateTime reviewedOn;

  /// The official terms/docs allow embedding or using the user's key from
  /// code running on the user's phone (not only from a server).
  final bool termsAllowClientSideKey;

  /// Direct calls from a public Android app are supported (no CORS/origin or
  /// server-only restriction, no ban on mobile clients).
  final bool supportsMobileApps;

  /// Price, free quota and overage behaviour are documented and shown to the
  /// user next to the key field.
  final bool costAndQuotaDocumented;

  /// Endpoint passed the same network policy as Wikipedia (HTTPS, host
  /// allowlist, no redirects, size cap) and key handling was reviewed.
  final bool securityReviewed;

  bool get approved =>
      termsAllowClientSideKey &&
      supportsMobileApps &&
      costAndQuotaDocumented &&
      securityReviewed;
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

  /// Providers whose review passed. Anything else is never shown or used.
  static List<ByokProvider> approvedOnly(Iterable<ByokProvider> providers) =>
      [for (final p in providers) if (p.review.approved) p];

  /// True while BYOK is future architecture only (no approved provider).
  static bool get available => approvedOnly(eligible).isNotEmpty;

  static const List<DeferredByokProvider> deferred = [
    DeferredByokProvider(
      'Brave Search',
      'وثائق Brave تصف المفتاح بأنه سري وتطلب عدم كشفه في كود يعمل على جهاز العميل، لذلك لا يُفعَّل مباشرة من التطبيق.',
    ),
  ];
}
