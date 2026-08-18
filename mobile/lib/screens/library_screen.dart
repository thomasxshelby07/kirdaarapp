import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:cached_network_image/cached_network_image.dart';
import '../providers/auth_provider.dart';
import '../providers/library_provider.dart';
import '../models/book.dart';
import '../theme/app_theme.dart';
import '../widgets/fade_slide_in.dart';
import 'book_detail_screen.dart';
import 'book_reader_screen.dart';
import '../utils/page_transitions.dart';

class LibraryScreen extends StatefulWidget {
  const LibraryScreen({super.key});

  @override
  State<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends State<LibraryScreen> {
  String _searchQuery = '';
  String? _selectedGenre;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _refreshCatalog();
    });
  }

  Future<void> _refreshCatalog() async {
    final auth = Provider.of<AuthProvider>(context, listen: false);
    await Provider.of<LibraryProvider>(context, listen: false).fetchCatalog(auth);
  }

  @override
  Widget build(BuildContext context) {
    final library = Provider.of<LibraryProvider>(context);

    // Extract all unique genres from books list
    final allGenres = library.allBooks
        .expand((b) => b.genres)
        .map((g) => g.trim())
        .where((g) => g.isNotEmpty)
        .toSet()
        .toList();

    // Filter books based on search query and selected genre
    final filteredBooks = library.allBooks.where((book) {
      final matchesSearch = book.title.toLowerCase().contains(_searchQuery.toLowerCase()) ||
          book.synopsis.toLowerCase().contains(_searchQuery.toLowerCase());
      final matchesGenre = _selectedGenre == null || book.genres.contains(_selectedGenre);
      return matchesSearch && matchesGenre;
    }).toList();

    return Scaffold(
      backgroundColor: AppTheme.background,
      body: RefreshIndicator(
        onRefresh: _refreshCatalog,
        color: AppTheme.primary,
        backgroundColor: const Color(0xFF1E1E24),
        child: CustomScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            // Glassmorphic App Header with search bar
            SliverAppBar(
              floating: true,
              pinned: true,
              expandedHeight: 130,
              backgroundColor: AppTheme.background.withOpacity(0.3),
              flexibleSpace: FlexibleSpaceBar(
                background: Container(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [Colors.black.withOpacity(0.4), Colors.transparent],
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                    ),
                  ),
                ),
              ),
              bottom: PreferredSize(
                preferredSize: const Size.fromHeight(60),
                child: Container(
                  height: 60,
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(14),
                    child: BackdropFilter(
                      filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
                      child: Container(
                        decoration: BoxDecoration(
                          color: Colors.white.withOpacity(0.04),
                          border: Border.all(color: Colors.white.withOpacity(0.08)),
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: TextField(
                          style: const TextStyle(color: Colors.white, fontSize: 14),
                          decoration: InputDecoration(
                            hintText: 'Search novels, authors, synopses...',
                            hintStyle: TextStyle(color: Colors.white.withOpacity(0.4), fontSize: 13),
                            prefixIcon: Icon(Icons.search_rounded, color: Colors.white.withOpacity(0.4), size: 20),
                            border: InputBorder.none,
                            contentPadding: const EdgeInsets.symmetric(vertical: 12),
                          ),
                          onChanged: (val) {
                            setState(() {
                              _searchQuery = val;
                            });
                          },
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              title: const Text(
                'Stories Books',
                style: TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w900),
              ),
              centerTitle: false,
            ),

            if (library.isLoading && library.allBooks.isEmpty)
              const SliverFillRemaining(
                child: Center(
                  child: CircularProgressIndicator(color: AppTheme.primary),
                ),
              )
            else if (library.errorMessage != null && library.allBooks.isEmpty)
              SliverFillRemaining(
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24.0),
                    child: Text(
                      library.errorMessage!,
                      style: const TextStyle(color: AppTheme.textMuted, fontSize: 14),
                    ),
                  ),
                ),
              )
            else ...[
              // Continue Reading Shelf
              if (library.continueReading.isNotEmpty && _searchQuery.isEmpty && _selectedGenre == null) ...[
                const SliverToBoxAdapter(
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(16, 20, 16, 12),
                    child: Text(
                      'Continue Reading',
                      style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w800),
                    ),
                  ),
                ),
                SliverToBoxAdapter(
                  child: SizedBox(
                    height: 180,
                    child: ListView.builder(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      itemCount: library.continueReading.length,
                      itemBuilder: (context, index) {
                        final book = library.continueReading[index];
                        return _ContinueReadingCard(book: book);
                      },
                    ),
                  ),
                ),
              ],

              // Genre Filter Row
              if (allGenres.isNotEmpty) ...[
                SliverToBoxAdapter(
                  child: Container(
                    height: 36,
                    margin: const EdgeInsets.only(top: 20, bottom: 8),
                    child: ListView.builder(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      itemCount: allGenres.length + 1,
                      itemBuilder: (context, index) {
                        final isAll = index == 0;
                        final genre = isAll ? 'All' : allGenres[index - 1];
                        final isSelected = isAll ? _selectedGenre == null : _selectedGenre == genre;

                        return Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 4),
                          child: ChoiceChip(
                            label: Text(
                              genre,
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: isSelected ? FontWeight.w800 : FontWeight.w500,
                                color: isSelected ? Colors.black : Colors.white.withOpacity(0.7),
                              ),
                            ),
                            selected: isSelected,
                            selectedColor: AppTheme.primary,
                            backgroundColor: Colors.white.withOpacity(0.04),
                            onSelected: (selected) {
                              setState(() {
                                _selectedGenre = isAll ? null : genre;
                              });
                            },
                          ),
                        );
                      },
                    ),
                  ),
                ),
              ],

              // Main Catalog Grid/List
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 80),
                sliver: filteredBooks.isEmpty
                    ? SliverToBoxAdapter(
                        child: Container(
                          padding: const EdgeInsets.symmetric(vertical: 40),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.menu_book_rounded, color: Colors.white.withOpacity(0.12), size: 48),
                              const SizedBox(height: 12),
                              Text(
                                'No matching books found',
                                style: TextStyle(color: Colors.white.withOpacity(0.4), fontSize: 13),
                              ),
                            ],
                          ),
                        ),
                      )
                    : SliverList(
                        delegate: SliverChildBuilderDelegate(
                          (context, index) {
                            final book = filteredBooks[index];
                            return FadeSlideIn(
                              delay: Duration(milliseconds: index * 50),
                              child: _BookCatalogItem(book: book),
                            );
                          },
                          childCount: filteredBooks.length,
                        ),
                      ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _ContinueReadingCard extends StatelessWidget {
  final Book book;

  const _ContinueReadingCard({required this.book});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: () {
        Navigator.push(
          context,
          fastRoute(BookReaderScreen(book: book, initialChapterNumber: book.currentChapter)),
        );
      },
      child: Container(
        width: 140,
        margin: const EdgeInsets.symmetric(horizontal: 4),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(16),
          child: Stack(
            fit: StackFit.expand,
            children: [
              // Cover Image or default background
              if (book.coverUrl != null && book.coverUrl!.isNotEmpty)
                CachedNetworkImage(
                  imageUrl: book.coverUrl!,
                  fit: BoxFit.cover,
                  errorWidget: (context, url, error) => const _DefaultCoverBack(),
                )
              else
                const _DefaultCoverBack(),

              // Blurred Cover overlay
              Positioned.fill(
                child: Container(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [
                        Colors.black.withOpacity(0.1),
                        Colors.black.withOpacity(0.85),
                      ],
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                    ),
                  ),
                ),
              ),

              // Title and Progress info overlay
              Padding(
                padding: const EdgeInsets.all(12.0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    Text(
                      book.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 13.5,
                        fontWeight: FontWeight.w900,
                        height: 1.2,
                        shadows: [Shadow(color: Colors.black, blurRadius: 4, offset: Offset(0, 1))],
                      ),
                    ),
                    const SizedBox(height: 6),
                    // Glassmorphic Progress Pill
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: Colors.white.withOpacity(0.08),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(color: Colors.white.withOpacity(0.12)),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.bookmark_added_rounded, color: AppTheme.primary, size: 10),
                          const SizedBox(width: 4),
                          Text(
                            'Ch ${book.currentChapter}',
                            style: const TextStyle(
                              color: AppTheme.primary,
                              fontSize: 10,
                              fontWeight: FontWeight.w800,
                            ),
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
      ),
    );
  }
}

class _BookCatalogItem extends StatelessWidget {
  final Book book;

  const _BookCatalogItem({required this.book});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: () {
        Navigator.push(context, fastRoute(BookDetailScreen(book: book)));
      },
      child: Container(
        margin: const EdgeInsets.only(bottom: 14),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: Colors.white.withOpacity(0.02),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: Colors.white.withOpacity(0.04)),
        ),
        child: Row(
          children: [
            // Cover Art
            ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: SizedBox(
                width: 76,
                height: 100,
                child: book.coverUrl != null && book.coverUrl!.isNotEmpty
                    ? CachedNetworkImage(
                        imageUrl: book.coverUrl!,
                        fit: BoxFit.cover,
                        errorWidget: (context, url, error) => const _DefaultCoverBack(),
                      )
                    : const _DefaultCoverBack(),
              ),
            ),
            const SizedBox(width: 14),
            // Info Content
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    book.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    _formatViews(book.views),
                    style: const TextStyle(
                      color: AppTheme.primary,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    book.synopsis,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: Colors.white.withOpacity(0.7),
                      fontSize: 12.5,
                      height: 1.35,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      // Rating badge
                      Icon(Icons.star_rounded, color: Colors.amber[400], size: 14),
                      const SizedBox(width: 2),
                      Text(
                        book.rating.toStringAsFixed(1),
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(width: 8),
                      // Genres tags
                      if (book.genres.isNotEmpty)
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            color: Colors.white.withOpacity(0.04),
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: Text(
                            book.genres.first,
                            style: TextStyle(
                              color: Colors.white.withOpacity(0.5),
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                            ),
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

  String _formatViews(int views) {
    if (views >= 1000) return '${(views / 1000).toStringAsFixed(1)}K reads';
    return '$views reads';
  }
}

class _DefaultCoverBack extends StatelessWidget {
  const _DefaultCoverBack();

  @override
  Widget build(BuildContext context) {
    return Container(
      color: const Color(0xFF1E1E24),
      child: Center(
        child: Icon(
          Icons.menu_book_rounded,
          color: Colors.white.withOpacity(0.12),
          size: 24,
        ),
      ),
    );
  }
}
