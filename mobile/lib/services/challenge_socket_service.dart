import 'package:socket_io_client/socket_io_client.dart' as io;
import 'api_service.dart';

// Its own socket instance on its own namespace ('/challenge-socket') —
// deliberately not sharing SocketService's connection. A reconnect storm,
// auth failure, or stray listener in one system can't touch the other.
class ChallengeSocketService {
  static final ChallengeSocketService _instance = ChallengeSocketService._internal();
  factory ChallengeSocketService() => _instance;
  ChallengeSocketService._internal();

  io.Socket? _socket;
  String? _tokenInUse;

  Future<String?> Function({bool force})? _tokenProvider;

  void setTokenProvider(Future<String?> Function({bool force}) provider) {
    _tokenProvider = provider;
  }

  void connect(String token) {
    if (_socket != null && token != _tokenInUse) {
      _socket!.disconnect();
      _socket = null;
    }

    if (_socket != null) {
      if (!_socket!.connected) _socket!.connect();
      return;
    }

    _tokenInUse = token;
    _socket = io.io(
      '${ApiService.baseUrl}/challenge-socket',
      io.OptionBuilder()
          .setTransports(['websocket'])
          .disableAutoConnect()
          .setAuth({'token': token})
          .build(),
    );

    _socket!.on('disconnect', (_) async {
      if (_tokenProvider != null && _socket != null) {
        final newToken = await _tokenProvider!(force: true);
        if (newToken != null && _socket != null) {
          _socket!.io.options!['auth'] = {'token': newToken};
          _tokenInUse = newToken;
        }
      }
    });

    _socket!.on('reconnect_attempt', (_) async {
      if (_tokenProvider != null && _socket != null) {
        final newToken = await _tokenProvider!();
        if (newToken != null && _socket != null) {
          _socket!.io.options!['auth'] = {'token': newToken};
          _tokenInUse = newToken;
        }
      }
    });

    _socket!.on('connect_error', (_) async {
      if (_tokenProvider != null && _socket != null) {
        final newToken = await _tokenProvider!(force: true);
        if (newToken != null && _socket != null) {
          _socket!.io.options!['auth'] = {'token': newToken};
          _tokenInUse = newToken;
          _socket!.connect();
        }
      }
    });

    _socket!.connect();
  }

  void joinChallenge(String challengeId) {
    if (_socket != null && _socket!.connected) {
      _socket?.emit('join_challenge', {'challenge_id': challengeId});
    } else {
      _socket?.off('connect');
      _socket?.on('connect', (_) {
        _socket?.emit('join_challenge', {'challenge_id': challengeId});
      });
      if (_socket != null && !_socket!.connected) {
        _socket!.connect();
      }
    }
  }

  void restartChallenge(String challengeId) {
    if (_socket != null && _socket!.connected) {
      _socket?.emit('restart_challenge', {'challenge_id': challengeId});
    } else {
      _socket?.off('connect');
      _socket?.on('connect', (_) {
        _socket?.emit('restart_challenge', {'challenge_id': challengeId});
      });
      if (_socket != null && !_socket!.connected) {
        _socket!.connect();
      }
    }
  }

  void sendMessage(String challengeConversationId, String text, {bool? useCoinsBypass}) {
    _socket?.emit('challenge_message', {
      'challenge_conversation_id': challengeConversationId,
      'text': text,
      if (useCoinsBypass != null) 'use_coins_bypass': useCoinsBypass,
    });
  }

  void onChallengeIntro(Function(Map<String, dynamic>) callback) {
    _socket?.off('challenge_intro');
    _socket?.on('challenge_intro', (data) => callback(Map<String, dynamic>.from(data)));
  }

  void onMessageStart(Function(Map<String, dynamic>) callback) {
    _socket?.off('challenge_message_start');
    _socket?.on('challenge_message_start', (data) => callback(Map<String, dynamic>.from(data)));
  }

  void onMessageChunk(Function(Map<String, dynamic>) callback) {
    _socket?.off('challenge_message_chunk');
    _socket?.on('challenge_message_chunk', (data) => callback(Map<String, dynamic>.from(data)));
  }

  void onMessageEnd(Function(Map<String, dynamic>) callback) {
    _socket?.off('challenge_message_end');
    _socket?.on('challenge_message_end', (data) => callback(Map<String, dynamic>.from(data)));
  }

  void onError(Function(Map<String, dynamic>) callback) {
    _socket?.off('error');
    _socket?.on('error', (data) => callback(Map<String, dynamic>.from(data)));
  }

  /// Dedicated event for the spam-prevention lock (see challenge.gateway.ts's
  /// checkSpamGuard) — kept separate from the generic 'error' event so the
  /// UI can show its own calm, purpose-built countdown state.
  void onSpamLock(Function(Map<String, dynamic>) callback) {
    _socket?.off('spam_lock');
    _socket?.on('spam_lock', (data) => callback(Map<String, dynamic>.from(data)));
  }

  void onConnectError(Function(dynamic) callback) {
    _socket?.off('connect_error');
    _socket?.on('connect_error', callback);
  }

  void requestHint(String challengeConversationId) {
    _socket?.emit('request_hint', {'challenge_conversation_id': challengeConversationId});
  }

  void onHintResponse(Function(Map<String, dynamic>) callback) {
    _socket?.off('challenge_hint_response');
    _socket?.on('challenge_hint_response', (data) => callback(Map<String, dynamic>.from(data)));
  }

  void sendTimeout(String challengeConversationId) {
    _socket?.emit('challenge_timeout', {'challenge_conversation_id': challengeConversationId});
  }

  void onTimeoutResponse(Function(Map<String, dynamic>) callback) {
    _socket?.off('challenge_timeout_response');
    _socket?.on('challenge_timeout_response', (data) => callback(Map<String, dynamic>.from(data)));
  }

  bool get isConnected => _socket?.connected ?? false;

  /// Same purpose as SocketService.updateAuthToken — see that file for the
  /// full reasoning. Kept as its own copy since this service intentionally
  /// doesn't share any code/state with SocketService.
  void updateAuthToken(String token) {
    if (_socket == null || token == _tokenInUse) return;
    _socket!.io.options!['auth'] = {'token': token};
    _tokenInUse = token;
  }

  void disconnect() {
    _socket?.disconnect();
    _socket = null;
    _tokenInUse = null;
  }
}
