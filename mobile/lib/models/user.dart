class User {
  final String id;
  final String username;
  final String? email;
  final String? displayName;
  final String? avatarUrl;
  // Index into the app's 7 predefined avatar images (see
  // KirdaarAssets.avatars) — null means the user hasn't picked one yet, so
  // every avatar display falls back to a colored circle with the first
  // letter of their display name/username.
  final int? avatarIndex;
  final int coinBalance;
  final int? age;
  final String? gender;
  final String? phone;
  final String? subscriptionPlan;
  final String? subscriptionStatus;
  final DateTime? subscriptionEndsAt;
  final int dailyMessagesSent;
  final int subscriptionLimit;
  final DateTime? lastMessageResetAt;

  User({
    required this.id,
    required this.username,
    this.email,
    this.displayName,
    this.avatarUrl,
    this.avatarIndex,
    required this.coinBalance,
    this.age,
    this.gender,
    this.phone,
    this.subscriptionPlan = 'none',
    this.subscriptionStatus = 'inactive',
    this.subscriptionEndsAt,
    this.dailyMessagesSent = 0,
    this.subscriptionLimit = 0,
    this.lastMessageResetAt,
  });

  factory User.fromJson(Map<String, dynamic> json) {
    return User(
      id: json['id']?.toString() ?? '',
      username: json['username'] ?? '',
      email: json['email'],
      displayName: json['display_name'],
      avatarUrl: json['avatar_url'],
      avatarIndex: json['avatar_index'],
      coinBalance: json['coin_balance'] ?? 0,
      age: json['age'],
      gender: json['gender'],
      phone: json['phone']?.toString(),
      subscriptionPlan: json['subscription_plan'] ?? 'none',
      subscriptionStatus: json['subscription_status'] ?? 'inactive',
      subscriptionEndsAt: json['subscription_ends_at'] != null ? DateTime.tryParse(json['subscription_ends_at'].toString()) : null,
      dailyMessagesSent: json['daily_messages_sent'] ?? 0,
      subscriptionLimit: json['subscription_limit'] ?? 0,
      lastMessageResetAt: json['last_message_reset_at'] != null ? DateTime.tryParse(json['last_message_reset_at'].toString()) : null,
    );
  }

  User copyWith({
    int? coinBalance,
    int? avatarIndex,
    String? displayName,
    int? age,
    String? gender,
    String? phone,
    String? subscriptionPlan,
    String? subscriptionStatus,
    DateTime? subscriptionEndsAt,
    int? dailyMessagesSent,
    int? subscriptionLimit,
    DateTime? lastMessageResetAt,
  }) {
    return User(
      id: id,
      username: username,
      email: email,
      displayName: displayName ?? this.displayName,
      avatarUrl: avatarUrl,
      avatarIndex: avatarIndex ?? this.avatarIndex,
      coinBalance: coinBalance ?? this.coinBalance,
      age: age ?? this.age,
      gender: gender ?? this.gender,
      phone: phone ?? this.phone,
      subscriptionPlan: subscriptionPlan ?? this.subscriptionPlan,
      subscriptionStatus: subscriptionStatus ?? this.subscriptionStatus,
      subscriptionEndsAt: subscriptionEndsAt ?? this.subscriptionEndsAt,
      dailyMessagesSent: dailyMessagesSent ?? this.dailyMessagesSent,
      subscriptionLimit: subscriptionLimit ?? this.subscriptionLimit,
      lastMessageResetAt: lastMessageResetAt ?? this.lastMessageResetAt,
    );
  }
}
