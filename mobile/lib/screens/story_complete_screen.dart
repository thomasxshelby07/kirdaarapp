import 'package:flutter/material.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:provider/provider.dart';
import '../models/story.dart';
import '../providers/chat_provider.dart';
import '../theme/app_theme.dart';
import '../widgets/result_reveal.dart';
import '../widgets/fade_slide_in.dart';

/// Shown the moment a story-mode conversation reaches an authored ending
/// scene. Story mode never had a resolution beat before — the conversation
/// just quietly stopped accepting new messages once max_messages ran out,
/// with no acknowledgement the player had actually finished anything. This
/// mirrors ChallengeResultScreen's structure (full-bleed cover, a closing
/// line, two exit actions) but without any win/lose/score framing, since
/// story mode isn't scored.
class StoryCompleteScreen extends StatelessWidget {
  final Story story;

  const StoryCompleteScreen({super.key, required this.story});

  @override
  Widget build(BuildContext context) {
    const accent = AppTheme.primary;

    return Scaffold(
      backgroundColor: AppTheme.background,
      body: Stack(
        children: [
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: MediaQuery.of(context).size.height * 0.55,
            child: CachedNetworkImage(
              imageUrl: story.coverUrl ?? 'https://images.unsplash.com/photo-1519681393784-d120267933ba?w=600&q=80',
              fit: BoxFit.cover,
              fadeInDuration: const Duration(milliseconds: 150),
              placeholder: (_, __) => Container(color: AppTheme.surface),
              errorWidget: (_, __, ___) => Container(
                color: AppTheme.surface,
                child: const Icon(Icons.auto_stories_rounded, size: 72, color: accent),
              ),
            ),
          ),
          Positioned.fill(
            child: Container(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [
                    Colors.black.withOpacity(0.25),
                    Colors.black.withOpacity(0.75),
                    AppTheme.background.withOpacity(0.98),
                    AppTheme.background,
                  ],
                  stops: const [0.0, 0.35, 0.6, 1.0],
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                ),
              ),
            ),
          ),
          SafeArea(
            child: Column(
              children: [
                const Spacer(),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      ResultBadge(
                        didWin: true,
                        accent: accent,
                        icon: Icons.auto_stories_rounded,
                        size: 44,
                      ),
                      const SizedBox(height: 18),
                      const FadeSlideIn(
                        delay: Duration(milliseconds: 300),
                        child: Text(
                          'KAHANI KHATAM',
                          style: TextStyle(
                            color: accent,
                            fontSize: 13,
                            fontWeight: FontWeight.w900,
                            letterSpacing: 2,
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),
                      FadeSlideIn(
                        delay: const Duration(milliseconds: 450),
                        child: Text(
                          story.title,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            color: AppTheme.textHigh,
                            fontSize: 22,
                            fontWeight: FontWeight.w800,
                            height: 1.25,
                          ),
                        ),
                      ),
                      const SizedBox(height: 14),
                      const FadeSlideIn(
                        delay: Duration(milliseconds: 600),
                        child: Text(
                          'Tumne is kahani ko poora kar liya. Iska ek anjaam ban gaya — chaho toh dobara alag raaste se khelo, ya nayi kahani shuru karo.',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: AppTheme.textMuted, fontSize: 13, height: 1.5),
                        ),
                      ),
                    ],
                  ),
                ),
                const Spacer(),
                Padding(
                  padding: EdgeInsets.fromLTRB(24, 0, 24, MediaQuery.of(context).padding.bottom + 20),
                  child: Column(
                    children: [
                      FadeSlideIn(
                        delay: const Duration(milliseconds: 750),
                        child: SizedBox(
                          width: double.infinity,
                          height: 52,
                          child: ElevatedButton(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: AppTheme.primary,
                              foregroundColor: Colors.black,
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                              elevation: 0,
                            ),
                            onPressed: () => Navigator.of(context).popUntil((route) => route.isFirst),
                            child: const Text(
                              'BACK TO CATALOG',
                              style: TextStyle(fontWeight: FontWeight.w900, fontSize: 14, letterSpacing: 0.8),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),
                      FadeSlideIn(
                        delay: const Duration(milliseconds: 900),
                        child: SizedBox(
                          width: double.infinity,
                          height: 48,
                          child: OutlinedButton.icon(
                            style: OutlinedButton.styleFrom(
                              side: BorderSide(color: accent.withOpacity(0.4)),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                            ),
                            onPressed: () {
                              context.read<ChatProvider>().restartStory();
                              Navigator.of(context).pop();
                            },
                            icon: const Icon(Icons.refresh_rounded, color: accent, size: 18),
                            label: const Text(
                              'Restart This Story',
                              style: TextStyle(color: accent, fontWeight: FontWeight.w700, fontSize: 13),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),
                      FadeSlideIn(
                        delay: const Duration(milliseconds: 1050),
                        child: SizedBox(
                          width: double.infinity,
                          height: 48,
                          child: OutlinedButton(
                            style: OutlinedButton.styleFrom(
                              side: BorderSide(color: Colors.white.withOpacity(0.15)),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                            ),
                            onPressed: () => Navigator.of(context).pop(),
                            child: const Text(
                              'Review Conversation',
                              style: TextStyle(color: AppTheme.textMuted, fontWeight: FontWeight.w600, fontSize: 13),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
