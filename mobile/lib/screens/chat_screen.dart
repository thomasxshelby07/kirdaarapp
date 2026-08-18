import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'dart:ui'; // added for ImageFilter
import 'package:cached_network_image/cached_network_image.dart';
import 'package:share_plus/share_plus.dart';
import 'package:razorpay_flutter/razorpay_flutter.dart';
import '../providers/chat_provider.dart';
import '../providers/auth_provider.dart';
import '../services/api_service.dart';
import '../theme/app_theme.dart';
import '../widgets/story_message_bubble.dart';
import '../widgets/pressable_scale.dart';
import '../models/structured_story_response.dart';
import '../utils/share_links.dart';
import 'challenge_result_screen.dart';
import 'story_complete_screen.dart';
import 'story_detail_screen.dart';
import 'coin_store_screen.dart';
import '../widgets/coin_icon.dart';
import '../utils/page_transitions.dart';

class ChatScreen extends StatefulWidget {
  const ChatScreen({super.key});

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> with TickerProviderStateMixin {
  final TextEditingController _inputController = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  late AnimationController _ffAnimController;
  late AnimationController _sceneChangeController;
  late AnimationController _hintSlideController;
  late Animation<double> _sceneChangeFade;
  late Animation<double> _sceneChangeScale;
  late Animation<Offset> _sceneChangeSlide;
  // Guards the scene-change banner's forward→hold→reverse sequence against
  // restarting mid-animation. build() re-runs on every notifyListeners()
  // (e.g. each streamed chunk while a reply is still typing out), and
  // sceneJustChanged stays true for the whole ~3.6s show duration — without
  // this flag, every one of those rebuilds would call forward(from: 0)
  // again, endlessly restarting the fade instead of showing it once cleanly.
  bool _sceneChangeAnimationActive = false;
  late Animation<Offset> _hintSlideAnim;
  late Animation<double> _hintFadeAnim;
  bool _isHintOverlayVisible = false;
  bool _showScrollToBottom = false;
  int? _lastItemCount;
  bool _lastIsGenerating = false;
  double _lastBottomInset = 0.0;

  bool _hasShownSubscriptionPrompt = false;
  late final Razorpay _razorpay;
  String? _pendingSubscriptionId;
  double _pendingAmount = 0.0;
  String? _lastSentText;
  bool _useCoinsBypass = false;
  List<dynamic> _subscriptionPacks = [];

  Future<void> _loadSubscriptionPacks() async {
    try {
      final auth = context.read<AuthProvider>();
      final token = await auth.getValidAccessToken();
      if (token == null) return;
      final packs = await ApiService.getSubscriptionPacks(token);
      if (!mounted) return;
      setState(() {
        _subscriptionPacks = packs;
      });
    } catch (e) {
      debugPrint('Error loading subscription packs: $e');
    }
  }

  // ── Older-message pagination, scroll-position-preserving ────────────────
  // This list is a plain top-to-bottom ListView (not `reverse: true`), so
  // prepending older messages at index 0 grows storyItems.length by exactly
  // the same signal a genuinely NEW message arriving does — without the
  // tracking below, build()'s generic "item count grew -> scroll to bottom"
  // logic couldn't tell the two apart and yanked the view straight back
  // down to the newest message the instant older history finished loading,
  // which is what made pagination feel broken even though the fetch itself
  // worked. `_lastLoadingEarlier` lets build() detect the exact frame a
  // history load just finished so it can restore position instead.
  bool _lastLoadingEarlier = false;
  double? _extentBeforeEarlierLoad;

  // Shared by both entry points ("scroll near top" and the tappable "Load
  // earlier messages" row) so neither one can start a load without first
  // capturing the scroll extent to restore afterward.
  void _loadEarlierMessagesPreservingScroll(ChatProvider chat) {
    if (!chat.hasMoreHistory || chat.loadingEarlierMessages) return;
    _extentBeforeEarlierLoad =
        _scrollController.hasClients ? _scrollController.position.maxScrollExtent : null;
    chat.loadEarlierMessages();
  }

  void _scrollListener() {
    if (!_scrollController.hasClients) return;

    // Load earlier messages when scrolling near the top
    if (_scrollController.offset <= 100) {
      _loadEarlierMessagesPreservingScroll(Provider.of<ChatProvider>(context, listen: false));
    }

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
    _razorpay = Razorpay();
    _razorpay.on(Razorpay.EVENT_PAYMENT_SUCCESS, _handleSubscriptionPaymentSuccess);
    _razorpay.on(Razorpay.EVENT_PAYMENT_ERROR, _handleSubscriptionPaymentError);
    _scrollController.addListener(_scrollListener);
    _ffAnimController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1200),
    )..repeat();

    _sceneChangeController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 600),
    );
    _sceneChangeFade =
        CurvedAnimation(parent: _sceneChangeController, curve: Curves.easeInOut);
    // Scale + slide give the banner an actual entrance — a flat opacity
    // fade alone reads as "content just appeared," not as a deliberate
    // scene-change beat. easeOutBack gives it a tiny confident overshoot
    // (a soft "pop") on the way in instead of a linear grow.
    _sceneChangeScale = Tween<double>(begin: 0.86, end: 1.0).animate(
        CurvedAnimation(parent: _sceneChangeController, curve: Curves.easeOutBack));
    _sceneChangeSlide = Tween<Offset>(
      begin: const Offset(0, -0.18),
      end: Offset.zero,
    ).animate(CurvedAnimation(parent: _sceneChangeController, curve: Curves.easeOutCubic));

    _hintSlideController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 380),
    );
    _hintSlideAnim = Tween<Offset>(
      begin: const Offset(0, 1.0),
      end: Offset.zero,
    ).animate(CurvedAnimation(parent: _hintSlideController, curve: Curves.easeOutCubic));
    _hintFadeAnim = Tween<double>(begin: 0.0, end: 1.0).animate(
        CurvedAnimation(parent: _hintSlideController, curve: Curves.easeOut));
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadSubscriptionPacks());
  }

  @override
  void dispose() {
    _scrollController.removeListener(_scrollListener);
    _razorpay.clear();
    _inputController.dispose();
    _scrollController.dispose();
    _ffAnimController.dispose();
    _sceneChangeController.dispose();
    _hintSlideController.dispose();
    super.dispose();
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 350),
          curve: Curves.easeOut,
        );
      }
    });
  }

  void _send() {
    final chat = context.read<ChatProvider>();
    if (chat.isGenerating) return; // don't clear/drop the draft while a reply is still streaming
    if (chat.completionResult != 'active') return; // conversation has ended — input bar is disabled below too
    final text = _inputController.text.trim();
    if (text.isEmpty) return;
    _lastSentText = text;
    chat.sendMessage(text, useCoinsBypass: _useCoinsBypass);
    _inputController.clear();
    _scrollToBottom();
  }

  void _showHint(ChatProvider chat) {
    setState(() {
      _isHintOverlayVisible = true;
    });
    chat.requestHint(() {
      if (mounted) {
        _hintSlideController.forward(from: 0);
      }
    });
  }

  void _dismissHint(ChatProvider chat) {
    _hintSlideController.reverse().then((_) {
      if (mounted) {
        setState(() {
          _isHintOverlayVisible = false;
        });
      }
      chat.dismissHint();
    });
  }

  @override
  Widget build(BuildContext context) {
    final chatProvider = Provider.of<ChatProvider>(context);
    final story = chatProvider.currentStory;
    final isChallenge = story?.isChallenge ?? false;
    final isStoryMode = chatProvider.isStoryMode;
    final primaryChar = story?.character;
    final primaryAvatarUrl = primaryChar?.avatarUrl;
    // The chat header represents the STORY, not whichever character happens
    // to be primary — a multi-character story isn't "about" one NPC's face
    // any more than it's "about" one NPC's name (see the title Text below).
    // Square cover is the asset made for exactly this small-card use case;
    // landscape cover is the fallback for stories without one uploaded yet.
    final headerImageUrl = story?.squareCoverUrl ?? story?.coverUrl;

    // Auto-scroll on new messages or when generation starts
    final currentCount = chatProvider.storyItems.length;
    final isGen = chatProvider.isGenerating;
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    
    if (bottomInset > 0 && bottomInset != _lastBottomInset) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_scrollController.hasClients) {
          _scrollController.jumpTo(_scrollController.position.maxScrollExtent);
        }
      });
    }
    _lastBottomInset = bottomInset;

    // Checked BEFORE the generic "item count grew -> scroll to bottom"
    // logic below — an older-messages load finishing also grows
    // currentCount (storyItems.length), and without this check it would be
    // indistinguishable from a new message arriving, undoing the whole
    // point of pagination by yanking the view back to the newest message
    // the moment older history loads.
    final earlierLoadJustFinished = _lastLoadingEarlier && !chatProvider.loadingEarlierMessages;
    _lastLoadingEarlier = chatProvider.loadingEarlierMessages;

    if (earlierLoadJustFinished) {
      _lastItemCount = currentCount; // absorb the growth — not a "new message" signal
      final capturedExtent = _extentBeforeEarlierLoad;
      _extentBeforeEarlierLoad = null;
      if (capturedExtent != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!_scrollController.hasClients) return;
          // maxScrollExtent grew by exactly the height of the older
          // messages that just got prepended (nothing else changed) —
          // shifting the offset by that same delta keeps whatever the
          // player was looking at fixed in place instead of visually
          // jumping when new content appears above it.
          final newExtent = _scrollController.position.maxScrollExtent;
          final delta = newExtent - capturedExtent;
          if (delta > 0) {
            _scrollController.jumpTo(_scrollController.offset + delta);
          }
        });
      }
    } else if (_lastItemCount == null) {
      _lastItemCount = currentCount;
      _lastIsGenerating = isGen;
      _scrollToBottom();
    } else if (currentCount > _lastItemCount! || (isGen && !_lastIsGenerating)) {
      _lastItemCount = currentCount;
      _lastIsGenerating = isGen;
      _scrollToBottom();
    } else if (!isGen && _lastIsGenerating) {
      _lastIsGenerating = false;
    }

    WidgetsBinding.instance.addPostFrameCallback((_) {

      // Animate scene change banner — guarded so it plays through once per
      // transition instead of restarting on every rebuild while it's showing.
      if (chatProvider.sceneJustChanged && !_sceneChangeAnimationActive) {
        _sceneChangeAnimationActive = true;
        _sceneChangeController.forward(from: 0).then((_) {
          Future.delayed(const Duration(seconds: 3), () {
            if (mounted) {
              _sceneChangeController.reverse().then((_) {
                chatProvider.clearSceneChange();
                _sceneChangeAnimationActive = false;
              });
            }
          });
        });
      }

      // Challenge resolved — hand off to the win/lose screen.
      if (chatProvider.justCompleted && isChallenge) {
        chatProvider.clearCompletion();
        Future.delayed(const Duration(milliseconds: 500), () {
          if (mounted) {
            Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => ChallengeResultScreen(
                  story: story!,
                  didWin: chatProvider.completionResult == 'win',
                  finalScore: chatProvider.progressValue,
                ),
              ),
            );
          }
        });
      }

      // Story mode reached its authored ending scene — same acknowledgement
      // beat Challenges already got, just without win/lose/score framing.
      // Previously a story-mode completion set the same justCompleted flag
      // but nothing on this screen ever reacted to it since this branch was
      // gated to isChallenge only — the conversation would just silently
      // stop being able to take new messages with no explanation to the
      // player.
      if (chatProvider.justCompleted && !isChallenge) {
        chatProvider.clearCompletion();
        Future.delayed(const Duration(milliseconds: 500), () {
          if (mounted) {
            Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => StoryCompleteScreen(story: story!),
              ),
            );
          }
        });
      }

      // Check daily limit exhausted error
      if (chatProvider.errorMessage != null &&
          chatProvider.errorMessage!.toUpperCase().contains('LIMIT_EXHAUSTED')) {
        final errorMsg = chatProvider.errorMessage!;
        chatProvider.clearErrorMessage();
        _showLimitExhaustedSheet(context, chatProvider, errorMsg);
      }

      // Check insufficient coins error
      if (chatProvider.errorMessage != null &&
          (chatProvider.errorMessage!.toLowerCase().contains('insufficient coins') ||
           chatProvider.errorMessage!.toLowerCase().contains('not enough coins'))) {
        final errorMsg = chatProvider.errorMessage!;
        chatProvider.clearErrorMessage();
        
        final auth = Provider.of<AuthProvider>(context, listen: false);
        if (auth.user != null && auth.user!.subscriptionStatus != 'inactive') {
          _showRechargeCoinsSheet(context);
        } else {
          _showSubscriptionMandateSheet(context);
        }
      }

      // Check mandate subscription prompt for free users
      final auth = Provider.of<AuthProvider>(context, listen: false);
      if (auth.user != null &&
          auth.user!.subscriptionStatus == 'inactive' &&
          chatProvider.messages.length >= 3 &&
          !_hasShownSubscriptionPrompt) {
        _hasShownSubscriptionPrompt = true;
        _showSubscriptionMandateSheet(context);
      }
    });

    return Scaffold(
      backgroundColor: AppTheme.background,
      resizeToAvoidBottomInset: true,
      body: Stack(
        children: [
          // Background atmosphere gradient
          if (isStoryMode)
            Positioned.fill(
              child: Container(
                decoration: const BoxDecoration(
                  // True-black atmosphere with a barely-there lift in the
                  // middle so the feed doesn't read as a flat void — no hue
                  // shift, just a luminance breathing room.
                  gradient: LinearGradient(
                    colors: [
                      AppTheme.background,
                      Color(0xFF0A0A0A),
                      AppTheme.background,
                    ],
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                  ),
                ),
              ),
            ),

          // Custom Chat Background Image with 0.18 opacity
          if (chatProvider.chatBackgroundImageUrl != null && chatProvider.chatBackgroundImageUrl!.isNotEmpty)
            Positioned.fill(
              child: Opacity(
                opacity: 0.18,
                child: CachedNetworkImage(
                  imageUrl: chatProvider.chatBackgroundImageUrl!,
                  fit: BoxFit.cover,
                  errorWidget: (context, url, error) => const SizedBox.shrink(),
                ),
              ),
            ),

          Column(
            children: [
              // ── App Bar ──────────────────────────────────────────────────
              _buildAppBar(context, chatProvider, story, primaryChar, headerImageUrl, isChallenge),

              // ── Challenge Progress Bar ───────────────────────────────────
              if (isChallenge) _buildChallengeProgressBar(chatProvider),

              // ── Story Variable Bar (Story Mode) ──────────────────────────
              if (isStoryMode && chatProvider.displayVariables.isNotEmpty)
                _buildVariableBar(chatProvider),

              // ── Story Completed Banner (Story Mode) ──────────────────────
              // Persistent — unlike the error banner, this stays up for as
              // long as the conversation is over, whether the player just
              // finished it or reopened an old completed one from the
              // catalog. This is the "always know the current status"
              // signal distinct from a transient error/retry state.
              if (isStoryMode && !isChallenge && chatProvider.completionResult != 'active')
                _buildCompletedBanner(chatProvider),

              // ── Current Scene Strip (Story Mode) ──────────────────────────
              // Leads with the scene NAME, bold and in the brand color, so
              // the player always has an immediate, unambiguous answer to
              // "which scene am I in right now" — the app bar subtitle shows
              // the same name but small and gets replaced by "Story
              // progressing..." while a reply streams, so it isn't reliable
              // on its own. The scene's Objective (what they're meant to be
              // doing in it) renders underneath as secondary detail.
              if (isStoryMode &&
                  !isChallenge &&
                  chatProvider.currentScene.trim().isNotEmpty)
                _buildObjectiveStrip(chatProvider),

              // ── Scene Change Banner ──────────────────────────────────────
              // Slide (from slightly above) + scale (small overshoot "pop")
              // + fade, all driven off the one controller — a genuinely
              // different, more cinematic entrance than a flat opacity fade,
              // while still being three cheap Transform-level animations
              // (no shaders/particles) so it stays light on Flutter Web.
              SlideTransition(
                position: _sceneChangeSlide,
                child: ScaleTransition(
                  scale: _sceneChangeScale,
                  child: FadeTransition(
                    opacity: _sceneChangeFade,
                    child: _buildSceneChangeBanner(chatProvider),
                  ),
                ),
              ),

              // ── Messages List ─────────────────────────────────────────────
              Expanded(
                child: ListView.builder(
                  controller: _scrollController,
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  itemCount: _computeItemCount(chatProvider, story, isStoryMode),
                  itemBuilder: (context, index) {
                    return _buildListItem(context, index, chatProvider, story,
                        isChallenge, isStoryMode, primaryAvatarUrl);
                  },
                ),
              ),
              // ── Choices/Options inline chips (Story Mode) ──────────────────
              if (isStoryMode &&
                  chatProvider.pendingChoices.isNotEmpty &&
                  chatProvider.completionResult == 'active' &&
                  !chatProvider.isGenerating)
                _buildChoiceChips(chatProvider),

              // ── Bottom Action Bar ─────────────────────────────────────────
              _buildBottomBar(context, chatProvider, isChallenge),
            ],
          ),

          // ── Scroll to Bottom Button ──────────────────────────────────────
          if (_showScrollToBottom)
            Positioned(
              right: 16,
              bottom: 86 + MediaQuery.of(context).viewInsets.bottom + 
                  (isStoryMode && chatProvider.pendingChoices.isNotEmpty && chatProvider.completionResult == 'active' && !chatProvider.isGenerating ? 44 : 0),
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

          // ── Hint Overlay (floating, not inline) ───────────────────────────
          if (_isHintOverlayVisible)
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: _buildHintOverlay(chatProvider),
            ),

          // ── Error Banner — a failed turn (LLM error, network hiccup, etc.)
          // must never fail silently. Without this the screen just sits
          // empty with no explanation, which is exactly what looked like
          // "the initial message doesn't appear." ──────────────────────────
          if (chatProvider.errorMessage != null)
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: (chatProvider.errorMessage!.toLowerCase().contains('insufficient coins') ||
                      chatProvider.errorMessage!.toLowerCase().contains('not enough coins'))
                  ? _buildInsufficientCoinsCard(context, chatProvider)
                  : _buildErrorBanner(context, chatProvider),
            ),
        ],
      ),
    );
  }

  // ── Error Banner ─────────────────────────────────────────────────────────

  Widget _buildErrorBanner(BuildContext context, ChatProvider chat) {
    // If the error is specifically "this story has concluded" (whether the
    // player just finished it or is revisiting an old completed
    // conversation), Retry/Regenerate can never help — the server will
    // reject every turn the same way. Offer Restart Story instead, which is
    // the only action that actually gets them unstuck.
    final hasEnded = chat.completionResult != 'active';
    return SafeArea(
      child: Container(
        margin: const EdgeInsets.all(12),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: AppTheme.surfaceElevated,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: AppTheme.danger.withOpacity(0.4)),
          boxShadow: [
            BoxShadow(color: Colors.black.withOpacity(0.4), blurRadius: 16, offset: const Offset(0, 4)),
          ],
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Icon(Icons.error_outline_rounded, color: AppTheme.danger, size: 20),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    hasEnded ? 'This story has ended' : 'Something went wrong',
                    style: const TextStyle(color: AppTheme.textHigh, fontSize: 13, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    chat.errorMessage ?? '',
                    style: const TextStyle(color: AppTheme.textMuted, fontSize: 12, height: 1.3),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      GestureDetector(
                        onTap: () {
                          chat.clearError();
                          if (hasEnded) {
                            chat.restartStory();
                          } else if (chat.conversationId != null) {
                            chat.regenerate();
                          } else {
                            chat.retryConnection();
                          }
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                          decoration: BoxDecoration(
                            color: AppTheme.primary,
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: Text(hasEnded ? 'Restart Story' : 'Retry',
                              style: const TextStyle(color: Colors.black, fontSize: 12, fontWeight: FontWeight.bold)),
                        ),
                      ),
                      const SizedBox(width: 10),
                      GestureDetector(
                        onTap: () => chat.clearError(),
                        child: const Text('Dismiss',
                            style: TextStyle(color: AppTheme.textMuted, fontSize: 12, fontWeight: FontWeight.w600)),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildInsufficientCoinsCard(BuildContext context, ChatProvider chat) {
    return SafeArea(
      child: Container(
        margin: const EdgeInsets.all(12),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: const Color(0xFF14130E), // deep premium dark gold surface
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppTheme.primary.withOpacity(0.35), width: 1.5),
          boxShadow: [
            BoxShadow(color: Colors.black.withOpacity(0.55), blurRadius: 20, offset: const Offset(0, 6)),
          ],
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            const GlowCoin(size: 42),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text(
                    'Your balance is low',
                    style: TextStyle(color: Colors.white, fontSize: 13.5, fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    chat.errorMessage ?? 'Insufficient coins.',
                    style: const TextStyle(color: AppTheme.textMuted, fontSize: 11.5, height: 1.3),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 14),
            Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                GestureDetector(
                  onTap: () {
                    chat.clearError();
                    Navigator.push(context, fastRoute(const CoinStoreScreen(isStandalone: true)));
                  },
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                    decoration: BoxDecoration(
                      gradient: AppTheme.goldGradient,
                      borderRadius: BorderRadius.circular(20),
                      boxShadow: [
                        BoxShadow(color: AppTheme.primary.withOpacity(0.25), blurRadius: 8, offset: const Offset(0, 2)),
                      ],
                    ),
                    child: const Text(
                      'Recharge Now',
                      style: TextStyle(color: Colors.black, fontSize: 11.5, fontWeight: FontWeight.w800),
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                GestureDetector(
                  onTap: () => chat.clearError(),
                  child: const Padding(
                    padding: EdgeInsets.symmetric(vertical: 2),
                    child: Text(
                      'Dismiss',
                      style: TextStyle(color: AppTheme.textMuted, fontSize: 11, fontWeight: FontWeight.w600),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  // ── App Bar ──────────────────────────────────────────────────────────────────

  Widget _buildAppBar(BuildContext context, ChatProvider chat, story, primaryChar,
      String? headerImageUrl, bool isChallenge) {
    return ClipRect(
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
        child: Container(
          padding: EdgeInsets.only(
            top: MediaQuery.of(context).padding.top + 6,
            bottom: 10,
            left: 4,
            right: 12,
          ),
          decoration: BoxDecoration(
            color: AppTheme.surface.withOpacity(0.15),
            border: Border(bottom: BorderSide(color: Colors.white.withOpacity(0.06))),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withOpacity(0.25),
                blurRadius: 12,
                offset: const Offset(0, 2),
              ),
            ],
          ),
          child: Row(
        children: [
          // Back button
          IconButton(
            icon: const Icon(Icons.arrow_back_ios_new_rounded,
                color: AppTheme.textHigh, size: 18),
            onPressed: () => Navigator.pop(context),
          ),

          // Story cover thumbnail (square cover, falling back to landscape
          // cover) with online ring — represents the STORY, not one NPC.
          Expanded(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () {
                if (story != null) {
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => StoryDetailScreen(story: story),
                    ),
                  );
                }
              },
              child: Row(
                children: [
                  // Story cover thumbnail (square cover, falling back to landscape
                  // cover) with online ring — represents the STORY, not one NPC.
                  Stack(
                    children: [
                      Container(
                        width: 40,
                        height: 40,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          gradient: const LinearGradient(
                            colors: [AppTheme.primary, AppTheme.secondary],
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                          ),
                        ),
                        padding: const EdgeInsets.all(1.5),
                        child: ClipOval(
                          child: CachedNetworkImage(
                            imageUrl: headerImageUrl ??
                                'https://images.unsplash.com/photo-1573496359142-b8d87734a5a2?w=400&q=80',
                            fit: BoxFit.cover,
                            fadeInDuration: const Duration(milliseconds: 150),
                            placeholder: (_, __) => Container(color: AppTheme.surface),
                            errorWidget: (_, __, ___) => Container(
                              color: AppTheme.surface,
                              child: const Icon(Icons.auto_stories_rounded,
                                  color: AppTheme.primary, size: 20),
                            ),
                          ),
                        ),
                      ),
                      // Online indicator
                      Positioned(
                        right: 1,
                        bottom: 1,
                        child: Container(
                          width: 10,
                          height: 10,
                          decoration: BoxDecoration(
                            color: chat.isGenerating ? AppTheme.primary : AppTheme.success,
                            shape: BoxShape.circle,
                            border: Border.all(color: AppTheme.surface, width: 1.5),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(width: 10),

                  // Story title + status
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          story?.title ?? primaryChar?.name ?? 'Story',
                          style: const TextStyle(
                            color: AppTheme.textHigh,
                            fontSize: 15,
                            fontWeight: FontWeight.bold,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                        Text(
                          chat.isGenerating
                              ? 'Story progressing...'
                              : isChallenge
                                  ? '🎯 Challenge · ${chat.messagesRemaining} turns left'
                                  : chat.currentScene.isNotEmpty
                                      ? '📍 ${chat.currentScene}'
                                      : '✨ Story · Online',
                          // The header subtitle must stay compact — a single
                          // line, truncated with "…" — never wrapping to a
                          // second line and pushing the header taller. This
                          // is distinct from the initial story message in
                          // the chat feed itself, which must always show its
                          // full text; only this header line is capped.
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(color: AppTheme.textMuted, fontSize: 11),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),

          // More options
          PopupMenuButton<String>(
            icon: const Icon(Icons.more_vert_rounded, color: AppTheme.textMuted, size: 20),
            color: AppTheme.surfaceElevated,
            surfaceTintColor: Colors.transparent,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
            onSelected: (value) {
              if (value == 'reset') _confirmResetStory(context, chat);
              if (value == 'share' && story != null) {
                Share.share(buildStoryShareText(story));
              }
            },
            itemBuilder: (context) => [
              if (story != null)
                PopupMenuItem(
                  value: 'share',
                  child: Row(
                    children: [
                      Icon(Icons.ios_share_rounded, color: AppTheme.primary, size: 18),
                      const SizedBox(width: 10),
                      const Text('Share Story', style: TextStyle(color: AppTheme.textHigh, fontSize: 13.5, fontWeight: FontWeight.w600)),
                    ],
                  ),
                ),
              PopupMenuItem(
                value: 'reset',
                child: Row(
                  children: [
                    Icon(Icons.restart_alt_rounded, color: AppTheme.danger.withOpacity(0.85), size: 18),
                    const SizedBox(width: 10),
                    const Text('Reset Story', style: TextStyle(color: AppTheme.textHigh, fontSize: 13.5, fontWeight: FontWeight.w600)),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    ),
        ),
      );
  }

  // ── Reset Story ──────────────────────────────────────────────────────────
  // Deletes this player's conversation for THIS story only (restartStory()
  // → restart_conversation socket event → chat.gateway.ts deletes the
  // existing conversation row scoped to {user_id, story_id}, which cascades
  // to that conversation's messages/memory facts via their FK, then
  // immediately re-joins to create a brand new conversation at scene 1 with
  // initial variable values — exactly "as if playing for the first time").
  // Scoped to this one (user, story) pair only — every other user and every
  // other story is untouched.
  void _confirmResetStory(BuildContext context, ChatProvider chat) {
    showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: AppTheme.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: const Text('Reset Story?', style: TextStyle(color: AppTheme.textHigh, fontWeight: FontWeight.w800)),
        content: const Text(
          'This deletes your entire chat history for this story and restarts it from the very beginning — scene, progress, and stats all reset. This cannot be undone.',
          style: TextStyle(color: AppTheme.textMuted, fontSize: 13.5),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel', style: TextStyle(color: AppTheme.textMuted)),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Reset', style: TextStyle(color: AppTheme.danger, fontWeight: FontWeight.w700)),
          ),
        ],
      ),
    ).then((confirmed) {
      if (confirmed == true) chat.restartStory();
    });
  }

  // ── Challenge Progress Bar ────────────────────────────────────────────────────

  Widget _buildChallengeProgressBar(ChatProvider chat) {
    final fraction = (chat.progressValue / chat.winThreshold).clamp(0.0, 1.0);
    final isNeg = chat.progressValue < 0;
    final barColor = isNeg ? AppTheme.danger : AppTheme.primary;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      color: AppTheme.surface.withOpacity(0.6),
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                chat.metricLabel.toUpperCase(),
                style: const TextStyle(
                    color: AppTheme.textMuted,
                    fontSize: 10,
                    fontWeight: FontWeight.bold,
                    letterSpacing: 1.2),
              ),
              Text(
                '${chat.progressValue}/${chat.winThreshold}',
                style: TextStyle(
                    color: barColor, fontSize: 12, fontWeight: FontWeight.bold),
              ),
            ],
          ),
          const SizedBox(height: 6),
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: LinearProgressIndicator(
              value: fraction,
              backgroundColor: Colors.white.withOpacity(0.08),
              valueColor: AlwaysStoppedAnimation<Color>(barColor),
              minHeight: 5,
            ),
          ),
        ],
      ),
    );
  }

  // ── Story Variable Bar ────────────────────────────────────────────────────────

  Widget _buildVariableBar(ChatProvider chat) {
    final vars = chat.displayVariables;
    return Container(
      height: 44,
      color: AppTheme.surface.withOpacity(0.5),
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        itemCount: vars.length,
        separatorBuilder: (_, __) => const SizedBox(width: 8),
        itemBuilder: (_, i) {
          final v = vars[i];
          final val = chat.getVariableValue(v.name);
          final progress = chat.getVariableProgress(v.name);

          return Container(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            decoration: BoxDecoration(
              color: AppTheme.surface,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: Colors.white.withOpacity(0.09)),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(v.label,
                    style: const TextStyle(
                        color: AppTheme.textMuted,
                        fontSize: 11,
                        fontWeight: FontWeight.w600)),
                const SizedBox(width: 6),
                SizedBox(
                  width: 36,
                  height: 4,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(2),
                    child: LinearProgressIndicator(
                      value: progress.clamp(0.0, 1.0),
                      backgroundColor: Colors.white.withOpacity(0.1),
                      valueColor:
                          const AlwaysStoppedAnimation<Color>(AppTheme.primary),
                    ),
                  ),
                ),
                const SizedBox(width: 4),
                Text('$val',
                    style: const TextStyle(
                        color: AppTheme.primary,
                        fontSize: 10,
                        fontWeight: FontWeight.bold)),
              ],
            ),
          );
        },
      ),
    );
  }

  // ── Story Completed Banner ──────────────────────────────────────────────────────

  Widget _buildCompletedBanner(ChatProvider chat) {
    String label;
    IconData icon;
    switch (chat.completionResult) {
      case 'win':
        label = '🏆 You Won This Story';
        icon = Icons.emoji_events_rounded;
        break;
      case 'lose':
        label = 'Story Ended';
        icon = Icons.flag_circle_rounded;
        break;
      default:
        label = 'Story Completed';
        icon = Icons.flag_circle_rounded;
    }
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      color: AppTheme.primary.withOpacity(0.12),
      child: Row(
        children: [
          Icon(icon, color: AppTheme.primary, size: 16),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              label,
              style: const TextStyle(color: AppTheme.textHigh, fontSize: 12.5, fontWeight: FontWeight.w800),
            ),
          ),
          GestureDetector(
            onTap: () => chat.restartStory(),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                color: AppTheme.primary,
                borderRadius: BorderRadius.circular(16),
              ),
              child: const Text('Restart',
                  style: TextStyle(color: Colors.black, fontSize: 11, fontWeight: FontWeight.w800)),
            ),
          ),
        ],
      ),
    );
  }

  // ── Current Scene Objective Strip ───────────────────────────────────────────────

  Widget _buildObjectiveStrip(ChatProvider chat) {
    final sceneName = chat.currentScene.trim();

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
      color: AppTheme.surface.withOpacity(0.3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          const Icon(Icons.explore_rounded, color: AppTheme.primary, size: 14),
          const SizedBox(width: 7),
          Expanded(
            child: Text(
              sceneName,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: AppTheme.primary,
                fontSize: 12.5,
                fontWeight: FontWeight.bold,
                letterSpacing: 0.1,
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ── Scene Change Banner ────────────────────────────────────────────────────────

  Widget _buildSceneChangeBanner(ChatProvider chat) {
    if (!chat.sceneJustChanged) return const SizedBox.shrink();
    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: Container(
        width: double.infinity,
        margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: [
              AppTheme.primary.withOpacity(0.15),
              AppTheme.primary.withOpacity(0.05),
            ],
          ),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: AppTheme.primary.withOpacity(0.3)),
        ),
        child: Stack(
          children: [
            // A single light streak sweeping left-to-right once as the
            // banner enters — the "cinematic" cue the flat fade was
            // missing, driven off the SAME controller (no extra ticker) so
            // it costs nothing beyond a Transform.translate.
            Positioned.fill(
              child: AnimatedBuilder(
                animation: _sceneChangeController,
                builder: (context, _) {
                  final t = _sceneChangeController.value;
                  return FractionalTranslation(
                    translation: Offset(-1.6 + (t * 3.2), 0),
                    child: Container(
                      width: 60,
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.centerLeft,
                          end: Alignment.centerRight,
                          colors: [
                            AppTheme.primary.withOpacity(0.0),
                            AppTheme.primary.withOpacity(0.18),
                            AppTheme.primary.withOpacity(0.0),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Icon(Icons.movie_filter_rounded, color: AppTheme.primary, size: 18),
                  const SizedBox(width: 10),
                  // Two-line layout so the notification reads as an actual event
                  // ("Scene Updated" — something just happened) rather than a quiet
                  // label. The scene name underneath still answers "which scene,"
                  // the same info the single-line version carried, just no longer
                  // the only thing on screen.
                  Flexible(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        const Text(
                          'Scene Updated',
                          style: TextStyle(
                              color: AppTheme.primary,
                              fontSize: 13,
                              fontWeight: FontWeight.bold,
                              letterSpacing: 0.3),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          chat.newSceneName ?? chat.currentScene,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                              color: AppTheme.primary.withOpacity(0.85),
                              fontSize: 11,
                              fontWeight: FontWeight.w500),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ── List Item Builder ──────────────────────────────────────────────────────────

  // Both story mode and challenge mode render through the same grouped-turn
  // feed now — one card per AI turn either way. Challenges just add the
  // points HUD and score chips on top of the same widgets, instead of
  // falling back to a separate plain-bubble rendering path.
  // The intro/Play-Guide card (role, objective, cost) is only useful before
  // the player has actually started playing — once they've sent a message
  // it's just clutter sitting above the live conversation, so it disappears
  // automatically the moment the first player message exists.
  bool _showIntroCard(ChatProvider chat) => true;

  int _computeItemCount(ChatProvider chat, story, bool isStoryMode) {
    int count = 0;
    if (chat.hasMoreHistory) count += 1; // "Load earlier messages" row
    count += 1; // AI label
    if (story != null && _showIntroCard(chat)) count += 1; // Intro card
    count += chat.storyItems.length;
    if (chat.isGenerating) count += 1;
    if (chat.messages.isNotEmpty && !chat.isGenerating) count += 1; // Action bar
    return count;
  }

  Widget _buildListItem(BuildContext context, int index, ChatProvider chat, story,
      bool isChallenge, bool isStoryMode, String? avatarUrl) {
    int offset = 0;

    // Item -1 (conceptually): "Load earlier messages" — only when the
    // server told us there's more history than the initial page it sent.
    // Long-running conversations no longer ship their entire history on
    // every reopen; older turns are fetched on demand from here.
    if (chat.hasMoreHistory && index == offset) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: chat.loadingEarlierMessages
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2, color: AppTheme.primary),
                )
              : GestureDetector(
                  onTap: () => _loadEarlierMessagesPreservingScroll(chat),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                    decoration: BoxDecoration(
                      color: AppTheme.surface,
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: Colors.white.withOpacity(0.1)),
                    ),
                    child: const Text('Load earlier messages',
                        style: TextStyle(color: AppTheme.textMuted, fontSize: 12, fontWeight: FontWeight.w600)),
                  ),
                ),
        ),
      );
    }
    if (chat.hasMoreHistory) offset++;

    // Item 0: AI label
    if (index == offset) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 12),
        child: Center(
          child: Text('Powered by Kirdaar',
              style: TextStyle(color: AppTheme.textMuted, fontSize: 11)),
        ),
      );
    }
    offset++;

    // Item 1: Intro card (only before the player's first message)
    final showIntro = story != null && _showIntroCard(chat);
    if (index == offset && showIntro) {
      return _buildIntroCard(story, isChallenge);
    }
    if (showIntro) offset++;

    // Messages — one grouped card per AI turn, one bubble per player message.
    final itemCount = chat.storyItems.length;
    if (index < offset + itemCount) {
      final i = index - offset;
      return StoryMessageBubble(
        item: chat.storyItems[i],
        isChallenge: isChallenge,
        primaryAvatarUrl: avatarUrl,
        metricLabel: chat.metricLabel,
      );
    }
    offset += itemCount;

    // Typing indicator
    if (chat.isGenerating && index == offset) {
      return StoryTypingIndicator(
        characterName: story?.character?.name,
        avatarUrl: avatarUrl,
        streamingText: chat.currentStreamingText,
        isChallenge: isChallenge,
        metricLabel: chat.metricLabel,
      );
    }
    if (chat.isGenerating) offset++;

    // Action bar
    if (index == offset) {
      return _buildActionBar(chat);
    }

    return const SizedBox.shrink();
  }

  Widget _buildIntroCard(story, bool isChallenge) {
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            AppTheme.primary.withOpacity(0.08),
            AppTheme.surface.withOpacity(0.6),
          ],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppTheme.primary.withOpacity(0.15)),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Header strip
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              decoration: BoxDecoration(
                color: AppTheme.primary.withOpacity(0.08),
                border: Border(
                    bottom: BorderSide(color: AppTheme.primary.withOpacity(0.12))),
              ),
              child: Row(
                children: [
                  Icon(
                    isChallenge ? Icons.military_tech_rounded : Icons.auto_stories_rounded,
                    color: AppTheme.primary,
                    size: 16,
                  ),
                  const SizedBox(width: 8),
                  Text(
                    isChallenge ? 'Mission Brief' : 'Story Begins',
                    style: const TextStyle(
                        color: AppTheme.primary,
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                        letterSpacing: 0.5),
                  ),
                ],
              ),
            ),
            // Body
            Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    story.about ?? 'Step into the scene and respond naturally.',
                    // Full text, no line cap — this was previously clamped to
                    // a single ellipsized line to keep the intro card short,
                    // but that meant the Story Begins card never actually
                    // showed the complete pitch, which read as "the story
                    // intro is cut off / disappearing." The header subtitle
                    // above (a few pixels up, in the app bar) is the
                    // deliberately-single-line compact version for glancing
                    // at while scrolled down — this card is the one place
                    // that's supposed to show the whole thing.
                    style: const TextStyle(
                        color: AppTheme.narrationText, fontSize: 13, height: 1.55),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      // The story no longer authors a fixed "Your Role Name"
                      // — the player's own account name is always the role,
                      // read live from AuthProvider rather than a per-story
                      // field, so it's automatically correct for whoever is
                      // actually playing.
                      Builder(builder: (_) {
                        final playerName =
                            Provider.of<AuthProvider>(context, listen: false).user?.displayName;
                        if (playerName == null || playerName.trim().isEmpty) return const SizedBox.shrink();
                        return Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                              decoration: BoxDecoration(
                                color: Colors.white.withOpacity(0.05),
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(color: Colors.white.withOpacity(0.1)),
                              ),
                              child: Text(
                                '👤 $playerName',
                                style: const TextStyle(
                                    color: AppTheme.textMuted, fontSize: 11),
                              ),
                            ),
                            const Spacer(),
                          ],
                        );
                      }),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                        decoration: BoxDecoration(
                          color: AppTheme.primary.withOpacity(0.12),
                          borderRadius: BorderRadius.circular(10),
                          border:
                              Border.all(color: AppTheme.primary.withOpacity(0.25)),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.monetization_on,
                                color: AppTheme.primary, size: 12),
                            const SizedBox(width: 4),
                            Text(
                              '${story.costPerMessage}/msg',
                              style: const TextStyle(
                                  color: AppTheme.primary,
                                  fontSize: 11,
                                  fontWeight: FontWeight.bold),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ── "Option to Choose" reply chips — Kavana's branching-choice pattern ──────

  Widget _buildChoiceChips(ChatProvider chat) {
    return Container(
      height: 48,
      margin: const EdgeInsets.only(bottom: 6),
      child: ListView.builder(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        itemCount: chat.pendingChoices.length,
        itemBuilder: (context, index) {
          final choice = chat.pendingChoices[index];
          return Padding(
            padding: const EdgeInsets.only(right: 8),
            child: Center(
              child: GestureDetector(
                onTap: () {
                  chat.selectChoice(choice);
                  _scrollToBottom();
                },
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                  decoration: BoxDecoration(
                    color: AppTheme.surfaceElevated,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: AppTheme.primary.withOpacity(0.4)),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withOpacity(0.12),
                        blurRadius: 4,
                        offset: const Offset(0, 2),
                      ),
                    ],
                  ),
                  child: Text(
                    choice.text,
                    style: const TextStyle(
                      color: AppTheme.primary,
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildActionBar(ChatProvider chat) {
    // Locked while a turn is already in flight OR the spam-prevention guard
    // is active — either way, tapping Fast Forward or Retry right now would
    // just be rejected server-side, so disabling here (visually dimmed, no
    // tap) is the "feels like an intentional product feature, not a system
    // failure" version of that instead of a silent no-op or a raw error.
    final locked = chat.isGenerating || chat.isSpamLocked;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
      child: Row(
        children: [
          _ActionButton(
            icon: Icons.fast_forward_rounded,
            label: 'Fast Forward',
            color: AppTheme.primary,
            onTap: locked ? null : () => chat.fastForward(useCoinsBypass: _useCoinsBypass),
          ),
          const SizedBox(width: 8),
          _ActionButton(
            icon: Icons.refresh_rounded,
            label: 'Retry',
            color: AppTheme.textMuted,
            onTap: locked ? null : () => chat.regenerate(),
          ),
        ],
      ),
    );
  }

  // ── Hint Overlay — Floating bottom sheet, NOT inline ────────────────────────────

  Widget _buildHintOverlay(ChatProvider chat) {
    // Since Choices/Options are now rendered inline as scrollable chips,
    // this floating overlay is strictly dedicated to dynamic Hints.
    const hasChoices = false;
    return SlideTransition(
      position: _hintSlideAnim,
      child: FadeTransition(
        opacity: _hintFadeAnim,
        child: GestureDetector(
          // Swipe down to dismiss
          onVerticalDragEnd: (details) {
            if (details.primaryVelocity != null && details.primaryVelocity! > 200) {
              _dismissHint(chat);
            }
          },
          child: Container(
            margin: EdgeInsets.only(
              left: 12,
              right: 12,
              bottom: MediaQuery.of(context).padding.bottom +
                  kToolbarHeight +
                  16,
            ),
            decoration: BoxDecoration(
              color: AppTheme.surfaceElevated,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: AppTheme.primary.withOpacity(0.45), width: 1.5),
              boxShadow: [
                BoxShadow(
                  color: AppTheme.primary.withOpacity(0.12),
                  blurRadius: 24,
                  spreadRadius: 2,
                ),
                BoxShadow(
                  color: Colors.black.withOpacity(0.6),
                  blurRadius: 16,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // Handle bar
                Container(
                  margin: const EdgeInsets.only(top: 10),
                  width: 36,
                  height: 3,
                  decoration: BoxDecoration(
                    color: AppTheme.primary.withOpacity(0.4),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Header
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 8, vertical: 4),
                            decoration: BoxDecoration(
                              color: AppTheme.primary.withOpacity(0.15),
                              borderRadius: BorderRadius.circular(8),
                              border:
                                  Border.all(color: AppTheme.primary.withOpacity(0.35)),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(hasChoices ? Icons.toc_rounded : Icons.lightbulb_rounded,
                                    color: AppTheme.primary, size: 12),
                                const SizedBox(width: 5),
                                Text(
                                  hasChoices ? 'OPTIONS' : 'HINT',
                                  style: const TextStyle(
                                    color: AppTheme.primary,
                                    fontSize: 10,
                                    fontWeight: FontWeight.w900,
                                    letterSpacing: 1.2,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const Spacer(),
                          IconButton(
                            icon: const Icon(Icons.close_rounded,
                                color: Colors.white38, size: 18),
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints(),
                            onPressed: () => _dismissHint(chat),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        hasChoices ? 'Select an option to continue' : 'Story hints & suggestions (for guidance only):',
                        style: const TextStyle(color: Colors.white38, fontSize: 11),
                      ),
                      const SizedBox(height: 10),
                      // Guidance options / hints
                      Column(
                        children: hasChoices
                            ? chat.pendingChoices.map((choice) {
                                return Padding(
                                  padding: const EdgeInsets.only(bottom: 8),
                                  child: PressableScale(
                                    pressedScale: 0.97,
                                    onTap: () {
                                      _dismissHint(chat);
                                      chat.selectChoice(choice);
                                      _scrollToBottom();
                                    },
                                    child: Container(
                                      width: double.infinity,
                                      padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 14),
                                      decoration: BoxDecoration(
                                        color: Colors.white.withOpacity(0.05),
                                        borderRadius: BorderRadius.circular(12),
                                        border: Border.all(color: AppTheme.primary.withOpacity(0.25)),
                                      ),
                                      child: Text(
                                        choice.text,
                                        style: const TextStyle(color: Colors.white, fontSize: 13, height: 1.4),
                                      ),
                                    ),
                                  ),
                                );
                              }).toList()
                            : chat.activeHints.map((hint) {
                                return Padding(
                                  padding: const EdgeInsets.only(bottom: 8),
                                  child: Container(
                                    width: double.infinity,
                                    padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 16),
                                    decoration: BoxDecoration(
                                      color: Colors.white.withOpacity(0.04),
                                      borderRadius: BorderRadius.circular(14),
                                      border: Border.all(color: AppTheme.primary.withOpacity(0.15)),
                                    ),
                                    child: Row(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        const Padding(
                                          padding: EdgeInsets.only(top: 2, right: 10),
                                          child: Icon(
                                            Icons.arrow_right_rounded,
                                            color: AppTheme.primary,
                                            size: 18,
                                          ),
                                        ),
                                        Expanded(
                                          child: Text(
                                            hint,
                                            style: const TextStyle(
                                              color: Colors.white,
                                              fontSize: 13.5,
                                              height: 1.4,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                );
                              }).toList(),
                      ),
                      GestureDetector(
                        onTap: () => _dismissHint(chat),
                        child: const Padding(
                          padding: EdgeInsets.only(top: 2),
                          child: Text(
                            'Dismiss',
                            style: TextStyle(color: Colors.white54, fontSize: 13, fontWeight: FontWeight.w500),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // ── Bottom Input Bar ───────────────────────────────────────────────────────────

  Widget _buildBottomBar(BuildContext context, ChatProvider chat, bool isChallenge) {
    final hasEnded = chat.completionResult != 'active';
    final spamLocked = chat.isSpamLocked;
    return ClipRect(
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
        child: Container(
          padding: EdgeInsets.only(
            left: 8,
            right: 8,
            top: 8,
            bottom: MediaQuery.of(context).padding.bottom + 8,
          ),
          decoration: BoxDecoration(
            color: Colors.black.withOpacity(0.12),
            border: Border(top: BorderSide(color: Colors.white.withOpacity(0.08))),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withOpacity(0.2),
                blurRadius: 10,
                offset: const Offset(0, -2),
              ),
            ],
          ),
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 250),
            switchInCurve: Curves.easeOut,
            switchOutCurve: Curves.easeIn,
            transitionBuilder: (child, animation) => FadeTransition(
              opacity: animation,
              child: SizeTransition(sizeFactor: animation, axisAlignment: -1, child: child),
            ),
            child: hasEnded
                ? _buildRestartBar(chat)
                : spamLocked
                    ? _buildSpamLockBar(chat)
                    : _buildInputRow(context, chat, isChallenge),
          ),
        ),
      ),
    );
  }

  Widget _buildInputRow(BuildContext context, ChatProvider chat, bool isChallenge) {
    final hasEnded = chat.completionResult != 'active';
    return Row(
        key: const ValueKey('inputRow'),
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          // Hint button (strictly for dynamic hints)
          Container(
            margin: const EdgeInsets.only(bottom: 1),
            decoration: BoxDecoration(
              gradient: RadialGradient(
                colors: [
                  AppTheme.primary.withOpacity(0.2),
                  AppTheme.primary.withOpacity(0.0),
                ],
                radius: 0.8,
              ),
              shape: BoxShape.circle,
              border: Border.all(
                color: AppTheme.primary.withOpacity(0.45),
                width: 1.5,
              ),
              boxShadow: [
                BoxShadow(
                  color: AppTheme.primary.withOpacity(0.15),
                  blurRadius: 8,
                  spreadRadius: 1,
                ),
              ],
            ),
            child: IconButton(
              icon: ShaderMask(
                shaderCallback: (bounds) => const LinearGradient(
                  colors: [AppTheme.primaryLight, AppTheme.secondary],
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                ).createShader(bounds),
                child: const Icon(
                  Icons.lightbulb_rounded,
                  color: Colors.white,
                  size: 22,
                ),
              ),
              onPressed: hasEnded ? null : () => _showHint(chat),
              tooltip: 'Get a Hint',
              padding: const EdgeInsets.all(8),
              constraints: const BoxConstraints(minWidth: 40, minHeight: 40),
            ),
          ),
          const SizedBox(width: 8),

          // Text input — disabled once the conversation has genuinely ended
          // (completionResult != 'active'), so the player sees a clear
          // "this story is over" state instead of being able to keep typing
          // into a dead conversation and getting bounced by the server.
          Expanded(
            child: Container(
              constraints: const BoxConstraints(minHeight: 42, maxHeight: 120),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
              decoration: BoxDecoration(
                color: Colors.black.withOpacity(0.12),
                borderRadius: BorderRadius.circular(24),
                border: Border.all(color: Colors.white.withOpacity(0.12)),
              ),
              child: TextField(
                controller: _inputController,
                enabled: !hasEnded,
                style: const TextStyle(color: AppTheme.textHigh, fontSize: 14),
                maxLines: null,
                minLines: 1,
                decoration: InputDecoration(
                  hintText: hasEnded
                      ? 'This story has ended'
                      : (isChallenge ? 'Respond to the challenge...' : 'What do you say?'),
                  hintStyle: const TextStyle(color: AppTheme.textMuted, fontSize: 14),
                  border: InputBorder.none,
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(vertical: 10),
                ),
                onSubmitted: (_) => _send(),
              ),
            ),
          ),
          const SizedBox(width: 8),

          // Send button — disabled (dimmed, no tap) while a reply is still
          // streaming or once the story has ended, so a double-tap can
          // never fire a second overlapping turn and a dead conversation
          // can't be typed into.
          PressableScale(
            pressedScale: 0.90,
            onTap: (chat.isGenerating || hasEnded) ? null : _send,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              width: 42,
              height: 42,
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: (chat.isGenerating || hasEnded)
                      ? [AppTheme.textFaint, AppTheme.textFaint]
                      : const [AppTheme.primary, AppTheme.secondary],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                shape: BoxShape.circle,
                boxShadow: (chat.isGenerating || hasEnded)
                    ? []
                    : [
                        // Restrained lift, not a glow — consistent with the
                        // rest of the app's "premium, not neon" direction.
                        BoxShadow(
                          color: AppTheme.primary.withOpacity(0.22),
                          blurRadius: 8,
                          offset: const Offset(0, 3),
                        ),
                      ],
              ),
              child: const Icon(Icons.send_rounded, color: Colors.black, size: 18),
            ),
          ),
        ],
      );
  }

  // Replaces the normal input row while the spam-prevention guard is
  // active (see chat.gateway.ts's checkSpamGuard) — the player fired off
  // several messages/Forward taps too quickly, and the server has put a
  // short cooldown on new requests. Framed as a deliberate product feature
  // ("Slow down!" + a visible countdown) rather than an error, per the
  // requirement that this never look like a system failure.
  Widget _buildSpamLockBar(ChatProvider chat) {
    final seconds = chat.spamLockRemainingSeconds;
    return Container(
      key: const ValueKey('spamLockBar'),
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: const Color(0xFFFFB020).withOpacity(0.10),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFFFB020).withOpacity(0.35)),
      ),
      child: Row(
        children: [
          TweenAnimationBuilder<double>(
            key: ValueKey('spamPulse_$seconds'),
            tween: Tween(begin: 0.7, end: 1.0),
            duration: const Duration(milliseconds: 500),
            curve: Curves.easeOut,
            builder: (context, scale, child) => Transform.scale(scale: scale, child: child),
            child: const Icon(Icons.timer_rounded, color: Color(0xFFFFB020), size: 22),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                  'Slow down!',
                  style: TextStyle(color: Color(0xFFFFB020), fontSize: 13.5, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 2),
                const Text(
                  "You're sending requests too quickly. Please wait before continuing.",
                  style: TextStyle(color: Color(0xFFFFD584), fontSize: 11.5, fontWeight: FontWeight.w500),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
            decoration: BoxDecoration(
              color: const Color(0xFFFFB020).withOpacity(0.18),
              borderRadius: BorderRadius.circular(20),
            ),
            child: Text(
              '${seconds}s',
              style: const TextStyle(color: Color(0xFFFFB020), fontSize: 13, fontWeight: FontWeight.w800),
            ),
          ),
        ],
      ),
    );
  }

  // Replaces the normal input row once a story has genuinely ended (win,
  // lose, or a generic "completed") — always visible from here, not just
  // when an error banner happens to be showing, so the player is never
  // stuck on a dead conversation with no obvious way forward.
  Widget _buildRestartBar(ChatProvider chat) {
    return SizedBox(
      width: double.infinity,
      height: 46,
      child: ElevatedButton.icon(
        onPressed: () {
          chat.clearError();
          chat.restartStory();
        },
        icon: const Icon(Icons.refresh_rounded, size: 18, color: Colors.black),
        label: const Text('Restart Story',
            style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: Colors.black)),
        style: ElevatedButton.styleFrom(
          backgroundColor: AppTheme.primary,
          elevation: 0,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        ),
      ),
    );
  }

  Future<void> _purchaseSubscription(String planType) async {
    final auth = context.read<AuthProvider>();
    final token = await auth.getValidAccessToken();
    if (token == null) return;
    try {
      final sub = await ApiService.createRazorpaySubscription(token, planType);
      _pendingSubscriptionId = sub['subscription_id'] as String?;
      _pendingAmount = 2.0;

      final pack = _subscriptionPacks.firstWhere(
        (p) => p['id'] == planType,
        orElse: () => null,
      );
      final desc = pack != null
          ? "${pack['name']} (₹${double.tryParse(pack['price']?.toString() ?? '0')?.toStringAsFixed(0)}/month, ${pack['limit']} daily messages)"
          : (planType == '199' ? '₹199/month (50 daily messages)' : '₹299/month (100 daily messages)');

      final options = <String, dynamic>{
        'key': sub['key_id'] ?? '',
        'subscription_id': sub['subscription_id'],
        'name': 'KIRDAAR PREMIUM',
        'description': desc,
        'prefill': {
          'name': auth.user?.displayName ?? auth.user?.username ?? '',
          if (auth.user?.email != null) 'email': auth.user!.email!,
          'contact': auth.user?.phone ?? '',
        },
        'hidden': {'contact': true},
        'theme': {'color': '#FFB800', 'backdrop_color': '#0C0C0C'},
      };

      _razorpay.open(options);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(backgroundColor: AppTheme.surface, content: Text('Error starting subscription: $e', style: const TextStyle(color: AppTheme.danger))),
      );
    }
  }

  Future<void> _handleSubscriptionPaymentSuccess(PaymentSuccessResponse response) async {
    final auth = context.read<AuthProvider>();
    try {
      final token = await auth.getValidAccessToken();
      if (token == null) throw Exception('Session expired');
      if (_pendingSubscriptionId != null) {
        await ApiService.verifyRazorpaySubscription(
          token,
          razorpaySubscriptionId: response.subscriptionId ?? _pendingSubscriptionId!,
          razorpayPaymentId: response.paymentId ?? '',
          razorpaySignature: response.signature ?? '',
        );
        await auth.refreshProfile();
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            backgroundColor: AppTheme.success,
            content: Text('Subscription activated! You now have unlimited daily messages.', style: TextStyle(color: Colors.black, fontWeight: FontWeight.bold)),
          ),
        );
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(backgroundColor: AppTheme.surface, content: Text('Verification failed: $e', style: const TextStyle(color: AppTheme.danger))),
      );
    } finally {
      _pendingSubscriptionId = null;
    }
  }

  void _handleSubscriptionPaymentError(PaymentFailureResponse response) {
    _pendingSubscriptionId = null;
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(backgroundColor: AppTheme.surface, content: Text('Mandate setup cancelled', style: TextStyle(color: AppTheme.danger))),
    );
  }

  void _showSubscriptionMandateSheet(BuildContext context) {
    String selectedPlan = _subscriptionPacks.isNotEmpty ? _subscriptionPacks.first['id'] : '199';
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (context, setModalState) {
            return Container(
              padding: const EdgeInsets.all(24),
              decoration: const BoxDecoration(
                color: Color(0xFF141414),
                borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(
                    child: Container(
                      width: 40,
                      height: 4,
                      decoration: BoxDecoration(color: Colors.white.withOpacity(0.15), borderRadius: BorderRadius.circular(2)),
                    ),
                  ),
                  const SizedBox(height: 20),
                  const Text(
                    'Start Your Free Trial!',
                    style: TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w900),
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'Set up a UPI AutoPay subscription for ₹2 upfront (2-day trial) and get daily messages limit. Cancel anytime.',
                    style: TextStyle(color: AppTheme.textMuted, fontSize: 13, height: 1.4),
                  ),
                  const SizedBox(height: 20),
                  
                  if (_subscriptionPacks.isNotEmpty) ...[
                    ..._subscriptionPacks.map((pack) {
                      final packId = pack['id'] as String;
                      final name = pack['name'] as String;
                      final priceStr = pack['price'] as String? ?? '0.00';
                      final price = double.tryParse(priceStr) ?? 0.0;
                      final limit = pack['limit'] as int? ?? 0;
                      final isSelected = selectedPlan == packId;

                      return Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: GestureDetector(
                          onTap: () => setModalState(() => selectedPlan = packId),
                          child: Container(
                            padding: const EdgeInsets.all(14),
                            decoration: BoxDecoration(
                              color: isSelected ? AppTheme.primary.withOpacity(0.08) : Colors.white.withOpacity(0.02),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: isSelected ? AppTheme.primary : Colors.white.withOpacity(0.08),
                                width: isSelected ? 1.5 : 1.0,
                              ),
                            ),
                            child: Row(
                              children: [
                                Icon(
                                  isSelected ? Icons.radio_button_checked_rounded : Icons.radio_button_off_rounded,
                                  color: isSelected ? AppTheme.primary : Colors.white24,
                                  size: 20,
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(name, style: const TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.bold)),
                                      const SizedBox(height: 2),
                                      Text('$limit messages per day • ₹${price.toStringAsFixed(0)}/month', style: const TextStyle(color: AppTheme.textMuted, fontSize: 11)),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      );
                    }),
                  ] else ...[
                    // Plan Option 199
                    GestureDetector(
                      onTap: () => setModalState(() => selectedPlan = '199'),
                      child: Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: selectedPlan == '199' ? AppTheme.primary.withOpacity(0.08) : Colors.white.withOpacity(0.02),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: selectedPlan == '199' ? AppTheme.primary : Colors.white.withOpacity(0.08),
                            width: selectedPlan == '199' ? 1.5 : 1.0,
                          ),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              selectedPlan == '199' ? Icons.radio_button_checked_rounded : Icons.radio_button_off_rounded,
                              color: selectedPlan == '199' ? AppTheme.primary : Colors.white24,
                              size: 20,
                            ),
                            const SizedBox(width: 12),
                            const Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text('Standard Premium', style: TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.bold)),
                                  SizedBox(height: 2),
                                  Text('50 messages per day • ₹199/month', style: TextStyle(color: AppTheme.textMuted, fontSize: 11)),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),

                    // Plan Option 299
                    GestureDetector(
                      onTap: () => setModalState(() => selectedPlan = '299'),
                      child: Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: selectedPlan == '299' ? AppTheme.primary.withOpacity(0.08) : Colors.white.withOpacity(0.02),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: selectedPlan == '299' ? AppTheme.primary : Colors.white.withOpacity(0.08),
                            width: selectedPlan == '299' ? 1.5 : 1.0,
                          ),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              selectedPlan == '299' ? Icons.radio_button_checked_rounded : Icons.radio_button_off_rounded,
                              color: selectedPlan == '299' ? AppTheme.primary : Colors.white24,
                              size: 20,
                            ),
                            const SizedBox(width: 12),
                            const Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text('Super Premium', style: TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.bold)),
                                  SizedBox(height: 2),
                                  Text('100 messages per day • ₹299/month', style: TextStyle(color: AppTheme.textMuted, fontSize: 11)),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(height: 24),
                  
                  SizedBox(
                    width: double.infinity,
                    height: 44,
                    child: ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.white,
                        foregroundColor: Colors.black,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                      onPressed: () {
                        Navigator.pop(ctx);
                        _purchaseSubscription(selectedPlan);
                      },
                      child: const Text(
                        'Start 2-Day Trial for ₹2',
                        style: TextStyle(fontWeight: FontWeight.w900, fontSize: 14),
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  void _showLimitExhaustedSheet(BuildContext context, ChatProvider chat, String errorText) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        return Container(
          padding: const EdgeInsets.all(24),
          decoration: const BoxDecoration(
            color: Color(0xFF141414),
            borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(color: Colors.white.withOpacity(0.15), borderRadius: BorderRadius.circular(2)),
              ),
              const SizedBox(height: 20),
              const Icon(Icons.warning_amber_rounded, color: AppTheme.primary, size: 40),
              const SizedBox(height: 16),
              const Text(
                'Daily Limit Exhausted!',
                style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w900),
              ),
              const SizedBox(height: 8),
              const Text(
                'You have reached your daily message limit. You can wait until midnight IST for reset, or use your coins to continue chatting.',
                textAlign: TextAlign.center,
                style: TextStyle(color: AppTheme.textMuted, fontSize: 13, height: 1.4),
              ),
              const SizedBox(height: 24),
              Row(
                children: [
                  Expanded(
                    child: SizedBox(
                      height: 42,
                      child: OutlinedButton(
                        style: OutlinedButton.styleFrom(
                          side: BorderSide(color: Colors.white.withOpacity(0.12)),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                        onPressed: () => Navigator.pop(ctx),
                        child: const Text('Wait for Midnight', style: TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.bold)),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: SizedBox(
                      height: 42,
                      child: ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppTheme.primary,
                          foregroundColor: Colors.black,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                        onPressed: () {
                          Navigator.pop(ctx);
                          setState(() {
                            _useCoinsBypass = true;
                          });
                          if (_lastSentText != null) {
                            chat.sendMessage(_lastSentText!, useCoinsBypass: true);
                          }
                        },
                        child: const Text('Use Coins', style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold)),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }

  void _showRechargeCoinsSheet(BuildContext context) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        return Container(
          padding: const EdgeInsets.all(24),
          decoration: const BoxDecoration(
            color: Color(0xFF141414),
            borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(color: Colors.white.withOpacity(0.15), borderRadius: BorderRadius.circular(2)),
              ),
              const SizedBox(height: 20),
              const Icon(Icons.account_balance_wallet_rounded, color: AppTheme.primary, size: 40),
              const SizedBox(height: 16),
              const Text(
                'Out of Coins!',
                style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w900),
              ),
              const SizedBox(height: 8),
              const Text(
                'You have exhausted both your daily message limit and your coin balance. Please recharge your coins to continue chatting.',
                textAlign: TextAlign.center,
                style: TextStyle(color: AppTheme.textMuted, fontSize: 13, height: 1.4),
              ),
              const SizedBox(height: 24),
              SizedBox(
                width: double.infinity,
                height: 44,
                child: ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppTheme.primary,
                    foregroundColor: Colors.black,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  onPressed: () {
                    Navigator.pop(ctx);
                    Navigator.push(context, fastRoute(const CoinStoreScreen(isStandalone: true)));
                  },
                  child: const Text('Recharge Coins Now', style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold)),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

// ── Action Button Widget ────────────────────────────────────────────────────────

class _ActionButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback? onTap;

  const _ActionButton({
    required this.icon,
    required this.label,
    required this.color,
    required this.onTap,
  });

  // A null onTap means "disabled" (currently generating, or locked by the
  // spam-prevention guard) — dimmed here so that's visually obvious rather
  // than the tap just silently doing nothing, matching the "Disable Forward
  // while a request is processing" / spam-lock requirement.
  bool get _disabled => onTap == null;

  @override
  Widget build(BuildContext context) {
    final effectiveColor = _disabled ? AppTheme.textFaint : color;
    return AnimatedOpacity(
      duration: const Duration(milliseconds: 200),
      opacity: _disabled ? 0.5 : 1.0,
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          decoration: BoxDecoration(
            color: effectiveColor.withOpacity(0.08),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: effectiveColor.withOpacity(0.25)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, color: effectiveColor, size: 15),
              const SizedBox(width: 5),
              Text(label,
                  style: TextStyle(
                      color: effectiveColor, fontSize: 12, fontWeight: FontWeight.w600)),
            ],
          ),
        ),
      ),
    );
  }
}
