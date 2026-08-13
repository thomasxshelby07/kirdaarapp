import 'package:flutter/material.dart';
import 'package:cached_network_image/cached_network_image.dart';
import '../models/story.dart';
import '../theme/app_theme.dart';

class FeaturedCarousel extends StatelessWidget {
  final List<Story> stories;
  final Function(Story) onStoryTap;

  const FeaturedCarousel({
    super.key,
    required this.stories,
    required this.onStoryTap,
  });

  @override
  Widget build(BuildContext context) {
    if (stories.isEmpty) return const SizedBox.shrink();

    return SizedBox(
      height: 180,
      child: PageView.builder(
        controller: PageController(viewportFraction: 0.94),
        itemCount: stories.length,
        itemBuilder: (context, index) {
          final story = stories[index];
          return GestureDetector(
            onTap: () => onStoryTap(story),
            child: Container(
              margin: const EdgeInsets.symmetric(horizontal: 4),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(16),
                // Landscape cover — this is exactly what the Featured
                // section is for. Cached to disk so re-scrolling the
                // carousel, and every future app open, doesn't re-fetch it.
                image: DecorationImage(
                  image: CachedNetworkImageProvider(
                    story.coverUrl ?? 'https://images.unsplash.com/photo-1544717305-2782549b5136?w=600&q=80',
                  ),
                  fit: BoxFit.cover,
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withOpacity(0.4),
                    blurRadius: 10,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
              child: Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(16),
                  // Bottom fade made much stronger (for title/metadata
                  // legibility), top fade made very subtle instead of the
                  // near-symmetric dark-both-ends look this used to have —
                  // the image itself should read clearly at the top.
                  gradient: LinearGradient(
                    colors: [
                      Colors.black.withOpacity(0.92),
                      Colors.transparent,
                      Colors.black.withOpacity(0.10),
                    ],
                    stops: const [0.0, 0.55, 1.0],
                    begin: Alignment.bottomCenter,
                    end: Alignment.topCenter,
                  ),
                ),
                // Title stays prominent but smaller/lighter than before;
                // rating/chat-count metadata is pushed into one small pill
                // in the bottom-right corner instead of stacking below the
                // title — keeps this reading as a clean hero visual, not
                // another card full of chrome. No buttons on this card.
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Expanded(
                      child: Text(
                        story.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          height: 1.15,
                          shadows: [Shadow(color: Colors.black54, blurRadius: 8, offset: Offset(0, 1))],
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
                      decoration: BoxDecoration(
                        color: Colors.black.withOpacity(0.4),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.local_fire_department_rounded, color: AppTheme.primary, size: 11),
                          const SizedBox(width: 3),
                          Text(
                            story.messageCount,
                            style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w700),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
