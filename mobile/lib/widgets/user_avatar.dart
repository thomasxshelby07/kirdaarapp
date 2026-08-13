import 'package:flutter/material.dart';
import '../theme/app_theme.dart';
import 'asset_or_fallback.dart';

/// The user's actual profile avatar — one of the 7 predefined images once
/// they've picked one (Profile → Edit Profile → Avatar), or a clean
/// colored circle with the first letter of their name until then. Used
/// everywhere the app shows "this is you": the top nav profile icon,
/// Profile screen header, Edit Profile's avatar picker preview.
///
/// Comments (see comment_avatar.dart) render this same avatar_index — the
/// backend keeps a commenting user's comment avatar in sync with whatever
/// they've picked here, so changing it in Edit Profile is reflected in
/// their comments too.
class UserAvatar extends StatelessWidget {
  final int? avatarIndex;
  final String? displayName;
  final double size;
  final double borderWidth;

  const UserAvatar({
    super.key,
    required this.avatarIndex,
    required this.displayName,
    this.size = 40,
    this.borderWidth = 1.5,
  });

  @override
  Widget build(BuildContext context) {
    final idx = avatarIndex;
    final hasAvatar = idx != null && idx >= 0 && idx < KirdaarAssets.avatars.length;

    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: AppTheme.surface,
        border: Border.all(color: AppTheme.primary.withOpacity(0.35), width: borderWidth),
      ),
      clipBehavior: Clip.antiAlias,
      child: hasAvatar
          ? Transform.scale(
              // A slight uniform zoom on top of BoxFit.cover — cover alone
              // was still leaving a sliver of each source image's own edge
              // visible inside the circle (the character reads slightly
              // "shrunk" with a rim of background around it). Scaling
              // uniformly (same factor both axes) crops further in without
              // stretching or distorting anything — just enough that the
              // edges are gone while the character stays fully framed and
              // recognizable, not zoomed past their face/shoulders.
              scale: 1.18,
              child: AssetOrFallback(
                assetPath: KirdaarAssets.avatars[idx],
                fit: BoxFit.cover,
                fallback: _initial(),
              ),
            )
          : _initial(),
    );
  }

  Widget _initial() {
    final name = (displayName ?? '').trim();
    final letter = name.isNotEmpty ? name[0].toUpperCase() : '?';
    return Container(
      alignment: Alignment.center,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [AppTheme.primary.withOpacity(0.3), AppTheme.primary.withOpacity(0.12)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
      ),
      child: Text(
        letter,
        style: TextStyle(color: AppTheme.primary, fontWeight: FontWeight.w800, fontSize: size * 0.42),
      ),
    );
  }
}
