import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:cached_network_image/cached_network_image.dart';
import '../models/challenge.dart';
import '../theme/app_theme.dart';
import '../widgets/result_reveal.dart';
import '../widgets/fade_slide_in.dart';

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
    final accent = didWin ? Colors.amber : AppTheme.danger;
    final glowColor = didWin ? Colors.amber.withOpacity(0.12) : AppTheme.danger.withOpacity(0.12);

    return Scaffold(
      backgroundColor: AppTheme.background,
      body: Stack(
        children: [
          // 1. Full-screen background cover image with high blur and low opacity
          if (challenge.coverUrl != null && challenge.coverUrl!.isNotEmpty)
            Positioned.fill(
              child: Opacity(
                opacity: 0.12,
                child: CachedNetworkImage(
                  imageUrl: challenge.coverUrl!,
                  fit: BoxFit.cover,
                  errorWidget: (_, __, ___) => const SizedBox.shrink(),
                ),
              ),
            ),

          // 2. Animated/Static Ambient Glow blobbies for premium depth
          Positioned(
            top: MediaQuery.of(context).size.height * 0.15,
            left: -50,
            child: Container(
              width: 150,
              height: 150,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                boxShadow: [
                  BoxShadow(
                    color: glowColor,
                    blurRadius: 100,
                    spreadRadius: 50,
                  ),
                ],
              ),
            ),
          ),
          Positioned(
            bottom: MediaQuery.of(context).size.height * 0.25,
            right: -50,
            child: Container(
              width: 150,
              height: 150,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                boxShadow: [
                  BoxShadow(
                    color: glowColor,
                    blurRadius: 100,
                    spreadRadius: 50,
                  ),
                ],
              ),
            ),
          ),

          // 3. Main content
          SafeArea(
            child: Column(
              children: [
                const Spacer(),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(24),
                    child: BackdropFilter(
                      filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
                      child: Container(
                        padding: const EdgeInsets.fromLTRB(20, 24, 20, 24),
                        decoration: BoxDecoration(
                          color: Colors.white.withOpacity(0.03),
                          borderRadius: BorderRadius.circular(24),
                          border: Border.all(color: Colors.white.withOpacity(0.08)),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withOpacity(0.3),
                              blurRadius: 20,
                              offset: const Offset(0, 10),
                            ),
                          ],
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            // Header badge
                            ResultBadge(
                              didWin: didWin,
                              accent: accent,
                              icon: didWin ? Icons.emoji_events_rounded : Icons.cancel_rounded,
                              size: 48,
                            ),
                            const SizedBox(height: 12),
                            // Status Label
                            FadeSlideIn(
                              delay: const Duration(milliseconds: 150),
                              child: Text(
                                didWin ? 'CHALLENGE COMPLETED' : 'CHALLENGE FAILED',
                                style: TextStyle(
                                  color: accent,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w900,
                                  letterSpacing: 2.0,
                                ),
                              ),
                            ),
                            const SizedBox(height: 8),
                            // Title
                            FadeSlideIn(
                              delay: const Duration(milliseconds: 220),
                              child: Text(
                                challenge.title,
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                  color: AppTheme.textHigh,
                                  fontSize: 22,
                                  fontWeight: FontWeight.w900,
                                  letterSpacing: 0.2,
                                ),
                              ),
                            ),
                            const SizedBox(height: 20),
                            // Glassmorphic Score Card
                            FadeSlideIn(
                              delay: const Duration(milliseconds: 280),
                              child: Container(
                                padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 20),
                                decoration: BoxDecoration(
                                  color: Colors.white.withOpacity(0.04),
                                  borderRadius: BorderRadius.circular(16),
                                  border: Border.all(color: Colors.white.withOpacity(0.06)),
                                ),
                                child: Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    AnimatedScoreCount(
                                      value: finalScore,
                                      style: TextStyle(
                                        color: accent,
                                        fontSize: 34,
                                        fontWeight: FontWeight.w900,
                                      ),
                                    ),
                                    Text(
                                      challenge.progressMetricLabel == '%' ? '/ ${challenge.winScore}%' : ' / ${challenge.winScore} ${challenge.progressMetricLabel}',
                                      style: const TextStyle(
                                        color: AppTheme.textMuted,
                                        fontSize: 14,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            const SizedBox(height: 16),
                            // Objective status block
                            FadeSlideIn(
                              delay: const Duration(milliseconds: 340),
                              child: Container(
                                width: double.infinity,
                                padding: const EdgeInsets.all(12),
                                decoration: BoxDecoration(
                                  color: Colors.black.withOpacity(0.2),
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    const Text(
                                      'TARGET OBJECTIVE:',
                                      style: TextStyle(
                                        color: AppTheme.textMuted,
                                        fontSize: 9,
                                        fontWeight: FontWeight.w800,
                                        letterSpacing: 1.0,
                                      ),
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      challenge.objective,
                                      style: TextStyle(
                                        color: AppTheme.textHigh.withOpacity(0.7),
                                        fontSize: 12,
                                        fontWeight: FontWeight.w600,
                                        height: 1.3,
                                      ),
                                    ),
                                    const Divider(color: Colors.white10, height: 16),
                                    Row(
                                      children: [
                                        Icon(
                                          didWin ? Icons.check_circle_outline_rounded : Icons.error_outline_rounded,
                                          color: didWin ? Colors.greenAccent : AppTheme.danger,
                                          size: 16,
                                        ),
                                        const SizedBox(width: 6),
                                        Expanded(
                                          child: Text(
                                            didWin
                                                ? 'Objective fully resolved! 🎯'
                                                : finalScore >= challenge.winScore
                                                    ? 'Target score met, but target details remained unsolved. 🔍'
                                                    : 'Failed to convince or extract objective info. ❌',
                                            style: TextStyle(
                                              color: didWin ? Colors.greenAccent : AppTheme.textMuted,
                                              fontSize: 11,
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                        ),
                                      ],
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
                ),
                const Spacer(),
                // Actions
                Padding(
                  padding: EdgeInsets.fromLTRB(24, 0, 24, MediaQuery.of(context).padding.bottom + 20),
                  child: Column(
                    children: [
                      SizedBox(
                        width: double.infinity,
                        height: 52,
                        child: ElevatedButton(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: accent,
                            foregroundColor: Colors.black,
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                            elevation: 0,
                          ),
                          onPressed: () => Navigator.of(context).popUntil((route) => route.isFirst),
                          child: const Text(
                            'GO HOME',
                            style: TextStyle(
                              fontWeight: FontWeight.w900,
                              fontSize: 14,
                              letterSpacing: 0.8,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),
                      SizedBox(
                        width: double.infinity,
                        height: 48,
                        child: OutlinedButton(
                          style: OutlinedButton.styleFrom(
                            side: BorderSide(color: Colors.white.withOpacity(0.12)),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                          ),
                          onPressed: () => Navigator.of(context).pop(),
                          child: const Text(
                            'Review Conversation',
                            style: TextStyle(
                              color: AppTheme.textMuted,
                              fontWeight: FontWeight.w700,
                              fontSize: 13,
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
