import 'package:flutter/material.dart';
import 'dart:ui';
import '../models/structured_story_response.dart';
import '../theme/app_theme.dart';
import '../utils/markdown_text.dart';

/// The immersive story message rendering widget.
/// Handles two visual types:
///  1. AI Turn — ONE card per turn: narration + every character's line
///     stacked as script text (name, colon, quote), plus an optional inline
///     HUD strip. This is the fix for characters rendering as separate chat
///     participants — a turn with three speaking characters is still one
///     card, never three bubbles.
///  2. User Message — right-aligned premium bubble.
class StoryMessageBubble extends StatelessWidget {
  final StoryMessageItem item;
  final bool isChallenge;
  final String? primaryAvatarUrl;
  final String metricLabel;

  const StoryMessageBubble({
    super.key,
    required this.item,
    this.isChallenge = false,
    this.primaryAvatarUrl,
    this.metricLabel = 'Points',
  });

  @override
  Widget build(BuildContext context) {
    switch (item.type) {
      case StoryMessageType.aiTurn:
        return StoryTurnCard(turn: item.turn!, isChallenge: isChallenge, metricLabel: metricLabel);
      case StoryMessageType.userMessage:
        return _buildUserMessage(context);
      case StoryMessageType.sceneMarker:
        return _buildSceneMarker();
    }
  }

  // ─── Scene Marker ───────────────────────────────────────────────────────────
  // A permanent divider in the scroll history — complements the transient
  // toast banner shown at the moment of transition, so a player scrolling
  // back through a long conversation can always see exactly where each
  // scene began, not just catch a few-second popup.

  Widget _buildSceneMarker() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      child: Row(
        children: [
          Expanded(child: Divider(color: Colors.white.withOpacity(0.08), thickness: 1)),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.movie_filter_rounded, color: AppTheme.primary, size: 12),
                const SizedBox(width: 6),
                Text(
                  item.sceneMarkerName ?? 'New Scene',
                  style: const TextStyle(
                      color: AppTheme.primary, fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: 0.3),
                ),
              ],
            ),
          ),
          Expanded(child: Divider(color: Colors.white.withOpacity(0.08), thickness: 1)),
        ],
      ),
    );
  }

  // ─── User Message ────────────────────────────────────────────────────────

  Widget _buildUserMessage(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          ClipRRect(
            borderRadius: const BorderRadius.only(
              topLeft: Radius.circular(18),
              topRight: Radius.circular(4),
              bottomLeft: Radius.circular(18),
              bottomRight: Radius.circular(18),
            ),
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 8, sigmaY: 8),
              child: Container(
                constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * 0.78),
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [
                      AppTheme.primary.withOpacity(0.04),
                      AppTheme.userBubble.withOpacity(0.07),
                    ],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  borderRadius: const BorderRadius.only(
                    topLeft: Radius.circular(18),
                    topRight: Radius.circular(4),
                    bottomLeft: Radius.circular(18),
                    bottomRight: Radius.circular(18),
                  ),
                  border: Border.all(color: AppTheme.primary.withOpacity(0.12)),
                ),
                child: Text(
                  item.userText ?? '',
                  style: const TextStyle(color: AppTheme.textHigh, fontSize: 14.5, height: 1.4),
                ),
              ),
            ),
          ),

          // Score delta + read receipt row
          Padding(
            padding: const EdgeInsets.only(top: 4, right: 2),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (isChallenge && item.scoreDelta != null && item.scoreDelta != 0) ...[
                  _ScoreDeltaBadge(delta: item.scoreDelta!),
                  const SizedBox(width: 6),
                ],
                const Icon(Icons.done_all_rounded, color: AppTheme.primary, size: 13),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// One AI turn rendered as a single card — narration up top, then every
/// character who spoke this turn as `Name: "line"`, script-style. No
/// per-line avatar, no per-line bubble border: this is what makes a
/// three-character scene still read as one continuous story beat instead of
/// a group chat.
class StoryTurnCard extends StatelessWidget {
  final StoryTurn turn;
  final bool isChallenge;
  final String metricLabel;
  final bool isStreaming;

  const StoryTurnCard({
    super.key,
    required this.turn,
    this.isChallenge = false,
    this.metricLabel = 'Points',
    this.isStreaming = false,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(18),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 8, sigmaY: 8),
          child: Container(
            width: double.infinity,
            padding: const EdgeInsets.fromLTRB(16, 15, 16, 16),
            decoration: BoxDecoration(
              color: AppTheme.aiBubble.withOpacity(0.07),
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: Colors.white.withOpacity(0.06)),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withOpacity(0.18),
                  blurRadius: 10,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (turn.hasHud) _buildInlineHud(),
                if (turn.hasHud) const SizedBox(height: 10),
                if (turn.hasNarration) _buildNarration(),
                if (turn.hasNarration && turn.dialogue.isNotEmpty) const SizedBox(height: 10),
                ...turn.dialogue.map(_buildDialogueLine),
                if (isStreaming && turn.dialogue.isEmpty && !turn.hasNarration) _buildDotPulse(),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // ─── Inline per-turn HUD strip ───────────────────────────────────────────
  // Story variables (trust, evidence, etc.) are deliberately NOT repeated
  // here — they already live in the persistent top HUD bar, and duplicating
  // them inside every single turn card was just visual noise. This strip
  // now only ever appears for challenge-mode progress, which has its own
  // per-turn meaning (score at the moment of that turn) distinct from the
  // always-current story variables.

  Widget _buildInlineHud() {
    final chips = <Widget>[];

    if (isChallenge && turn.progressValue != null) {
      chips.add(_hudChip(Icons.bolt_rounded, '$metricLabel: ${turn.progressValue}'));
    }
    if (isChallenge && turn.messagesRemaining != null) {
      chips.add(_hudChip(Icons.hourglass_bottom_rounded, '${turn.messagesRemaining} left'));
    }

    if (chips.isEmpty) return const SizedBox.shrink();

    return Wrap(spacing: 6, runSpacing: 6, children: chips);
  }

  Widget _hudChip(IconData icon, String label) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: AppTheme.primary.withOpacity(0.1),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppTheme.primary.withOpacity(0.22)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 11, color: AppTheme.primary),
          const SizedBox(width: 4),
          Text(
            label,
            style: const TextStyle(color: AppTheme.primary, fontSize: 10.5, fontWeight: FontWeight.w700),
          ),
        ],
      ),
    );
  }

  // ─── Narration (Cinematic Italic Text) ──────────────────────────────────

  Widget _buildNarration() {
    // A thin accent rule down the left edge is the one addition here — a
    // quiet, standard "scene direction" visual cue that separates narration
    // from dialogue at a glance without changing the text treatment itself
    // (still italic, same size/line-height as before).
    return Container(
      padding: const EdgeInsets.only(left: 10),
      decoration: BoxDecoration(
        border: Border(left: BorderSide(color: AppTheme.primary.withOpacity(0.28), width: 2)),
      ),
      child: Text(
        turn.narration,
        textAlign: TextAlign.start,
        style: TextStyle(
          color: AppTheme.textHigh.withOpacity(0.65),
          fontStyle: FontStyle.italic,
          fontSize: 13.5,
          height: 1.5,
          letterSpacing: 0.2,
        ),
      ),
    );
  }

  // ─── One character's line: bold name + plain quote, script-style ────────

  Widget _buildDialogueLine(DialogueLine line) {
    final color = _colorForCharacter(line.character);
    const dialogueStyle = TextStyle(color: AppTheme.textHigh, fontSize: 14.5, height: 1.5, fontWeight: FontWeight.w400);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: RichText(
        text: TextSpan(
          children: [
            TextSpan(
              text: '${line.character}: ',
              style: TextStyle(
                  color: color, fontWeight: FontWeight.w800, fontSize: 14.5, height: 1.5, letterSpacing: 0.15),
            ),
            // No wrapping quotes — reads like a real chat message, not a
            // script transcript. The name + colon prefix already makes
            // clear who's speaking. Run through the same inline Markdown
            // parser Challenge Mode uses so a stray **bold**/*italic* from
            // the model never shows up as literal asterisks here either.
            ...parseInlineMarkdown(line.text, dialogueStyle),
          ],
        ),
      ),
    );
  }

  Widget _buildDotPulse() {
    return const Padding(
      padding: EdgeInsets.only(top: 2),
      child: _TypingDots(),
    );
  }

  Color _colorForCharacter(String name) {
    if (name.isEmpty) return AppTheme.primary;
    final colors = [
      AppTheme.primary,
      const Color(0xFF38BDF8),
      const Color(0xFFA78BFA),
      const Color(0xFF34D399),
      const Color(0xFFFB7185),
      const Color(0xFFFFD666),
    ];
    final index = name.codeUnitAt(0) % colors.length;
    return colors[index];
  }
}

class _ScoreDeltaBadge extends StatelessWidget {
  final int delta;
  const _ScoreDeltaBadge({required this.delta});

  @override
  Widget build(BuildContext context) {
    final isPositive = delta > 0;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: (isPositive ? AppTheme.success : AppTheme.danger).withOpacity(0.9),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        '${isPositive ? '+' : ''}$delta pt',
        style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.bold),
      ),
    );
  }
}

/// Streaming indicator shown while an AI turn is generating. Renders a live
/// `StoryTurnCard` parsed from the growing plain-text stream once any text
/// has arrived (which — now that streaming isn't blocked behind a JSON
/// envelope — is almost immediately), so there's no visual "flash" when the
/// turn finishes: the in-progress card just settles into its final form.
class StoryTypingIndicator extends StatefulWidget {
  final String? characterName;
  final String? avatarUrl;
  final String streamingText;
  final bool isChallenge;
  final String metricLabel;

  const StoryTypingIndicator({
    super.key,
    this.characterName,
    this.avatarUrl,
    required this.streamingText,
    this.isChallenge = false,
    this.metricLabel = 'Points',
  });

  @override
  State<StoryTypingIndicator> createState() => _StoryTypingIndicatorState();
}

class _StoryTypingIndicatorState extends State<StoryTypingIndicator> {
  @override
  Widget build(BuildContext context) {
    if (widget.streamingText.trim().isEmpty) {
      return const Padding(
        padding: EdgeInsets.symmetric(horizontal: 20, vertical: 10),
        child: _TypingDots(),
      );
    }

    final liveTurn = StoryTurn.parseFromText(widget.streamingText);
    return StoryTurnCard(
      turn: liveTurn,
      isChallenge: widget.isChallenge,
      metricLabel: widget.metricLabel,
      isStreaming: true,
    );
  }
}

class _TypingDots extends StatefulWidget {
  const _TypingDots();

  @override
  State<_TypingDots> createState() => _TypingDotsState();
}

class _TypingDotsState extends State<_TypingDots> with SingleTickerProviderStateMixin {
  late AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(vsync: this, duration: const Duration(milliseconds: 900))..repeat();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (_, __) {
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: List.generate(3, (i) {
            final delay = i * 0.3;
            final opacity = ((_controller.value - delay).abs() % 1.0 < 0.5) ? 1.0 : 0.3;
            return Container(
              margin: const EdgeInsets.only(right: 4),
              width: 6,
              height: 6,
              decoration: BoxDecoration(
                color: AppTheme.primary.withOpacity(opacity),
                shape: BoxShape.circle,
              ),
            );
          }),
        );
      },
    );
  }
}
