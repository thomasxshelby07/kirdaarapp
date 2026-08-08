class User {
  final String id;
  final String username;
  final String? email;
  final String? displayName;
  final String? avatarUrl;
  final int coinBalance;
  final int? age;
  final String? gender;

  User({
    required this.id,
    required this.username,
    this.email,
    this.displayName,
    this.avatarUrl,
    required this.coinBalance,
    this.age,
    this.gender,
  });

  factory User.fromJson(Map<String, dynamic> json) {
    return User(
      id: json['id']?.toString() ?? '',
      username: json['username'] ?? '',
      email: json['email'],
      displayName: json['display_name'],
      avatarUrl: json['avatar_url'],
      coinBalance: json['coin_balance'] ?? 0,
      age: json['age'],
      gender: json['gender'],
    );
  }

  User copyWith({int? coinBalance}) {
    return User(
      id: id,
      username: username,
      email: email,
      displayName: displayName,
      avatarUrl: avatarUrl,
      coinBalance: coinBalance ?? this.coinBalance,
      age: age,
      gender: gender,
    );
  }
}
