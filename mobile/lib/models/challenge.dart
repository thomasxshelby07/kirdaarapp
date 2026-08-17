// Independent from models/story.dart on purpose — Challenge Mode has its
// own backend schema (ChallengeEntity, not StoryEntity), so it gets its own
// client-side model rather than being shoehorned into Story's fields.
class Challenge {
  final String id;
  final String title;
  final List<String> genres;
  final String? coverUrl;
  // Card Image (Vertical) — the only image every Challenge card renders
  // (catalog grid, Search results, Home page Challenges row). Falls back to
  // coverUrl server-side for challenges an admin hasn't re-uploaded yet.
  final String? cardImageVerticalUrl;
  // Square Image — shown at the top of the Challenge chat screen once
  // opened, replacing the NPC avatar there.
  final String? squareImageUrl;
  final String? about;
  final String objective;
  final String? objectiveCategory;
  final int costPerMessage;
  final int maxMessages;
  final int winScore;
  final int loseScore;
  final String progressMetricLabel;
  final String characterName;
  final String? characterAvatarUrl;
  final String playCount;
  final bool isFeatured;
  final String? chatBackgroundImageUrl;
  final int turnTimerSeconds;
  // Cache-busting version stamp for characterAvatarUrl (see
  // utils/image_cache_bust.dart) — bumped server-side any time an admin
  // edits this challenge, including re-uploading the character's photo.
  final DateTime? updatedAt;

  // Populated only when this challenge came from the "active" endpoint —
  // the player's in-progress state for the catalog card (ACCEPT vs
  // CONTINUE, running score/messages-left line).
  final String? challengeConversationId;
  final int? currentScore;
  final int? currentMessagesRemaining;
  final bool isCompleted;
  final String? result;

  Challenge({
    required this.id,
    required this.title,
    required this.genres,
    this.coverUrl,
    this.cardImageVerticalUrl,
    this.squareImageUrl,
    this.chatBackgroundImageUrl,
    this.turnTimerSeconds = 60,
    this.about,
    required this.objective,
    this.objectiveCategory,
    required this.costPerMessage,
    required this.maxMessages,
    required this.winScore,
    required this.loseScore,
    required this.progressMetricLabel,
    required this.characterName,
    this.characterAvatarUrl,
    this.playCount = '0',
    this.isFeatured = false,
    this.updatedAt,
    this.challengeConversationId,
    this.currentScore,
    this.currentMessagesRemaining,
    this.isCompleted = false,
    this.result,
  });

  factory Challenge.fromJson(Map<String, dynamic> json) {
    return Challenge(
      id: json['id'].toString(),
      title: json['title'] ?? '',
      genres: (json['genres'] as List<dynamic>? ?? []).map((g) => g.toString()).toList(),
      coverUrl: json['cover_url'],
      cardImageVerticalUrl: json['card_image_vertical_url'],
      squareImageUrl: json['square_image_url'],
      about: json['about'],
      objective: json['objective'] ?? '',
      objectiveCategory: json['objective_category'],
      costPerMessage: json['cost_per_message'] ?? 9,
      maxMessages: json['max_messages'] ?? 10,
      winScore: json['win_score'] ?? 3,
      loseScore: json['lose_score'] ?? -5,
      progressMetricLabel: json['progress_metric_label'] ?? 'Points',
      characterName: json['character_name'] ?? '',
      characterAvatarUrl: json['character_avatar_url'],
      playCount: (json['play_count'] ?? '0').toString(),
      isFeatured: json['is_featured'] == true,
      chatBackgroundImageUrl: json['chat_background_image_url'],
      turnTimerSeconds: json['turn_timer_seconds'] ?? 60,
      updatedAt: json['updated_at'] != null ? DateTime.tryParse(json['updated_at'].toString()) : null,
    );
  }

  /// Card Image (Vertical) with the same cover_url fallback the backend
  /// already applies — kept here too since the "active" endpoint still
  /// only returns cover_url for now (see ChallengeApiService).
  String? get displayCardImage => cardImageVerticalUrl ?? coverUrl;

  Challenge copyWithActiveState({
    required String challengeConversationId,
    required int currentScore,
    required int currentMessagesRemaining,
    required bool isCompleted,
    String? result,
  }) {
    return Challenge(
      id: id,
      title: title,
      genres: genres,
      coverUrl: coverUrl,
      cardImageVerticalUrl: cardImageVerticalUrl,
      squareImageUrl: squareImageUrl,
      about: about,
      objective: objective,
      objectiveCategory: objectiveCategory,
      costPerMessage: costPerMessage,
      maxMessages: maxMessages,
      winScore: winScore,
      loseScore: loseScore,
      progressMetricLabel: progressMetricLabel,
      characterName: characterName,
      characterAvatarUrl: characterAvatarUrl,
      playCount: playCount,
      isFeatured: isFeatured,
      chatBackgroundImageUrl: chatBackgroundImageUrl,
      updatedAt: updatedAt,
      challengeConversationId: challengeConversationId,
      currentScore: currentScore,
      currentMessagesRemaining: currentMessagesRemaining,
      isCompleted: isCompleted,
      result: result,
    );
  }
}
