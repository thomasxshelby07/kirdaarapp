import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'dart:ui'; // added for ImageFilter
import 'dart:async';
import 'package:flutter/services.dart';
import 'dart:math' as math;
import 'package:cached_network_image/cached_network_image.dart';
import 'package:share_plus/share_plus.dart';
import '../models/challenge.dart';
import '../providers/challenge_provider.dart';
import '../providers/auth_provider.dart';
import '../theme/app_theme.dart';
import '../widgets/pressable_scale.dart';
import '../utils/markdown_text.dart';
import '../utils/image_cache_bust.dart';
import '../utils/share_links.dart';
import 'challenge_mode_result_screen.dart';

// Independent from chat_screen.dart on purpose — its own layout for its
// own game mode, not a shared widget tree with `if (isChallenge)` branches.
class ChallengeChatScreen extends StatefulWidget {
  final Challenge challenge;

  const ChallengeChatScreen({super.key, required this.challenge});

  @override
  State<ChallengeChatScreen> createState() => _ChallengeChatScreenState();
}

class _ChallengeChatScreenState extends State<ChallengeChatScreen> with SingleTickerProviderStateMixin {
  final TextEditingController _inputController = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  bool _joined = false;
  bool _showScrollToBottom = false;
  int? _lastItemCount;
  bool _lastIsGenerating = false;
  double _lastBottomInset = 0.0;
  late AnimationController _shakeController;
  late Animation<double> _shakeAnimation;
  bool _showLossFlash = false;
  int? _lastScore;

  void _scrollListener() {
    if (!_scrollController.hasClients) return;
    final diff = _scrollController.position.maxScrollExtent - _scrollController.offset;
    final shouldShow = diff > 200;
    if (shouldShow != _showScrollToBottom) {
      setState(() {
        _showScrollToBottom = shouldShow;
      });
    }
  }

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_scrollListener);
    _shakeController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 350),
    );
    _shakeAnimation = Tween<double>(begin: 0.0, end: 12.0)
        .chain(CurveTween(curve: Curves.elasticIn))
        .animate(_shakeController);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_joined) {
      _joined = true;
      final auth = context.read<AuthProvider>();
      final challengeProvider = context.read<ChallengeProvider>();
      _lastScore = challengeProvider.score;
      auth.getValidAccessToken().then((token) {
        if (token != null) {
          challengeProvider.connectAndJoin(token, widget.challenge);
        }
      });
    }
  }

  @override
  void dispose() {
    _scrollController.removeListener(_scrollListener);
    _inputController.dispose();
    _scrollController.dispose();
    _shakeController.dispose();
    super.dispose();
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      Future.delayed(const Duration(milliseconds: 150), () {
        if (mounted && _scrollController.hasClients) {
          _scrollController.animateTo(
            _scrollController.position.maxScrollExtent,
            duration: const Duration(milliseconds: 250),
            curve: Curves.easeOut,
          );
        }
      });
    });
  }

  void _send() {
    final provider = context.read<ChallengeProvider>();
    if (provider.isGenerating || provider.isSpamLocked) return;
    final text = _inputController.text.trim();
    if (text.isEmpty) return;
    provider.sendMessage(text);
    _inputController.clear();
    _scrollToBottom();
  }

  @override
  Widget build(BuildContext context) {
    final provider = Provider.of<ChallengeProvider>(context);
    final challenge = widget.challenge;

    final score = provider.score;
    if (_lastScore != null && score < _lastScore!) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !_showLossFlash) {
          setState(() {
            _showLossFlash = true;
          });
          _shakeController.forward(from: 0).then((_) => _shakeController.reverse());
          HapticFeedback.vibrate();
          Future.delayed(const Duration(milliseconds: 300), () {
            if (mounted) {
              setState(() {
                _showLossFlash = false;
              });
            }
          });
        }
      });
    }
    _lastScore = score;

    // Auto-scroll on new messages or when generation starts
    final currentCount = provider.messages.length;
    final isGen = provider.isGenerating;
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    
    if (bottomInset > 0 && bottomInset != _lastBottomInset) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_scrollController.hasClients) {
          _scrollController.jumpTo(_scrollController.position.maxScrollExtent);
        }
      });
    }
    _lastBottomInset = bottomInset;

    if (_lastItemCount == null) {
      _lastItemCount = currentCount;
      _lastIsGenerating = isGen;
      _scrollToBottom();
    } else if (currentCount > _lastItemCount! || (isGen && !_lastIsGenerating)) {
      _lastItemCount = currentCount;
      _lastIsGenerating = isGen;
      _scrollToBottom();
    } else if (!isGen && _lastIsGenerating) {
      _lastIsGenerating = false;
      _scrollToBottom();
    }

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (provider.justCompleted) {
        provider.clearCompletion();
        Future.delayed(const Duration(milliseconds: 400), () {
          if (mounted) {
            Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => ChallengeModeResultScreen(
                  challenge: challenge,
                  didWin: provider.completionResult == 'win',
                  finalScore: provider.score,
                ),
              ),
            );
          }
        });
      }
    });

    return Scaffold(
      backgroundColor: AppTheme.background,
      appBar: AppBar(
        backgroundColor: AppTheme.surface.withOpacity(0.82),
        elevation: 0,
        titleSpacing: 0,
        flexibleSpace: ClipRect(
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
            child: Container(color: Colors.transparent),
          ),
        ),
        title: Row(
          children: [
            // Square Image — the Admin-configured image for this challenge,
            // shown here in place of the NPC avatar. Falls back through the
            // vertical card image, then the legacy character avatar, before
            // finally showing a plain icon tile.
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(10),
                color: AppTheme.surface,
                border: Border.all(color: AppTheme.primary.withOpacity(0.25)),
              ),
              clipBehavior: Clip.antiAlias,
              child: (challenge.squareImageUrl ?? challenge.cardImageVerticalUrl ?? challenge.characterAvatarUrl) != null
                  ? CachedNetworkImage(
                      // Cache-busted with the challenge's own updated_at — see
                      // utils/image_cache_bust.dart for why this is needed on
                      // top of normal URL-based caching.
                      imageUrl: versionedImageUrl(
                        challenge.squareImageUrl ?? challenge.cardImageVerticalUrl ?? challenge.characterAvatarUrl,
                        challenge.updatedAt,
                      )!,
                      fit: BoxFit.cover,
                      errorWidget: (_, __, ___) => const Icon(Icons.gavel_rounded, size: 18, color: AppTheme.primary),
                    )
                  : const Icon(Icons.gavel_rounded, size: 18, color: AppTheme.primary),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(challenge.title, maxLines: 1, overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: AppTheme.textHigh, fontSize: 15, fontWeight: FontWeight.w700)),
                  Row(
                    children: [
                      Icon(Icons.timer_outlined, size: 11, color: provider.messagesRemaining <= 2 ? AppTheme.danger : AppTheme.textMuted),
                      const SizedBox(width: 3),
                      Text('${provider.messagesRemaining} messages left',
                          style: TextStyle(color: provider.messagesRemaining <= 2 ? AppTheme.danger : AppTheme.textMuted, fontSize: 11, fontWeight: FontWeight.w600)),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.ios_share_rounded, color: AppTheme.textMuted, size: 20),
            onPressed: () => Share.share(buildChallengeShareText(challenge)),
          ),
        ],
      ),
      body: Stack(
        children: [
          // Custom Chat Background Image with 0.18 opacity
          if (provider.chatBackgroundImageUrl != null && provider.chatBackgroundImageUrl!.isNotEmpty)
            Positioned.fill(
              child: Opacity(
                opacity: 0.18,
                child: CachedNetworkImage(
                  imageUrl: provider.chatBackgroundImageUrl!,
                  fit: BoxFit.cover,
                  errorWidget: (context, url, error) => const SizedBox.shrink(),
                ),
              ),
            ),

          AnimatedBuilder(
            animation: _shakeAnimation,
            builder: (context, child) {
              double dx = 0.0;
              if (_shakeController.isAnimating) {
                dx = math.sin(_shakeController.value * math.pi * 5) * (12.0 * (1.0 - _shakeController.value));
              }
              return Transform.translate(
                offset: Offset(dx, 0),
                child: child,
              );
            },
            child: Column(
              children: [
                _ScoreBar(score: provider.score, winScore: provider.winScore, metricLabel: provider.metricLabel),
                Expanded(
                  child: provider.isConnecting
                      ? const Center(child: CircularProgressIndicator(color: AppTheme.primary))
                      : ListView(
                          controller: _scrollController,
                          padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                          children: [
                            _AboutChallengeCard(challenge: challenge),
                            const SizedBox(height: 10),
                            ...provider.messages.map((m) => _ChallengeBubble(message: m)),
                            if (provider.isGenerating)
                              _StreamingBubble(text: provider.streamingText),
                            if (provider.errorMessage != null)
                              Padding(
                                padding: const EdgeInsets.symmetric(vertical: 8),
                                child: Text(provider.errorMessage!, style: const TextStyle(color: AppTheme.danger, fontSize: 12)),
                              ),
                          ],
                        ),
                ),
                provider.completionResult != 'active'
                    ? _buildReChallengeBar(context, provider)
                    : provider.isSpamLocked
                        ? _buildSpamLockBar(provider)
                        : _OptionsBar(provider: provider, onSend: _scrollToBottom),
              ],
            ),
          ),

          if (_showLossFlash)
            Positioned.fill(
              child: IgnorePointer(
                child: Container(
                  color: Colors.red.withOpacity(0.15),
                ),
              ),
            ),

          if (provider.completionResult == 'win')
            const _ConfettiWidget(),
          if (_showScrollToBottom)
            Positioned(
              right: 16,
              bottom: 86 + MediaQuery.of(context).viewInsets.bottom,
              child: PressableScale(
                onTap: _scrollToBottom,
                child: Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: AppTheme.surfaceElevated.withOpacity(0.9),
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: AppTheme.primary.withOpacity(0.3),
                      width: 1.5,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withOpacity(0.4),
                        blurRadius: 6,
                        offset: const Offset(0, 3),
                      ),
                    ],
                  ),
                  child: const Center(
                    child: Icon(
                      Icons.keyboard_arrow_down_rounded,
                      color: AppTheme.primary,
                      size: 24,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  // Same purpose-built lock bar as chat_screen.dart's _buildSpamLockBar —
  // replaces the input row (rather than disabling it in place) so it reads
  // as an intentional product state, not a greyed-out broken control.
  Widget _buildSpamLockBar(ChallengeProvider provider) {
    final seconds = provider.spamLockRemainingSeconds;
    return SafeArea(
      top: false,
      child: Container(
        key: const ValueKey('challengeSpamLockBar'),
        margin: const EdgeInsets.fromLTRB(12, 8, 12, 10),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        decoration: BoxDecoration(
          color: const Color(0xFFFFB020).withOpacity(0.12),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: const Color(0xFFFFB020).withOpacity(0.35)),
        ),
        child: Row(
          children: [
            TweenAnimationBuilder<double>(
              key: ValueKey(seconds),
              tween: Tween(begin: 0.85, end: 1.15),
              duration: const Duration(milliseconds: 500),
              curve: Curves.easeInOut,
              builder: (context, scale, child) => Transform.scale(scale: scale, child: child),
              child: const Icon(Icons.timer_rounded, color: Color(0xFFFFB020), size: 22),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text('Slow down!',
                      style: TextStyle(color: Color(0xFFFFB020), fontSize: 13, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 2),
                  Text("You're sending requests too quickly. Please wait before continuing.",
                      style: TextStyle(color: Colors.white.withOpacity(0.75), fontSize: 11.5, height: 1.3)),
                ],
              ),
            ),
            const SizedBox(width: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: const Color(0xFFFFB020).withOpacity(0.18),
                borderRadius: BorderRadius.circular(20),
              ),
              child: Text('${seconds}s',
                  style: const TextStyle(color: Color(0xFFFFB020), fontSize: 13, fontWeight: FontWeight.w800)),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildReChallengeBar(BuildContext context, ChallengeProvider provider) {
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
        child: SizedBox(
          width: double.infinity,
          height: 48,
          child: Row(
            children: [
              Expanded(
                child: ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppTheme.primary,
                    foregroundColor: Colors.black,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                    elevation: 0,
                  ),
                  onPressed: () {
                    final auth = context.read<AuthProvider>();
                    auth.getValidAccessToken().then((token) {
                      if (token != null) {
                        provider.restartChallenge(token, widget.challenge);
                      }
                    });
                  },
                  child: const Text(
                    'RETRY CHALLENGE',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontWeight: FontWeight.w900, fontSize: 11.5, letterSpacing: 0.6),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    side: BorderSide(color: Colors.white.withOpacity(0.18)),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                    padding: EdgeInsets.zero,
                  ),
                  onPressed: () {
                    Navigator.of(context).pop();
                  },
                  child: const Text(
                    'TRY ANOTHER',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: AppTheme.textHigh, fontWeight: FontWeight.w700, fontSize: 11.5, letterSpacing: 0.6),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ScoreBar extends StatelessWidget {
  final int score;
  final int winScore;
  final String metricLabel;

  const _ScoreBar({required this.score, required this.winScore, required this.metricLabel});

  @override
  Widget build(BuildContext context) {
    final provider = Provider.of<ChallengeProvider>(context);
    final loseScore = provider.loseScore;
    final totalRange = winScore - loseScore;
    final progress = totalRange > 0 ? ((score - loseScore) / totalRange).clamp(0.0, 1.0) : 0.0;
    final color = score < 0 ? AppTheme.danger : AppTheme.primary;
    final combo = provider.comboStreak;
    final sentiment = provider.opponentSentiment;

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(16),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
          child: Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: Colors.white.withOpacity(0.04),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: Colors.white.withOpacity(0.08)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          metricLabel.toUpperCase(),
                          style: const TextStyle(
                            color: AppTheme.textMuted,
                            fontSize: 10,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 1.2,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '$score / $winScore',
                          style: TextStyle(
                            color: color,
                            fontSize: 18,
                            fontWeight: FontWeight.w900,
                            letterSpacing: 0.5,
                          ),
                        ),
                      ],
                    ),
                    Row(
                      children: [
                        if (combo > 1) ...[
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                            decoration: BoxDecoration(
                              gradient: const LinearGradient(
                                colors: [Colors.orange, Colors.redAccent],
                              ),
                              borderRadius: BorderRadius.circular(20),
                              boxShadow: [
                                BoxShadow(
                                  color: Colors.redAccent.withOpacity(0.4),
                                  blurRadius: 8,
                                  offset: const Offset(0, 2),
                                ),
                              ],
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  'Combo x$combo 🔥',
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 11,
                                    fontWeight: FontWeight.w900,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                        ],
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                          decoration: BoxDecoration(
                            color: Colors.white.withOpacity(0.08),
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(color: Colors.white.withOpacity(0.12)),
                          ),
                          child: Text(
                            'Mood: $sentiment',
                            style: const TextStyle(
                              color: AppTheme.textHigh,
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: TweenAnimationBuilder<double>(
                    tween: Tween(begin: 0, end: progress),
                    duration: const Duration(milliseconds: 400),
                    curve: Curves.easeOut,
                    builder: (context, value, _) => LinearProgressIndicator(
                      value: value,
                      minHeight: 8,
                      backgroundColor: Colors.white.withOpacity(0.08),
                      valueColor: AlwaysStoppedAnimation(color),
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

class _AboutChallengeCard extends StatefulWidget {
  final Challenge challenge;
  const _AboutChallengeCard({required this.challenge});

  @override
  State<_AboutChallengeCard> createState() => _AboutChallengeCardState();
}

class _AboutChallengeCardState extends State<_AboutChallengeCard> {
  // Collapsed by default — the player already saw the full briefing on
  // ChallengeDetailScreen before accepting, so this stays out of the way
  // of the conversation until tapped, rather than pushing every message
  // down every time.
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final challenge = widget.challenge;
    final objective = challenge.objective.isNotEmpty
        ? challenge.objective
        : 'Navigate the conversation carefully and reach the target score before your messages run out.';

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppTheme.cardBg,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.white.withOpacity(0.06)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => setState(() => _expanded = !_expanded),
            child: Row(
              children: [
                const Icon(Icons.flag_rounded, size: 14, color: AppTheme.primary),
                const SizedBox(width: 6),
                const Text('About Challenge', style: TextStyle(color: AppTheme.primary, fontSize: 12, fontWeight: FontWeight.w700)),
                const Spacer(),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(color: Colors.white.withOpacity(0.06), borderRadius: BorderRadius.circular(20)),
                  child: Text('🪙 ${challenge.costPerMessage}/message', style: const TextStyle(color: AppTheme.textMuted, fontSize: 10, fontWeight: FontWeight.w600)),
                ),
                const SizedBox(width: 6),
                AnimatedRotation(
                  turns: _expanded ? 0.5 : 0,
                  duration: const Duration(milliseconds: 200),
                  child: const Icon(Icons.keyboard_arrow_down_rounded, size: 18, color: AppTheme.textMuted),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Text(objective, style: const TextStyle(color: AppTheme.textHigh, fontSize: 13, height: 1.4)),
          AnimatedCrossFade(
            duration: const Duration(milliseconds: 220),
            crossFadeState: _expanded ? CrossFadeState.showFirst : CrossFadeState.showSecond,
            firstChild: Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if ((challenge.about ?? '').isNotEmpty) ...[
                    Text(challenge.about!, style: TextStyle(color: Colors.white.withOpacity(0.75), fontSize: 12.5, height: 1.4)),
                    const SizedBox(height: 10),
                  ],
                  Row(
                    children: [
                      Expanded(
                        child: _MiniStat(
                          icon: Icons.emoji_events_rounded,
                          color: AppTheme.primary,
                          label: 'Win at ${challenge.winScore} ${challenge.progressMetricLabel.toLowerCase()}',
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _MiniStat(
                          icon: Icons.dangerous_rounded,
                          color: AppTheme.danger,
                          label: 'Lose at ${challenge.loseScore}',
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            secondChild: const SizedBox.shrink(),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Icon(Icons.auto_awesome_rounded, size: 11, color: AppTheme.textFaint),
              const SizedBox(width: 4),
              const Text('Powered by Kirdaar', style: TextStyle(color: AppTheme.textFaint, fontSize: 10, fontWeight: FontWeight.w600)),
            ],
          ),
        ],
      ),
    );
  }
}

class _MiniStat extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String label;
  const _MiniStat({required this.icon, required this.color, required this.label});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      decoration: BoxDecoration(
        color: Colors.black.withOpacity(0.4),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withOpacity(0.25)),
      ),
      child: Row(
        children: [
          Icon(icon, size: 12, color: color),
          const SizedBox(width: 5),
          Expanded(
            child: Text(label, style: TextStyle(color: color, fontSize: 10, fontWeight: FontWeight.w700), maxLines: 1, overflow: TextOverflow.ellipsis),
          ),
        ],
      ),
    );
  }
}

class _ChallengeBubble extends StatelessWidget {
  final ChallengeChatMessage message;
  const _ChallengeBubble({required this.message});

  @override
  Widget build(BuildContext context) {
    final isUser = message.role == 'user';
    final pip = message.scoreDelta != null && message.scoreDelta != 0
        ? Container(
            margin: const EdgeInsets.only(top: 4),
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            decoration: BoxDecoration(
              color: (message.scoreDelta! > 0 ? AppTheme.success : AppTheme.danger).withOpacity(0.15),
              borderRadius: BorderRadius.circular(6),
            ),
            child: Text(
              '${message.scoreDelta! > 0 ? '+' : ''}${message.scoreDelta} Point',
              style: TextStyle(color: message.scoreDelta! > 0 ? AppTheme.success : AppTheme.danger, fontSize: 10, fontWeight: FontWeight.w700),
            ),
          )
        : const SizedBox.shrink();

    return Align(
      alignment: isUser ? Alignment.centerRight : Alignment.centerLeft,
      child: Column(
        crossAxisAlignment: isUser ? CrossAxisAlignment.end : CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child: BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 8, sigmaY: 8),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * 0.75),
                  decoration: BoxDecoration(
                    color: isUser ? AppTheme.primary.withOpacity(0.18) : AppTheme.userBubble.withOpacity(0.55),
                    border: Border.all(
                      color: Colors.white.withOpacity(isUser ? 0.12 : 0.06),
                      width: 1,
                    ),
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: MarkdownText(message.content, style: const TextStyle(color: AppTheme.textHigh, fontSize: 13.5, height: 1.4)),
                ),
              ),
            ),
          ),
          pip,
        ],
      ),
    );
  }
}

class _StreamingBubble extends StatelessWidget {
  final String text;
  const _StreamingBubble({required this.text});

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.centerLeft,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(16),
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 8, sigmaY: 8),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * 0.75),
              decoration: BoxDecoration(
                color: AppTheme.userBubble.withOpacity(0.55),
                border: Border.all(
                  color: Colors.white.withOpacity(0.06),
                  width: 1,
                ),
                borderRadius: BorderRadius.circular(16),
              ),
              child: text.isEmpty
                  ? const _TypingDots()
                  : MarkdownText(text, style: const TextStyle(color: AppTheme.textHigh, fontSize: 13.5, height: 1.4)),
            ),
          ),
        ),
      ),
    );
  }
}

class _TypingDots extends StatefulWidget {
  const _TypingDots();
  @override
  State<_TypingDots> createState() => _TypingDotsState();
}

class _TypingDotsState extends State<_TypingDots> with SingleTickerProviderStateMixin {
  late final AnimationController _controller =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 900))..repeat();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 30,
      height: 14,
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, _) {
          return Row(
            mainAxisSize: MainAxisSize.min,
            children: List.generate(3, (i) {
              final t = (_controller.value - (i * 0.2)) % 1.0;
              final opacity = (0.3 + 0.7 * (1 - (t - 0.5).abs() * 2)).clamp(0.3, 1.0);
              return Padding(
                padding: const EdgeInsets.symmetric(horizontal: 2),
                child: Opacity(
                  opacity: opacity,
                  child: Container(width: 6, height: 6, decoration: const BoxDecoration(color: AppTheme.primary, shape: BoxShape.circle)),
                ),
              );
            }),
          );
        },
      ),
    );
  }
}

class _OptionsBar extends StatefulWidget {
  final ChallengeProvider provider;
  final VoidCallback onSend;

  const _OptionsBar({required this.provider, required this.onSend});

  @override
  State<_OptionsBar> createState() => _OptionsBarState();
}

class _OptionsBarState extends State<_OptionsBar> {
  Timer? _timer;
  int _timeLeft = 30;
  List<Map<String, dynamic>> _lastOptions = [];

  @override
  void initState() {
    super.initState();
    _startTimerIfNeeded();
  }

  @override
  void didUpdateWidget(covariant _OptionsBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    _startTimerIfNeeded();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _startTimerIfNeeded() {
    final currentOptions = widget.provider.activeOptions;

    // If options are empty or generating, cancel timer
    if (currentOptions.isEmpty || widget.provider.isGenerating) {
      _timer?.cancel();
      _timer = null;
      return;
    }

    // Check if options actually changed
    bool changed = false;
    if (currentOptions.length != _lastOptions.length) {
      changed = true;
    } else {
      for (int i = 0; i < currentOptions.length; i++) {
        if (currentOptions[i]['text'] != _lastOptions[i]['text']) {
          changed = true;
          break;
        }
      }
    }

    if (changed || _timer == null) {
      _lastOptions = List<Map<String, dynamic>>.from(currentOptions);
      _timeLeft = widget.provider.turnTimerSeconds;
      _timer?.cancel();
      _timer = Timer.periodic(const Duration(seconds: 1), (t) {
        if (!mounted) return;
        setState(() {
          if (_timeLeft > 0) {
            _timeLeft--;
          } else {
            _timer?.cancel();
            _timer = null;
            _autoSubmit();
          }
        });
      });
    }
  }

  void _autoSubmit() {
    final options = widget.provider.activeOptions;
    if (options.isNotEmpty && !widget.provider.isGenerating) {
      // Auto-submit the second option (usually neutral) instead of the first
      // to avoid automatically rewarding the player with the best choice
      final targetIndex = options.length > 1 ? 1 : 0;
      final text = options[targetIndex]['text']?.toString() ?? '';
      widget.provider.sendMessage(text);
      widget.onSend();
    }
  }

  @override
  Widget build(BuildContext context) {
    final options = widget.provider.activeOptions;

    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 300),
      switchInCurve: Curves.easeInOutCubic,
      switchOutCurve: Curves.easeInOutCubic,
      transitionBuilder: (child, animation) {
        return FadeTransition(
          opacity: animation,
          child: SizeTransition(
            sizeFactor: animation,
            axis: Axis.vertical,
            axisAlignment: -1.0,
            child: child,
          ),
        );
      },
      child: options.isEmpty
          ? const SizedBox(key: ValueKey('empty_options'), height: 0)
          : SafeArea(
              key: const ValueKey('options_list'),
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 4, 14, 8),
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    maxHeight: MediaQuery.of(context).size.height * 0.38,
                  ),
                  child: SingleChildScrollView(
                    physics: const BouncingScrollPhysics(),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        // Timer and Hint Row
                        if (options.isNotEmpty && !widget.provider.isGenerating)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 8, left: 2, right: 2),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Row(
                                  children: [
                                    Icon(
                                      Icons.alarm_rounded,
                                      size: 14,
                                      color: _timeLeft <= 10 ? AppTheme.danger : AppTheme.primary,
                                    ),
                                    const SizedBox(width: 4),
                                    Text(
                                      '${_timeLeft}s remaining',
                                      style: TextStyle(
                                        color: _timeLeft <= 10 ? AppTheme.danger : AppTheme.textMuted,
                                        fontSize: 12,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ],
                                ),
                                PressableScale(
                                  onTap: widget.provider.isRequestingHint
                                      ? null
                                      : () {
                                          widget.provider.requestHint(() {
                                            if (widget.provider.activeHint != null) {
                                              ScaffoldMessenger.of(context).showSnackBar(
                                                SnackBar(
                                                  content: Text(
                                                    widget.provider.activeHint!,
                                                    style: const TextStyle(fontWeight: FontWeight.w600, color: Colors.white),
                                                  ),
                                                  backgroundColor: AppTheme.primary,
                                                  duration: const Duration(seconds: 5),
                                                  behavior: SnackBarBehavior.floating,
                                                ),
                                              );
                                            }
                                          });
                                        },
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                                    decoration: BoxDecoration(
                                      color: AppTheme.primary.withOpacity(0.12),
                                      borderRadius: BorderRadius.circular(12),
                                      border: Border.all(color: AppTheme.primary.withOpacity(0.3)),
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        if (widget.provider.isRequestingHint)
                                          const SizedBox(
                                            width: 10,
                                            height: 10,
                                            child: CircularProgressIndicator(
                                              strokeWidth: 2,
                                              valueColor: AlwaysStoppedAnimation(AppTheme.primary),
                                            ),
                                          )
                                        else
                                          const Icon(Icons.lightbulb_outline_rounded, size: 13, color: AppTheme.primary),
                                        const SizedBox(width: 4),
                                        const Text(
                                          'Get Hint',
                                          style: TextStyle(
                                            color: AppTheme.primary,
                                            fontSize: 11,
                                            fontWeight: FontWeight.w800,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ...List.generate(options.length, (idx) {
                          final option = options[idx];
                          final text = option['text']?.toString() ?? '';
                          return Padding(
                            padding: const EdgeInsets.only(bottom: 6),
                            child: PressableScale(
                              pressedScale: 0.98,
                              onTap: widget.provider.isGenerating
                                  ? null
                                  : () {
                                      widget.provider.sendMessage(text);
                                      widget.onSend();
                                    },
                              child: Container(
                                width: double.infinity,
                                padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 14),
                                decoration: BoxDecoration(
                                  color: AppTheme.cardBg.withOpacity(0.65),
                                  borderRadius: BorderRadius.circular(14),
                                  border: Border.all(
                                    color: AppTheme.primary.withOpacity(0.2),
                                    width: 1.2,
                                  ),
                                  boxShadow: [
                                    BoxShadow(
                                      color: Colors.black.withOpacity(0.25),
                                      blurRadius: 10,
                                      offset: const Offset(0, 3),
                                    ),
                                  ],
                                ),
                                child: Row(
                                  children: [
                                    Container(
                                      width: 20,
                                      height: 20,
                                      decoration: BoxDecoration(
                                        color: AppTheme.primary.withOpacity(0.12),
                                        shape: BoxShape.circle,
                                        border: Border.all(color: AppTheme.primary.withOpacity(0.35)),
                                      ),
                                      child: Center(
                                        child: Text(
                                          '${idx + 1}',
                                          style: const TextStyle(
                                            color: AppTheme.primary,
                                            fontSize: 9.5,
                                            fontWeight: FontWeight.w900,
                                          ),
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Text(
                                        text,
                                        style: const TextStyle(
                                          color: AppTheme.textHigh,
                                          fontSize: 12,
                                          height: 1.35,
                                          fontWeight: FontWeight.w500,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 6),
                                    const Icon(
                                      Icons.chevron_right_rounded,
                                      color: AppTheme.textFaint,
                                      size: 16,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          );
                        }),
                      ],
                    ),
                  ),
                ),
              ),
            ),
    );
  }
}

class _ConfettiParticle {
  double x;
  double y;
  double vx;
  double vy;
  Color color;
  double size;
  double rotation;
  double rotationSpeed;

  _ConfettiParticle({
    required this.x,
    required this.y,
    required this.vx,
    required this.vy,
    required this.color,
    required this.size,
    required this.rotation,
    required this.rotationSpeed,
  });
}

class _ConfettiWidget extends StatefulWidget {
  const _ConfettiWidget({super.key});

  @override
  State<_ConfettiWidget> createState() => _ConfettiWidgetState();
}

class _ConfettiWidgetState extends State<_ConfettiWidget> with SingleTickerProviderStateMixin {
  late AnimationController _controller;
  final List<_ConfettiParticle> _particles = [];
  final math.Random _random = math.Random();

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 4),
    );

    // Initialize particles
    for (int i = 0; i < 80; i++) {
      final color = [
        Colors.redAccent,
        Colors.blueAccent,
        Colors.greenAccent,
        Colors.yellowAccent,
        Colors.orangeAccent,
        Colors.purpleAccent,
        Colors.pinkAccent,
      ][_random.nextInt(7)];

      _particles.add(_ConfettiParticle(
        x: _random.nextDouble(), // 0.0 to 1.0 (screen width ratio)
        y: -0.1 - _random.nextDouble() * 0.5, // start above screen
        vx: (_random.nextDouble() - 0.5) * 0.02, // horizontal speed
        vy: 0.01 + _random.nextDouble() * 0.03, // fall speed
        color: color,
        size: 6 + _random.nextDouble() * 8,
        rotation: _random.nextDouble() * math.pi * 2,
        rotationSpeed: (_random.nextDouble() - 0.5) * 0.1,
      ));
    }

    _controller.addListener(() {
      if (!mounted) return;
      setState(() {
        for (final p in _particles) {
          p.x += p.vx;
          p.y += p.vy;
          p.rotation += p.rotationSpeed;

          // boundary checks
          if (p.x < 0) p.x = 1.0;
          if (p.x > 1) p.x = 0.0;
        }
      });
    });

    _controller.repeat();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Positioned.fill(
      child: IgnorePointer(
        child: CustomPaint(
          painter: _ConfettiPainter(particles: _particles),
        ),
      ),
    );
  }
}

class _ConfettiPainter extends CustomPainter {
  final List<_ConfettiParticle> particles;

  _ConfettiPainter({required this.particles});

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..style = PaintingStyle.fill;

    for (final p in particles) {
      if (p.y > 1.2 || p.y < -0.6) continue;

      final px = p.x * size.width;
      final py = p.y * size.height;

      canvas.save();
      canvas.translate(px, py);
      canvas.rotate(p.rotation);

      paint.color = p.color;
      // Draw rectangular confetti piece
      canvas.drawRect(
        Rect.fromCenter(center: Offset.zero, width: p.size, height: p.size * 0.6),
        paint,
      );

      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => true;
}
