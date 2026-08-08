import 'package:flutter/material.dart';
import 'package:cached_network_image/cached_network_image.dart';
import '../models/challenge.dart';
import '../theme/app_theme.dart';
import '../widgets/fade_slide_in.dart';
import '../widgets/pressable_scale.dart';
import '../widgets/coin_icon.dart';
import 'challenge_chat_screen.dart';

/// The pre-game briefing for Challenge Mode — what StoryEntity-backed
/// stories already get from MissionBriefingScreen, Challenge Mode never
/// had. Tapping "Accept Challenge" used to drop the player straight into
/// ChallengeChatScreen with only a small collapsed "About Challenge" card
/// (just the objective line) to go on. This screen answers, in one clear
/// pass before any coins are spent, everything the brief asked for: what
/// the challenge is about, what the objective is, who you're up against,
/// how scoring/messages work, and exactly what winning vs. losing means.
///
/// Only shown for a challenge the player hasn't started yet — an
/// already-in-progress challenge (has a challengeConversationId and isn't
/// completed) skips straight back into ChallengeChatScreen, same as
/// "Continue" has always worked for Stories.
class ChallengeDetailScreen extends StatelessWidget {
  final Challenge challenge;

  const ChallengeDetailScreen({super.key, required this.challenge});

  @override
  Widget build(BuildContext context) {
    final heroImage = challenge.squareImageUrl ?? challenge.displayCardImage;

    return Scaffold(
      backgroundColor: AppTheme.background,
      body: Stack(
        children: [
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: MediaQuery.of(context).size.height * 0.46,
            child: heroImage != null
                ? CachedNetworkImage(
                    imageUrl: heroImage,
                    fit: BoxFit.cover,
                    fadeInDuration: const Duration(milliseconds: 150),
                    placeholder: (_, __) => Container(color: AppTheme.surface),
                    errorWidget: (_, __, ___) => Container(
                      color: AppTheme.surface,
                      child: const Center(child: Icon(Icons.gavel_rounded, size: 64, color: AppTheme.primary)),
                    ),
                  )
                : Container(
                    color: AppTheme.surface,
                    child: const Center(child: Icon(Icons.gavel_rounded, size: 64, color: AppTheme.primary)),
                  ),
          ),
          Positioned.fill(
            child: Container(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [
                    Colors.black.withOpacity(0.25),
                    Colors.black.withOpacity(0.75),
                    AppTheme.background.withOpacity(0.97),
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
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                  child: Row(
                    children: [
                      Container(
                        decoration: BoxDecoration(
                          color: Colors.black.withOpacity(0.6),
                          shape: BoxShape.circle,
                          border: Border.all(color: Colors.white.withOpacity(0.15)),
                        ),
                        child: IconButton(
                          icon: const Icon(Icons.arrow_back, color: Colors.white),
                          onPressed: () => Navigator.pop(context),
                        ),
                      ),
                      const Spacer(),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                        decoration: BoxDecoration(
                          color: AppTheme.primary.withOpacity(0.2),
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(color: AppTheme.primary.withOpacity(0.6)),
                        ),
                        child: const Row(
                          children: [
                            Icon(Icons.gavel_rounded, color: AppTheme.primary, size: 14),
                            SizedBox(width: 6),
                            Text(
                              'CHALLENGE MODE',
                              style: TextStyle(
                                color: AppTheme.primary,
                                fontWeight: FontWeight.w900,
                                fontSize: 11,
                                letterSpacing: 0.8,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const SizedBox(height: 8),
                        FadeSlideIn(
                          child: Text(
                            challenge.title,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 26,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.2,
                              height: 1.2,
                            ),
                          ),
                        ),
                        if (challenge.genres.isNotEmpty) ...[
                          const SizedBox(height: 8),
                          FadeSlideIn(
                            delay: const Duration(milliseconds: 40),
                            child: Text(
                              challenge.genres.join(' • '),
                              style: TextStyle(color: Colors.white.withOpacity(0.5), fontSize: 12.5, fontWeight: FontWeight.w600),
                            ),
                          ),
                        ],
                        const SizedBox(height: 18),

                        // ── What the challenge is about ─────────────────
                        if ((challenge.about ?? '').isNotEmpty) ...[
                          FadeSlideIn(
                            delay: const Duration(milliseconds: 80),
                            child: _DetailCard(
                              icon: Icons.menu_book_rounded,
                              iconColor: AppTheme.primary,
                              title: 'What\'s Happening',
                              child: Text(
                                challenge.about!,
                                style: const TextStyle(color: Colors.white, fontSize: 14, height: 1.5),
                              ),
                            ),
                          ),
                          const SizedBox(height: 12),
                        ],

                        // ── Objective ────────────────────────────────────
                        FadeSlideIn(
                          delay: const Duration(milliseconds: 120),
                          child: _DetailCard(
                            icon: Icons.flag_rounded,
                            iconColor: AppTheme.primary,
                            title: 'Your Objective',
                            child: Text(
                              challenge.objective.isNotEmpty
                                  ? challenge.objective
                                  : 'Navigate the conversation carefully and reach the target score before your messages run out.',
                              style: const TextStyle(color: Colors.white, fontSize: 14, height: 1.5),
                            ),
                          ),
                        ),
                        const SizedBox(height: 12),

                        // ── Who you're talking to ────────────────────────
                        FadeSlideIn(
                          delay: const Duration(milliseconds: 160),
                          child: Container(
                            width: double.infinity,
                            padding: const EdgeInsets.all(14),
                            decoration: BoxDecoration(
                              color: AppTheme.cardBg.withOpacity(0.92),
                              borderRadius: BorderRadius.circular(18),
                              border: Border.all(color: Colors.white.withOpacity(0.1)),
                            ),
                            child: Row(
                              children: [
                                Container(
                                  width: 44,
                                  height: 44,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: AppTheme.surface,
                                    border: Border.all(color: AppTheme.primary.withOpacity(0.3)),
                                  ),
                                  clipBehavior: Clip.antiAlias,
                                  child: challenge.characterAvatarUrl != null
                                      ? CachedNetworkImage(imageUrl: challenge.characterAvatarUrl!, fit: BoxFit.cover)
                                      : const Icon(Icons.person_rounded, color: AppTheme.primary),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        'You\'re talking to',
                                        style: TextStyle(color: Colors.white.withOpacity(0.5), fontSize: 11, fontWeight: FontWeight.w600),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        challenge.characterName,
                                        style: const TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w700),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(height: 12),

                        // ── How It Works ─────────────────────────────────
                        FadeSlideIn(
                          delay: const Duration(milliseconds: 200),
                          child: _DetailCard(
                            icon: Icons.settings_suggest_rounded,
                            iconColor: AppTheme.primaryLight,
                            title: 'How It Works',
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                _HowItWorksLine(
                                  number: '1',
                                  text: 'Every message you send is scored against ${challenge.characterName}\'s reaction — smart, in-character moves raise your ${challenge.progressMetricLabel.toLowerCase()}; weak or careless ones lower it.',
                                ),
                                const SizedBox(height: 8),
                                _HowItWorksLine(
                                  number: '2',
                                  text: 'You have ${challenge.maxMessages} messages total, at 🪙 ${challenge.costPerMessage} coins each — make them count.',
                                ),
                                const SizedBox(height: 8),
                                _HowItWorksLine(
                                  number: '3',
                                  text: 'Reach ${challenge.winScore} ${challenge.progressMetricLabel.toLowerCase()} to win. Drop to ${challenge.loseScore} and it\'s over early.',
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(height: 12),

                        // ── Win / Lose / Cost / Messages stat grid ───────
                        FadeSlideIn(
                          delay: const Duration(milliseconds: 240),
                          child: Row(
                            children: [
                              Expanded(
                                child: _StatTile(
                                  icon: Icons.emoji_events_rounded,
                                  iconColor: AppTheme.primary,
                                  label: 'Win At',
                                  value: '${challenge.winScore}',
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: _StatTile(
                                  icon: Icons.dangerous_rounded,
                                  iconColor: AppTheme.danger,
                                  label: 'Lose At',
                                  value: '${challenge.loseScore}',
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 10),
                        FadeSlideIn(
                          delay: const Duration(milliseconds: 260),
                          child: Row(
                            children: [
                              Expanded(
                                child: _StatTile(
                                  icon: Icons.forum_rounded,
                                  iconColor: Colors.white70,
                                  label: 'Messages',
                                  value: '${challenge.maxMessages}',
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: _StatTile(
                                  icon: null,
                                  iconColor: AppTheme.primary,
                                  label: 'Per Message',
                                  value: '${challenge.costPerMessage}',
                                  showCoin: true,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 20),

                        // ── START CHALLENGE ──────────────────────────────
                        FadeSlideIn(
                          delay: const Duration(milliseconds: 300),
                          child: SizedBox(
                            width: double.infinity,
                            height: 54,
                            child: PressableScale(
                              pressedScale: 0.97,
                              onTap: () => _startChallenge(context),
                              child: Container(
                                decoration: BoxDecoration(
                                  color: Colors.white,
                                  borderRadius: BorderRadius.circular(16),
                                  boxShadow: [
                                    BoxShadow(color: Colors.black.withOpacity(0.35), blurRadius: 14, offset: const Offset(0, 6)),
                                  ],
                                ),
                                alignment: Alignment.center,
                                child: const Text(
                                  'ACCEPT CHALLENGE',
                                  style: TextStyle(color: Colors.black, fontWeight: FontWeight.w900, fontSize: 15, letterSpacing: 1.0),
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 6),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  void _startChallenge(BuildContext context) {
    // ChallengeChatScreen handles the actual join/connect itself (see its
    // didChangeDependencies) — this screen's only job was making sure the
    // player understood what they were accepting before that happens.
    Navigator.pushReplacement(
      context,
      MaterialPageRoute(builder: (_) => ChallengeChatScreen(challenge: challenge)),
    );
  }
}

class _DetailCard extends StatelessWidget {
  final IconData icon;
  final Color iconColor;
  final String title;
  final Widget child;

  const _DetailCard({required this.icon, required this.iconColor, required this.title, required this.child});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppTheme.cardBg.withOpacity(0.92),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: Colors.white.withOpacity(0.1)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, color: iconColor, size: 18),
              const SizedBox(width: 8),
              Text(title, style: TextStyle(color: iconColor, fontWeight: FontWeight.w700, fontSize: 14)),
            ],
          ),
          const SizedBox(height: 10),
          child,
        ],
      ),
    );
  }
}

class _HowItWorksLine extends StatelessWidget {
  final String number;
  final String text;

  const _HowItWorksLine({required this.number, required this.text});

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 18,
          height: 18,
          margin: const EdgeInsets.only(top: 1),
          decoration: BoxDecoration(shape: BoxShape.circle, color: AppTheme.primary.withOpacity(0.16)),
          alignment: Alignment.center,
          child: Text(number, style: const TextStyle(color: AppTheme.primary, fontSize: 10, fontWeight: FontWeight.w800)),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Text(text, style: TextStyle(color: Colors.white.withOpacity(0.85), fontSize: 12.5, height: 1.45)),
        ),
      ],
    );
  }
}

class _StatTile extends StatelessWidget {
  final IconData? icon;
  final Color iconColor;
  final String label;
  final String value;
  final bool showCoin;

  const _StatTile({
    required this.icon,
    required this.iconColor,
    required this.label,
    required this.value,
    this.showCoin = false,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 14),
      decoration: BoxDecoration(
        color: Colors.black.withOpacity(0.5),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.white.withOpacity(0.08)),
      ),
      child: Row(
        children: [
          if (showCoin)
            const CoinIcon(size: 16)
          else if (icon != null)
            Icon(icon, color: iconColor, size: 16),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(value, style: TextStyle(color: iconColor, fontSize: 15, fontWeight: FontWeight.w800)),
                Text(label, style: TextStyle(color: Colors.white.withOpacity(0.5), fontSize: 10.5, fontWeight: FontWeight.w600)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
