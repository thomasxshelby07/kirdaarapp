class Character {
  final String id;
  final String name;
  final String? roleOfCharacter;
  final String? roleOfUser;
  final String? avatarUrl;
  final String? speakingStyle;
  final List<String> personalityTraits;
  final List<String> hardRules;
  final bool isPrimary;
  final String characterType;
  final String? relationshipToPlayer;
  final List<String> characterGoals;
  final List<String> characterMemories;
  final String? appearance;
  // Cache-busting version stamp for avatarUrl (see utils/image_cache_bust.dart).
  final DateTime? updatedAt;

  const Character({
    required this.id,
    required this.name,
    this.roleOfCharacter,
    this.roleOfUser,
    this.avatarUrl,
    this.speakingStyle,
    required this.personalityTraits,
    required this.hardRules,
    required this.isPrimary,
    required this.characterType,
    this.relationshipToPlayer,
    required this.characterGoals,
    required this.characterMemories,
    this.appearance,
    this.updatedAt,
  });

  factory Character.fromJson(Map<String, dynamic> json) {
    return Character(
      id: json['id']?.toString() ?? '',
      name: json['name'] ?? '',
      roleOfCharacter: json['role_of_character'],
      roleOfUser: json['role_of_user'],
      avatarUrl: json['avatar_url'],
      speakingStyle: json['speaking_style'],
      personalityTraits: json['personality_traits'] != null
          ? List<String>.from(json['personality_traits'])
          : [],
      hardRules: json['hard_rules'] != null ? List<String>.from(json['hard_rules']) : [],
      isPrimary: json['is_primary'] ?? false,
      characterType: json['character_type'] ?? 'npc',
      relationshipToPlayer: json['relationship_to_player'],
      characterGoals: json['character_goals'] != null
          ? List<String>.from(json['character_goals'])
          : [],
      characterMemories: json['character_memories'] != null
          ? List<String>.from(json['character_memories'])
          : [],
      appearance: json['appearance'],
      updatedAt: json['updated_at'] != null ? DateTime.tryParse(json['updated_at'].toString()) : null,
    );
  }
}
