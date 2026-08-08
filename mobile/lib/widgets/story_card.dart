import 'package:flutter/material.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:google_fonts/google_fonts.dart';
import '../models/story.dart';
import '../theme/app_theme.dart';

/// The one card design used everywhere a story is shown as a grid tile —
/// New Releases, Stories, Challenges, and Top Ranked all use this exact same
/// shell so every tab's cards are identically sized. Top Ranked's rank
/// numeral and play count are just optional overlays on the same card, not
/// a separate widget with its own dimensions — that's what used to make
/// Top Ranked cards look smaller/different from the rest.
class StoryCard extends StatefulWidget {
  final Story story;
  final VoidCallback onTap;
  // Non-null only in the Top Rank filter — the card's 1-based position in
  // that sort order. Renders as a large unboxed numeral, not a separate
  // avatar-style badge.
  final int? rank;
  // Non-null only in the Top Rank filter — a "played by" count. Real user
  // counts aren't tracked yet, so callers currently pass a stable
  // placeholder derived from the story; swap for a real field once the
  // backend/Admin Panel tracks it.
  final String? playCount;
  // Non-null only on the Active Stories ("Chats") tab — a compact pill in
  // the card's top-right corner that jumps straight back into that story's
  // chat, without making the whole rest of the card any less tappable (the
  // card's own onTap already does the same thing; this just gives an
  // explicit, unmissable affordance for "I want to keep chatting" instead
  // of relying on the player to remember tapping the cover works too).
  final VoidCallback? onContinueTap;

  const StoryCard({
    super.key,
    required this.story,
    required this.onTap,
    this.rank,
    this.playCount,
    this.onContinueTap,
  });

  @override
  State<StoryCard> createState() => _StoryCardState();
}

class _StoryCardState extends State<StoryCard> {
  double _scale = 1.0;

  void _setPressed(bool pressed) {
    setState(() => _scale = pressed ? 0.97 : 1.0);
  }

  @override
  Widget build(BuildContext context) {
    final story = widget.story;
    final onTap = widget.onTap;
    final isChallenge = story.contentType == 'challenge' || story.isChallenge;
    final rank = widget.rank;

    return GestureDetector(
      onTap: onTap,
      onTapDown: (_) => _setPressed(true),
      onTapUp: (_) => _setPressed(false),
      onTapCancel: () => _setPressed(false),
      child: AnimatedScale(
        scale: _scale,
        duration: const Duration(milliseconds: 120),
        curve: Curves.easeOut,
        child: Container(
          decoration: BoxDecoration(
            color: AppTheme.cardBg,
            borderRadius: BorderRadius.circular(14),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withOpacity(0.45),
                blurRadius: 14,
                offset: const Offset(0, 7),
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(14),
            child: Stack(
              fit: StackFit.expand,
              children: [
                // ── Full-card cover image — every card, every tab, same
                // full-bleed treatment. Never cropped into a smaller inset;
                // it fills the whole card and everything else overlays it.
                CachedNetworkImage(
                  imageUrl: story.verticalCoverUrl ??
                      story.coverUrl ??
                      'https://images.unsplash.com/photo-1544717305-2782549b5136?w=600&q=80',
                  fit: BoxFit.cover,
                  fadeInDuration: const Duration(milliseconds: 150),
                  placeholder: (_, __) => Container(color: AppTheme.surface),
                  errorWidget: (_, __, ___) => Container(
                    color: AppTheme.surface,
                    child: const Center(
                      child: Icon(Icons.movie_creation_rounded, color: AppTheme.primary, size: 36),
                    ),
                  ),
                ),

                // ── Bottom gradient — part of the card itself, no separate box.
                Container(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [
                        Colors.transparent,
                        Colors.black.withOpacity(0.18),
                        Colors.black.withOpacity(0.78),
                        Colors.black.withOpacity(0.95),
                      ],
                      stops: const [0.0, 0.4, 0.7, 1.0],
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                    ),
                  ),
                ),

                // ── Rank numeral (Top Ranked only) — large, unboxed, anchored
                // to the bottom-right corner rather than top-left: sitting
                // low and right, right above the caption block, reads as a
                // deliberate premium design element integrated into the
                // card's lower half instead of a sticker slapped in a top
                // corner. Positioned just above the caption text (not
                // overlapping it) using an offset tuned per size tier.
                if (rank != null)
                  Positioned(
                    right: 6,
                    bottom: (rank == 1 ? 70.0 : (rank <= 3 ? 56.0 : 44.0)),
                    child: _RankNumeral(rank: rank),
                  ),

                // Coin cost badge removed per request — no coin price shown
                // on Story cards anymore. (Legacy is_challenge stories no
                // longer render through this card at all — the dedicated
                // Challenge model + ChallengeCard owns that path now — so
                // there's no cost/win-threshold badge to preserve either way.)

                // ── Bottom text content — title, genre tag, meta ──────────
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: Padding(
                    // Bottom padding bumped up (11 → 16) so the title/genre
                    // block gets more breathing room off the card's bottom
                    // edge — explicitly bottom-only, top stays tight to the
                    // gradient the way it always has.
                    padding: const EdgeInsets.fromLTRB(11, 0, 11, 16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          story.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            height: 1.22,
                            letterSpacing: 0.1,
                            shadows: [
                              Shadow(color: Colors.black87, blurRadius: 10, offset: Offset(0, 1)),
                            ],
                          ),
                        ),
                        const SizedBox(height: 5),
                        if (isChallenge) ...[
                          SizedBox(
                            width: double.infinity,
                            height: 28,
                            child: ElevatedButton(
                              style: ElevatedButton.styleFrom(
                                backgroundColor: AppTheme.primary,
                                foregroundColor: Colors.black,
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                                padding: EdgeInsets.zero,
                                elevation: 0,
                              ),
                              onPressed: onTap,
                              child: const Text(
                                'ACCEPT CHALLENGE',
                                style: TextStyle(fontWeight: FontWeight.w900, fontSize: 9.5, letterSpacing: 0.7),
                              ),
                            ),
                          ),
                        ] else
                          Row(
                            children: [
                              // Genre tag — lightweight label, not a boxed
                              // chip: a small gold dot + uppercase text,
                              // nothing else. Subtle by design.
                              if (story.genres.isNotEmpty) ...[
                                Container(
                                  width: 4,
                                  height: 4,
                                  decoration: const BoxDecoration(color: AppTheme.primary, shape: BoxShape.circle),
                                ),
                                const SizedBox(width: 5),
                                Flexible(
                                  child: Text(
                                    story.genres.first.toUpperCase(),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: AppTheme.primaryLight,
                                      fontSize: 7.5,
                                      fontWeight: FontWeight.w700,
                                      letterSpacing: 0.4,
                                    ),
                                  ),
                                ),
                              ],
                              const Spacer(),
                              if (widget.playCount != null) ...[
                                const Icon(Icons.local_fire_department_rounded, color: AppTheme.primary, size: 10),
                                const SizedBox(width: 2),
                                Text(
                                  widget.playCount!,
                                  style: const TextStyle(color: AppTheme.textMuted, fontSize: 8, fontWeight: FontWeight.w600),
                                ),
                              ] else
                                const Icon(Icons.play_circle_outline_rounded, color: Colors.white54, size: 14),
                            ],
                          ),
                      ],
                    ),
                  ),
                ),
                // ── Continue pill (Active Stories tab only) — compact,
                // top-right, immediately reopens this story's chat without
                // the player needing to remember the whole card is tappable.
                if (widget.onContinueTap != null)
                  Positioned(
                    top: 8,
                    right: 8,
                    child: GestureDetector(
                      onTap: widget.onContinueTap,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                        decoration: BoxDecoration(
                          color: Colors.black.withOpacity(0.55),
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(color: AppTheme.primary.withOpacity(0.55), width: 1),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: const [
                            Icon(Icons.play_arrow_rounded, color: AppTheme.primary, size: 12),
                            SizedBox(width: 2),
                            Text(
                              'Continue',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 9.5,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 0.1,
                              ),
                            ),
                          ],
                        ),
                      ),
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

/// The Top Rank position numeral — deliberately oversized and translucent,
/// a soft black-to-gold watermark that reads as a premium design element
/// baked into the card rather than a sticker slapped on top of it. No boxed
/// background, no outline/stroke of any kind — legibility against the photo
/// comes purely from the gradient's own dark starting stop and a faint,
/// wide, low-opacity glow (not a hard drop shadow, which was reading as an
/// outline). Set in Anton — a bold, condensed display font — for a modern,
/// striking numeral rather than an editorial serif; #1 is stepped up
/// noticeably larger than #2/#3, which are themselves larger than the rest,
/// so rank reads as a strong visual hierarchy at a glance.
class _RankNumeral extends StatelessWidget {
  final int rank;
  const _RankNumeral({required this.rank});

  @override
  Widget build(BuildContext context) {
    final isTopThree = rank <= 3;
    final size = rank == 1 ? 96.0 : (isTopThree ? 70.0 : 54.0);
    final text = '$rank';

    return Opacity(
      opacity: isTopThree ? 0.92 : 0.62,
      child: ShaderMask(
        shaderCallback: (bounds) => (isTopThree
                ? const LinearGradient(
                    colors: [Color(0xFF1A1712), AppTheme.primary, AppTheme.primaryLight],
                    stops: [0.0, 0.6, 1.0],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  )
                : const LinearGradient(
                    colors: [Color(0xFF2A2A2A), Color(0xFFD8D8D8)],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ))
            .createShader(bounds),
        child: Text(
          text,
          style: GoogleFonts.anton(
            fontSize: size,
            height: 1.0,
            letterSpacing: -1,
            color: Colors.white,
            shadows: const [
              // A wide, soft, low-opacity glow to keep the numeral readable
              // against busy cover art — deliberately NOT a tight/dark
              // shadow, which is what reads as an outline/stroke.
              Shadow(color: Colors.black38, blurRadius: 24, offset: Offset(0, 1)),
            ],
          ),
        ),
      ),
    );
  }
}
