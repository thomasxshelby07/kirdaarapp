import 'package:flutter/material.dart';
import 'package:cached_network_image/cached_network_image.dart';
import '../models/offer_banner.dart';
import '../theme/app_theme.dart';

/// The Home page's admin-controlled promo banner — a wide image card with
/// title, optional subtitle, and an optional CTA button. Lives inside the
/// Featured/For You section, right below Continue Your Story (see
/// catalog_screen.dart). Renders nothing itself when there's no button
/// (`ctaType == 'none'`) beyond the announcement text — tapping the card
/// only does something when there's actually somewhere for it to go.
class OfferBannerCard extends StatelessWidget {
  final OfferBanner banner;
  final VoidCallback? onCtaTap;

  const OfferBannerCard({super.key, required this.banner, this.onCtaTap});

  @override
  Widget build(BuildContext context) {
    final hasCta = banner.ctaType != 'none' && banner.ctaLabel.trim().isNotEmpty;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: GestureDetector(
        onTap: hasCta ? onCtaTap : null,
        child: Container(
          height: 150,
          decoration: BoxDecoration(
            color: AppTheme.cardBg,
            borderRadius: BorderRadius.circular(18),
            boxShadow: [
              BoxShadow(color: Colors.black.withOpacity(0.4), blurRadius: 14, offset: const Offset(0, 7)),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(18),
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (banner.imageUrl != null && banner.imageUrl!.isNotEmpty)
                  CachedNetworkImage(
                    imageUrl: banner.imageUrl!,
                    fit: BoxFit.cover,
                    fadeInDuration: const Duration(milliseconds: 150),
                    placeholder: (_, __) => Container(color: AppTheme.surface),
                    errorWidget: (_, __, ___) => Container(color: AppTheme.surface),
                  )
                else
                  // No image configured — a subtle brand gradient rather
                  // than a broken-image icon, so an admin can ship a
                  // text-only announcement before an image is ready.
                  Container(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: [AppTheme.primary.withOpacity(0.35), AppTheme.surface],
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                      ),
                    ),
                  ),
                Container(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [Colors.black.withOpacity(0.15), Colors.black.withOpacity(0.68)],
                      stops: const [0.0, 1.0],
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                    ),
                  ),
                ),
                Positioned(
                  left: 16,
                  right: 16,
                  bottom: 14,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        banner.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                          shadows: [Shadow(color: Colors.black87, blurRadius: 8, offset: Offset(0, 1))],
                        ),
                      ),
                      if (banner.subtitle != null && banner.subtitle!.trim().isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Text(
                          banner.subtitle!,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(color: Colors.white70, fontSize: 12, height: 1.3),
                        ),
                      ],
                      if (hasCta) ...[
                        const SizedBox(height: 10),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                          decoration: BoxDecoration(
                            color: AppTheme.primary,
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: Text(
                            banner.ctaLabel,
                            style: const TextStyle(color: Colors.black, fontSize: 12, fontWeight: FontWeight.w800),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
