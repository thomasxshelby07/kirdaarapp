import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'dart:ui'; // added for ImageFilter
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

class _ChallengeChatScreenState extends State<ChallengeChatScreen> {
  final TextEditingController _inputController = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  bool _joined = false;
  bool _showScrollToBottom = false;
  int? _lastItemCount;
  bool _lastIsGenerating = false;
  double _lastBottomInset = 0.0;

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
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_joined) {
      _joined = true;
      final auth = context.read<AuthProvider>();
      final challengeProvider = context.read<ChallengeProvider>();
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
    super.dispose();
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOut,
        );
      }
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
          Column(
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
    final progress = winScore > 0 ? (score / winScore).clamp(0.0, 1.0) : 0.0;
    final color = score < 0 ? AppTheme.danger : AppTheme.primary;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(metricLabel.toUpperCase(), style: const TextStyle(color: AppTheme.textMuted, fontSize: 11, fontWeight: FontWeight.w700, letterSpacing: 1)),
              Text('$score/$winScore', style: TextStyle(color: color, fontSize: 13, fontWeight: FontWeight.w800)),
            ],
          ),
          const SizedBox(height: 6),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: TweenAnimationBuilder<double>(
              tween: Tween(begin: 0, end: progress),
              duration: const Duration(milliseconds: 400),
              curve: Curves.easeOut,
              builder: (context, value, _) => LinearProgressIndicator(
                value: value,
                minHeight: 6,
                backgroundColor: Colors.white.withOpacity(0.08),
                valueColor: AlwaysStoppedAnimation(color),
              ),
            ),
          ),
        ],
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
          Container(
            margin: const EdgeInsets.symmetric(vertical: 4),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * 0.75),
            decoration: BoxDecoration(
              color: isUser ? AppTheme.primary.withOpacity(0.15) : AppTheme.userBubble,
              borderRadius: BorderRadius.circular(16),
            ),
            child: MarkdownText(message.content, style: const TextStyle(color: AppTheme.textHigh, fontSize: 13.5, height: 1.4)),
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
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 4),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * 0.75),
        decoration: BoxDecoration(color: AppTheme.userBubble, borderRadius: BorderRadius.circular(16)),
        child: text.isEmpty
            ? const _TypingDots()
            : MarkdownText(text, style: const TextStyle(color: AppTheme.textHigh, fontSize: 13.5, height: 1.4)),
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

class _OptionsBar extends StatelessWidget {
  final ChallengeProvider provider;
  final VoidCallback onSend;

  const _OptionsBar({required this.provider, required this.onSend});

  @override
  Widget build(BuildContext context) {
    final options = provider.activeOptions;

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
                    maxHeight: MediaQuery.of(context).size.height * 0.32,
                  ),
                  child: SingleChildScrollView(
                    physics: const BouncingScrollPhysics(),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: List.generate(options.length, (idx) {
                        final option = options[idx];
                        final text = option['text']?.toString() ?? '';
                        return Padding(
                          padding: const EdgeInsets.only(bottom: 6),
                          child: PressableScale(
                            pressedScale: 0.98,
                            onTap: provider.isGenerating
                                ? null
                                : () {
                                    provider.sendMessage(text);
                                    onSend();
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
                    ),
                  ),
                ),
              ),
            ),
    );
  }
}
