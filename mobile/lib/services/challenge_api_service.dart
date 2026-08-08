import 'dart:convert';
import 'package:http/http.dart' as http;
import '../models/challenge.dart';
import 'api_service.dart';

// Deliberately its own small service rather than more methods bolted onto
// ApiService — Challenge Mode's REST surface is tiny (catalog + active
// state) and keeping it separate means nothing here can accidentally start
// depending on Story-mode request/response shapes. Reuses only
// ApiService.baseUrl (a plain constant, not logic) to avoid a second
// hardcoded host string.
class ChallengeApiService {
  static Future<List<Challenge>> getChallenges() async {
    final response = await http.get(Uri.parse('${ApiService.baseUrl}/challenges'));
    if (response.statusCode != 200) {
      throw Exception('Failed to load challenges');
    }
    final List<dynamic> data = jsonDecode(response.body);
    return data.map((j) => Challenge.fromJson(j as Map<String, dynamic>)).toList();
  }

  // Powers the Home page's For You "Challenges" row — up to 4 cards,
  // admin-flagged ones boosted to the front (see GET /challenges/featured).
  static Future<List<Challenge>> getFeaturedChallenges({int limit = 4}) async {
    final response = await http.get(Uri.parse('${ApiService.baseUrl}/challenges/featured?limit=$limit'));
    if (response.statusCode != 200) {
      throw Exception('Failed to load featured challenges');
    }
    final List<dynamic> data = jsonDecode(response.body);
    return data.map((j) => Challenge.fromJson(j as Map<String, dynamic>)).toList();
  }

  static Future<Map<String, Challenge>> getActiveChallengeState(String token) async {
    final response = await http.get(
      Uri.parse('${ApiService.baseUrl}/challenges/active'),
      headers: {'Authorization': 'Bearer $token'},
    );
    if (response.statusCode != 200) return {};
    final List<dynamic> data = jsonDecode(response.body);
    final Map<String, Challenge> byId = {};
    for (final row in data) {
      final id = row['challenge_id'].toString();
      byId[id] = Challenge(
        id: id,
        title: row['title'] ?? '',
        genres: const [],
        coverUrl: row['cover_url'],
        objective: '',
        costPerMessage: 0,
        maxMessages: 0,
        winScore: 0,
        loseScore: 0,
        progressMetricLabel: 'Points',
        characterName: '',
        challengeConversationId: row['challenge_conversation_id'].toString(),
        currentScore: row['score'] ?? 0,
        currentMessagesRemaining: row['messages_remaining'] ?? 0,
        isCompleted: row['is_completed'] ?? false,
        result: row['result'],
      );
    }
    return byId;
  }
}
