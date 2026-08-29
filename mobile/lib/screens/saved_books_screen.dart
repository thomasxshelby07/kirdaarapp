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
import '../utils/page_transitions.dart';

/// A dedicated "Saved Books" / personal library screen, reachable from the
/// Story Books catalog's top-right Saved button. Lists every book the user
/// has bookmarked (LibraryProvider.savedBooks, backed by
/// UserLibraryProgressEntity.is_saved on the backend) with quick access to
/// remove a book from the list without leaving the screen.
class SavedBooksScreen extends StatefulWidget {
  const SavedBooksScreen({super.key});

  @override
  State<SavedBooksScreen> createState() => _SavedBooksScreenState();
}

class _SavedBooksScreenState extends State<SavedBooksScreen> {
  Future<void> _refresh() async {
    final auth = Provider.of<AuthProvider>(context, listen: false);
    await Provider.of<LibraryProvider>(context, listen: false).fetchCatalog(auth);
  }

  @override
  Widget build(BuildContext context) {
    final library = Provider.of<LibraryProvider>(context);
    final savedBooks = library.savedBooks;

    return Scaffold(
      backgroundColor: AppTheme.background,
      body: RefreshIndicator(
        onRefresh: _refresh,
        color: AppTheme.primary,
        backgroundColor: const Color(0xFF1E1E24),
        child: CustomScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            SliverAppBar(
              pinned: true,
              backgroundColor: AppTheme.background.withOpacity(0.92),
              elevation: 0,
              iconTheme: const IconThemeData(color: Colors.white),
              title: const Text(
                'Saved Books',
                style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w900),
              ),
              bottom: PreferredSize(
                preferredSize: const Size.fromHeight(28),
                child: Padding(
                  padding: const EdgeInsets.only(left: 16, bottom: 10),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      savedBooks.isEmpty
                          ? 'Your personal library'
                          : '${savedBooks.length} book${savedBooks.length == 1 ? '' : 's'} in your library',
                      style: TextStyle(color: Colors.white.withOpacity(0.4), fontSize: 12.5, fontWeight: FontWeight.w600),
                    ),
                  ),
                ),
              ),
            ),

            if (library.isLoading && savedBooks.isEmpty)
              const SliverFillRemaining(
                child: Center(child: CircularProgressIndicator(color: AppTheme.primary)),
              )
            else if (savedBooks.isEmpty)
              SliverFillRemaining(
                hasScrollBody: false,
                child: _EmptySavedState(onBrowse: () => Navigator.pop(context)),
              )
            else
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 80),
                sliver: SliverList(
                  delegate: SliverChildBuilderDelegate(
                    (context, index) {
                      final book = savedBooks[index];
                      return FadeSlideIn(
                        delay: Duration(milliseconds: index * 50),
                        child: _SavedBookCard(book: book),
                      );
                    },
                    childCount: savedBooks.length,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _EmptySavedState extends StatelessWidget {
  final VoidCallback onBrowse;

  const _EmptySavedState({required this.onBrowse});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 84,
              height: 84,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: AppTheme.primary.withOpacity(0.08),
              ),
              child: Icon(Icons.bookmark_border_rounded, color: AppTheme.primary.withOpacity(0.7), size: 38),
            ),
            const SizedBox(height: 20),
            const Text(
              'No saved books yet',
              style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 8),
            Text(
              'Tap "Save to Library" on any book to build your personal reading list here.',
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.white.withOpacity(0.45), fontSize: 13, height: 1.5),
            ),
            const SizedBox(height: 24),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: AppTheme.primary,
                foregroundColor: Colors.black,
                elevation: 0,
                padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
              onPressed: onBrowse,
              child: const Text('Browse Story Books', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13)),
            ),
          ],
        ),
      ),
    );
  }
}

class _SavedBookCard extends StatelessWidget {
  final Book book;

  const _SavedBookCard({required this.book});

  String _formatViews(int views) {
    if (views >= 1000) return '${(views / 1000).toStringAsFixed(1)}K reads';
    return '$views reads';
  }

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
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: SizedBox(
                width: 76,
                height: 100,
                child: book.coverUrl != null && book.coverUrl!.isNotEmpty
                    ? CachedNetworkImage(
                        imageUrl: book.coverUrl!,
                        fit: BoxFit.cover,
                        errorWidget: (context, url, error) => _fallbackCover(),
                      )
                    : _fallbackCover(),
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    book.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      Text(
                        _formatViews(book.views),
                        style: const TextStyle(color: AppTheme.primary, fontSize: 11.5, fontWeight: FontWeight.w800),
                      ),
                      const SizedBox(width: 8),
                      Icon(Icons.star_rounded, color: Colors.amber[400], size: 13),
                      const SizedBox(width: 2),
                      Text(
                        book.rating.toStringAsFixed(1),
                        style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w700),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  if (book.currentChapter > 1 && book.chapters.isNotEmpty) ...[
                    ClipRRect(
                      borderRadius: BorderRadius.circular(20),
                      child: LinearProgressIndicator(
                        value: (book.currentChapter / book.chapters.length).clamp(0.0, 1.0),
                        minHeight: 4,
                        backgroundColor: Colors.white.withOpacity(0.06),
                        valueColor: const AlwaysStoppedAnimation<Color>(AppTheme.primary),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Chapter ${book.currentChapter} of ${book.chapters.length}',
                      style: TextStyle(color: Colors.white.withOpacity(0.4), fontSize: 10.5, fontWeight: FontWeight.w700),
                    ),
                  ] else
                    Text(
                      'Not started yet',
                      style: TextStyle(color: Colors.white.withOpacity(0.35), fontSize: 11),
                    ),
                ],
              ),
            ),
            // Remove-from-saved action — this screen's whole point is
            // managing the saved list, so it's a first-class, always-visible
            // action rather than buried in a detail screen.
            IconButton(
              icon: const Icon(Icons.bookmark_remove_rounded, color: AppTheme.primary, size: 22),
              tooltip: 'Remove from Saved',
              onPressed: () {
                final auth = Provider.of<AuthProvider>(context, listen: false);
                final library = Provider.of<LibraryProvider>(context, listen: false);
                library.toggleSaveBook(auth, book);
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _fallbackCover() {
    return Container(
      color: const Color(0xFF1E1E24),
      child: Center(
        child: Icon(Icons.menu_book_rounded, color: Colors.white.withOpacity(0.12), size: 24),
      ),
    );
  }
}
