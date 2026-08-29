import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:cached_network_image/cached_network_image.dart';
import '../providers/auth_provider.dart';
import '../providers/library_provider.dart';
import '../models/book.dart';
import '../theme/app_theme.dart';
import '../widgets/fade_slide_in.dart';
import 'book_reader_screen.dart';
import '../utils/page_transitions.dart';

class BookDetailScreen extends StatefulWidget {
  final Book book;

  const BookDetailScreen({super.key, required this.book});

  @override
  State<BookDetailScreen> createState() => _BookDetailScreenState();
}

class _BookDetailScreenState extends State<BookDetailScreen> {
  late Book _book;
  bool _isFetchingDetails = true;

  @override
  void initState() {
    super.initState();
    _book = widget.book;
    _loadFullDetails();
  }

  Future<void> _loadFullDetails() async {
    final auth = Provider.of<AuthProvider>(context, listen: false);
    final provider = Provider.of<LibraryProvider>(context, listen: false);
    final fullBook = await provider.fetchBookDetail(auth, _book.id);
    if (mounted && fullBook != null) {
      setState(() {
        _book = fullBook;
        _isFetchingDetails = false;
      });
    } else if (mounted) {
      setState(() => _isFetchingDetails = false);
    }
  }

  String _formatViews(int views) {
    if (views >= 1000) return '${(views / 1000).toStringAsFixed(1)}K reads';
    return '$views reads';
  }

  // A chapter is considered "completed" once the reader has moved past it —
  // there's no separate per-chapter completion flag in the backend, but
  // current_chapter only ever advances when a chapter is opened (see
  // LibraryService.getChapter), so "chapter number < current chapter" is a
  // reliable proxy for "already read."
  int _completedChapterCount() {
    if (_book.chapters.isEmpty) return 0;
    final completed = _book.chapters.where((c) => c.chapterNumber < _book.currentChapter).length;
    return completed.clamp(0, _book.chapters.length);
  }

  @override
  Widget build(BuildContext context) {
    final library = Provider.of<LibraryProvider>(context);

    // Sync save state from provider
    final savedBook = library.allBooks.firstWhere((b) => b.id == _book.id, orElse: () => _book);
    final isSaved = savedBook.isSaved;

    return Scaffold(
      backgroundColor: AppTheme.background,
      body: CustomScrollView(
        slivers: [
          // Hero Back Header
          SliverAppBar(
            expandedHeight: 280,
            pinned: true,
            backgroundColor: AppTheme.background,
            iconTheme: const IconThemeData(color: Colors.white),
            flexibleSpace: FlexibleSpaceBar(
              background: Stack(
                fit: StackFit.expand,
                children: [
                  if (_book.coverUrl != null && _book.coverUrl!.isNotEmpty)
                    CachedNetworkImage(
                      imageUrl: _book.coverUrl!,
                      fit: BoxFit.cover,
                    )
                  else
                    Container(color: const Color(0xFF1E1E24)),
                  Container(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: [
                          Colors.transparent,
                          AppTheme.background.withOpacity(0.9),
                          AppTheme.background,
                        ],
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        stops: const [0.0, 0.7, 1.0],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),

          // Detail list
          SliverList(
            delegate: SliverChildListDelegate([
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Title
                    Text(
                      _book.title,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 22,
                        fontWeight: FontWeight.w900,
                        height: 1.25,
                      ),
                    ),
                    const SizedBox(height: 8),

                    // Author + Rating + Saved
                    Row(
                      children: [
                        Text(
                          _formatViews(_book.views),
                          style: const TextStyle(
                            color: AppTheme.primary,
                            fontSize: 13,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const Spacer(),
                        Icon(Icons.star_rounded, color: Colors.amber[400], size: 18),
                        const SizedBox(width: 4),
                        Text(
                          _book.rating.toStringAsFixed(1),
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 13,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),

                    // Actions Row
                    Row(
                      children: [
                        // Save to library button
                        Expanded(
                          child: ElevatedButton.icon(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: isSaved ? Colors.white.withOpacity(0.08) : Colors.white,
                              foregroundColor: isSaved ? Colors.white : Colors.black,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                                side: isSaved ? BorderSide(color: Colors.white.withOpacity(0.12)) : BorderSide.none,
                              ),
                              padding: const EdgeInsets.symmetric(vertical: 14),
                              elevation: 0,
                            ),
                            onPressed: () {
                              final auth = Provider.of<AuthProvider>(context, listen: false);
                              library.toggleSaveBook(auth, _book);
                            },
                            icon: Icon(isSaved ? Icons.bookmark_added_rounded : Icons.bookmark_add_outlined),
                            label: Text(
                              isSaved ? 'In Library' : 'Save to Library',
                              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13),
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        // Begin Reading
                        Expanded(
                          child: Container(
                            decoration: BoxDecoration(
                              gradient: AppTheme.goldGradient,
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: ElevatedButton(
                              style: ElevatedButton.styleFrom(
                                backgroundColor: Colors.transparent,
                                foregroundColor: Colors.black,
                                shadowColor: Colors.transparent,
                                padding: const EdgeInsets.symmetric(vertical: 14),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12),
                                ),
                              ),
                              onPressed: () {
                                Navigator.push(
                                  context,
                                  fastRoute(BookReaderScreen(
                                    book: _book,
                                    initialChapterNumber: _book.currentChapter,
                                  )),
                                );
                              },
                              child: Text(
                                _book.currentChapter > 1 ? 'Continue Reading' : 'Begin Reading',
                                style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 13),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 24),

                    // Genres tags list
                    if (_book.genres.isNotEmpty) ...[
                      const Text(
                        'Genres',
                        style: TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w800),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: _book.genres.map((genre) {
                          return Container(
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                            decoration: BoxDecoration(
                              color: Colors.white.withOpacity(0.04),
                              borderRadius: BorderRadius.circular(20),
                              border: Border.all(color: Colors.white.withOpacity(0.06)),
                            ),
                            child: Text(
                              genre,
                              style: TextStyle(
                                color: Colors.white.withOpacity(0.7),
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          );
                        }).toList(),
                      ),
                      const SizedBox(height: 24),
                    ],

                    // About This Story (was "Synopsis" — a flatter, more premium label
                    // that reads naturally whether this is the reader's first visit or a
                    // return trip mid-book)
                    const Text(
                      'About This Story',
                      style: TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w800),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      _book.synopsis,
                      style: TextStyle(
                        color: Colors.white.withOpacity(0.8),
                        fontSize: 13.5,
                        height: 1.45,
                      ),
                    ),
                    const SizedBox(height: 28),

                    // Chapters Index List
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        const Text(
                          'Chapters',
                          style: TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w800),
                        ),
                        const Spacer(),
                        if (_book.chapters.isNotEmpty)
                          Text(
                            '${_completedChapterCount()} of ${_book.chapters.length} read',
                            style: TextStyle(color: Colors.white.withOpacity(0.4), fontSize: 11.5, fontWeight: FontWeight.w700),
                          ),
                      ],
                    ),
                    if (_book.chapters.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(20),
                        child: LinearProgressIndicator(
                          value: _completedChapterCount() / _book.chapters.length,
                          minHeight: 5,
                          backgroundColor: Colors.white.withOpacity(0.06),
                          valueColor: const AlwaysStoppedAnimation<Color>(AppTheme.primary),
                        ),
                      ),
                    ],
                    const SizedBox(height: 16),

                    if (_isFetchingDetails)
                      const Center(
                        child: Padding(
                          padding: EdgeInsets.symmetric(vertical: 20),
                          child: CircularProgressIndicator(color: AppTheme.primary),
                        ),
                      )
                    else if (_book.chapters.isEmpty)
                      Center(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 20),
                          child: Text(
                            'No chapters added yet.',
                            style: TextStyle(color: Colors.white.withOpacity(0.4), fontSize: 12),
                          ),
                        ),
                      )
                    else
                      ListView.builder(
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        padding: const EdgeInsets.only(bottom: 40),
                        itemCount: _book.chapters.length,
                        itemBuilder: (context, index) {
                          final ch = _book.chapters[index];
                          return FadeSlideIn(
                            delay: Duration(milliseconds: index * 40),
                            child: _ChapterListTile(
                              chapter: ch,
                              book: _book,
                              totalChapters: _book.chapters.length,
                            ),
                          );
                        },
                      ),
                  ],
                ),
              ),
            ]),
          ),
        ],
      ),
    );
  }
}

class _ChapterListTile extends StatelessWidget {
  final Chapter chapter;
  final Book book;
  final int totalChapters;

  const _ChapterListTile({required this.chapter, required this.book, required this.totalChapters});

  @override
  Widget build(BuildContext context) {
    final isCurrent = book.currentChapter == chapter.chapterNumber;
    final isCompleted = chapter.chapterNumber < book.currentChapter;
    final isLast = chapter.chapterNumber == totalChapters;

    return GestureDetector(
      onTap: () {
        Navigator.push(
          context,
          fastRoute(BookReaderScreen(book: book, initialChapterNumber: chapter.chapterNumber)),
        );
      },
      child: Container(
        margin: EdgeInsets.only(bottom: isLast ? 0 : 10),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        decoration: BoxDecoration(
          color: isCurrent ? AppTheme.primary.withOpacity(0.08) : Colors.white.withOpacity(0.02),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: isCurrent ? AppTheme.primary.withOpacity(0.35) : Colors.white.withOpacity(0.04),
            width: isCurrent ? 1.4 : 1,
          ),
        ),
        child: Row(
          children: [
            Container(
              width: 30,
              height: 30,
              decoration: BoxDecoration(
                color: isCurrent
                    ? AppTheme.primary
                    : isCompleted
                        ? AppTheme.primary.withOpacity(0.14)
                        : Colors.white.withOpacity(0.04),
                shape: BoxShape.circle,
                border: isCompleted && !isCurrent ? Border.all(color: AppTheme.primary.withOpacity(0.4)) : null,
              ),
              child: Center(
                child: isCompleted && !isCurrent
                    ? const Icon(Icons.check_rounded, color: AppTheme.primary, size: 16)
                    : Text(
                        chapter.chapterNumber.toString(),
                        style: TextStyle(
                          color: isCurrent ? Colors.black : Colors.white.withOpacity(0.55),
                          fontSize: 12,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    chapter.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: isCurrent ? AppTheme.primary : (isCompleted ? Colors.white.withOpacity(0.85) : Colors.white),
                      fontSize: 13.5,
                      fontWeight: isCurrent ? FontWeight.w800 : FontWeight.w600,
                    ),
                  ),
                  if (isCurrent) ...[
                    const SizedBox(height: 2),
                    const Text(
                      'Currently reading',
                      style: TextStyle(color: AppTheme.primary, fontSize: 10.5, fontWeight: FontWeight.w700),
                    ),
                  ],
                ],
              ),
            ),
            Icon(
              isCurrent ? Icons.play_circle_fill_rounded : Icons.chevron_right_rounded,
              color: isCurrent ? AppTheme.primary : Colors.white.withOpacity(0.3),
              size: isCurrent ? 22 : 20,
            ),
          ],
        ),
      ),
    );
  }
}



extension on Row {
  Row get gap => this; // Dummy spacer helper extension since we don't have built-in gap on row
}
