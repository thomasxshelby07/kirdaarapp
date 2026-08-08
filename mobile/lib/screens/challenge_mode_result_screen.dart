import 'package:flutter/material.dart';
import 'package:cached_network_image/cached_network_image.dart';
import '../models/challenge.dart';
import '../theme/app_theme.dart';
import '../widgets/result_reveal.dart';
import '../widgets/fade_slide_in.dart';

// Independent from challenge_result_screen.dart (the legacy, Story-model-
// backed win/lose screen) — this one is built directly against the new
// Challenge model, not a repurposed Story object.
class ChallengeModeResultScreen extends StatelessWidget {
  final Challenge challenge;
  final bool didWin;
  final int finalScore;

  const ChallengeModeResultScreen({
    super.key,
    required this.challenge,
    required this.didWin,
    required this.finalScore,
  });

  @override
  Widget build(BuildContext context) {
    final accent = didWin ? AppTheme.primary : AppTheme.danger;

    return Scaffold(
      backgroundColor: AppTheme.background,
      body: Stack(
        children: [
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: MediaQuery.of(context).size.height * 0.5,
            child: CachedNetworkImage(
              imageUrl: challenge.coverUrl ?? 'https://images.unsplash.com/photo-1589829545856-d10d557cf95f?w=600&q=80',
              fit: BoxFit.cover,
              errorWidget: (_, __, ___) => Container(
                color: AppTheme.surface,
                child: Icon(Icons.gavel_rounded, size: 72, color: accent),
              ),
            ),
          ),
          Positioned.fill(
            child: Container(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [
                    Colors.black.withOpacity(0.2),
                    Colors.black.withOpacity(0.8),
                    AppTheme.background.withOpacity(0.98),
                    AppTheme.background,
                  ],
                  stops: const [0.0, 0.4, 0.65, 1.0],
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
                          didWin ? 'CHALLENGE WON' : 'CHALLENGE FAILED',
                          style: TextStyle(color: accent, fontSize: 13, fontWeight: FontWeight.w900, letterSpacing: 2),
                        ),
                      ),
                      const SizedBox(height: 10),
                      FadeSlideIn(
                        delay: const Duration(milliseconds: 260),
                        child: Text(
                          challenge.title,
                          textAlign: TextAlign.center,
                          style: const TextStyle(color: AppTheme.textHigh, fontSize: 22, fontWeight: FontWeight.w800, height: 1.25),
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
                                style: TextStyle(color: accent, fontSize: 30, fontWeight: FontWeight.w900),
                              ),
                              Text(' / ${challenge.winScore} ${challenge.progressMetricLabel}',
                                  style: const TextStyle(color: AppTheme.textMuted, fontSize: 15, fontWeight: FontWeight.w600)),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 8),
                      FadeSlideIn(
                        delay: const Duration(milliseconds: 380),
                        child: Text(
                          didWin
                              ? 'Tumne ${challenge.characterName} ko convince kar liya.'
                              : 'Is baar nahi ho paya — ${challenge.characterName} convince nahi hui.',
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
                          child: const Text('GO HOME', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 14, letterSpacing: 0.8)),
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
                          child: const Text('Review Conversation', style: TextStyle(color: AppTheme.textMuted, fontWeight: FontWeight.w600, fontSize: 13)),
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
