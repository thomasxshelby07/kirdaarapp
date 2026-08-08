import 'package:flutter/material.dart';
import '../theme/app_theme.dart';

/// One of a fixed set of generic avatars a commenter is assigned — never
/// the user's real profile picture, and never tappable/navigable (this
/// widget takes no onTap on purpose; wrap it in a GestureDetector is a
/// deliberate choice the caller would have to make explicitly, not
/// something this widget offers by default). Backend assigns avatarIndex
/// (see CommentsService.avatarIndexForUser) — this widget only renders
/// whichever index it's told, it never computes one itself, so the visual
/// set here must stay in sync with COMMENT_AVATAR_COUNT on the backend.
class CommentAvatar extends StatelessWidget {
  final int avatarIndex;
  final double size;

  const CommentAvatar({super.key, required this.avatarIndex, this.size = 34});

  // 8 colors × 8 icons, both drawn from the existing app palette so every
  // avatar reads as "belongs to Kirdaar" rather than a generic placeholder
  // set bolted on from elsewhere. Gold stays reserved for the app's own
  // primary accent (used sparingly, index 0 only) so avatars don't compete
  // with real UI actions for attention.
  static const List<Color> _colors = [
    AppTheme.primary,
    Color(0xFF7C8CF8), // periwinkle
    Color(0xFFEF7B9C), // rose
    Color(0xFF4FD1C5), // teal
    Color(0xFFB794F4), // lavender
    Color(0xFFF6AD55), // amber
    Color(0xFF63B3ED), // sky
    Color(0xFF9AE6B4), // mint
  ];

  static const List<IconData> _icons = [
    Icons.theater_comedy_rounded,
    Icons.auto_awesome_rounded,
    Icons.favorite_rounded,
    Icons.explore_rounded,
    Icons.local_fire_department_rounded,
    Icons.emoji_emotions_rounded,
    Icons.star_rounded,
    Icons.bolt_rounded,
  ];

  @override
  Widget build(BuildContext context) {
    final idx = avatarIndex % _colors.length;
    final color = _colors[idx];
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: LinearGradient(
          colors: [color.withOpacity(0.35), color.withOpacity(0.15)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        border: Border.all(color: color.withOpacity(0.4)),
      ),
      child: Icon(_icons[idx], color: color, size: size * 0.5),
    );
  }
}
