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

  // Circle diameter defined once, referenced everywhere below (width,
  // height, row height, tile width) instead of repeating the same magic
  // number in several places — keeps the circle an actual circle (equal
  // width/height can never drift out of sync) and makes resizing later a
  // one-line change.
  static const double _diameter = 84;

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
          // Circle + spacing + 2-line title budget below it.
          height: _diameter + 6 + 32,
          child: ListView.builder(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            itemCount: stories.length,
            itemBuilder: (context, index) {
              final story = stories[index];

              return GestureDetector(
                onTap: () => onStoryTap(story),
                child: Container(
                  width: _diameter + 12,
                  margin: const EdgeInsets.symmetric(horizontal: 6),
                  child: Column(
                    children: [
                      // Full circular clip — ClipOval (not a rounded rect)
                      // is what makes this an actual circle rather than a
                      // very-rounded square. BoxFit.cover inside a square
                      // (diameter x diameter) bounding box always fills it
                      // fully with no stretching or distortion, regardless
                      // of the source image's own aspect ratio.
                      ClipOval(
                        child: SizedBox(
                          width: _diameter,
                          height: _diameter,
                          // Existing square story image asset, unchanged —
                          // squareCoverUrl first, falling back to the
                          // landscape cover only for stories that don't
                          // have a square one uploaded yet.
                          child: CachedNetworkImage(
                            imageUrl: story.squareCoverUrl ??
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
