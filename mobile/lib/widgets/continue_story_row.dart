import 'package:flutter/material.dart';
import 'package:cached_network_image/cached_network_image.dart';
import '../models/story.dart';
import '../theme/app_theme.dart';

/// Represents the STORY the player is mid-way through, not a character —
/// title and story cover art, not a character's name and portrait. A
/// player can be "continuing" a story regardless of which character is
/// currently on screen, so the card has to say "this is where you left
/// off in Blackout Mein Katal," not "this is a picture of SI Kavya."
class ContinueStoryRow extends StatelessWidget {
  final List<Story> stories;
  final Function(Story) onStoryTap;

  const ContinueStoryRow({
    super.key,
    required this.stories,
    required this.onStoryTap,
  });

  @override
  Widget build(BuildContext context) {
    if (stories.isEmpty) return const SizedBox.shrink();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Padding(
          padding: EdgeInsets.symmetric(horizontal: 16),
          child: Text(
            'Continue Your Story',
            style: TextStyle(
              color: AppTheme.textHigh,
              fontSize: 17,
              fontWeight: FontWeight.bold,
            ),
          ),
        ),
        const SizedBox(height: 12),
        SizedBox(
          // Wider tile + 2-line title budget so titles like "Blackout Mein
          // Katal" render in full instead of ellipsizing after ~6 chars.
          height: 138,
          child: ListView.builder(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            itemCount: stories.length,
            itemBuilder: (context, index) {
              final story = stories[index];

              return GestureDetector(
                onTap: () => onStoryTap(story),
                child: Container(
                  width: 96,
                  margin: const EdgeInsets.symmetric(horizontal: 6),
                  child: Column(
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(14),
                        child: SizedBox(
                          width: 96,
                          height: 96,
                          // Square crop — this is exactly the "smaller
                          // story list" square-image use case. Falls back
                          // to the landscape cover if a dedicated square
                          // image hasn't been set for this story.
                          child: CachedNetworkImage(
                            imageUrl: story.squareCoverUrl ??
                                story.coverUrl ??
                                'https://images.unsplash.com/photo-1544717305-2782549b5136?w=600&q=80',
                            fit: BoxFit.cover,
                            fadeInDuration: const Duration(milliseconds: 150),
                            placeholder: (_, __) => Container(color: AppTheme.surface),
                            errorWidget: (_, __, ___) => Container(
                              color: AppTheme.surface,
                              child: const Icon(Icons.menu_book_rounded, color: AppTheme.primary, size: 28),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        story.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: AppTheme.textHigh,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          height: 1.25,
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}
