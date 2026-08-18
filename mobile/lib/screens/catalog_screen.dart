import 'package:flutter/material.dart';
import 'dart:async';
import 'package:flutter/rendering.dart';
import 'package:provider/provider.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:share_plus/share_plus.dart';
import '../providers/auth_provider.dart';
import '../providers/catalog_provider.dart';
import '../providers/chat_provider.dart';
import '../models/story.dart';
import '../models/challenge.dart';
import '../models/popular_genre.dart';
import '../models/offer_banner.dart';
import '../services/challenge_api_service.dart';
import '../theme/app_theme.dart';
import '../widgets/kirdar_header.dart';
import '../widgets/featured_carousel.dart';
import '../widgets/continue_story_row.dart';
import '../widgets/offer_banner_card.dart';
import '../widgets/category_tab_bar.dart';
import '../widgets/story_card.dart';
import '../widgets/challenge_card.dart';
import '../widgets/kirdar_search_sheet.dart';
import '../widgets/coin_icon.dart';
import '../widgets/daily_bonus_dialog.dart';
import '../widgets/notification_prompt_sheet.dart';
import '../widgets/fade_slide_in.dart';
import 'story_detail_screen.dart';
import 'chat_screen.dart';
import '../utils/page_transitions.dart';
import 'coin_store_screen.dart';
import 'profile_screen.dart';
import 'challenge_chat_screen.dart';
import 'challenge_detail_screen.dart';
import 'deep_link_resolver_screen.dart';
import 'library_screen.dart';

class CatalogScreen extends StatefulWidget {
  const CatalogScreen({super.key});

  @override
  State<CatalogScreen> createState() => _CatalogScreenState();
}

class _CatalogScreenState extends State<CatalogScreen> with WidgetsBindingObserver {
  int _currentNavIndex = 0;
  bool _isNavVisible = true;
  bool _isHeaderVisible = true;
  final ScrollController _scrollController = ScrollController();

  // Challenge Mode data — independent of CatalogProvider (which only ever
  // serves `stories` rows) since Challenge Mode is its own backend schema.
  // Loaded once here and reused by both the Challenges primary tab and the
  // For You "Challenges" row, rather than each fetching its own copy.
  List<Challenge> _challengeList = [];
  List<Challenge> _featuredChallenges = [];
  bool _challengesLoading = true;
  StreamSubscription? _coinsSubscription;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    
    final authProvider = Provider.of<AuthProvider>(context, listen: false);
    _coinsSubscription = authProvider.coinsAddedStream.listen((diff) {
      _showCoinsAddedPopup(diff);
    });

    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final catalogProvider = Provider.of<CatalogProvider>(context, listen: false);
      // Paint instantly from whatever was cached on the last app open, then
      // let the network calls below silently refresh it in the background.
      await catalogProvider.loadFromCache('for_you');
      if (!mounted) return;
      catalogProvider.fetchCatalog('for_you');
      catalogProvider.fetchFeaturedStories();
      catalogProvider.fetchHomePreviews();
      catalogProvider.fetchPopularGenres();
      catalogProvider.fetchOfferBanner();
      final authProvider = Provider.of<AuthProvider>(context, listen: false);
      if (authProvider.accessToken != null) {
        Provider.of<CatalogProvider>(context, listen: false).fetchActiveStories(authProvider);
      }
      _loadChallengeModeData();
      _warmUpConnection();

      // Daily Bonus first, then the notification prompt only if there was
      // no bonus popup this time — stacking two dialogs on top of each
      // other on cold open would feel like being ambushed, not welcomed.
      if (authProvider.accessToken != null) {
        final showedBonus = await _maybeShowDailyBonus();
        if (!showedBonus && mounted) {
          await maybeShowNotificationPrompt(context);
        }
      }
    });

    _scrollController.addListener(_onScroll);
  }

  Future<bool> _maybeShowDailyBonus() async {
    if (!mounted) return false;
    return checkAndShowDailyBonus(context);
  }

  Future<void> _loadChallengeModeData() async {
    try {
      final results = await Future.wait([
        ChallengeApiService.getChallenges(),
        ChallengeApiService.getFeaturedChallenges(),
      ]);
      final all = results[0];
      final featured = results[1];

      Map<String, Challenge> active = {};
      final authProvider = Provider.of<AuthProvider>(context, listen: false);
      final token = authProvider.accessToken != null ? await authProvider.getValidAccessToken() : null;
      if (token != null) {
        active = await ChallengeApiService.getActiveChallengeState(token);
      }

      Challenge withActive(Challenge c) {
        final a = active[c.id];
        if (a == null) return c;
        return c.copyWithActiveState(
          challengeConversationId: a.challengeConversationId!,
          currentScore: a.currentScore ?? 0,
          currentMessagesRemaining: a.currentMessagesRemaining ?? c.maxMessages,
          isCompleted: a.isCompleted,
          result: a.result,
        );
      }

      if (!mounted) return;
      setState(() {
        _challengeList = all.map(withActive).toList();
        _featuredChallenges = featured.map(withActive).toList();
        _challengesLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _challengesLoading = false);
    }
  }

  void _openChallenge(Challenge challenge) {
    final inProgress = challenge.challengeConversationId != null && !challenge.isCompleted;
    Navigator.push(
      context,
      fastRoute(inProgress ? ChallengeChatScreen(challenge: challenge) : ChallengeDetailScreen(challenge: challenge)),
    ).then((_) {
      _loadChallengeModeData();
    });
  }

  // Redundant with the warm-up SplashScreen already kicks off, but cheap
  // (connect() no-ops if already connected) and covers the case where this
  // screen gets rebuilt independently of a fresh app launch.
  void _warmUpConnection() {
    final authProvider = Provider.of<AuthProvider>(context, listen: false);
    if (authProvider.accessToken == null) return;
    authProvider.getValidAccessToken().then((token) {
      if (!mounted || token == null) return;
      Provider.of<ChatProvider>(context, listen: false).ensureConnected(token);
    });
  }

  // The OS can and does tear down a backgrounded app's socket connection
  // (or the process gets suspended long enough that it's stale by the time
  // the app is foregrounded again). Without this, a player who backgrounds
  // the app and comes back later hits exactly the "cold connection" delay
  // this whole warm-up strategy is meant to avoid — reconnecting on resume
  // keeps the connection warm across that gap too, not just on cold start.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _warmUpConnection();
    }
  }

  @override
  void dispose() {
    _coinsSubscription?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    super.dispose();
  }

  void _showCoinsAddedPopup(int count) {
    if (!mounted) return;
    showGeneralDialog(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Coins Credited',
      transitionDuration: const Duration(milliseconds: 300),
      pageBuilder: (context, anim1, anim2) => const SizedBox.shrink(),
      transitionBuilder: (context, anim1, anim2, child) {
        final scale = 0.85 + (0.15 * anim1.value);
        final opacity = anim1.value;
        return Transform.scale(
          scale: scale,
          child: Opacity(
            opacity: opacity,
            child: AlertDialog(
              backgroundColor: const Color(0xFF1E1E24),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(24),
                side: BorderSide(color: Colors.white.withOpacity(0.08)),
              ),
              contentPadding: const EdgeInsets.fromLTRB(20, 24, 20, 20),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 64,
                    height: 64,
                    decoration: BoxDecoration(
                      color: const Color(0xFFFFD700).withOpacity(0.12),
                      shape: BoxShape.circle,
                      border: Border.all(color: const Color(0xFFFFD700).withOpacity(0.3), width: 1.5),
                    ),
                    child: const Center(
                      child: Icon(Icons.monetization_on_rounded, color: Color(0xFFFFD700), size: 36),
                    ),
                  ),
                  const SizedBox(height: 18),
                  const Text(
                    'Coins Credited!',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 20,
                      fontWeight: FontWeight.w900,
                      letterSpacing: 0.2,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    '+$count Coins have been added to your wallet.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: Colors.white.withOpacity(0.7),
                      fontSize: 13.5,
                      height: 1.4,
                    ),
                  ),
                  const SizedBox(height: 24),
                  SizedBox(
                    width: double.infinity,
                    height: 46,
                    child: ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppTheme.primary,
                        foregroundColor: Colors.black,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                        elevation: 0,
                      ),
                      onPressed: () => Navigator.pop(context),
                      child: const Text(
                        'Awesome',
                        style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14.5),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  void _onScroll() {
    if (_scrollController.position.userScrollDirection == ScrollDirection.reverse) {
      if (_isNavVisible || _isHeaderVisible) {
        setState(() {
          _isNavVisible = false;
          _isHeaderVisible = false;
        });
      }
    } else if (_scrollController.position.userScrollDirection == ScrollDirection.forward) {
      if (!_isNavVisible || !_isHeaderVisible) {
        setState(() {
          _isNavVisible = true;
          _isHeaderVisible = true;
        });
      }
    }
  }

  String _getGreeting() {
    final hour = DateTime.now().hour;
    if (hour < 12) return 'Good Morning';
    if (hour < 17) return 'Good Afternoon';
    return 'Good Evening';
  }

  void _navigateToStory(Story story) async {
    // Challenge mode is retired for now — every story routes to the single
    // Story Details experience. Revisit when Challenge mode is redesigned.
    final catalogProvider = Provider.of<CatalogProvider>(context, listen: false);
    // No longer optimistically marks the story active on a mere tap —
    // "Active" now means the player has actually sent a message, not just
    // opened the story. The reconciliation fetch below (which runs every
    // time the player backs out, all the way to this screen) picks up the
    // real state from the server, which is the only source of truth now.
    await Navigator.push(
      context,
      fastRoute(StoryDetailScreen(story: story)),
    );
    // Reconcile with the server on return — picks up new/finished
    // conversations so Continue Story never drifts from what's real.
    if (!mounted) return;
    final authProvider = Provider.of<AuthProvider>(context, listen: false);
    if (authProvider.accessToken != null) {
      catalogProvider.fetchActiveStories(authProvider);
    }
  }

  /// Skips Story Details entirely and drops straight into the chat for a
  /// story the player already has an active conversation in — used by the
  /// Continue pill on Active Stories cards. Mirrors the token-refresh +
  /// initConversation + push sequence Story Details' own Begin/Continue
  /// button runs, just without the detail screen in between.
  void _continueStory(Story story) async {
    final authProvider = Provider.of<AuthProvider>(context, listen: false);
    final chatProvider = Provider.of<ChatProvider>(context, listen: false);

    final token = await authProvider.getValidAccessToken();
    if (!mounted) return;
    if (token == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Your session expired. Please log in again.')),
      );
      return;
    }

    chatProvider.initConversation(
      story,
      token,
      (updatedCoins) => authProvider.updateUserCoins(updatedCoins),
    );

    await Navigator.push(context, fastRoute(const ChatScreen()));

    if (!mounted) return;
    final catalogProvider = Provider.of<CatalogProvider>(context, listen: false);
    if (authProvider.accessToken != null) {
      catalogProvider.fetchActiveStories(authProvider);
    }
  }

  /// Routes the Home offer banner's CTA tap to wherever the admin configured
  /// it — see offer-banner.entity.ts's cta_type doc comment for the full
  /// list of destinations this mirrors.
  void _handleOfferBannerTap(OfferBanner banner) {
    final value = banner.ctaValue?.trim() ?? '';
    switch (banner.ctaType) {
      case 'wallet':
        setState(() => _currentNavIndex = 4);
        break;
      case 'story':
        if (value.isEmpty) return;
        Navigator.push(context, fastRoute(DeepLinkResolverScreen(type: 'story', id: value)));
        break;
      case 'challenge':
        if (value.isEmpty) return;
        Navigator.push(context, fastRoute(DeepLinkResolverScreen(type: 'challenge', id: value)));
        break;
      case 'external_url':
        // No url_launcher dependency in this project — Share.share puts the
        // link in the same native share sheet the app's own Share feature
        // already uses (see share_links.dart), which on most devices lists
        // the browser as a direct target. Simple, no new dependency, and
        // consistent with an already-shipped, already-tested code path.
        if (value.isEmpty) return;
        Share.share(value);
        break;
      default:
        // 'none' — no destination configured, nothing to do.
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.background,
      body: IndexedStack(
        index: _currentNavIndex,
        children: [
          _buildHomeTab(context),
          _buildSearchTab(context),
          const LibraryScreen(),
          _buildChatsTab(context),
          const CoinStoreScreen(),
        ],
      ),
      // Premium metallic treatment: rounded top corners only (flat bottom
      // edge, since it sits flush against the device chrome), a refined
      // gold-accented top border, and a dark vertical sheen instead of a
      // flat single color — restrained enough to read as brushed metal,
      // not a glowing bar.
      bottomNavigationBar: AnimatedContainer(
        duration: const Duration(milliseconds: 300),
        height: _isNavVisible ? kBottomNavigationBarHeight + MediaQuery.of(context).padding.bottom : 0,
        child: Wrap(
          children: [
            Stack(
              children: [
                ClipRRect(
                  borderRadius: const BorderRadius.only(topLeft: Radius.circular(26), topRight: Radius.circular(26)),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        colors: [Color(0xFF1C1806), Color(0xFF0D0D0D)],
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        stops: [0.0, 0.5],
                      ),
                      boxShadow: [
                        BoxShadow(color: Colors.black.withOpacity(0.35), blurRadius: 18, offset: const Offset(0, -3)),
                      ],
                    ),
                    child: BottomNavigationBar(
                      currentIndex: _currentNavIndex,
                      onTap: (index) {
                        // Coming back to Home from another tab always lands on
                        // For You, never wherever the category filter happened to
                        // be left — that's the "Home always defaults to For You"
                        // requirement.
                        final returningToHome = index == 0 && _currentNavIndex != 0;
                        setState(() => _currentNavIndex = index);
                        if (returningToHome) {
                          Provider.of<CatalogProvider>(context, listen: false)
                              .fetchCatalog('for_you', clearGenre: true);
                        }
                      },
                      backgroundColor: Colors.transparent,
                      selectedItemColor: AppTheme.primary,
                      unselectedItemColor: AppTheme.textMuted,
                      selectedFontSize: 11,
                      unselectedFontSize: 10.5,
                      selectedLabelStyle: const TextStyle(fontWeight: FontWeight.w700, letterSpacing: 0.1),
                      unselectedLabelStyle: const TextStyle(fontWeight: FontWeight.w500),
                      selectedIconTheme: const IconThemeData(size: 26),
                      unselectedIconTheme: const IconThemeData(size: 24),
                      type: BottomNavigationBarType.fixed,
                      elevation: 0,
                      items: [
                        BottomNavigationBarItem(
                          icon: const Icon(Icons.home_outlined),
                          activeIcon: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(Icons.home_rounded, color: AppTheme.primary, size: 26),
                              const SizedBox(height: 3),
                              Container(width: 4, height: 4, decoration: const BoxDecoration(color: AppTheme.primary, shape: BoxShape.circle)),
                            ],
                          ),
                          label: 'Home',
                        ),
                        BottomNavigationBarItem(
                          icon: const Icon(Icons.search_rounded),
                          activeIcon: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(Icons.search_rounded, color: AppTheme.primary, size: 26),
                              const SizedBox(height: 3),
                              Container(width: 4, height: 4, decoration: const BoxDecoration(color: AppTheme.primary, shape: BoxShape.circle)),
                            ],
                          ),
                          label: 'Search',
                        ),
                        BottomNavigationBarItem(
                          icon: const Icon(Icons.auto_stories_outlined),
                          activeIcon: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(Icons.auto_stories_rounded, color: AppTheme.primary, size: 26),
                              const SizedBox(height: 3),
                              Container(width: 4, height: 4, decoration: const BoxDecoration(color: AppTheme.primary, shape: BoxShape.circle)),
                            ],
                          ),
                          label: 'Kirdaar',
                        ),
                        BottomNavigationBarItem(
                          icon: const Icon(Icons.chat_bubble_outline_rounded),
                          activeIcon: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(Icons.chat_bubble_rounded, color: AppTheme.primary, size: 26),
                              const SizedBox(height: 3),
                              Container(width: 4, height: 4, decoration: const BoxDecoration(color: AppTheme.primary, shape: BoxShape.circle)),
                            ],
                          ),
                          label: 'Chats',
                        ),
                        BottomNavigationBarItem(
                          icon: const Icon(Icons.account_balance_wallet_outlined),
                          activeIcon: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(Icons.account_balance_wallet_rounded, color: AppTheme.primary, size: 26),
                              const SizedBox(height: 3),
                              Container(width: 4, height: 4, decoration: const BoxDecoration(color: AppTheme.primary, shape: BoxShape.circle)),
                            ],
                          ),
                          label: 'Wallet',
                        ),
                      ],
                    ),
                  ),
                ),
                // Refined top border — a warm gold hairline with a soft
                // glow behind it. Previously drawn as a flat rectangle
                // (Container with left:0/right:0), which meant its ends hit
                // the screen edges as hard 90° corners even though the bar
                // itself has rounded top corners (26px) right underneath —
                // the line and the shape it sat on visibly didn't match.
                // This traces the SAME rounded-corner path the bar's own
                // ClipRRect uses, so the line curves down into the corner
                // exactly like the bar's edge does, instead of cutting
                // across it in a straight line.
                Positioned.fill(
                  child: IgnorePointer(
                    child: CustomPaint(
                      painter: _NavGlowPainter(radius: 26),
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

  // Real play count straight from the backend (CatalogService.attachPlayCounts
  // — same signal the Admin Panel's Story Analytics uses: distinct sessions
  // where the player actually sent a message). Formatted the way the Admin
  // Panel/Analytics convention reads: "1.2K played" above 1000, plain count
  // below it.
  String _formatPlayCount(Story story) {
    final n = story.totalPlays;
    if (n >= 1000) return '${(n / 1000).toStringAsFixed(1)}K played';
    return '$n played';
  }

  // Shared section header for every For You preview strip (and the
  // browsing-tab grid label) — title on the left, an optional "View All"
  // on the right that hands off to whichever primary tab has the full list.
  Widget _sectionHeader(String title, {VoidCallback? onViewAll}) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            title,
            style: const TextStyle(color: AppTheme.textHigh, fontSize: 17, fontWeight: FontWeight.bold),
          ),
          if (onViewAll != null)
            GestureDetector(
              onTap: onViewAll,
              child: const Row(
                children: [
                  Text('View All', style: TextStyle(color: AppTheme.primary, fontWeight: FontWeight.bold, fontSize: 13)),
                  SizedBox(width: 2),
                  Icon(Icons.arrow_forward_ios_rounded, color: AppTheme.primary, size: 11),
                ],
              ),
            ),
        ],
      ),
    );
  }

  // Shared preview grid for the For You page's curated strips — same
  // StoryCard shell as every browsing tab, just capped to a short list and
  // (for 3-per-row) a slightly narrower aspect ratio to fit.
  Widget _previewGrid(List<Story> stories, {required int crossAxisCount, bool ranked = false}) {
    if (stories.isEmpty) return const SizedBox.shrink();
    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      padding: const EdgeInsets.symmetric(horizontal: 16),
      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: crossAxisCount,
        childAspectRatio: crossAxisCount == 3 ? 0.62 : 0.70,
        crossAxisSpacing: 10,
        mainAxisSpacing: 10,
      ),
      itemCount: stories.length,
      itemBuilder: (context, index) {
        final story = stories[index];
        return FadeSlideIn(
          delay: Duration(milliseconds: 25 * (index % 10)),
          child: StoryCard(
            story: story,
            onTap: () => _navigateToStory(story),
            rank: ranked ? index + 1 : null,
            playCount: ranked ? _formatPlayCount(story) : null,
          ),
        );
      },
    );
  }

  // Section header + grid label per primary tab — also doubles as the empty
  // state description so "New Releases" doesn't say "Stories & Series".
  String _gridTitleFor(String tab) {
    switch (tab) {
      case 'new_release':
        return 'New Releases';
      case 'top_rank':
        return 'Top Ranked';
      case 'story':
        return 'All Stories';
      case 'challenges':
        return 'Challenges';
      default:
        return 'Stories & Series';
    }
  }

  Widget _buildHomeTab(BuildContext context) {
    final user = Provider.of<AuthProvider>(context).user;
    final catalogProvider = Provider.of<CatalogProvider>(context);
    final primaryTab = catalogProvider.selectedTab;
    final isForYou = primaryTab == 'for_you';
    final isTopRank = primaryTab == 'top_rank';

    final filteredChallenges = catalogProvider.selectedGenre == null
        ? _challengeList
        : _challengeList
            .where((c) => c.genres.any((g) => g.toLowerCase() == catalogProvider.selectedGenre!.toLowerCase()))
            .toList();

    // The Challenges tab's whole point is to show challenge content, so it
    // uses the raw fetch as-is; every other tab hides challenge-type
    // stories from the general browsing grid (challenge mode has its own
    // dedicated entry point elsewhere), falling back to the raw list only
    // if filtering happens to leave nothing.
    final storyList = primaryTab == 'challenges'
        ? catalogProvider.stories
        : (catalogProvider.regularStories.isNotEmpty ? catalogProvider.regularStories : catalogProvider.stories);

    return SafeArea(
      child: Column(
        children: [
          // Auto-hiding Top Header Bar — collapses to a compact wordmark-only
          // strip on scroll-down instead of vanishing entirely, so brand
          // identity stays visible while still reclaiming most of the space.
          AnimatedContainer(
            duration: const Duration(milliseconds: 250),
            height: _isHeaderVisible ? 60 : 34,
            child: SingleChildScrollView(
              physics: const NeverScrollableScrollPhysics(),
              child: KirdarHeader(
                compact: !_isHeaderVisible,
                // One consistent Search experience everywhere — tapping the
                // header's search icon just switches to the same Search tab
                // the bottom nav uses, instead of opening a differently
                // shaped modal sheet with its own separate results UI.
                onSearchTap: () => setState(() => _currentNavIndex = 1),
                onProfileTap: () {
                  Navigator.push(context, fastRoute(const ProfileScreen()));
                },
              ),
            ),
          ),

          Expanded(
            child: RefreshIndicator(
              color: AppTheme.primary,
              backgroundColor: AppTheme.surface,
              onRefresh: () => catalogProvider.refresh(),
              child: CustomScrollView(
                controller: _scrollController,
                physics: const AlwaysScrollableScrollPhysics(),
                slivers: [
                  // Greeting is a For You-only concept — a personal "welcome
                  // back" line makes sense on the mixed homepage feed, but
                  // reads as clutter repeated at the top of a focused
                  // browsing list like New Releases or Challenges.
                  if (isForYou)
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                        child: RichText(
                          text: TextSpan(
                            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                            children: [
                              TextSpan(text: '${_getGreeting()}, ', style: const TextStyle(color: AppTheme.textHigh)),
                              TextSpan(
                                // Real Name, not username — "Good morning,
                                // Aman" reads as a personal greeting;
                                // "Good morning, aman123" reads like a
                                // system log. Same displayName-first,
                                // username-as-fallback order used
                                // everywhere else the app shows the user's
                                // identity (Profile, header avatar, etc.).
                                text: user?.displayName ?? user?.username ?? 'Storyteller',
                                style: const TextStyle(color: AppTheme.primary),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),

                  // STICKY filter bars — Primary (For You / New Releases /
                  // Top Ranked / Stories / Challenges) plus, on every tab
                  // except For You, the secondary genre row right beneath
                  // it. Both stay pinned together while browsing, not just
                  // the primary row.
                  SliverPersistentHeader(
                    pinned: true,
                    delegate: _StickyCategoryTabBarDelegate(
                      selectedTab: primaryTab,
                      onSelectTab: (tab) {
                        catalogProvider.fetchCatalog(tab);
                      },
                      showGenreBar: !isForYou,
                      genres: catalogProvider.popularGenres.map((g) => g.name).toList(),
                      selectedGenre: catalogProvider.selectedGenre,
                      onSelectGenre: (genre) {
                        catalogProvider.fetchCatalog(primaryTab, genre: genre, clearGenre: genre == null);
                      },
                    ),
                  ),

                  SliverToBoxAdapter(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const SizedBox(height: 14),

                        if (catalogProvider.isLoading && catalogProvider.stories.isEmpty) ...[
                          const SizedBox(height: 80),
                          const Center(
                            child: CircularProgressIndicator(color: AppTheme.primary),
                          ),
                        ] else if (catalogProvider.errorMessage != null && catalogProvider.stories.isEmpty) ...[
                          const SizedBox(height: 60),
                          Center(
                            child: Column(
                              children: [
                                const Icon(Icons.wifi_off_rounded, color: AppTheme.textMuted, size: 48),
                                const SizedBox(height: 12),
                                Text(
                                  catalogProvider.errorMessage!,
                                  style: const TextStyle(color: AppTheme.textMuted),
                                ),
                                const SizedBox(height: 16),
                                ElevatedButton.icon(
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: AppTheme.primary,
                                    foregroundColor: Colors.black,
                                  ),
                                  onPressed: () => catalogProvider.refresh(),
                                  icon: const Icon(Icons.refresh),
                                  label: const Text('Try Again'),
                                ),
                              ],
                            ),
                          ),
                        ] else ...[
                          // Featured Carousel + Continue Your Story — For You
                          // only. Every other primary tab is a focused
                          // browsing list, not the mixed homepage feed.
                          if (isForYou) ...[
                            FeaturedCarousel(
                              stories: catalogProvider.featuredStories,
                              onStoryTap: (story) => _navigateToStory(story),
                            ),
                            const SizedBox(height: 20),
                            ContinueStoryRow(
                              stories: catalogProvider.activeStories,
                              onStoryTap: (story) => _navigateToStory(story),
                            ),
                            const SizedBox(height: 20),
                            // ── Admin-controlled Offer Banner ─────────────
                            // Inside the Featured/For You section per spec,
                            // right after Continue Your Story. Renders
                            // nothing at all (not even a SizedBox — no
                            // reserved space) when there's no enabled
                            // banner, so it never affects layout or paint
                            // time on the common "no banner configured" case.
                            if (catalogProvider.offerBanner != null) ...[
                              OfferBannerCard(
                                banner: catalogProvider.offerBanner!,
                                onCtaTap: () => _handleOfferBannerTap(catalogProvider.offerBanner!),
                              ),
                              const SizedBox(height: 20),
                            ],
                          ],

                          if (isForYou) ...[
                            // ── New Releases preview: 6 latest, 3-per-row ──
                            // Admin curation is now strict membership (see
                            // catalog.service.ts) — this can legitimately be
                            // empty until an admin flags stories as New
                            // Release, so the whole block hides rather than
                            // showing an empty header over nothing.
                            if (catalogProvider.newReleasesPreview.isNotEmpty) ...[
                              _sectionHeader(
                                'New Releases',
                                onViewAll: () => catalogProvider.fetchCatalog('new_release'),
                              ),
                              const SizedBox(height: 10),
                              _previewGrid(
                                catalogProvider.newReleasesPreview.take(6).toList(),
                                crossAxisCount: 3,
                              ),
                              const SizedBox(height: 24),
                            ],

                            // ── Popular Genres ──────────────────────────────
                            _sectionHeader('Popular Genres'),
                            const SizedBox(height: 12),
                            _PopularGenres(
                              genres: catalogProvider.popularGenres,
                              onGenreTap: (genre) => catalogProvider.fetchCatalog('story', genre: genre),
                            ),

                            const SizedBox(height: 24),

                            // ── Top 10 This Week (shows first 4) ────────────
                            // Same strict-membership fix — hides entirely
                            // until an admin assigns Top Rank positions.
                            if (catalogProvider.topRankedPreview.isNotEmpty) ...[
                              _sectionHeader(
                                'Top 10 This Week',
                                onViewAll: () => catalogProvider.fetchCatalog('top_rank'),
                              ),
                              const SizedBox(height: 10),
                              _previewGrid(
                                catalogProvider.topRankedPreview.take(4).toList(),
                                crossAxisCount: 2,
                                ranked: true,
                              ),
                              const SizedBox(height: 24),
                            ],

                            // ── Top Up promo card ───────────────────────────
                            // A permanent, premium wallet nudge on the default
                            // For You tab — not tucked away in Profile/Wallet
                            // only. Tapping Top Up jumps straight to the
                            // Wallet tab via the bottom nav's own index.
                            _TopUpPromoCard(onTopUp: () => setState(() => _currentNavIndex = 3)),
                            const SizedBox(height: 24),

                            // ── Challenges (4 featured, premium cards) ──────
                            // Surfaces Challenge Mode from Home so it's
                            // discoverable without switching tabs.
                            if (_challengesLoading || _featuredChallenges.isNotEmpty) ...[
                              _sectionHeader(
                                'Challenges',
                                onViewAll: () => catalogProvider.fetchCatalog('challenges'),
                              ),
                              const SizedBox(height: 10),
                              if (_challengesLoading)
                                const SizedBox(
                                  height: 120,
                                  child: Center(child: CircularProgressIndicator(color: AppTheme.primary, strokeWidth: 2)),
                                )
                              else
                                GridView.builder(
                                  shrinkWrap: true,
                                  physics: const NeverScrollableScrollPhysics(),
                                  padding: const EdgeInsets.symmetric(horizontal: 16),
                                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                                    crossAxisCount: 2,
                                    childAspectRatio: 0.70,
                                    crossAxisSpacing: 12,
                                    mainAxisSpacing: 12,
                                  ),
                                  itemCount: _featuredChallenges.take(4).length,
                                  itemBuilder: (context, index) {
                                    final challenge = _featuredChallenges[index];
                                    return FadeSlideIn(
                                      delay: Duration(milliseconds: 25 * (index % 10)),
                                      child: ChallengeCard(challenge: challenge, onTap: () => _openChallenge(challenge)),
                                    );
                                  },
                                ),
                              const SizedBox(height: 24),
                            ],

                            // ── Top Picks For You ───────────────────────────
                            // Not a real recommendation engine yet — sourced
                            // from the general catalog as a placeholder until
                            // there's an actual personalization signal to
                            // rank on.
                            _sectionHeader('Top Picks For You'),
                            const SizedBox(height: 10),
                            _previewGrid(storyList.take(4).toList(), crossAxisCount: 2),

                            const SizedBox(height: 24),

                            // ── All Stories — the endless finale ────────────
                            // Deliberately the one section with no cap: the
                            // full catalog (already loaded in `storyList` for
                            // the for_you fetch, no extra network round trip)
                            // so Home always has more to scroll into instead
                            // of hard-stopping after a handful of curated rows.
                            if (storyList.isNotEmpty) ...[
                              _sectionHeader('All Stories'),
                              const SizedBox(height: 10),
                              _previewGrid(storyList, crossAxisCount: 2),
                              const SizedBox(height: 24),
                            ],
                          ] else if (primaryTab == 'challenges') ...[
                            // Challenge Mode's own cards, shown directly in
                            // this tab — no separate "New: Challenge Mode"
                            // banner/hand-off screen anymore.
                            _sectionHeader('Challenges'),
                            const SizedBox(height: 10),
                            
                            if (_challengesLoading) ...[
                              const SizedBox(height: 40),
                              const Center(child: CircularProgressIndicator(color: AppTheme.primary)),
                              const SizedBox(height: 40),
                            ] else if (filteredChallenges.isEmpty) ...[
                              const SizedBox(height: 40),
                              Center(
                                child: Column(
                                  children: [
                                    const Icon(Icons.gavel_rounded, color: AppTheme.textMuted, size: 40),
                                    const SizedBox(height: 10),
                                    Text(
                                      catalogProvider.selectedGenre != null
                                          ? 'No challenges found for ${catalogProvider.selectedGenre}'
                                          : 'No challenges available right now',
                                      style: const TextStyle(color: AppTheme.textMuted, fontSize: 13),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 40),
                            ] else ...[
                              GridView.builder(
                                shrinkWrap: true,
                                physics: const NeverScrollableScrollPhysics(),
                                padding: const EdgeInsets.symmetric(horizontal: 16),
                                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                                  crossAxisCount: 2,
                                  childAspectRatio: 0.70,
                                  crossAxisSpacing: 12,
                                  mainAxisSpacing: 12,
                                ),
                                itemCount: filteredChallenges.length,
                                itemBuilder: (context, index) {
                                  final challenge = filteredChallenges[index];
                                  return FadeSlideIn(
                                    delay: Duration(milliseconds: 25 * (index % 10)),
                                    child: ChallengeCard(challenge: challenge, onTap: () => _openChallenge(challenge)),
                                  );
                                },
                              ),
                            ],

                            const SizedBox(height: 24),
                          ] else ...[
                            // Section header
                            _sectionHeader(_gridTitleFor(primaryTab)),
                            const SizedBox(height: 10),

                            if (storyList.isEmpty) ...[
                              const SizedBox(height: 40),
                              Center(
                                child: Column(
                                  children: [
                                    const Icon(Icons.search_off_rounded, color: AppTheme.textMuted, size: 40),
                                    const SizedBox(height: 10),
                                    Text(
                                      'No stories found${catalogProvider.selectedGenre != null ? ' for ${catalogProvider.selectedGenre}' : ''}',
                                      style: const TextStyle(color: AppTheme.textMuted, fontSize: 13),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 40),
                            ] else ...[
                              // Same card shell as every other tab — Top
                              // Ranked just adds a rank numeral + play count
                              // overlay, it never uses a differently-sized card.
                              GridView.builder(
                                shrinkWrap: true,
                                physics: const NeverScrollableScrollPhysics(),
                                padding: const EdgeInsets.symmetric(horizontal: 16),
                                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                                  crossAxisCount: 2,
                                  childAspectRatio: 0.70,
                                  crossAxisSpacing: 12,
                                  mainAxisSpacing: 12,
                                ),
                                itemCount: storyList.length,
                                itemBuilder: (context, index) {
                                  final story = storyList[index];
                                  return FadeSlideIn(
                                    delay: Duration(milliseconds: 25 * (index % 10)),
                                    child: StoryCard(
                                      story: story,
                                      onTap: () => _navigateToStory(story),
                                      rank: isTopRank ? index + 1 : null,
                                      playCount: isTopRank ? _formatPlayCount(story) : null,
                                    ),
                                  );
                                },
                              ),
                            ],

                            const SizedBox(height: 24),
                          ],
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSearchTab(BuildContext context) {
    return const KirdarSearchSheet();
  }

  Widget _buildChatsTab(BuildContext context) {
    final catalogProvider = Provider.of<CatalogProvider>(context);
    final activeList = catalogProvider.activeStories;

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Active Stories',
              style: TextStyle(color: AppTheme.textHigh, fontSize: 20, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 4),
            const Text('Continue your ongoing AI character chats',
                style: TextStyle(color: AppTheme.textMuted, fontSize: 13)),
            const SizedBox(height: 16),
            Expanded(
              child: RefreshIndicator(
                color: AppTheme.primary,
                backgroundColor: AppTheme.surface,
                onRefresh: () => catalogProvider.refresh(),
                child: activeList.isEmpty
                    ? ListView(
                        children: [
                          const SizedBox(height: 100),
                          Center(
                            child: Column(
                              children: [
                                const Icon(Icons.forum_outlined, size: 54, color: AppTheme.textMuted),
                                const SizedBox(height: 12),
                                const Text(
                                  'No active stories yet',
                                  style: TextStyle(color: AppTheme.textMuted, fontSize: 15),
                                ),
                                const SizedBox(height: 8),
                                TextButton(
                                  onPressed: () => setState(() => _currentNavIndex = 0),
                                  child: const Text('Browse Stories & Challenges',
                                      style: TextStyle(color: AppTheme.primary)),
                                ),
                              ],
                            ),
                          ),
                        ],
                      )
                    // Horizontal list rows — same layout language as the
                    // Messages/Chat list (cover thumbnail on the left, title
                    // + progress + a clear Continue action on the right)
                    // instead of the grid-of-posters treatment used for
                    // browsing. Active Stories is a "pick up where you left
                    // off" list, not a discovery surface, so it reads more
                    // like an inbox than a catalog.
                    : ListView.separated(
                        padding: const EdgeInsets.only(bottom: 16),
                        itemCount: activeList.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 10),
                        itemBuilder: (context, index) {
                          final story = activeList[index];
                          return FadeSlideIn(
                            delay: Duration(milliseconds: 25 * (index % 10)),
                            child: _ActiveStoryRow(
                              story: story,
                              onTap: () => _navigateToStory(story),
                              onContinueTap: () => _continueStory(story),
                            ),
                          );
                        },
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// One row on the Active Stories ("Chats") tab — a compact cover thumbnail,
/// title, a real progress indicator (messages sent vs. this story's
/// configured length), and an unmissable Continue action. Deliberately an
/// inbox-style row rather than a poster card: this tab is "pick up where you
/// left off," not "browse and discover," so it should read like the rest of
/// the Messages/Chat surface, not like the story catalog above it.
class _ActiveStoryRow extends StatefulWidget {
  final Story story;
  final VoidCallback onTap;
  final VoidCallback onContinueTap;

  const _ActiveStoryRow({
    required this.story,
    required this.onTap,
    required this.onContinueTap,
  });

  @override
  State<_ActiveStoryRow> createState() => _ActiveStoryRowState();
}

class _ActiveStoryRowState extends State<_ActiveStoryRow> {
  double _scale = 1.0;

  void _setPressed(bool pressed) => setState(() => _scale = pressed ? 0.98 : 1.0);

  @override
  Widget build(BuildContext context) {
    final story = widget.story;
    final sentCount = int.tryParse(story.messageCount) ?? 0;
    final maxMessages = story.maxMessages > 0 ? story.maxMessages : 1;
    final progress = (sentCount / maxMessages).clamp(0.0, 1.0);
    final isChallenge = story.contentType == 'challenge' || story.isChallenge;

    return GestureDetector(
      onTap: widget.onTap,
      onTapDown: (_) => _setPressed(true),
      onTapUp: (_) => _setPressed(false),
      onTapCancel: () => _setPressed(false),
      child: AnimatedScale(
        scale: _scale,
        duration: const Duration(milliseconds: 110),
        curve: Curves.easeOut,
        child: Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: AppTheme.cardBg,
            borderRadius: BorderRadius.circular(16),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withOpacity(0.35),
                blurRadius: 12,
                offset: const Offset(0, 5),
              ),
            ],
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // ── Cover thumbnail — square, rounded, consistent with the
              // rest of the app's card language rather than a full-bleed
              // poster (that treatment belongs to the browse/grid cards).
              ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: SizedBox(
                  width: 72,
                  height: 72,
                  child: CachedNetworkImage(
                    imageUrl: story.squareCoverUrl ??
                        story.verticalCoverUrl ??
                        story.coverUrl ??
                        'https://images.unsplash.com/photo-1544717305-2782549b5136?w=600&q=80',
                    fit: BoxFit.cover,
                    fadeInDuration: const Duration(milliseconds: 150),
                    placeholder: (_, __) => Container(color: AppTheme.surface),
                    errorWidget: (_, __, ___) => Container(
                      color: AppTheme.surface,
                      child: const Icon(Icons.menu_book_rounded, color: AppTheme.primary, size: 26),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              // ── Title, status line, progress bar ──────────────────────
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      story.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: AppTheme.textHigh,
                        fontSize: 14.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        Icon(
                          isChallenge ? Icons.emoji_events_rounded : Icons.auto_stories_rounded,
                          size: 12,
                          color: AppTheme.primary,
                        ),
                        const SizedBox(width: 4),
                        Flexible(
                          child: Text(
                            isChallenge
                                ? 'Challenge in progress'
                                : (story.genres.isNotEmpty ? story.genres.first : 'Story in progress'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(color: AppTheme.textMuted, fontSize: 11.5, fontWeight: FontWeight.w500),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 9),
                    // Real progress — messages sent so far against this
                    // story's configured length, the same numbers driving
                    // the chat screen's own progress UI, not a decorative
                    // placeholder bar.
                    ClipRRect(
                      borderRadius: BorderRadius.circular(3),
                      child: LinearProgressIndicator(
                        value: progress,
                        minHeight: 5,
                        backgroundColor: Colors.white.withOpacity(0.08),
                        valueColor: const AlwaysStoppedAnimation<Color>(AppTheme.primary),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '$sentCount / ${story.maxMessages} messages',
                      style: const TextStyle(color: AppTheme.textMuted, fontSize: 10.5, fontWeight: FontWeight.w600),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              // ── Continue action — explicit button, not just "the whole
              // row is tappable," so the next step is never ambiguous.
              GestureDetector(
                onTap: widget.onContinueTap,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(
                    color: AppTheme.primary,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.play_arrow_rounded, color: Colors.black, size: 15),
                      SizedBox(width: 2),
                      Text(
                        'Continue',
                        style: TextStyle(color: Colors.black, fontSize: 11.5, fontWeight: FontWeight.w800),
                      ),
                    ],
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

/// Draws the bottom nav bar's top glow line following the exact same
/// rounded-corner path as the bar itself (see the ClipRRect around
/// BottomNavigationBar above, also radius 26) — a soft blurred stroke
/// underneath a crisp hairline on top, both traced along that curved path
/// instead of a flat rectangle. This is what makes the glow's ends curve
/// smoothly down into the bar's corners instead of hitting the screen
/// edges as hard, straight-line cutoffs.
class _NavGlowPainter extends CustomPainter {
  final double radius;
  const _NavGlowPainter({required this.radius});

  Path _borderPath(Size size) {
    final r = radius.clamp(0.0, size.width / 2);
    return Path()
      ..moveTo(0, r)
      ..quadraticBezierTo(0, 0, r, 0)
      ..lineTo(size.width - r, 0)
      ..quadraticBezierTo(size.width, 0, size.width, r);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final path = _borderPath(size);
    final rect = Rect.fromLTWH(0, 0, size.width, radius + 2);
    final gradient = LinearGradient(
      colors: [
        AppTheme.primary.withOpacity(0.0),
        AppTheme.primary.withOpacity(0.12),
        AppTheme.primaryLight.withOpacity(0.20),
        AppTheme.primary.withOpacity(0.12),
        AppTheme.primary.withOpacity(0.0),
      ],
      stops: const [0.0, 0.25, 0.5, 0.75, 1.0],
    );
    final shader = gradient.createShader(rect);

    // Crisp hairline on top, same path, no blur.
    final linePaint = Paint()
      ..shader = shader
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0
      ..strokeCap = StrokeCap.round;
    canvas.drawPath(path, linePaint);
  }

  @override
  bool shouldRepaint(covariant _NavGlowPainter oldDelegate) => oldDelegate.radius != radius;
}

/// Icon + label chips for the For You page's "Popular Genres" section.
/// Tapping one jumps to the Stories tab pre-filtered by that genre.
class _PopularGenres extends StatelessWidget {
  final List<PopularGenre> genres;
  final ValueChanged<String> onGenreTap;
  const _PopularGenres({required this.genres, required this.onGenreTap});

  // Built-in fallback (label + icon) — used only until the Admin Panel's
  // Popular Genres list loads, or if it's ever left empty, so this row is
  // never blank. Real, admin-managed genres come from `genres` and render
  // with their uploaded icon image instead of one of these glyphs.
  static const List<Map<String, dynamic>> _fallback = [
    {'label': 'Romance', 'icon': Icons.favorite_rounded},
    {'label': 'Crime', 'icon': Icons.local_police_rounded},
    {'label': 'Horror', 'icon': Icons.dark_mode_rounded},
    {'label': 'Mystery', 'icon': Icons.search_rounded},
    {'label': 'Drama', 'icon': Icons.theater_comedy_rounded},
    {'label': 'Thriller', 'icon': Icons.bolt_rounded},
    {'label': 'Sci-Fi', 'icon': Icons.rocket_launch_rounded},
    {'label': 'Fantasy', 'icon': Icons.auto_fix_high_rounded},
  ];

  @override
  Widget build(BuildContext context) {
    final usingAdminGenres = genres.isNotEmpty;
    final itemCount = usingAdminGenres ? genres.length : _fallback.length;

    return SizedBox(
      height: 84,
      child: ListView.builder(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        itemCount: itemCount,
        itemBuilder: (context, index) {
          final label = usingAdminGenres ? genres[index].name : _fallback[index]['label'] as String;
          final iconUrl = usingAdminGenres ? genres[index].iconUrl : null;
          final fallbackIcon = usingAdminGenres ? Icons.local_fire_department_rounded : _fallback[index]['icon'] as IconData;

          return Padding(
            padding: const EdgeInsets.only(right: 14),
            child: GestureDetector(
              onTap: () => onGenreTap(label),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 56,
                    height: 56,
                    decoration: BoxDecoration(
                      color: AppTheme.surface,
                      shape: BoxShape.circle,
                      border: Border.all(color: Colors.white.withOpacity(0.08)),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: iconUrl != null
                        ? CachedNetworkImage(
                            imageUrl: iconUrl,
                            fit: BoxFit.cover,
                            errorWidget: (_, __, ___) => Icon(fallbackIcon, color: AppTheme.primary, size: 24),
                          )
                        : Icon(fallbackIcon, color: AppTheme.primary, size: 24),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: AppTheme.textMuted, fontSize: 11, fontWeight: FontWeight.w600),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

class _StickyCategoryTabBarDelegate extends SliverPersistentHeaderDelegate {
  final String selectedTab;
  final ValueChanged<String> onSelectTab;
  final bool showGenreBar;
  final String? selectedGenre;
  final ValueChanged<String?> onSelectGenre;
  final List<String> genres;

  _StickyCategoryTabBarDelegate({
    required this.selectedTab,
    required this.onSelectTab,
    required this.showGenreBar,
    required this.selectedGenre,
    required this.onSelectGenre,
    this.genres = const [],
  });

  // Must exactly match PrimaryTabBar's and GenreTagBar's own SizedBox
  // heights (36 and 28) — a pinned SliverPersistentHeader is given a TIGHT
  // height constraint equal to maxExtent/minExtent, and if the declared
  // extent doesn't match what the child actually renders at, the sliver's
  // paint/layout geometry disagree and Flutter throws (this is exactly what
  // crashed Home: paintExtent 36 vs the old, wrong layoutExtent 44).
  static const double _primaryHeight = 36.0;
  static const double _genreHeight = 28.0;

  @override
  Widget build(BuildContext context, double shrinkOffset, bool overlapsContent) {
    // Explicit SizedBox(height: maxExtent) forces the actual rendered size
    // to match the declared extent exactly, regardless of the children's
    // own intrinsic sizing — no reliance on Column/Container sizing rules.
    return SizedBox(
      height: maxExtent,
      child: Container(
        color: AppTheme.background,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            PrimaryTabBar(selectedTab: selectedTab, onSelectTab: onSelectTab),
            if (showGenreBar) GenreTagBar(selectedGenre: selectedGenre, onSelectGenre: onSelectGenre, genres: genres),
          ],
        ),
      ),
    );
  }

  @override
  double get maxExtent => showGenreBar ? _primaryHeight + _genreHeight : _primaryHeight;

  @override
  double get minExtent => showGenreBar ? _primaryHeight + _genreHeight : _primaryHeight;

  @override
  bool shouldRebuild(covariant _StickyCategoryTabBarDelegate oldDelegate) {
    return oldDelegate.selectedTab != selectedTab ||
        oldDelegate.showGenreBar != showGenreBar ||
        oldDelegate.selectedGenre != selectedGenre ||
        oldDelegate.genres.length != genres.length ||
        !_sameOrder(oldDelegate.genres, genres);
  }

  bool _sameOrder(List<String> a, List<String> b) {
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}

/// Horizontal wallet nudge shown on the default For You tab, right below
/// Top 10 This Week — a permanent, premium-looking prompt rather than
/// something buried only in Profile/Wallet. Black-to-gold gradient card
/// with the real KIRDAAR coin artwork and a single Top Up action straight
/// into the Wallet tab.
class _TopUpPromoCard extends StatelessWidget {
  final VoidCallback onTopUp;
  const _TopUpPromoCard({required this.onTopUp});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Container(
        padding: const EdgeInsets.fromLTRB(18, 16, 16, 16),
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            colors: [Color(0xFF1C1806), Color(0xFF2A2308), Color(0xFF15120A)],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: AppTheme.primary.withOpacity(0.22)),
        ),
        child: Row(
          children: [
            // Bare coin artwork, no colored circle — larger, with a soft
            // black glow behind it so it stands out as the card's focal
            // point against the dark gradient background.
            const GlowCoin(size: 46),
            const SizedBox(width: 6),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Your balance is low',
                    style: TextStyle(color: AppTheme.textHigh, fontSize: 14.5, fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'Top up now to keep your stories going.',
                    style: TextStyle(color: AppTheme.textMuted.withOpacity(0.9), fontSize: 12),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            GestureDetector(
              onTap: onTopUp,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                decoration: BoxDecoration(
                  gradient: AppTheme.goldGradient,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Text(
                  'Top Up',
                  style: TextStyle(color: Colors.black, fontSize: 13, fontWeight: FontWeight.w800),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
