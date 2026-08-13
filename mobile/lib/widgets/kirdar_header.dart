import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../theme/app_theme.dart';
import '../providers/auth_provider.dart';
import 'asset_or_fallback.dart';
import 'user_avatar.dart';

class KirdarHeader extends StatelessWidget {
  final VoidCallback onSearchTap;
  final VoidCallback onProfileTap;
  // When true, renders a small, compact version — just the wordmark, no
  // search/profile actions — instead of disappearing entirely on scroll.
  // Keeps brand identity on screen at all times while still reclaiming most
  // of the vertical space the full header used.
  final bool compact;

  // Coin balance is deliberately NOT shown here anymore — it lives inside
  // the Wallet tab now, keeping the top nav bar clean rather than
  // duplicating balance info in two places.
  const KirdarHeader({
    super.key,
    required this.onSearchTap,
    required this.onProfileTap,
    this.compact = false,
  });

  @override
  Widget build(BuildContext context) {
    if (compact) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
        child: Row(
          children: [
            // Wordmark-only branding — the sparkle icon badge read as a
            // generic "AI assistant" mark (easily mistaken for another
            // product's logo) rather than distinct Kirdar identity, so it's
            // gone. Real logo once uploaded; gold-gradient wordmark until then.
            _brandMark(height: 18, fontSize: 15, letterSpacing: 1.5),
          ],
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      child: Row(
        children: [
          _brandMark(height: 28, fontSize: 24, letterSpacing: 2.2),
          const Spacer(),

          // Search Button
          IconButton(
            icon: const Icon(Icons.search_rounded, color: AppTheme.textHigh, size: 22),
            onPressed: onSearchTap,
            tooltip: 'Search stories',
          ),
          const SizedBox(width: 4),

          // Profile Icon — the user's own chosen avatar once they've picked
          // one, same first-letter fallback as everywhere else until then.
          Consumer<AuthProvider>(
            builder: (context, auth, _) => GestureDetector(
              onTap: onProfileTap,
              child: UserAvatar(
                avatarIndex: auth.user?.avatarIndex,
                displayName: auth.user?.displayName ?? auth.user?.username,
                size: 36,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _brandMark({required double height, required double fontSize, required double letterSpacing}) {
    return AssetOrFallback(
      assetPath: KirdaarAssets.logo,
      height: height,
      fallback: ShaderMask(
        shaderCallback: (bounds) => AppTheme.goldGradient.createShader(bounds),
        child: Text(
          'KIRDAAR',
          style: TextStyle(
            fontWeight: FontWeight.w900,
            fontSize: fontSize,
            letterSpacing: letterSpacing,
            color: Colors.white, // masked by the gradient shader above
          ),
        ),
      ),
    );
  }
}
