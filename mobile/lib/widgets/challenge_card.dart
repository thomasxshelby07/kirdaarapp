import 'package:flutter/material.dart';
import 'package:cached_network_image/cached_network_image.dart';
import '../models/challenge.dart';
import '../theme/app_theme.dart';

/// The one card design used everywhere a Challenge Mode challenge is shown
/// as a grid tile — the Challenges primary tab, the Home page's For You
/// "Challenges" row, and Search results. Deliberately mirrors StoryCard's
/// visual DNA (full-bleed image, bottom gradient baked into the card,
/// press-scale) so Challenges never look like a bolted-on second design
/// language, just a different card for a different content type.
class ChallengeCard extends StatefulWidget {
  final Challenge challenge;
  final VoidCallback onTap;

  const ChallengeCard({super.key, required this.challenge, required this.onTap});

  @override
  State<ChallengeCard> createState() => _ChallengeCardState();
}

class _ChallengeCardState extends State<ChallengeCard> {
  double _scale = 1.0;

  void _setPressed(bool pressed) => setState(() => _scale = pressed ? 0.97 : 1.0);

  @override
  Widget build(BuildContext context) {
    final challenge = widget.challenge;
    final inProgress = challenge.challengeConversationId != null && !challenge.isCompleted;

    return GestureDetector(
      onTap: widget.onTap,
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
              BoxShadow(color: Colors.black.withOpacity(0.45), blurRadius: 14, offset: const Offset(0, 7)),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(14),
            child: Stack(
              fit: StackFit.expand,
              children: [
                CachedNetworkImage(
                  imageUrl: challenge.displayCardImage ?? 'https://images.unsplash.com/photo-1589829545856-d10d557cf95f?w=600&q=80',
                  fit: BoxFit.cover,
                  fadeInDuration: const Duration(milliseconds: 150),
                  placeholder: (_, __) => Container(color: AppTheme.surface),
                  errorWidget: (_, __, ___) => Container(
                    color: AppTheme.surface,
                    child: const Center(child: Icon(Icons.gavel_rounded, color: AppTheme.primary, size: 36)),
                  ),
                ),

                Container(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [
                        Colors.transparent,
                        Colors.black.withOpacity(0.15),
                        Colors.black.withOpacity(0.55),
                      ],
                      stops: const [0.0, 0.6, 1.0],
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                    ),
                  ),
                ),

                if (challenge.isFeatured)
                  Positioned(
                    top: 10,
                    left: 10,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                      decoration: BoxDecoration(
                        gradient: AppTheme.goldGradient,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: const Text(
                        '⭐ FEATURED',
                        style: TextStyle(color: Colors.black, fontSize: 8.5, fontWeight: FontWeight.w900, letterSpacing: 0.3),
                      ),
                    ),
                  ),

                // Win-score badge removed per request — the raw number
                // ("3/3/3"-looking) wasn't reading well. The score itself is
                // still fully visible in-context once the challenge is open
                // (the chat screen's score bar), just not stamped on the card.

                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(11, 0, 11, 11),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          challenge.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            height: 1.22,
                            letterSpacing: 0.1,
                            shadows: [Shadow(color: Colors.black87, blurRadius: 10, offset: Offset(0, 1))],
                          ),
                        ),
                        const SizedBox(height: 5),
                        // Compact metadata row — objective category + a
                        // running-state hint, small and unobtrusive rather
                        // than a second line of description text.
                        Row(
                          children: [
                            Container(
                              width: 4,
                              height: 4,
                              decoration: const BoxDecoration(color: AppTheme.primary, shape: BoxShape.circle),
                            ),
                            const SizedBox(width: 5),
                            Flexible(
                              child: Text(
                                (challenge.objectiveCategory ?? challenge.genres.firstOrNull ?? 'Challenge').toUpperCase(),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: AppTheme.primaryLight,
                                  fontSize: 8.5,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: 0.4,
                                ),
                              ),
                            ),
                            if (inProgress) ...[
                              const Spacer(),
                              Text(
                                '${challenge.currentMessagesRemaining ?? challenge.maxMessages} left',
                                style: const TextStyle(color: AppTheme.textMuted, fontSize: 9, fontWeight: FontWeight.w600),
                              ),
                            ],
                          ],
                        ),
                        const SizedBox(height: 7),
                        SizedBox(
                          width: double.infinity,
                          height: 28,
                          child: ElevatedButton(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: inProgress ? Colors.white : AppTheme.primary,
                              foregroundColor: Colors.black,
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                              padding: EdgeInsets.zero,
                              elevation: 0,
                            ),
                            onPressed: widget.onTap,
                            child: Text(
                              challenge.isCompleted
                                  ? 'RE-CHALLENGE'
                                  : (inProgress ? 'CONTINUE CHALLENGE' : 'ACCEPT CHALLENGE'),
                              style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 9.5, letterSpacing: 0.7),
                            ),
                          ),
                        ),
                      ],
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

extension _FirstOrNull<T> on List<T> {
  T? get firstOrNull => isEmpty ? null : first;
}
