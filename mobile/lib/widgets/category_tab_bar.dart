import 'package:flutter/material.dart';
import '../theme/app_theme.dart';

/// The primary navigation filter row — For You / New Releases / Top Ranked /
/// Stories / Challenges. These are the core sections of the Home page; each
/// one changes what layout is shown, not just what's filtered (For You shows
/// Featured + Continue Your Story, New Releases doesn't, Top Ranked uses a
/// completely different card design, etc.) — see catalog_screen.dart.
class PrimaryTabBar extends StatelessWidget {
  final String selectedTab;
  final Function(String) onSelectTab;

  const PrimaryTabBar({
    super.key,
    required this.selectedTab,
    required this.onSelectTab,
  });

  static const List<Map<String, String>> tabs = [
    {'id': 'for_you', 'label': 'For You'},
    {'id': 'new_release', 'label': 'New Releases'},
    {'id': 'top_rank', 'label': 'Top Ranked'},
    {'id': 'story', 'label': 'Stories'},
    {'id': 'challenges', 'label': 'Challenges'},
  ];

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 36,
      child: ListView.builder(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        itemCount: tabs.length,
        itemBuilder: (context, index) {
          final tab = tabs[index];
          final isSelected = selectedTab == tab['id'];

          return GestureDetector(
            onTap: () => onSelectTab(tab['id']!),
            child: Container(
              margin: const EdgeInsets.only(right: 20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Text(
                    tab['label']!,
                    style: TextStyle(
                      color: isSelected ? AppTheme.textHigh : AppTheme.textMuted,
                      fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
                      fontSize: 15,
                    ),
                  ),
                  const SizedBox(height: 4),
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 200),
                    height: 2.5,
                    width: isSelected ? 24 : 0,
                    decoration: BoxDecoration(
                      color: AppTheme.primary,
                      borderRadius: BorderRadius.circular(2),
                    ),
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

/// Secondary category tags — English / Drama / Romance / Mystery / Horror /
/// Crime / etc. Independent of, and layered on top of, whichever primary
/// tab is selected above (never shown on For You — see catalog_screen.dart).
/// Deliberately plain: just text in a row, no per-item boxed/button
/// treatment — the only visual cue for the active one is color, weight, and
/// a hairline underline, echoing PrimaryTabBar's own underline language so
/// the two bars read as one connected, lightweight filter system.
/// "All" is always present and is the default selection (selectedGenre ==
/// null means "All" is active).
class GenreTagBar extends StatelessWidget {
  final String? selectedGenre;
  final Function(String?) onSelectGenre;
  // Admin-managed Popular Genres, already sorted by sort_order — this bar
  // must always match that same list and order (that's the whole point of
  // it being admin-configurable). Falls back to the built-in default list
  // only until the real list has loaded, so the bar is never blank.
  final List<String>? genres;

  const GenreTagBar({
    super.key,
    required this.selectedGenre,
    required this.onSelectGenre,
    this.genres,
  });

  static const List<String> _fallbackGenres = [
    'English',
    'Drama',
    'Romance',
    'Mystery',
    'Horror',
    'Crime',
    'Thriller',
  ];

  @override
  Widget build(BuildContext context) {
    final effectiveGenres = (genres != null && genres!.isNotEmpty) ? genres! : _fallbackGenres;
    // "All" occupies index 0 and isn't part of the genre list itself — it's
    // the null-genre state, not a real category value sent to the backend.
    final itemCount = effectiveGenres.length + 1;

    return SizedBox(
      height: 28,
      child: Align(
        alignment: Alignment.topCenter,
        child: ListView.builder(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.fromLTRB(16, 2, 16, 0),
          itemCount: itemCount,
          itemBuilder: (context, index) {
            final isAll = index == 0;
            final genre = isAll ? null : effectiveGenres[index - 1];
            final label = isAll ? 'All' : genre!;
            final isSelected = isAll ? selectedGenre == null : selectedGenre?.toLowerCase() == genre!.toLowerCase();

            return Padding(
              padding: const EdgeInsets.only(right: 18),
              child: GestureDetector(
                onTap: () => onSelectGenre(isAll ? null : (isSelected ? null : genre)),
                behavior: HitTestBehavior.opaque,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Text(
                      label,
                      style: TextStyle(
                        color: isSelected ? AppTheme.primary : AppTheme.textMuted,
                        fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                        fontSize: 12,
                      ),
                    ),
                    const SizedBox(height: 3),
                    AnimatedContainer(
                      duration: const Duration(milliseconds: 150),
                      height: 1.5,
                      width: isSelected ? 14 : 0,
                      decoration: BoxDecoration(
                        color: AppTheme.primary,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}
