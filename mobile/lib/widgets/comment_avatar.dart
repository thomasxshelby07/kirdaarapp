import 'package:flutter/material.dart';
import '../theme/app_theme.dart';
import 'asset_or_fallback.dart';

/// Renders the commenter's avatar — never tappable/navigable (this widget
/// takes no onTap on purpose; wrapping it in a GestureDetector is a
/// deliberate choice the caller would have to make explicitly, not
/// something this widget offers by default). The backend decides
/// avatarIndex (see CommentsService.resolveAvatarIndex) and keeps it in
/// sync with the commenting user's real Profile avatar — this widget only
/// renders whichever index it's told, it never computes one itself.
class CommentAvatar extends StatelessWidget {
  final int avatarIndex;
  final double size;

  const CommentAvatar({super.key, required this.avatarIndex, this.size = 34});

  // Same 7-color ring used as the fallback tint if an avatar image ever
  // fails to load (corrupt file, asset stripped from a build, etc.) — never
  // shows a broken-image icon.
  static const List<Color> _colors = [
    AppTheme.primary,
    Color(0xFF7C8CF8), // periwinkle
    Color(0xFFEF7B9C), // rose
    Color(0xFF4FD1C5), // teal
    Color(0xFFB794F4), // lavender
    Color(0xFFF6AD55), // amber
    Color(0xFF63B3ED), // sky
  ];

  @override
  Widget build(BuildContext context) {
    final count = KirdaarAssets.avatars.length;
    final idx = avatarIndex % count;
    final color = _colors[idx % _colors.length];
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(color: color.withOpacity(0.5), width: 1.5),
      ),
      clipBehavior: Clip.antiAlias,
      child: AssetOrFallback(
        assetPath: KirdaarAssets.avatars[idx],
        fit: BoxFit.cover,
        fallback: Container(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: [color.withOpacity(0.35), color.withOpacity(0.15)],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
          ),
          child: Icon(Icons.theater_comedy_rounded, color: color, size: size * 0.5),
        ),
      ),
    );
  }
}
