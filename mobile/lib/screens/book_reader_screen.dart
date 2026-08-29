import 'dart:async';
import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:google_fonts/google_fonts.dart';
import '../providers/auth_provider.dart';
import '../providers/library_provider.dart';
import '../models/book.dart';
import '../theme/app_theme.dart';

enum ReaderTheme { dark, sepia, light }

const List<String> _readerFonts = [
  'Outfit',
  'Merriweather',
  'Lora',
  'Playfair Display',
  'Inter',
];

class BookReaderScreen extends StatefulWidget {
  final Book book;
  final int initialChapterNumber;

  const BookReaderScreen({
    super.key,
    required this.book,
    required this.initialChapterNumber,
  });

  @override
  State<BookReaderScreen> createState() => _BookReaderScreenState();
}

class _BookReaderScreenState extends State<BookReaderScreen> {
  late int _currentChapterNumber;
  Chapter? _currentChapter;
  Book? _fullBook; // widget.book with a guaranteed-populated chapters list
  bool _isLoading = true;
  double _fontSize = 16.0;
  ReaderTheme _theme = ReaderTheme.dark;
  String _selectedFontFamily = 'Outfit';

  final ScrollController _scrollController = ScrollController();
  final ValueNotifier<double> _scrollProgress = ValueNotifier<double>(0.0);
  Timer? _scrollDebounce;

  @override
  void initState() {
    super.initState();
    _currentChapterNumber = widget.initialChapterNumber;
    _loadSettings();
    _loadChapterContent();
    _scrollController.addListener(_onScroll);
  }

  @override
  void dispose() {
    _scrollDebounce?.cancel();
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    _scrollProgress.dispose();
    super.dispose();
  }

  Future<void> _loadSettings() async {
    final prefs = await SharedPreferences.getInstance();
    if (mounted) {
      setState(() {
        _fontSize = prefs.getDouble('reader_font_size') ?? 16.0;
        final themeIdx = prefs.getInt('reader_theme') ?? 0;
        _theme = ReaderTheme.values[themeIdx];
        _selectedFontFamily = prefs.getString('reader_font_family') ?? 'Outfit';
      });
    }
  }

  Future<void> _saveFontSize(double size) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble('reader_font_size', size);
    setState(() => _fontSize = size);
  }

  Future<void> _saveTheme(ReaderTheme theme) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt('reader_theme', theme.index);
    setState(() => _theme = theme);
  }

  Future<void> _saveFontFamily(String family) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('reader_font_family', family);
    setState(() => _selectedFontFamily = family);
  }

  Future<void> _loadChapterContent() async {
    setState(() => _isLoading = true);

    // Find the chapter metadata
    final bookProvider = Provider.of<LibraryProvider>(context, listen: false);
    final auth = Provider.of<AuthProvider>(context, listen: false);

    // If full book details (with chapters list) aren't loaded, load them —
    // widget.book alone can be a catalog-row Book with no chapters attached
    // (e.g. opened straight from a Continue Reading card), so the chapter
    // nav row below must not rely on it directly.
    Book? fullBook = widget.book;
    if (widget.book.chapters.isEmpty) {
      fullBook = await bookProvider.fetchBookDetail(auth, widget.book.id);
    }

    if (fullBook == null || !mounted) {
      setState(() => _isLoading = false);
      return;
    }
    _fullBook = fullBook;

    final chapterMeta = fullBook.chapters.firstWhere(
      (c) => c.chapterNumber == _currentChapterNumber,
      orElse: () => fullBook!.chapters.first,
    );

    final fullChapter = await bookProvider.fetchChapter(auth, widget.book.id, _currentChapterNumber);

    if (fullChapter == null || !mounted) {
      setState(() => _isLoading = false);
      return;
    }

    setState(() {
      _currentChapter = fullChapter;
      _isLoading = false;
    });
    // Wait a brief frame, then scroll to saved position if starting on initial chapter
    if (_currentChapterNumber == widget.initialChapterNumber && widget.book.scrollPosition > 0.0) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_scrollController.hasClients) {
          _scrollController.jumpTo(widget.book.scrollPosition);
        }
      });
    }
  }

  void _onScroll() {
    if (_scrollController.hasClients && _scrollController.position.maxScrollExtent > 0) {
      _scrollProgress.value = (_scrollController.offset / _scrollController.position.maxScrollExtent).clamp(0.0, 1.0);
    }

    if (_scrollDebounce?.isActive ?? false) _scrollDebounce!.cancel();
    _scrollDebounce = Timer(const Duration(milliseconds: 1000), () {
      if (!mounted) return;
      final auth = Provider.of<AuthProvider>(context, listen: false);
      final provider = Provider.of<LibraryProvider>(context, listen: false);
      
      // Save progress to database
      provider.saveProgress(
        auth,
        widget.book.id,
        _currentChapterNumber,
        _scrollController.offset,
      );
    });
  }

  Color _getBgColor() {
    switch (_theme) {
      case ReaderTheme.dark:
        return const Color(0xFF0F0E13);
      case ReaderTheme.sepia:
        return const Color(0xFFF4ECD8);
      case ReaderTheme.light:
        return const Color(0xFFF9F9F9);
    }
  }

  Color _getTextColor() {
    switch (_theme) {
      case ReaderTheme.dark:
        return Colors.white.withOpacity(0.9);
      case ReaderTheme.sepia:
        return const Color(0xFF4F3F2F);
      case ReaderTheme.light:
        return const Color(0xFF2C2C2C);
    }
  }

  void _changeChapter(int num) {
    setState(() {
      _currentChapterNumber = num;
    });
    _scrollProgress.value = 0.0;
    _loadChapterContent();
    if (_scrollController.hasClients) {
      _scrollController.jumpTo(0.0);
    }
  }

  @override
  Widget build(BuildContext context) {
    final bgColor = _getBgColor();
    final textColor = _getTextColor();
    final isDark = _theme == ReaderTheme.dark;

    return Scaffold(
      backgroundColor: bgColor,
      appBar: AppBar(
        backgroundColor: bgColor.withOpacity(0.9),
        elevation: 0,
        iconTheme: IconThemeData(color: isDark ? Colors.white : Colors.black87),
        title: Text(
          widget.book.title,
          style: TextStyle(
            color: isDark ? Colors.white : Colors.black87,
            fontSize: 14.5,
            fontWeight: FontWeight.w800,
          ),
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.format_size_rounded),
            onPressed: () => _showSettingsSheet(),
          ),
        ],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(2),
          child: ValueListenableBuilder<double>(
            valueListenable: _scrollProgress,
            builder: (context, progress, _) => LinearProgressIndicator(
              value: progress,
              minHeight: 2,
              backgroundColor: (isDark ? Colors.white : Colors.black).withOpacity(0.06),
              valueColor: const AlwaysStoppedAnimation<Color>(AppTheme.primary),
            ),
          ),
        ),
      ),
      body: Stack(
        children: [
          if (widget.book.backgroundUrl != null && widget.book.backgroundUrl!.isNotEmpty)
            Positioned.fill(
              child: Opacity(
                opacity: isDark ? 0.35 : 0.22,
                child: CachedNetworkImage(
                  imageUrl: widget.book.backgroundUrl!,
                  fit: BoxFit.cover,
                  errorWidget: (context, url, error) => const SizedBox.shrink(),
                ),
              ),
            ),
          if (widget.book.backgroundUrl != null && widget.book.backgroundUrl!.isNotEmpty)
            Positioned.fill(
              child: BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
                child: Container(
                  color: bgColor.withOpacity(isDark ? 0.75 : 0.82),
                ),
              ),
            ),
          _isLoading
              ? const Center(child: CircularProgressIndicator(color: AppTheme.primary))
              : _currentChapter == null
                  ? Center(
                      child: Text(
                        'Chapter content not available.',
                        style: TextStyle(color: textColor.withOpacity(0.5)),
                      ),
                    )
                  : SafeArea(
                      child: ListView(
                        controller: _scrollController,
                        padding: const EdgeInsets.fromLTRB(20, 16, 20, 80),
                        children: [
                          // Illustration header
                          if (_currentChapter!.illustrationUrl != null &&
                              _currentChapter!.illustrationUrl!.isNotEmpty) ...[
                            ClipRRect(
                              borderRadius: BorderRadius.circular(16),
                              child: CachedNetworkImage(
                                imageUrl: _currentChapter!.illustrationUrl!,
                                height: 200,
                                width: double.infinity,
                                fit: BoxFit.cover,
                                placeholder: (context, url) => Container(
                                  height: 200,
                                  color: isDark ? Colors.white.withOpacity(0.03) : Colors.black.withOpacity(0.03),
                                  child: const Center(child: CircularProgressIndicator()),
                                ),
                              ),
                            ),
                            const SizedBox(height: 24),
                          ],

                          // Chapter Header
                          Text(
                            'Chapter ${_currentChapter!.chapterNumber}',
                            style: TextStyle(
                              color: isDark ? AppTheme.primary : AppTheme.secondary,
                              fontSize: 13,
                              fontWeight: FontWeight.w900,
                              letterSpacing: 1.0,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            _currentChapter!.title,
                            style: TextStyle(
                              color: isDark ? Colors.white : Colors.black,
                              fontSize: 24,
                              fontWeight: FontWeight.w900,
                              height: 1.2,
                            ),
                          ),
                          const SizedBox(height: 24),

                          // Chapter Content Text (formatted paragraphs)
                          ..._currentChapter!.content
                              .split('\n')
                              .map((p) => p.trim())
                              .where((p) => p.isNotEmpty)
                              .map((para) => Padding(
                                    padding: const EdgeInsets.only(bottom: 16.0),
                                    child: Text(
                                      para,
                                      textAlign: TextAlign.justify,
                                      style: GoogleFonts.getFont(
                                        _selectedFontFamily,
                                        textStyle: TextStyle(
                                          color: textColor,
                                          fontSize: _fontSize,
                                          height: 1.65,
                                          fontWeight: FontWeight.w400,
                                        ),
                                      ),
                                    ),
                                  ))
                              .toList(),
                          const SizedBox(height: 32),
                          Container(height: 1, color: (isDark ? Colors.white : Colors.black).withOpacity(0.06)),
                          const SizedBox(height: 20),

                          // Chapter navigation — shows the actual prev/next
                          // chapter title (not just a generic label) so the
                          // reader knows where each button takes them, and
                          // always reads from the fully-loaded chapters list
                          // (_fullBook) rather than widget.book, which can
                          // arrive here with an empty chapters list when
                          // opened straight from a Continue Reading card.
                          Builder(builder: (context) {
                            final chapters = (_fullBook ?? widget.book).chapters;
                            Chapter? findChapter(int number) {
                              for (final c in chapters) {
                                if (c.chapterNumber == number) return c;
                              }
                              return null;
                            }

                            final prevChapter = _currentChapterNumber > 1 ? findChapter(_currentChapterNumber - 1) : null;
                            final nextChapter = chapters.isNotEmpty ? findChapter(_currentChapterNumber + 1) : null;
                            final totalChapters = chapters.length;

                            return Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                if (totalChapters > 0) ...[
                                  Center(
                                    child: Text(
                                      'Chapter $_currentChapterNumber of $totalChapters',
                                      style: TextStyle(
                                        color: (isDark ? Colors.white : Colors.black).withOpacity(0.35),
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w700,
                                        letterSpacing: 0.4,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(height: 14),
                                ],
                                Row(
                                  crossAxisAlignment: CrossAxisAlignment.stretch,
                                  children: [
                                    if (_currentChapterNumber > 1)
                                      Expanded(
                                        child: _ChapterNavButton(
                                          isDark: isDark,
                                          isPrimary: false,
                                          icon: Icons.arrow_back_rounded,
                                          label: 'Previous',
                                          chapterTitle: prevChapter?.title,
                                          onTap: () => _changeChapter(_currentChapterNumber - 1),
                                        ),
                                      ),
                                    if (_currentChapterNumber > 1 && nextChapter != null) const SizedBox(width: 12),
                                    if (nextChapter != null)
                                      Expanded(
                                        child: _ChapterNavButton(
                                          isDark: isDark,
                                          isPrimary: true,
                                          icon: Icons.arrow_forward_rounded,
                                          label: 'Next',
                                          chapterTitle: nextChapter.title,
                                          onTap: () => _changeChapter(_currentChapterNumber + 1),
                                        ),
                                      ),
                                  ],
                                ),
                              ],
                            );
                          }),
                        ],
                      ),
                    ),
        ],
      ),
    );
  }

  void _showSettingsSheet() {
    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF1E1E24),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.only(topLeft: Radius.circular(20), topRight: Radius.circular(20)),
      ),
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setSheetState) {
            return Padding(
              padding: const EdgeInsets.fromLTRB(24, 20, 24, 30),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Reader Options',
                    style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 20),

                  // Font size adjust
                  Row(
                    children: [
                      const Text('Text Size', style: TextStyle(color: Colors.white70, fontSize: 14)),
                      const Spacer(),
                      IconButton(
                        icon: const Icon(Icons.remove_rounded, color: Colors.white),
                        onPressed: _fontSize > 12.0
                            ? () {
                                _saveFontSize(_fontSize - 1.0);
                                setSheetState(() {});
                              }
                            : null,
                      ),
                      Text(
                        _fontSize.toInt().toString(),
                        style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w800),
                      ),
                      IconButton(
                        icon: const Icon(Icons.add_rounded, color: Colors.white),
                        onPressed: _fontSize < 28.0
                            ? () {
                                _saveFontSize(_fontSize + 1.0);
                                setSheetState(() {});
                              }
                            : null,
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),

                  // Font selection
                  const Text('Font Style', style: TextStyle(color: Colors.white70, fontSize: 14)),
                  const SizedBox(height: 10),
                  SizedBox(
                    height: 38,
                    child: ListView.builder(
                      scrollDirection: Axis.horizontal,
                      itemCount: _readerFonts.length,
                      itemBuilder: (context, index) {
                        final font = _readerFonts[index];
                        final isSel = _selectedFontFamily == font;
                        return Padding(
                          padding: const EdgeInsets.only(right: 8.0),
                          child: ChoiceChip(
                            label: Text(
                              font,
                              style: TextStyle(
                                fontSize: 12,
                                color: isSel ? Colors.black : Colors.white70,
                                fontWeight: isSel ? FontWeight.w800 : FontWeight.w500,
                              ),
                            ),
                            selected: isSel,
                            selectedColor: AppTheme.primary,
                            backgroundColor: Colors.white.withOpacity(0.04),
                            onSelected: (selected) {
                              _saveFontFamily(font);
                              setSheetState(() {});
                            },
                          ),
                        );
                      },
                    ),
                  ),
                  const SizedBox(height: 16),

                  // Theme adjustment selector
                  const Text('Theme', style: TextStyle(color: Colors.white70, fontSize: 14)),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      _ThemeOption(
                        label: 'Dark',
                        isSelected: _theme == ReaderTheme.dark,
                        bgColor: const Color(0xFF0F0E13),
                        textColor: Colors.white,
                        onTap: () {
                          _saveTheme(ReaderTheme.dark);
                          setSheetState(() {});
                        },
                      ),
                      const SizedBox(width: 10),
                      _ThemeOption(
                        label: 'Sepia',
                        isSelected: _theme == ReaderTheme.sepia,
                        bgColor: const Color(0xFFF4ECD8),
                        textColor: const Color(0xFF4F3F2F),
                        onTap: () {
                          _saveTheme(ReaderTheme.sepia);
                          setSheetState(() {});
                        },
                      ),
                      const SizedBox(width: 10),
                      _ThemeOption(
                        label: 'Light',
                        isSelected: _theme == ReaderTheme.light,
                        bgColor: const Color(0xFFF9F9F9),
                        textColor: const Color(0xFF2C2C2C),
                        onTap: () {
                          _saveTheme(ReaderTheme.light);
                          setSheetState(() {});
                        },
                      ),
                    ],
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }
}

class _ThemeOption extends StatelessWidget {
  final String label;
  final bool isSelected;
  final Color bgColor;
  final Color textColor;
  final VoidCallback onTap;

  const _ThemeOption({
    required this.label,
    required this.isSelected,
    required this.bgColor,
    required this.textColor,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          height: 44,
          decoration: BoxDecoration(
            color: bgColor,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: isSelected ? AppTheme.primary : Colors.white.withOpacity(0.08),
              width: isSelected ? 2.0 : 1.0,
            ),
          ),
          child: Center(
            child: Text(
              label,
              style: TextStyle(
                color: textColor,
                fontSize: 13,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// A single chapter navigation button showing both the destination
// ("Previous"/"Next") and, when known, that chapter's real title — a plain
// generic label doesn't tell the reader where the button actually takes
// them, especially for "Previous" where the last-read content is easy to
// forget mid-book.
class _ChapterNavButton extends StatelessWidget {
  final bool isDark;
  final bool isPrimary;
  final IconData icon;
  final String label;
  final String? chapterTitle;
  final VoidCallback onTap;

  const _ChapterNavButton({
    required this.isDark,
    required this.isPrimary,
    required this.icon,
    required this.label,
    required this.chapterTitle,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final fg = isPrimary ? Colors.black : (isDark ? Colors.white : Colors.black87);
    final iconRow = label == 'Previous'
        ? [Icon(icon, size: 15, color: fg.withOpacity(0.8)), const SizedBox(width: 6), Text(label, style: TextStyle(color: fg.withOpacity(0.8), fontSize: 11, fontWeight: FontWeight.w700))]
        : [Text(label, style: TextStyle(color: fg.withOpacity(0.8), fontSize: 11, fontWeight: FontWeight.w700)), const SizedBox(width: 6), Icon(icon, size: 15, color: fg.withOpacity(0.8))];

    return Material(
      color: isPrimary ? AppTheme.primary : (isDark ? Colors.white.withOpacity(0.06) : Colors.black.withOpacity(0.04)),
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Column(
            crossAxisAlignment: label == 'Previous' ? CrossAxisAlignment.start : CrossAxisAlignment.end,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: label == 'Previous' ? MainAxisAlignment.start : MainAxisAlignment.end,
                children: iconRow,
              ),
              if (chapterTitle != null && chapterTitle!.isNotEmpty) ...[
                const SizedBox(height: 3),
                Text(
                  chapterTitle!,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: label == 'Previous' ? TextAlign.left : TextAlign.right,
                  style: TextStyle(color: fg, fontSize: 13, fontWeight: FontWeight.w800),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
