import 'dart:async';
import 'package:flutter/material.dart';
import '../models/challenge.dart';
import '../services/challenge_socket_service.dart';
import '../utils/friendly_error.dart';
import 'auth_provider.dart';

class ChallengeChatMessage {
  final String role; // 'user' | 'assistant'
  final String content;
  final int? scoreDelta;

  ChallengeChatMessage({required this.role, required this.content, this.scoreDelta});
}

// Independent from ChatProvider on purpose — no isStoryMode branching here
// because this provider only ever handles Challenge Mode. Simpler state
// too: a single running score instead of a variable map, no scenes, no
// world state, no character roster.
class ChallengeProvider with ChangeNotifier {
  final ChallengeSocketService _socketService = ChallengeSocketService();

  Challenge? _currentChallenge;
  String? _challengeConversationId;
  final List<ChallengeChatMessage> _messages = [];

  String _streamingText = '';
  bool _isGenerating = false;
  bool _isConnecting = false;

  int _score = 0;
  int _winScore = 3;
  int _loseScore = -5;
  int _messagesRemaining = 10;
  String _metricLabel = 'Points';

  bool _justCompleted = false;
  String _completionResult = 'active'; // 'active' | 'win' | 'lose'

  String? _errorMessage;

  List<Map<String, dynamic>> _activeOptions = [];
  List<Map<String, dynamic>> get activeOptions => _activeOptions;

  // Mirrors ChatProvider's spam-lock handling (see that file for the full
  // rationale) — server is authoritative via the 'spam_lock' event, this
  // Timer is purely a local 1s countdown for the UI.
  int _spamLockRemainingSeconds = 0;
  Timer? _spamLockCountdown;
  bool get isSpamLocked => _spamLockRemainingSeconds > 0;
  int get spamLockRemainingSeconds => _spamLockRemainingSeconds;

  void _startSpamLock(int remainingMs) {
    _spamLockCountdown?.cancel();
    _spamLockRemainingSeconds = (remainingMs / 1000).ceil().clamp(1, 300);
    notifyListeners();
    _spamLockCountdown = Timer.periodic(const Duration(seconds: 1), (_) {
      _spamLockRemainingSeconds -= 1;
      if (_spamLockRemainingSeconds <= 0) {
        _spamLockRemainingSeconds = 0;
        _spamLockCountdown?.cancel();
        _spamLockCountdown = null;
      }
      notifyListeners();
    });
  }

  Challenge? get currentChallenge => _currentChallenge;
  List<ChallengeChatMessage> get messages => _messages;
  String get streamingText => _streamingText;
  bool get isGenerating => _isGenerating;
  bool get isConnecting => _isConnecting;
  int get score => _score;
  int get winScore => _winScore;
  int get loseScore => _loseScore;
  int get messagesRemaining => _messagesRemaining;
  String get metricLabel => _metricLabel;
  bool get justCompleted => _justCompleted;
  String get completionResult => _completionResult;
  String? get errorMessage => _errorMessage;

  void clearCompletion() {
    _justCompleted = false;
  }

  void connectAndJoin(String token, Challenge challenge) {
    _currentChallenge = challenge;
    _messages.clear();
    _streamingText = '';
    _isConnecting = true;
    _errorMessage = null;
    notifyListeners();

    _socketService.connect(token);

    _socketService.onChallengeIntro((data) {
      _challengeConversationId = data['challenge_conversation_id']?.toString();
      _score = data['score'] ?? 0;
      _winScore = data['win_score'] ?? 3;
      _loseScore = data['lose_score'] ?? -5;
      _messagesRemaining = data['messages_remaining'] ?? 10;
      _metricLabel = data['metric_label'] ?? 'Points';
      _completionResult = (data['is_completed'] == true) ? (data['result'] ?? 'active') : 'active';
      _activeOptions = List<Map<String, dynamic>>.from(data['current_options'] ?? []);

      final history = (data['history'] as List<dynamic>? ?? []);
      _messages.clear();
      for (final row in history) {
        _messages.add(ChallengeChatMessage(
          role: row['role'] ?? 'assistant',
          content: row['content'] ?? '',
          scoreDelta: row['score_delta'],
        ));
      }
      // First-ever join with no history yet but an opening line configured
      // server-side — the gateway saves it before this event only on the
      // very first join, so a reconnect won't duplicate it.
      if (history.isEmpty && (data['opening_text'] ?? '').toString().isNotEmpty) {
        _messages.add(ChallengeChatMessage(role: 'assistant', content: data['opening_text']));
      }

      _isConnecting = false;
      notifyListeners();
    });

    _socketService.onMessageChunk((data) {
      _streamingText += data['chunk'] ?? '';
      notifyListeners();
    });

    _socketService.onMessageEnd((data) {
      _messages.add(ChallengeChatMessage(
        role: 'assistant',
        content: data['full_text'] ?? _streamingText,
        scoreDelta: data['score_delta'],
      ));
      _streamingText = '';
      _isGenerating = false;
      _score = data['score'] ?? _score;
      _messagesRemaining = data['messages_remaining'] ?? _messagesRemaining;
      _activeOptions = List<Map<String, dynamic>>.from(data['next_options'] ?? []);

      if (data['is_completed'] == true) {
        _justCompleted = true;
        _completionResult = data['result'] ?? 'active';
      }

      notifyListeners();
    });

    _socketService.onSpamLock((data) {
      final remainingMs = (data['remaining_ms'] as num?)?.toInt() ?? 60000;
      _startSpamLock(remainingMs);
    });

    _socketService.onError((data) {
      final errorMsg = data['message']?.toString() ?? '';
      if (errorMsg.contains('Session expired')) {
        AuthProvider.instance?.logout();
        return;
      }
      _errorMessage = friendlyErrorMessage(errorMsg, action: 'the challenge');
      _isGenerating = false;
      _isConnecting = false;
      notifyListeners();
    });

    _socketService.joinChallenge(challenge.id);
  }

  void restartChallenge(String token, Challenge challenge) {
    _currentChallenge = challenge;
    _messages.clear();
    _streamingText = '';
    _isConnecting = true;
    _errorMessage = null;
    _justCompleted = false;
    _completionResult = 'active';
    _score = 0;
    _activeOptions = [];
    notifyListeners();

    _socketService.connect(token);
    _socketService.restartChallenge(challenge.id);
  }

  void sendMessage(String text) {
    if (_challengeConversationId == null || _isGenerating || isSpamLocked) return;
    _messages.add(ChallengeChatMessage(role: 'user', content: text));
    _isGenerating = true;
    _streamingText = '';
    _errorMessage = null;
    _activeOptions = [];
    notifyListeners();
    _socketService.sendMessage(_challengeConversationId!, text);
  }

  void disconnect() {
    _socketService.disconnect();
  }

  @override
  void dispose() {
    _spamLockCountdown?.cancel();
    super.dispose();
  }
}
