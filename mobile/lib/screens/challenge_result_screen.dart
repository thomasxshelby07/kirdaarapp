import 'package:flutter/material.dart';
import 'package:cached_network_image/cached_network_image.dart';
import '../models/story.dart';
import '../theme/app_theme.dart';
import '../widgets/result_reveal.dart';
import '../widgets/fade_slide_in.dart';

/// Shown the moment a challenge resolves (win or lose) — the resolution
/// screen Kirdar was missing. Kavana's challenges make the ending feel like
/// a clear beat, not a message that quietly stops responding; this mirrors
/// that with a full-bleed cover, a verdict, and a final score readout.
class ChallengeResultScreen extends StatelessWidget {
  final Story story;
  final bool didWin;
  final int finalScore;

  const ChallengeResultScreen({
    super.key,
    required this.story,
    required this.didWin,
    required this.finalScore,
  });

  @override
  Widget build(BuildContext context) {
    final accent = didWin ? AppTheme.primary : AppTheme.textMuted;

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
              imageUrl: story.coverUrl ?? 'https://images.unsplash.com/photo-1573496359142-b8d87734a5a2?w=600&q=80',
              fit: BoxFit.cover,
              fadeInDuration: const Duration(milliseconds: 150),
              placeholder: (_, __) => Container(color: AppTheme.surface),
              errorWidget: (_, __, ___) => Container(
                color: AppTheme.surface,
                child: Icon(Icons.military_tech_rounded, size: 72, color: accent),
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
                        didWin: didWin,
                        accent: accent,
                        icon: didWin ? Icons.emoji_events_rounded : Icons.close_rounded,
                      ),
                      const SizedBox(height: 10),
                      FadeSlideIn(
                        delay: const Duration(milliseconds: 200),
                        child: Text(
                          didWin ? 'CHALLENGE COMPLETE' : 'CHALLENGE FAILED',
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
                        delay: const Duration(milliseconds: 260),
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
                      const SizedBox(height: 22),
                      FadeSlideIn(
                        delay: const Duration(milliseconds: 320),
                        child: Container(
                          width: double.infinity,
                          padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 18),
                          decoration: BoxDecoration(
                            color: AppTheme.cardBg.withOpacity(0.92),
                            borderRadius: BorderRadius.circular(18),
                            border: Border.all(color: Colors.white.withOpacity(0.08)),
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              AnimatedScoreCount(
                                value: finalScore,
                                style: TextStyle(
                                  color: accent,
                                  fontSize: 30,
                                  fontWeight: FontWeight.w900,
                                ),
                              ),
                              Text(
                                ' / ${story.winThreshold} ${story.progressMetricLabel}',
                                style: const TextStyle(
                                  color: AppTheme.textMuted,
                                  fontSize: 15,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 8),
                      FadeSlideIn(
                        delay: const Duration(milliseconds: 380),
                        child: Text(
                          didWin
                              ? 'You held your ground and got the outcome you were after.'
                              : 'Not this time — the pressure got the better of the conversation.',
                          textAlign: TextAlign.center,
                          style: const TextStyle(color: AppTheme.textMuted, fontSize: 13, height: 1.5),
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
                      SizedBox(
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
                      const SizedBox(height: 10),
                      SizedBox(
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
