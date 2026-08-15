/// Admin-controlled Home page promo banner (see backend's OfferBannerEntity
/// and GET /catalog/offer-banner). `ctaType` decides what tapping the
/// button does — see OfferBannerCard's onTap handling in catalog_screen.dart
/// for the actual switch over these values.
class OfferBanner {
  final bool enabled;
  final String? imageUrl;
  final String title;
  final String? subtitle;
  final String ctaLabel;
  final String ctaType; // 'external_url' | 'story' | 'challenge' | 'wallet' | 'none'
  final String? ctaValue;

  const OfferBanner({
    required this.enabled,
    this.imageUrl,
    required this.title,
    this.subtitle,
    required this.ctaLabel,
    required this.ctaType,
    this.ctaValue,
  });

  factory OfferBanner.fromJson(Map<String, dynamic> json) {
    return OfferBanner(
      enabled: json['enabled'] == true,
      imageUrl: json['image_url'],
      title: json['title'] ?? '',
      subtitle: json['subtitle'],
      ctaLabel: json['cta_label'] ?? '',
      ctaType: json['cta_type'] ?? 'none',
      ctaValue: json['cta_value'],
    );
  }
}
