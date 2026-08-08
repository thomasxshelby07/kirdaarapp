class Message {
  final String id;
  final String role; // 'user' | 'assistant'
  final String content;
  final DateTime createdAt;
  final int? scoreDelta;

  Message({
    required this.id,
    required this.role,
    required this.content,
    required this.createdAt,
    this.scoreDelta,
  });

  factory Message.fromJson(Map<String, dynamic> json) {
    return Message(
      id: json['id']?.toString() ?? '',
      role: json['role'] ?? 'user',
      content: json['content'] ?? '',
      createdAt: json['created_at'] != null ? DateTime.parse(json['created_at']) : DateTime.now(),
      scoreDelta: json['score_delta'],
    );
  }
}
