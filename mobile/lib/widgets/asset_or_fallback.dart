import 'package:flutter/material.dart';

/// Expected paths for brand assets Nitesh is going to drop into
/// mobile/assets/images/ — declared once here so every screen that needs
/// the logo/background/coin references the exact same filename. Until a
/// given file actually exists, every use of it below falls back to the
/// current in-code design (Image.asset's errorBuilder catches the missing
/// file synchronously), so nothing breaks or looks broken in the meantime.
class KirdaarAssets {
  static const String logo = 'assets/images/kirdaar_logo.png';
  static const String splashBackground = 'assets/images/splash_background.png';
  static const String authBackground = 'assets/images/auth_background.png';
  static const String coin = 'assets/images/kirdaar_coin.png';
}

/// Renders `assetPath` if it's actually bundled; otherwise renders
/// `fallback`. This is the one mechanism every "use the logo/coin/bg once
/// it's uploaded" requirement is built on — no code changes needed on this
/// end once the real files land in assets/images/, just drop them in and
/// rebuild.
class AssetOrFallback extends StatelessWidget {
  final String assetPath;
  final Widget fallback;
  final BoxFit fit;
  final double? width;
  final double? height;
  final Color? color;

  const AssetOrFallback({
    super.key,
    required this.assetPath,
    required this.fallback,
    this.fit = BoxFit.contain,
    this.width,
    this.height,
    this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Image.asset(
      assetPath,
      fit: fit,
      width: width,
      height: height,
      color: color,
      errorBuilder: (context, error, stackTrace) => fallback,
    );
  }
}
