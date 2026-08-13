import 'character.dart';
import 'story_variable.dart';

class Story {
  final String id;
  final String title;
  final String contentType; // 'story' | 'challenge'
  final List<String> genres;
  final String? coverUrl; // landscape — Featured section
  final String? verticalCoverUrl; // vertical — browse-page vertical cards
  final String? squareCoverUrl; // square — small cards/lists (Continue Your Story, etc.)
  final List<String> galleryImageUrls;
  final String? about;
  final String? worldDescription;
  final String? missionGoal;
  final String? playerRoleName;
  final String? playerRoleDescription;
  final int maxMessages;
  final int winThreshold;
  final int loseThreshold;
  final String progressMetricLabel;
  final int costPerMessage;
  final bool isChallenge;
  final String messageCount;
  final String? openingNarratorPrompt;
  final String? initialContext;
  final String? playGuideText;
  // Distinct from playerRoleDescription (identity/who-you-are): this is
  // what the player needs to accomplish, taken from the story's first
  // scene objective so "Your Role" and "Goal" never show duplicate text.
  final String? goalText;
  final List<StoryVariable> variables;
  final Character? character; // Primary character (for backward compat)
  final List<Character> allCharacters;
  // Real engagement data — same numbers the Admin Panel's Story Analytics
  // shows (see CatalogService.attachPlayCounts on the backend), not a
  // client-derived placeholder. totalPlays only counts sessions where the
  // player actually sent a message; totalUsers is distinct players.
  final int totalPlays;
  final int totalUsers;

  const Story({
    required this.id,
    required this.title,
    required this.contentType,
    required this.genres,
    this.coverUrl,
    this.verticalCoverUrl,
    this.squareCoverUrl,
    required this.galleryImageUrls,
    this.about,
    this.worldDescription,
    this.missionGoal,
    this.playerRoleName,
    this.playerRoleDescription,
    required this.maxMessages,
    required this.winThreshold,
    required this.loseThreshold,
    required this.progressMetricLabel,
    required this.costPerMessage,
    required this.isChallenge,
    required this.messageCount,
    this.openingNarratorPrompt,
    this.initialContext,
    this.playGuideText,
    this.goalText,
    required this.variables,
    this.character,
    required this.allCharacters,
    this.totalPlays = 0,
    this.totalUsers = 0,
  });

  factory Story.fromJson(Map<String, dynamic> json) {
    // Build characters list
    final characterData = json['character'];
    final allCharsData = json['allCharacters'] ?? json['all_characters'] ?? json['characters'];
    
    Character? primaryChar;
    List<Character> allChars = [];

    if (allCharsData is List && allCharsData.isNotEmpty) {
      allChars = allCharsData.map((c) => Character.fromJson(c as Map<String, dynamic>)).toList();
      primaryChar = allChars.firstWhere((c) => c.isPrimary, orElse: () => allChars.first);
    } else if (characterData != null) {
      primaryChar = Character.fromJson(characterData as Map<String, dynamic>);
      allChars = [primaryChar];
    }

    // Parse variables
    final varsData = json['variables'];
    List<StoryVariable> vars = [];
    if (varsData is List) {
      vars = varsData.map((v) => StoryVariable.fromJson(v as Map<String, dynamic>)).toList();
    }

    // Parse gallery images
    final galleryData = json['gallery_image_urls'];
    List<String> gallery = [];
    if (galleryData is List) {
      gallery = List<String>.from(galleryData);
    }

    // Goal = the first authored scene's objective, distinct from
    // playerRoleDescription (identity). Falls back to mission_goal
    // (challenge-mode field) if a story has no scenes for some reason.
    String? goal;
    final scenesData = json['scenes'];
    if (scenesData is List && scenesData.isNotEmpty) {
      final firstScene = scenesData.first;
      if (firstScene is Map && firstScene['objective'] != null) {
        goal = firstScene['objective'].toString();
      }
    }
    goal ??= json['mission_goal'];

    return Story(
      id: json['id']?.toString() ?? '',
      title: json['title'] ?? '',
      contentType: json['content_type'] ?? 'story',
      genres: json['genres'] != null ? List<String>.from(json['genres']) : [],
      coverUrl: json['cover_url'],
      verticalCoverUrl: json['vertical_cover_url'],
      squareCoverUrl: json['square_cover_url'],
      galleryImageUrls: gallery,
      about: json['about'],
      worldDescription: json['world_description'],
      missionGoal: json['mission_goal'],
      playerRoleName: json['player_role_name'],
      playerRoleDescription: json['player_role_description'],
      maxMessages: json['max_messages'] != null ? int.parse(json['max_messages'].toString()) : 10,
      winThreshold: json['win_threshold'] != null ? int.parse(json['win_threshold'].toString()) : 4,
      loseThreshold: json['lose_threshold'] != null ? int.parse(json['lose_threshold'].toString()) : -5,
      progressMetricLabel: json['progress_metric_label'] ?? 'Points',
      costPerMessage: json['cost_per_message'] != null ? int.parse(json['cost_per_message'].toString()) : 9,
      isChallenge: json['is_challenge'] ?? false,
      messageCount: json['message_count']?.toString() ?? '0',
      openingNarratorPrompt: json['opening_narrator_prompt'],
      initialContext: json['initial_context'],
      playGuideText: json['play_guide_text'],
      goalText: goal,
      variables: vars,
      character: primaryChar,
      allCharacters: allChars,
      totalPlays: json['total_plays'] != null ? int.tryParse(json['total_plays'].toString()) ?? 0 : 0,
      totalUsers: json['total_users'] != null ? int.tryParse(json['total_users'].toString()) ?? 0 : 0,
    );
  }
}
