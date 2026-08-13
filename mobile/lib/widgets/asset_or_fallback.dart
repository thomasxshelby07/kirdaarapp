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

  // The 7 predefined avatar images — used both for a user's own Profile
  // avatar selection and (separately, anonymously) for Comments. Index
  // 0-6 maps 1:1 to avatar_1.jpg..avatar_7.jpg.
  static const List<String> avatars = [
    'assets/images/avatar_1.jpg',
    'assets/images/avatar_2.jpg',
    'assets/images/avatar_3.jpg',
    'assets/images/avatar_4.jpg',
    'assets/images/avatar_5.jpg',
    'assets/images/avatar_6.jpg',
    'assets/images/avatar_7.jpg',
  ];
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
