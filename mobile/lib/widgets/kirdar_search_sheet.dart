import 'dart:async';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../models/story.dart';
import '../models/challenge.dart';
import '../models/search_result.dart';
import '../providers/auth_provider.dart';
import '../providers/chat_provider.dart';
import '../services/api_service.dart';
import '../theme/app_theme.dart';
import '../widgets/story_card.dart';
import '../widgets/challenge_card.dart';
import '../widgets/fade_slide_in.dart';
import '../widgets/pressable_scale.dart';
import '../screens/mission_briefing_screen.dart';
import '../screens/chat_screen.dart';
import '../screens/challenge_chat_screen.dart';
import '../screens/challenge_detail_screen.dart';
import '../utils/page_transitions.dart';

/// Kirdar's Search page — one unified search across Stories, Challenges, and
/// Genres, backed by GET /catalog/search. Deliberately card-based (StoryCard
/// / ChallengeCard, the same shells the rest of the app already uses) rather
/// than plain text rows, so results feel like the same browsable, premium
/// catalog Home does, not a bolted-on list view. Kept as a full page (not an
/// actual bottom sheet) since it lives inline as one of CatalogScreen's
/// IndexedStack tabs — the old drag-handle/close-button chrome that made
/// sense for a real modal has been dropped.
class KirdarSearchSheet extends StatefulWidget {
  const KirdarSearchSheet({super.key});

  @override
  State<KirdarSearchSheet> createState() => _KirdarSearchSheetState();
}

class _KirdarSearchSheetState extends State<KirdarSearchSheet> {
  final TextEditingController _searchController = TextEditingController();
  Timer? _debounce;
  String _query = '';
  SearchResult? _result;
  bool _loading = true;
  String? _error;
  // 'all' | 'stories' | 'challenges' — a persistent filter, independent of
  // the search query, so there's always a way to browse everything (or just
  // one content type) without having to type anything.
  String _filter = 'all';

  @override
  void initState() {
    super.initState();
    _runSearch('');
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  void _onQueryChanged(String value) {
    setState(() => _query = value);
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 350), () => _runSearch(value.trim()));
  }

  Future<void> _runSearch(String query) async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final result = await ApiService.search(query);
      if (!mounted) return;
      setState(() {
        _result = result;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = 'Could not search right now — pull down to retry.';
        _loading = false;
      });
    }
  }

  void _onGenreTap(String genre) {
    _searchController.text = genre;
    setState(() => _query = genre);
    _runSearch(genre);
  }

  Future<void> _openStory(Story story) async {
    final isChallengeStory = story.contentType == 'challenge' || story.isChallenge;
    if (isChallengeStory) {
      Navigator.push(context, fastRoute(MissionBriefingScreen(story: story)));
      return;
    }
    final authProvider = Provider.of<AuthProvider>(context, listen: false);
    final chatProvider = Provider.of<ChatProvider>(context, listen: false);
    final token = await authProvider.getValidAccessToken();
    if (!mounted || token == null) return;
    chatProvider.initConversation(story, token, (updatedCoins) {
      authProvider.updateUserCoins(updatedCoins);
    });
    Navigator.push(context, fastRoute(const ChatScreen()));
  }

  void _openChallenge(Challenge challenge) {
    final inProgress = challenge.challengeConversationId != null && !challenge.isCompleted;
    Navigator.push(
      context,
      fastRoute(inProgress ? ChallengeChatScreen(challenge: challenge) : ChallengeDetailScreen(challenge: challenge)),
    ).then((_) {
      _runSearch(_query);
    });
  }

  @override
  Widget build(BuildContext context) {
    final result = _result;
    final isBrowsing = _query.isEmpty;

    return SafeArea(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Search', style: TextStyle(color: AppTheme.textHigh, fontSize: 22, fontWeight: FontWeight.w800)),
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  decoration: BoxDecoration(
                    color: AppTheme.surface,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: Colors.white.withOpacity(0.08)),
                  ),
                  child: TextField(
                    controller: _searchController,
                    style: const TextStyle(color: AppTheme.textHigh, fontSize: 14),
                    onChanged: _onQueryChanged,
                    decoration: InputDecoration(
                      icon: const Icon(Icons.search_rounded, color: AppTheme.primary, size: 20),
                      hintText: 'Search stories, challenges, genres...',
                      hintStyle: const TextStyle(color: AppTheme.textMuted, fontSize: 13),
                      border: InputBorder.none,
                      isDense: true,
                      contentPadding: const EdgeInsets.symmetric(vertical: 14),
                      suffixIcon: _query.isNotEmpty
                          ? IconButton(
                              icon: const Icon(Icons.clear_rounded, color: AppTheme.textMuted, size: 18),
                              onPressed: () {
                                _searchController.clear();
                                _onQueryChanged('');
                              },
                            )
                          : null,
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    _filterChip('All', 'all'),
                    const SizedBox(width: 8),
                    _filterChip('Stories', 'stories'),
                    const SizedBox(width: 8),
                    _filterChip('Challenges', 'challenges'),
                  ],
                ),
              ],
            ),
          ),
          Expanded(
            child: RefreshIndicator(
              color: AppTheme.primary,
              onRefresh: () => _runSearch(_query),
              child: _loading && result == null
                  ? const Center(child: CircularProgressIndicator(color: AppTheme.primary))
                  : _error != null
                      ? ListView(
                          children: [
                            const SizedBox(height: 80),
                            Center(child: Text(_error!, style: const TextStyle(color: AppTheme.textMuted, fontSize: 13))),
                          ],
                        )
                      : result == null
                          ? const SizedBox.shrink()
                          : _buildResults(result, isBrowsing),
            ),
          ),
        ],
      ),
    );
  }

  Widget _filterChip(String label, String value) {
    final selected = _filter == value;
    return PressableScale(
      pressedScale: 0.94,
      onTap: () => setState(() => _filter = value),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
        decoration: BoxDecoration(
          color: selected ? AppTheme.primary : AppTheme.surface,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: selected ? AppTheme.primary : Colors.white.withOpacity(0.08)),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: selected ? Colors.black : AppTheme.textMuted,
            fontSize: 12.5,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }

  Widget _buildResults(SearchResult result, bool isBrowsing) {
    final showStories = _filter != 'challenges';
    final showChallenges = _filter != 'stories';
    final showGenres = _filter == 'all';

    final nothingToShowForFilter =
        (!showStories || result.stories.isEmpty) && (!showChallenges || result.challenges.isEmpty);

    if (!isBrowsing && nothingToShowForFilter) {
      return ListView(
        children: [
          const SizedBox(height: 80),
          Center(
            child: Column(
              children: [
                Icon(Icons.search_off_rounded, size: 44, color: AppTheme.textMuted.withOpacity(0.5)),
                const SizedBox(height: 12),
                Text('No results for "${result.query}"', style: const TextStyle(color: AppTheme.textMuted, fontSize: 13)),
                const SizedBox(height: 4),
                const Text('Try a different title, genre, or character name',
                    style: TextStyle(color: AppTheme.textFaint, fontSize: 11)),
              ],
            ),
          ),
        ],
      );
    }

    return ListView(
      padding: const EdgeInsets.only(bottom: 24),
      children: [
        if (showGenres && result.genres.isNotEmpty) ...[
          _sectionLabel(isBrowsing ? 'Browse Genres' : 'Genres'),
          const SizedBox(height: 10),
          SizedBox(
            height: 36,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              itemCount: result.genres.length,
              separatorBuilder: (_, __) => const SizedBox(width: 8),
              itemBuilder: (context, index) {
                final genre = result.genres[index];
                return FadeSlideIn(
                  delay: Duration(milliseconds: 20 * (index % 10)),
                  child: PressableScale(
                    pressedScale: 0.94,
                    onTap: () => _onGenreTap(genre.name),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                      decoration: BoxDecoration(
                        color: AppTheme.surface,
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(color: Colors.white.withOpacity(0.08)),
                      ),
                      child: Text(genre.name, style: const TextStyle(color: AppTheme.textHigh, fontSize: 12.5, fontWeight: FontWeight.w600)),
                    ),
                  ),
                );
              },
            ),
          ),
          const SizedBox(height: 22),
        ],
        if (showStories && result.stories.isNotEmpty) ...[
          _sectionLabel(isBrowsing ? 'Trending Stories' : 'Stories'),
          const SizedBox(height: 10),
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
            itemCount: result.stories.length,
            itemBuilder: (context, index) {
              final story = result.stories[index];
              return FadeSlideIn(
                delay: Duration(milliseconds: 25 * (index % 10)),
                child: StoryCard(story: story, onTap: () => _openStory(story)),
              );
            },
          ),
          const SizedBox(height: 22),
        ],
        if (showChallenges && result.challenges.isNotEmpty) ...[
          _sectionLabel('Challenges'),
          const SizedBox(height: 10),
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
            itemCount: result.challenges.length,
            itemBuilder: (context, index) {
              final challenge = result.challenges[index];
              return FadeSlideIn(
                delay: Duration(milliseconds: 25 * (index % 10)),
                child: ChallengeCard(challenge: challenge, onTap: () => _openChallenge(challenge)),
              );
            },
          ),
          const SizedBox(height: 22),
        ],
      ],
    );
  }

  Widget _sectionLabel(String text) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Text(text, style: const TextStyle(color: AppTheme.textHigh, fontSize: 15, fontWeight: FontWeight.w700)),
    );
  }
}
