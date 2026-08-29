class Chapter {
  final String id;
  final String bookId;
  final int chapterNumber;
  final String title;
  final String content;
  final String? illustrationUrl;
  final DateTime createdAt;

  Chapter({
    required this.id,
    required this.bookId,
    required this.chapterNumber,
    required this.title,
    required this.content,
    this.illustrationUrl,
    required this.createdAt,
  });

  factory Chapter.fromJson(Map<String, dynamic> json) {
    return Chapter(
      id: json['id'] ?? '',
      bookId: json['book_id'] ?? '',
      chapterNumber: json['chapter_number'] ?? 1,
      title: json['title'] ?? '',
      content: json['content'] ?? '',
      illustrationUrl: json['illustration_url'],
      createdAt: json['created_at'] != null ? DateTime.parse(json['created_at']) : DateTime.now(),
    );
  }
}

class Book {
  final String id;
  final String title;
  final String author;
  final String synopsis;
  final List<String> genres;
  final String? coverUrl;
  final String? backgroundUrl;
  final String? squareUrl;
  final int views;
  final double rating;
  final bool isSaved;
  final bool isFeatured;
  final int currentChapter;
  final double scrollPosition;
  final List<Chapter> chapters;

  Book({
    required this.id,
    required this.title,
    required this.author,
    required this.synopsis,
    required this.genres,
    this.coverUrl,
    this.backgroundUrl,
    this.squareUrl,
    required this.views,
    required this.rating,
    required this.isSaved,
    required this.isFeatured,
    required this.currentChapter,
    required this.scrollPosition,
    required this.chapters,
  });

  factory Book.fromJson(Map<String, dynamic> json) {
    final list = json['chapters'] as List?;
    return Book(
      id: json['id'] ?? '',
      title: json['title'] ?? '',
      author: json['author'] ?? 'AI Generated',
      synopsis: json['synopsis'] ?? '',
      genres: List<String>.from(json['genres'] ?? []),
      coverUrl: json['cover_url'],
      backgroundUrl: json['background_url'],
      squareUrl: json['square_url'],
      views: json['views'] ?? 0,
      rating: double.tryParse(json['rating']?.toString() ?? '5.0') ?? 5.0,
      isSaved: json['is_saved'] ?? false,
      isFeatured: json['is_featured'] ?? false,
      currentChapter: json['current_chapter'] ?? 1,
      scrollPosition: double.tryParse(json['scroll_position']?.toString() ?? '0.0') ?? 0.0,
      chapters: list != null ? list.map((item) => Chapter.fromJson(item)).toList() : [],
    );
  }

  Book copyWith({
    bool? isSaved,
    bool? isFeatured,
    int? currentChapter,
    double? scrollPosition,
  }) {
    return Book(
      id: id,
      title: title,
      author: author,
      synopsis: synopsis,
      genres: genres,
      coverUrl: coverUrl,
      backgroundUrl: backgroundUrl,
      squareUrl: squareUrl,
      views: views,
      rating: rating,
      isSaved: isSaved ?? this.isSaved,
      isFeatured: isFeatured ?? this.isFeatured,
      currentChapter: currentChapter ?? this.currentChapter,
      scrollPosition: scrollPosition ?? this.scrollPosition,
      chapters: chapters,
    );
  }
}
