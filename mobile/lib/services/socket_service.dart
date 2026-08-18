import 'package:socket_io_client/socket_io_client.dart' as io;

class SocketService {
  static final SocketService _instance = SocketService._internal();
  factory SocketService() => _instance;
  SocketService._internal();

  io.Socket? _socket;
  io.Socket? get socket => _socket;

  // The auth token is baked into the socket at creation time (setAuth
  // below); tracked so a later connect() call with a rotated (refreshed)
  // token knows the existing socket's credentials are now stale.
  String? _tokenInUse;

  Future<String?> Function({bool force})? _tokenProvider;

  void setTokenProvider(Future<String?> Function({bool force}) provider) {
    _tokenProvider = provider;
  }

  // Now called from several places (splash warm-up, catalog warm-up, app
  // resume, initConversation) since the whole point is to get the socket
  // connecting as early and as often as reasonable rather than only at the
  // moment a story is opened. Because of that, this must never abandon an
  // in-flight handshake to start a new one — creating a fresh io.io(...)
  // every time this is called mid-handshake would repeatedly restart the
  // slow part instead of ever letting it finish, which is worse than not
  // warming up at all. So: only ever create the socket object once per
  // token; every later call with the SAME token just nudges the existing
  // one to (re)connect if it isn't already connected or already trying. A
  // DIFFERENT token (the access token was refreshed since this socket was
  // created) means the baked-in credentials are stale — that one case is
  // worth tearing down and recreating for, since reconnecting with a dead
  // token would just get rejected by the gateway anyway.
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
      'https://kirdaarapp-production.up.railway.app',
      io.OptionBuilder()
          .setTransports(['websocket'])
          .disableAutoConnect()
          .setAuth({'token': token})
          .build(),
    );

    // IMPORTANT: neither handler below may force a manual disconnect()/
    // connect() cycle. socket.io's own Manager already auto-reconnects
    // with exponential backoff whenever `reconnection` is enabled (the
    // default) — these handlers exist ONLY to make sure the credentials
    // used for the NEXT attempt are fresh, by updating `io.options['auth']`
    // before the Manager fires it. Forcing a manual reconnect here used to
    // interrupt the Manager's own in-flight attempt and reset its backoff
    // back to the shortest delay every single time, which is what produced
    // production log bursts like "Connection rejected: Invalid/expired
    // token" repeating every ~1-2s for 20+ seconds straight instead of a
    // normal, sparse backoff — a self-inflicted reconnect storm. Each of
    // those forced reconnects also re-triggered 'connect' -> re-emitted
    // join_conversation -> made the server resend story_intro, which could
    // race against an in-flight turn and made chat messages/the Story
    // Begins card appear to randomly disappear mid-conversation. Just
    // keeping the token fresh here (and letting the Manager handle timing)
    // fixes both problems at once.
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

  void joinStory(String storyId) {
    if (_socket != null && _socket!.connected) {
      _socket?.emit('join_conversation', {'story_id': storyId});
    } else {
      _socket?.off('connect');
      _socket?.on('connect', (_) {
        _socket?.emit('join_conversation', {'story_id': storyId});
      });
      if (_socket != null && !_socket!.connected) {
        _socket!.connect();
      }
    }
  }

  // Deletes the player's existing conversation for this story server-side
  // and immediately re-joins, which the server treats identically to a
  // first-ever play (fresh scene, fresh variables, full message budget).
  // Same connect-if-needed handling as joinStory since this can be called
  // right after a completion screen where the socket may have gone idle.
  void restartStory(String storyId) {
    if (_socket != null && _socket!.connected) {
      _socket?.emit('restart_conversation', {'story_id': storyId});
    } else {
      _socket?.off('connect');
      _socket?.on('connect', (_) {
        _socket?.emit('restart_conversation', {'story_id': storyId});
      });
      if (_socket != null && !_socket!.connected) {
        _socket!.connect();
      }
    }
  }

  void sendMessage(String conversationId, String text, {bool? useCoinsBypass}) {
    _socket?.emit('user_message', {
      'conversation_id': conversationId,
      'text': text,
      if (useCoinsBypass != null) 'use_coins_bypass': useCoinsBypass,
    });
  }

  void regenerate(String conversationId) {
    _socket?.emit('regenerate', {'conversation_id': conversationId});
  }

  void fastForward(String conversationId, {bool? useCoinsBypass}) {
    _socket?.emit('fast_forward', {
      'conversation_id': conversationId,
      if (useCoinsBypass != null) 'use_coins_bypass': useCoinsBypass,
    });
  }

  void onStoryIntro(Function(Map<String, dynamic>) callback) {
    _socket?.off('story_intro');
    _socket?.on('story_intro', (data) => callback(Map<String, dynamic>.from(data)));
  }

  void onAIMessageStart(Function(Map<String, dynamic>) callback) {
    _socket?.off('ai_message_start');
    _socket?.on('ai_message_start', (data) => callback(Map<String, dynamic>.from(data)));
  }

  void onAIMessageChunk(Function(Map<String, dynamic>) callback) {
    _socket?.off('ai_message_chunk');
    _socket?.on('ai_message_chunk', (data) => callback(Map<String, dynamic>.from(data)));
  }

  void onAIMessageEnd(Function(Map<String, dynamic>) callback) {
    _socket?.off('ai_message_end');
    _socket?.on('ai_message_end', (data) => callback(Map<String, dynamic>.from(data)));
  }

  void onError(Function(Map<String, dynamic>) callback) {
    _socket?.off('error');
    _socket?.on('error', (data) => callback(Map<String, dynamic>.from(data)));
  }

  /// Dedicated event for the spam-prevention lock (see chat.gateway.ts's
  /// checkSpamGuard) — kept entirely separate from the generic 'error'
  /// event so the UI can show its own calm, purpose-built countdown state
  /// instead of routing this through the same path as a real failure.
  void onSpamLock(Function(Map<String, dynamic>) callback) {
    _socket?.off('spam_lock');
    _socket?.on('spam_lock', (data) => callback(Map<String, dynamic>.from(data)));
  }

  void onSceneChanged(Function(Map<String, dynamic>) callback) {
    _socket?.off('scene_changed');
    _socket?.on('scene_changed', (data) => callback(Map<String, dynamic>.from(data)));
  }

  void onVariablesUpdated(Function(Map<String, dynamic>) callback) {
    _socket?.off('variables_updated');
    _socket?.on('variables_updated', (data) => callback(Map<String, dynamic>.from(data)));
  }

  void onHintResponse(Function(Map<String, dynamic>) callback) {
    _socket?.off('hint_response');
    _socket?.on('hint_response', (data) => callback(Map<String, dynamic>.from(data)));
  }

  // Fires fast (usually well under a second) when the handshake is actively
  // rejected — wrong host, server down, auth rejected at the transport
  // layer. This is distinct from "still trying" (a slow-but-working cold
  // handshake), which should NOT be treated as a failure. Callers use this
  // to short-circuit a long timeout only for genuinely dead connections.
  void onConnectError(Function(dynamic) callback) {
    _socket?.off('connect_error');
    _socket?.on('connect_error', callback);
  }

  bool get isConnected => _socket?.connected ?? false;

  void loadEarlierMessages(String conversationId, String beforeCreatedAt) {
    _socket?.emit('load_earlier_messages', {
      'conversation_id': conversationId,
      'before_created_at': beforeCreatedAt,
    });
  }

  void onEarlierMessages(Function(Map<String, dynamic>) callback) {
    _socket?.off('earlier_messages');
    _socket?.on('earlier_messages', (data) => callback(Map<String, dynamic>.from(data)));
  }

  /// Pushes a freshly-refreshed token into the live socket's credentials
  /// WITHOUT forcing a reconnect. Socket.IO only reads io.options['auth']
  /// at the start of a handshake, so this just makes sure that whenever the
  /// NEXT handshake happens — for any reason: a network blip, the server
  /// restarting on a redeploy, anything — it presents a token that was
  /// refreshed proactively (see AuthProvider's freshness timer) rather than
  /// whatever was baked in when this socket was first created, possibly
  /// hours or days ago.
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
