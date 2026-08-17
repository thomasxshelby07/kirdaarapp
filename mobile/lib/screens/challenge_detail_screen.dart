import 'package:flutter/material.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:share_plus/share_plus.dart';
import '../models/challenge.dart';
import '../theme/app_theme.dart';
import '../widgets/fade_slide_in.dart';
import '../widgets/pressable_scale.dart';
import '../widgets/coin_icon.dart';
import '../utils/image_cache_bust.dart';
import '../utils/share_links.dart';
import 'challenge_chat_screen.dart';
import '../widgets/gradient_button.dart';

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
      body: CustomScrollView(
        slivers: [
          // ── Hero Cover Image ──
          SliverAppBar(
            expandedHeight: MediaQuery.of(context).size.height * 0.40,
            pinned: true,
            backgroundColor: AppTheme.background,
            elevation: 0,
            leading: Padding(
              padding: const EdgeInsets.all(8),
              child: GestureDetector(
                onTap: () => Navigator.pop(context),
                child: Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: Colors.black.withOpacity(0.5),
                    shape: BoxShape.circle,
                    border: Border.all(color: Colors.white.withOpacity(0.15)),
                  ),
                  child: const Center(
                    child: Icon(Icons.arrow_back_ios_new_rounded, color: Colors.white, size: 16),
                  ),
                ),
              ),
            ),
            actions: [
              Padding(
                padding: const EdgeInsets.all(8),
                child: GestureDetector(
                  onTap: () => Share.share(buildChallengeShareText(challenge)),
                  child: Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: Colors.black.withOpacity(0.5),
                      shape: BoxShape.circle,
                      border: Border.all(color: Colors.white.withOpacity(0.15)),
                    ),
                    child: const Center(
                      child: Icon(Icons.ios_share_rounded, color: Colors.white, size: 20),
                    ),
                  ),
                ),
              ),
            ],
            flexibleSpace: FlexibleSpaceBar(
              background: Stack(
                fit: StackFit.expand,
                children: [
                  if (heroImage != null)
                    CachedNetworkImage(
                      imageUrl: heroImage,
                      fit: BoxFit.cover,
                      fadeInDuration: const Duration(milliseconds: 150),
                      placeholder: (_, __) => Container(color: AppTheme.surface),
                      errorWidget: (_, __, ___) => Container(
                        color: AppTheme.surface,
                        child: const Center(child: Icon(Icons.gavel_rounded, size: 64, color: AppTheme.primary)),
                      ),
                    )
                  else
                    Container(
                      color: AppTheme.surface,
                      child: const Center(child: Icon(Icons.gavel_rounded, size: 64, color: AppTheme.primary)),
                    ),
                  // Bottom fade to background
                  Positioned(
                    bottom: 0,
                    left: 0,
                    right: 0,
                    height: 120,
                    child: Container(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: [
                            AppTheme.background.withOpacity(0.0),
                            AppTheme.background.withOpacity(0.6),
                            AppTheme.background,
                          ],
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),

          // ── Scrollable briefing content ──
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 20, 20, 100),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  FadeSlideIn(
                    child: Text(
                      challenge.title,
                      style: const TextStyle(
                        color: AppTheme.textHigh,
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
                        style: TextStyle(color: AppTheme.textMuted.withOpacity(0.8), fontSize: 12.5, fontWeight: FontWeight.w600),
                      ),
                    ),
                  ],
                  const SizedBox(height: 20),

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
                          style: const TextStyle(color: AppTheme.textMuted, fontSize: 14, height: 1.5),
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
                        style: const TextStyle(color: AppTheme.textMuted, fontSize: 14, height: 1.5),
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
                                ? CachedNetworkImage(
                                    imageUrl: versionedImageUrl(challenge.characterAvatarUrl, challenge.updatedAt)!,
                                    fit: BoxFit.cover,
                                  )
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
                            text: challenge.progressMetricLabel == '%' ? 'Reach ${challenge.winScore}% to win. Drop to ${challenge.loseScore}% and it\'s over early.' : 'Reach ${challenge.winScore} ${challenge.progressMetricLabel.toLowerCase()} to win. Drop to ${challenge.loseScore} and it\'s over early.',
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
                ],
              ),
            ),
          ),
        ],
      ),
      bottomNavigationBar: Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: [AppTheme.background.withOpacity(0.0), AppTheme.background, AppTheme.background],
            stops: const [0.0, 0.35, 1.0],
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
          ),
        ),
        padding: const EdgeInsets.fromLTRB(20, 24, 20, 12),
        child: SafeArea(
          top: false,
          child: GradientButton(
            text: challenge.isCompleted
                ? 'TRY AGAIN / RE-CHALLENGE'
                : (challenge.challengeConversationId != null && !challenge.isCompleted
                    ? 'CONTINUE CHALLENGE'
                    : 'ACCEPT CHALLENGE'),
            icon: Icons.play_arrow_rounded,
            onPressed: () => _startChallenge(context),
          ),
        ),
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
