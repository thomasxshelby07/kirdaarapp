import 'package:flutter/material.dart';
import '../theme/app_theme.dart';
import 'asset_or_fallback.dart';

/// The one coin icon used everywhere a coin amount is shown — balance pill,
/// Wallet, Coin Packs, Purchase History, Store, etc. Renders the real
/// KIRDAAR coin image once it's uploaded to assets/images/kirdaar_coin.png;
/// falls back to a gold coin glyph until then. Centralizing this here means
/// dropping in the real asset later is a one-file change, not a find/replace
/// across a dozen screens.
class CoinIcon extends StatelessWidget {
  final double size;
  const CoinIcon({super.key, this.size = 18});

  @override
  Widget build(BuildContext context) {
    return AssetOrFallback(
      assetPath: KirdaarAssets.coin,
      width: size,
      height: size,
      fallback: Icon(Icons.monetization_on_rounded, color: AppTheme.primary, size: size),
    );
  }
}

/// The "hero" coin presentation — just a larger CoinIcon, full stop. An
/// earlier version wrapped this in a soft radial glow, but that still read
/// as unwanted "round padding" around the coin, so it's gone: no circle, no
/// background shape, no extra spacing, exactly the bare artwork at a bigger
/// size. Kept as its own named widget (rather than inlining CoinIcon
/// everywhere) purely so call sites stay self-documenting about which coin
/// usages are meant to be the primary visual focus of their card.
class GlowCoin extends StatelessWidget {
  final double size;
  const GlowCoin({super.key, this.size = 56});

  @override
  Widget build(BuildContext context) {
    return CoinIcon(size: size);
  }
}
