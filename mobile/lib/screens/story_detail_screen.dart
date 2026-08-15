import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:share_plus/share_plus.dart';
import '../models/story.dart';
import '../providers/auth_provider.dart';
import '../providers/chat_provider.dart';
import '../theme/app_theme.dart';
import '../widgets/gradient_button.dart';
import '../widgets/story_comments_section.dart';
import 'chat_screen.dart';
import 'auth_screen.dart';
import '../utils/page_transitions.dart';
import '../utils/share_links.dart';

class StoryDetailScreen extends StatefulWidget {
  final Story story;

  const StoryDetailScreen({super.key, required this.story});

  @override
  State<StoryDetailScreen> createState() => _StoryDetailScreenState();
}

class _StoryDetailScreenState extends State<StoryDetailScreen> {
  final PageController _galleryController = PageController();
  int _currentGalleryPage = 0;

  @override
  void dispose() {
    _galleryController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final story = widget.story;
    final hasGallery = story.galleryImageUrls.isNotEmpty;

    return Scaffold(
      backgroundColor: AppTheme.background,
      body: CustomScrollView(
        slivers: [
          // ── Hero Cover Image ────────────────────────────────────────────
          SliverAppBar(
            expandedHeight: MediaQuery.of(context).size.height * 0.45,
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
                    child: Icon(Icons.arrow_back_ios_new_rounded, color: Colors.white, size: 18),
                  ),
                ),
              ),
            ),
            actions: [
              Padding(
                padding: const EdgeInsets.all(8),
                child: GestureDetector(
                  onTap: () => Share.share(buildStoryShareText(story)),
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
                  // Cover image (square cover preferred)
                  CachedNetworkImage(
                    imageUrl: story.squareCoverUrl ?? story.coverUrl ?? story.verticalCoverUrl ?? 'https://images.unsplash.com/photo-1573496359142-b8d87734a5a2?w=600&q=80',
                    fit: BoxFit.cover,
                    fadeInDuration: const Duration(milliseconds: 150),
                    placeholder: (_, __) => Container(color: AppTheme.surface),
                    errorWidget: (_, __, ___) => Container(
                      color: AppTheme.surface,
                      child: const Center(child: Icon(Icons.auto_stories_rounded, size: 72, color: AppTheme.primary)),
                    ),
                  ),
                  // Gradient overlay
                  Container(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: [
                          Colors.black.withOpacity(0.15),
                          Colors.transparent,
                          Colors.black.withOpacity(0.15),
                          Colors.black.withOpacity(0.35),
                        ],
                        stops: const [0.0, 0.3, 0.7, 1.0],
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                      ),
                    ),
                  ),
                  // Bottom fade to background
                  Positioned(
                    bottom: 0,
                    left: 0,
                    right: 0,
                    height: 70,
                    child: Container(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: [
                            AppTheme.background.withOpacity(0.0),
                            AppTheme.background.withOpacity(0.45),
                            AppTheme.background,
                          ],
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                        ),
                      ),
                    ),
                  ),
                  // Genre tags overlay on cover
                  Positioned(
                    bottom: 24,
                    left: 20,
                    child: Wrap(
                      spacing: 6,
                      children: story.genres.take(3).map((g) {
                        return Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                          decoration: BoxDecoration(
                            color: Colors.black.withOpacity(0.55),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: Colors.white.withOpacity(0.2)),
                          ),
                          child: Text(g, style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w600)),
                        );
                      }).toList(),
                    ),
                  ),
                ],
              ),
            ),
          ),

          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // ── Title ──────────────────────────────────────────────────
                  Text(
                    story.title,
                    style: const TextStyle(
                      color: AppTheme.textHigh,
                      fontSize: 24,
                      fontWeight: FontWeight.w800,
                      height: 1.2,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      const Icon(Icons.chat_bubble_outline_rounded, color: AppTheme.textMuted, size: 13),
                      const SizedBox(width: 4),
                      // Real play count (CatalogService.attachPlayCounts) — this
                      // used to show story.messageCount here, which is the
                      // story's own internal turn-count field, not how many
                      // people have actually played it. That read as a "plays"
                      // stat but wasn't one.
                      Text(
                        story.totalPlays >= 1000
                            ? '${(story.totalPlays / 1000).toStringAsFixed(1)}K plays'
                            : '${story.totalPlays} plays',
                        style: const TextStyle(color: AppTheme.textMuted, fontSize: 12),
                      ),
                      const SizedBox(width: 12),
                      const Icon(Icons.monetization_on_outlined, color: AppTheme.primary, size: 13),
                      const SizedBox(width: 4),
                      Text('${story.costPerMessage} coins/turn', style: const TextStyle(color: AppTheme.primary, fontSize: 12)),
                    ],
                  ),

                  const SizedBox(height: 20),

                  // ── Goal — distinct from "Your Role" below.
                  if (story.goalText != null && story.goalText!.trim().isNotEmpty) ...[
                    const _SectionHeader(title: 'Goal'),
                    const SizedBox(height: 10),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: AppTheme.surface,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: Colors.white.withOpacity(0.08)),
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Icon(Icons.my_location_rounded, color: AppTheme.primary, size: 18),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              story.goalText!,
                              style: const TextStyle(color: AppTheme.textHigh, fontSize: 14, height: 1.5),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 20),
                  ],

                  // ── About ───────────────────────────────────────────────────
                  const _SectionHeader(title: 'About'),
                  const SizedBox(height: 10),
                  Text(
                    story.about ?? 'Step into this living story world where your choices shape the narrative.',
                    style: const TextStyle(color: AppTheme.textMuted, fontSize: 14, height: 1.6),
                  ),
                  const SizedBox(height: 20),

                  // ── Cast & Characters Roster ────────────────────────────────
                  _buildCharactersRoster(story),

                  // ── Player Role Section ─────────────────────────────────────
                  // The role's "name" is always the player's own account
                  // name now (Story Guide's "Player Role Name" field is
                  // gone) — only the Role Description is still authored
                  // per-story, so this section shows the account name plus
                  // whatever description the story defines.
                  if ((Provider.of<AuthProvider>(context, listen: false).user?.displayName?.trim().isNotEmpty ?? false) ||
                      story.playerRoleDescription != null) ...[
                    const _SectionHeader(title: 'Your Role'),
                    const SizedBox(height: 10),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: AppTheme.primary.withOpacity(0.08),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: AppTheme.primary.withOpacity(0.25)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Builder(builder: (_) {
                            final playerName =
                                Provider.of<AuthProvider>(context, listen: false).user?.displayName;
                            if (playerName == null || playerName.trim().isEmpty) return const SizedBox.shrink();
                            return Row(
                              children: [
                                const Icon(Icons.person_pin_rounded, color: AppTheme.primary, size: 18),
                                const SizedBox(width: 8),
                                Text(
                                  playerName,
                                  style: const TextStyle(color: AppTheme.primary, fontWeight: FontWeight.bold, fontSize: 15),
                                ),
                              ],
                            );
                          }),
                          if (story.playerRoleDescription != null) ...[
                            const SizedBox(height: 8),
                            Text(
                              story.playerRoleDescription!,
                              style: const TextStyle(color: AppTheme.textMuted, fontSize: 13, height: 1.5),
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: 20),
                  ],

                  // ── Image Gallery (Scene Images) ────────────────────────────
                  if (hasGallery) ...[
                    _buildGallery(story),
                    const SizedBox(height: 20),
                  ],

                  // Story Variables and Personality traits are gameplay-only
                  // information — they belong inside the active story where
                  // they actually update, not on this pre-read page. Removed
                  // to keep the details screen focused on what a player needs
                  // before starting.

                  // ── Play Guide — genuine "how to play" tips, distinct from
                  // the Role and Goal sections above. ─────────────────────────
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: AppTheme.surface,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: AppTheme.primary.withOpacity(0.25)),
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.lightbulb_rounded, color: AppTheme.primary, size: 18),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            story.playGuideText ??
                                'Act in-character, respond naturally, and let the story unfold through your choices.',
                            style: const TextStyle(color: AppTheme.narrationText, fontSize: 12, height: 1.4),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 20),

                  // ── Comments ─────────────────────────────────────────────
                  StoryCommentsSection(storyId: story.id),

                  // Bottom padding so the last content clears the sticky
                  // CTA bar living in bottomNavigationBar below — the button
                  // itself no longer scrolls away with the page.
                  const SizedBox(height: 100),
                ],
              ),
            ),
          ),
        ],
      ),
      bottomNavigationBar: _buildStickyCta(context, story),
    );
  }

  // ── Sticky Bottom CTA ────────────────────────────────────────────────────
  // Always reachable without scrolling — a subtle gradient fade behind it
  // keeps content underneath legible instead of a hard-edged bar.

  Widget _buildStickyCta(BuildContext context, Story story) {
    return Container(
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
        child: Row(
          children: [
            Expanded(
              child: GradientButton(
                text: 'BEGIN STORY',
                icon: Icons.play_arrow_rounded,
                onPressed: () async {
                  final authProvider = Provider.of<AuthProvider>(context, listen: false);
                  final chatProvider = Provider.of<ChatProvider>(context, listen: false);

                  // Proactively refreshed if the access token is stale — the
                  // socket gateway now rejects unverifiable/expired tokens
                  // outright instead of silently accepting them, so this has to
                  // be current before the socket ever tries to connect.
                  final token = await authProvider.getValidAccessToken();
                  if (!context.mounted) return;
                  if (token == null) {
                    // getValidAccessToken returns null in exactly one case now:
                    // the session's token was genuinely dead and couldn't be
                    // refreshed, so it force-logged-out. Say so and send them
                    // to log back in, rather than leaving the button looking
                    // like it silently did nothing on a screen where nothing
                    // else will work either now that they're signed out.
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('Your session expired. Please log in again.')),
                    );
                    Navigator.of(context).pushAndRemoveUntil(
                      MaterialPageRoute(builder: (_) => const AuthScreen()),
                      (route) => false,
                    );
                    return;
                  }

                  chatProvider.initConversation(
                    story,
                    token,
                    (updatedCoins) => authProvider.updateUserCoins(updatedCoins),
                  );

                  Navigator.push(context, fastRoute(const ChatScreen()));
                },
              ),
            ),
            const SizedBox(width: 12),
            GestureDetector(
              onTap: () => Share.share(buildStoryShareText(story)),
              child: Container(
                height: 52, // Matches GradientButton default height
                width: 52,
                decoration: BoxDecoration(
                  color: AppTheme.surfaceElevated,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: Colors.white.withOpacity(0.08)),
                ),
                child: const Icon(Icons.share_rounded, color: AppTheme.primary, size: 20),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ── Cast & Characters Roster ──────────────────────────────────────────────

  Widget _buildCharactersRoster(Story story) {
    // The player's own roster card now always uses their real account name
    // — stories no longer author a fixed "Your Role Name," so there's
    // nothing per-story to fall back to or be missing here.
    final playerName = Provider.of<AuthProvider>(context, listen: false).user?.displayName;
    final hasPlayer = playerName != null && playerName.trim().isNotEmpty;
    if (story.allCharacters.isEmpty && !hasPlayer) return const SizedBox.shrink();

    final totalCount = story.allCharacters.length + (hasPlayer ? 1 : 0);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const _SectionHeader(title: 'Cast & Characters'),
        const SizedBox(height: 12),
        SizedBox(
          height: 90,
          child: ListView.builder(
            scrollDirection: Axis.horizontal,
            itemCount: totalCount,
            itemBuilder: (context, index) {
              if (hasPlayer && index == 0) {
                // Player's own character card
                return Container(
                  width: 200,
                  margin: const EdgeInsets.only(right: 12),
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: AppTheme.primary.withOpacity(0.08),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: AppTheme.primary,
                      width: 1.5,
                    ),
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 44,
                        height: 44,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: AppTheme.primary.withOpacity(0.12),
                          border: Border.all(
                            color: AppTheme.primary,
                            width: 1.5,
                          ),
                        ),
                        child: const Center(
                          child: Icon(Icons.face_retouching_natural_rounded, color: AppTheme.primary, size: 22),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Text(
                              playerName!,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: AppTheme.textHigh,
                                fontSize: 13,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            const SizedBox(height: 2),
                            const Text(
                              'You (Player)',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: AppTheme.primary,
                                fontSize: 10,
                                fontWeight: FontWeight.bold,
                                height: 1.2,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                );
              }

              final charIndex = hasPlayer ? index - 1 : index;
              final char = story.allCharacters[charIndex];
              final avatarUrl = char.avatarUrl;
              return Container(
                width: 200,
                margin: const EdgeInsets.only(right: 12),
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: AppTheme.surfaceElevated,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: char.isPrimary 
                        ? AppTheme.primary.withOpacity(0.45) 
                        : Colors.white.withOpacity(0.06),
                    width: char.isPrimary ? 1.5 : 1.0,
                  ),
                ),
                child: Row(
                  children: [
                    Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: char.isPrimary ? AppTheme.primary : Colors.white24,
                          width: char.isPrimary ? 1.5 : 1.0,
                        ),
                      ),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(22),
                        child: avatarUrl != null && avatarUrl.isNotEmpty
                            ? CachedNetworkImage(
                                imageUrl: avatarUrl,
                                fit: BoxFit.cover,
                                placeholder: (_, __) => Container(color: AppTheme.surface),
                                errorWidget: (_, __, ___) => const Icon(Icons.person_rounded, color: Colors.white38, size: 20),
                              )
                            : const Icon(Icons.person_rounded, color: Colors.white38, size: 20),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text(
                            char.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: AppTheme.textHigh,
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            char.roleOfCharacter ?? (char.isPrimary ? 'Primary Character' : 'NPC'),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: AppTheme.textMuted,
                              fontSize: 10,
                              height: 1.2,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 20),
      ],
    );
  }

  // ── Gallery Widget ──────────────────────────────────────────────────────────

  Widget _buildGallery(Story story) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _SectionHeader(title: 'Scenes'),
        const SizedBox(height: 10),
        SizedBox(
          height: 180,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(14),
            child: PageView.builder(
              controller: _galleryController,
              itemCount: story.galleryImageUrls.length,
              onPageChanged: (i) => setState(() => _currentGalleryPage = i),
              itemBuilder: (_, i) {
                return Container(
                  margin: const EdgeInsets.only(right: 0),
                  child: CachedNetworkImage(
                    imageUrl: story.galleryImageUrls[i],
                    fit: BoxFit.cover,
                    fadeInDuration: const Duration(milliseconds: 150),
                    placeholder: (_, __) => Container(color: AppTheme.surface),
                    errorWidget: (_, __, ___) => Container(
                      color: AppTheme.surface,
                      child: const Center(child: Icon(Icons.image_outlined, color: AppTheme.textMuted, size: 32)),
                    ),
                  ),
                );
              },
            ),
          ),
        ),
        if (story.galleryImageUrls.length > 1) ...[
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: List.generate(story.galleryImageUrls.length, (i) {
              return Container(
                width: _currentGalleryPage == i ? 16 : 6,
                height: 6,
                margin: const EdgeInsets.symmetric(horizontal: 3),
                decoration: BoxDecoration(
                  color: _currentGalleryPage == i ? AppTheme.primary : AppTheme.textMuted.withOpacity(0.4),
                  borderRadius: BorderRadius.circular(3),
                ),
              );
            }),
          ),
        ],
      ],
    );
  }

}

class _SectionHeader extends StatelessWidget {
  final String title;
  const _SectionHeader({required this.title});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Container(width: 3, height: 16, decoration: BoxDecoration(color: AppTheme.primary, borderRadius: BorderRadius.circular(2))),
        const SizedBox(width: 8),
        Text(title, style: const TextStyle(color: AppTheme.textHigh, fontSize: 16, fontWeight: FontWeight.bold)),
      ],
    );
  }
}
