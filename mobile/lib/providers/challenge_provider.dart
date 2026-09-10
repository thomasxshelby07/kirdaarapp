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
  String? _chatBackgroundImageUrl;
  int _comboStreak = 0;
  String? _activeHint;
  bool _isRequestingHint = false;
  int _turnTimerSeconds = 60;
  int get turnTimerSeconds => _turnTimerSeconds;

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
  String? get chatBackgroundImageUrl => _chatBackgroundImageUrl;
  int get comboStreak => _comboStreak;
  String? get activeHint => _activeHint;
  bool get isRequestingHint => _isRequestingHint;

  String get opponentSentiment {
    if (_currentChallenge == null) return 'Observant 😐';
    final range = _currentChallenge!.winScore - _currentChallenge!.loseScore;
    if (range <= 0) return 'Observant 😐';
    final progress = (_score - _currentChallenge!.loseScore) / range;
    if (progress >= 0.75) return 'Cooperative 😊';
    if (progress <= 0.25) return 'Guarded 😡';
    return 'Observant 😐';
  }

  void clearCompletion() {
    _justCompleted = false;
  }

  void connectAndJoin(String token, Challenge challenge) {
    _currentChallenge = challenge;
    _challengeConversationId = null;
    _messages.clear();
    _streamingText = '';
    _isConnecting = true;
    _errorMessage = null;
    _activeOptions = [];
    _activeHint = null;
    _isRequestingHint = false;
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
      _chatBackgroundImageUrl = data['chat_background_image_url'] ?? challenge.chatBackgroundImageUrl;
      _turnTimerSeconds = data['turn_timer_seconds'] ?? challenge.turnTimerSeconds;
      _comboStreak = 0;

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

    _socketService.onMessageStart((data) {
      _streamingText = '';
      _isGenerating = true;
      _errorMessage = null;
      notifyListeners();
    });

    _socketService.onMessageChunk((data) {
      _streamingText += data['chunk'] ?? '';
      notifyListeners();
    });

    _socketService.onMessageEnd((data) {
      final scoreDelta = data['score_delta'] != null ? int.tryParse(data['score_delta'].toString()) : null;
      _messages.add(ChallengeChatMessage(
        role: 'assistant',
        content: data['full_text'] ?? _streamingText,
        scoreDelta: scoreDelta,
      ));
      _streamingText = '';
      _isGenerating = false;
      _score = data['score'] ?? _score;
      _messagesRemaining = data['messages_remaining'] ?? _messagesRemaining;
      _activeOptions = List<Map<String, dynamic>>.from(data['next_options'] ?? []);

      if (scoreDelta != null) {
        if (scoreDelta > 0) {
          _comboStreak += 1;
        } else if (scoreDelta < 0) {
          _comboStreak = 0;
        }
      }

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
        if (AuthProvider.instance?.isAuthenticated == true) {
          AuthProvider.instance?.logout();
        }
        return;
      }
      _errorMessage = friendlyErrorMessage(errorMsg, action: 'the challenge');
      _isGenerating = false;
      _isConnecting = false;
      notifyListeners();
    });

    _socketService.onTimeoutResponse((data) {
      _messagesRemaining = data['messages_remaining'] ?? _messagesRemaining;
      _activeOptions = List<Map<String, dynamic>>.from(data['next_options'] ?? []);
      _isGenerating = false;

      if (data['is_completed'] == true) {
        _justCompleted = true;
        _completionResult = data['result'] ?? 'active';
      }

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
    _activeHint = null;
    _isRequestingHint = false;
    notifyListeners();

    _socketService.connect(token);
    _socketService.restartChallenge(challenge.id);
  }

  void sendMessage(String text, {bool? useCoinsBypass}) {
    if (_challengeConversationId == null || _isGenerating || isSpamLocked) return;
    _messages.add(ChallengeChatMessage(role: 'user', content: text));
    _isGenerating = true;
    _streamingText = '';
    _errorMessage = null;
    _activeOptions = [];
    notifyListeners();
    _socketService.sendMessage(_challengeConversationId!, text, useCoinsBypass: useCoinsBypass);
  }

  void sendTimeout() {
    if (_challengeConversationId == null || _isGenerating) return;
    _isGenerating = true;
    _errorMessage = null;
    _activeOptions = [];
    notifyListeners();
    _socketService.sendTimeout(_challengeConversationId!);
  }

  void disconnect() {
    _socketService.disconnect();
  }

  void requestHint(VoidCallback onDone) {
    if (_challengeConversationId == null || _isRequestingHint) return;
    _isRequestingHint = true;
    notifyListeners();

    _socketService.onHintResponse((data) {
      _activeHint = data['hint'];
      _isRequestingHint = false;
      onDone();
      notifyListeners();
    });

    _socketService.requestHint(_challengeConversationId!);
  }

  void dismissHint() {
    _activeHint = null;
    notifyListeners();
  }

  void clearErrorMessage() {
    _errorMessage = null;
    notifyListeners();
  }

  /// Cleans up state, active timers, and disconnects sockets on logout.
  void resetState() {
    _spamLockCountdown?.cancel();
    _socketService.disconnect();
    _messages.clear();
    _currentChallenge = null;
    _challengeConversationId = null;
    _streamingText = '';
    _isGenerating = false;
    _isConnecting = false;
    _score = 0;
    _winScore = 3;
    _loseScore = -5;
    _messagesRemaining = 10;
    _metricLabel = 'Points';
    _justCompleted = false;
    _completionResult = 'active';
    _errorMessage = null;
    _chatBackgroundImageUrl = null;
    _comboStreak = 0;
    _activeHint = null;
    _isRequestingHint = false;
    _turnTimerSeconds = 60;
    _activeOptions = [];
    _spamLockRemainingSeconds = 0;
    notifyListeners();
  }

  @override
  void dispose() {
    _spamLockCountdown?.cancel();
    _socketService.disconnect();
    super.dispose();
  }
}
