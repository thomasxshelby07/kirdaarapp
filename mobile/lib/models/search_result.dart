import 'story.dart';
import 'challenge.dart';
import 'popular_genre.dart';

/// The unified shape returned by GET /catalog/search — stories, challenges,
/// and genres in one response so the Search page can render one cohesive
/// results list instead of three separate round trips. For short/empty
/// queries the backend returns a "browse" result (top stories + genres,
/// no challenges) instead of an empty set, so Search never opens blank.
class SearchResult {
  final String query;
  final List<Story> stories;
  final List<Challenge> challenges;
  final List<PopularGenre> genres;

  SearchResult({
    required this.query,
    required this.stories,
    required this.challenges,
    required this.genres,
  });

  factory SearchResult.fromJson(Map<String, dynamic> json) {
    final storiesData = json['stories'] as List<dynamic>? ?? [];
    final challengesData = json['challenges'] as List<dynamic>? ?? [];
    final genresData = json['genres'] as List<dynamic>? ?? [];
    return SearchResult(
      query: json['query'] ?? '',
      stories: storiesData.map((j) => Story.fromJson(Map<String, dynamic>.from(j))).toList(),
      challenges: challengesData.map((j) => Challenge.fromJson(Map<String, dynamic>.from(j))).toList(),
      genres: genresData.map((j) => PopularGenre.fromJson(Map<String, dynamic>.from(j))).toList(),
    );
  }

  bool get isEmpty => stories.isEmpty && challenges.isEmpty;
}
