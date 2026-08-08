/// A single Story comment. Deliberately carries no user_id/profile data at
/// all client-side — displayName and avatarIndex are the ONLY identity the
/// UI ever has to work with, which is what makes "no profile navigation
/// possible from a comment" true by construction rather than just a UI
/// choice that could accidentally be bypassed later.
class StoryComment {
  final String id;
  final String displayName;
  final int avatarIndex;
  final String text;
  final int likeCount;
  final bool isAdminCreated;
  final DateTime createdAt;

  StoryComment({
    required this.id,
    required this.displayName,
    required this.avatarIndex,
    required this.text,
    required this.likeCount,
    required this.isAdminCreated,
    required this.createdAt,
  });

  factory StoryComment.fromJson(Map<String, dynamic> json) {
    return StoryComment(
      id: json['id'].toString(),
      displayName: json['displayName'] ?? 'Player',
      avatarIndex: json['avatarIndex'] ?? 0,
      text: json['text'] ?? '',
      likeCount: json['likeCount'] ?? 0,
      isAdminCreated: json['isAdminCreated'] ?? false,
      createdAt: DateTime.tryParse(json['createdAt'] ?? '') ?? DateTime.now(),
    );
  }

  StoryComment copyWith({int? likeCount}) {
    return StoryComment(
      id: id,
      displayName: displayName,
      avatarIndex: avatarIndex,
      text: text,
      likeCount: likeCount ?? this.likeCount,
      isAdminCreated: isAdminCreated,
      createdAt: createdAt,
    );
  }

  /// Compact relative time — "1w", "3d", "6h" — matching the tight
  /// metadata style comments feeds conventionally use, rather than a full
  /// timestamp that would dominate the line visually.
  String get relativeTime {
    final diff = DateTime.now().difference(createdAt);
    if (diff.inDays >= 365) return '${(diff.inDays / 365).floor()}y';
    if (diff.inDays >= 30) return '${(diff.inDays / 30).floor()}mo';
    if (diff.inDays >= 7) return '${(diff.inDays / 7).floor()}w';
    if (diff.inDays >= 1) return '${diff.inDays}d';
    if (diff.inHours >= 1) return '${diff.inHours}h';
    if (diff.inMinutes >= 1) return '${diff.inMinutes}m';
    return 'now';
  }
}

class CommentsPage {
  final List<StoryComment> comments;
  final bool hasMore;
  final int? total;

  CommentsPage({required this.comments, required this.hasMore, this.total});

  factory CommentsPage.fromJson(Map<String, dynamic> json) {
    return CommentsPage(
      comments: (json['comments'] as List<dynamic>? ?? []).map((c) => StoryComment.fromJson(Map<String, dynamic>.from(c))).toList(),
      hasMore: json['hasMore'] ?? false,
      total: json['total'],
    );
  }
}
