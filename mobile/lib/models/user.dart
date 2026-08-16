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
    );
  }

  User copyWith({
    int? coinBalance,
    int? avatarIndex,
    String? displayName,
    int? age,
    String? gender,
    String? phone,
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
    );
  }
}
