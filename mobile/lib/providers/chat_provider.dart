import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/story.dart';
import '../models/message.dart';
import '../models/story_variable.dart';
import '../models/structured_story_response.dart';
import '../models/character.dart';
import '../services/socket_service.dart';
import '../utils/friendly_error.dart';
import 'auth_provider.dart';

class ChatProvider extends ChangeNotifier {
  final SocketService _socketService = SocketService();

  Story? _currentStory;
  String? _conversationId;
  final List<Message> _messages = []; // Raw messages for non-story (challenge) fallback rendering
  final List<StoryMessageItem> _storyItems = []; // One item per AI turn or per user message
  bool _isGenerating = false;
  // The live reveal text lives in its own notifier: the reveal ticker fires
  // ~40 times a second, and calling notifyListeners() on every tick rebuilt
  // the ENTIRE chat screen (header, every visible bubble, input bar) that
  // often. Now only the one streaming bubble listens to these ticks.
  final ValueNotifier<String> streamingTextListenable = ValueNotifier<String>('');
  String get _currentStreamingText => streamingTextListenable.value;
  set _currentStreamingText(String v) => streamingTextListenable.value = v;
  String? _errorMessage;
  String? _chatBackgroundImageUrl;

  // ── Spam Prevention lock ──────────────────────────────────────────────────
  // Mirrors chat.gateway.ts's checkSpamGuard: the server tells us (via the
  // dedicated 'spam_lock' event, never the generic 'error' one) that this
  // user fired off too many messages/Forward taps too quickly and is now on
  // a cooldown. Counted down locally on a 1s ticker purely for the UI —
  // the server is still the actual authority and will keep rejecting
  // requests until its own lock clears, this timer just avoids the app
  // silently swallowing taps with no explanation for up to a minute.
  int _spamLockRemainingSeconds = 0;
  Timer? _spamLockCountdown;

  // Paced reveal: the server streams a whole ~55-word turn in well under a
  // couple of seconds, which made replies feel like they "dumped" onto the
  // screen rather than being typed out. Chunks land in _revealBuffer
  // immediately, but what the UI shows (_currentStreamingText) is drip-fed
  // from that buffer on a fixed cadence instead of all at once.
  //
  // The original pace here (3 chars/16ms, ~190 chars/sec) was tuned to
  // read like natural typing, but for a full ~350-450 char turn that's
  // 2-2.5 seconds of pure reveal animation ON TOP of real network/LLM
  // time — which is exactly what read as "the backend already responded
  // but it takes forever to appear." Sped up to ~600 chars/sec: still
  // visibly eases in rather than slamming onto screen, but a full turn
  // now finishes revealing in well under a second.
  String _revealBuffer = '';
  Timer? _revealTicker;
  Map<String, dynamic>? _pendingEndData;
  static const int _revealCharsPerTick = 1;
  static const Duration _revealTickInterval = Duration(milliseconds: 25);

  // Challenge mode
  int _progressValue = 0;
  int _messagesRemaining = 10;
  int _winThreshold = 4;
  String _metricLabel = 'Points';
  bool _justCompleted = false;
  String _completionResult = 'active'; // 'active' | 'win' | 'lose'

  // Story mode — dynamic variables
  Map<String, int> _currentVariables = {};
  List<StoryVariable> _variablesConfig = [];
  List<Character> _activeCharacters = [];
  String _currentScene = '';
  bool _sceneJustChanged = false;
  String? _newSceneName;
  String? _pendingSceneMarkerName;
  String? _sceneObjective;
  String? _playerRoleName;
  String? _playerRoleDescription;
  String? _missionGoal;

  // Hint — 2-3 short, tap-to-send options rather than one paragraph.
  List<String> _activeHints = [];
  VoidCallback? _pendingHintCallback;

  // Guards against a connection that never resolves (dead network, server
  // down, wrong host) leaving the optimistic loading state spinning forever
  // with no feedback at all.
  Timer? _connectTimeout;
  bool _hasRetriedConnect = false;

  // Second layer of defense against a frozen chat, on top of the server's
  // own 40s per-turn watchdog in chat.gateway.ts. That server watchdog force
  // -releases its lock and emits an `error` event if a turn hangs — but it
  // can only help if that error event actually reaches this client (a
  // dropped/lagging socket message, a background app getting suspended
  // mid-turn, etc. could still lose it). This timer is started the moment
  // _isGenerating flips true and independently clears the generating state
  // if NEITHER ai_message_end NOR error shows up within its own window. Set
  // deliberately longer than the server's 40s so the server's own recovery
  // always gets first chance to resolve things cleanly; this only fires as
  // a last resort.
  Timer? _generationWatchdog;
  static const Duration _generationWatchdogDuration = Duration(seconds: 55);

  // Pagination — history beyond the most recent page is fetched on demand
  // rather than shipped in full on every reopen.
  bool _hasMoreHistory = false;
  bool _loadingEarlierMessages = false;

  // Stashed from initConversation() so the paced-reveal finalize step
  // (_finalizeAiTurn, now a standalone method rather than a closure) can
  // still report updated coin balances the same way the inline callback did.
  Function(int)? _onCoinsUpdated;

  // Stashed the same way, so a hard-failed first connection can be retried
  // from scratch (retryConnection()) without the caller needing to re-pass
  // the story/token — the error banner's Retry button has neither on hand.
  String? _lastToken;

  // ── Getters ────────────────────────────────────────────────────────────────

  Story? get currentStory => _currentStory;
  String? get conversationId => _conversationId;
  List<Message> get messages => _messages;
  List<StoryMessageItem> get storyItems => _storyItems;
  bool get isGenerating => _isGenerating;
  String get currentStreamingText => _currentStreamingText;
  String? get errorMessage => _errorMessage;
  List<String> get activeHints => _activeHints;
  bool get hasMoreHistory => _hasMoreHistory;
  bool get loadingEarlierMessages => _loadingEarlierMessages;
  String? get chatBackgroundImageUrl => _chatBackgroundImageUrl;
  bool get isSpamLocked => _spamLockRemainingSeconds > 0;
  int get spamLockRemainingSeconds => _spamLockRemainingSeconds;

  int get progressValue => _progressValue;
  int get messagesRemaining => _messagesRemaining;
  int get winThreshold => _winThreshold;
  String get metricLabel => _metricLabel;
  bool get justCompleted => _justCompleted;
  String get completionResult => _completionResult;

  Map<String, int> get currentVariables => _currentVariables;
  List<StoryVariable> get variablesConfig => _variablesConfig;
  List<Character> get activeCharacters => _activeCharacters;
  String get currentScene => _currentScene;
  bool get sceneJustChanged => _sceneJustChanged;
  String? get newSceneName => _newSceneName;

  /// What the player should be trying to do right now — prefers the live
  /// scene objective, falls back to the story's overall mission goal, then
  /// the player's role description. Always non-null once a story has loaded
  /// so the UI never has to guess.
  String? get objectiveText => _sceneObjective ?? _missionGoal ?? _playerRoleDescription;
  String? get playerRoleName => _playerRoleName;

  bool get isStoryMode => !(_currentStory?.isChallenge ?? false) && _currentStory?.contentType != 'challenge';

  /// Choices offered by the most recent AI turn, IF that turn is still the
  /// last thing in the feed (i.e. the player hasn't replied yet) and nothing
  /// is generating. Rendered as tappable chips above the input bar.
  List<StoryChoice> get pendingChoices {
    if (_isGenerating || _storyItems.isEmpty) return const [];
    final last = _storyItems.last;
    if (last.type != StoryMessageType.aiTurn || last.turn == null) return const [];
    return last.turn!.choices;
  }

  double getVariableProgress(String name) {
    final config = _variablesConfig.firstWhere((v) => v.name == name, orElse: () => StoryVariable(name: name, label: name, initialValue: 0, min: -100, max: 100, display: true));
    final val = (_currentVariables[name] ?? config.initialValue).clamp(config.min, config.max);
    if (config.max == config.min) return 0.5;
    return (val - config.min) / (config.max - config.min);
  }

  int getVariableValue(String name) {
    final config = _variablesConfig.firstWhere((v) => v.name == name, orElse: () => StoryVariable(name: name, label: name, initialValue: 0, min: -100, max: 100, display: true));
    return (_currentVariables[name] ?? config.initialValue);
  }

  List<StoryVariable> get displayVariables => _variablesConfig.where((v) => v.display).toList();

  void dismissHint() {
    _activeHints = [];
    notifyListeners();
  }

  /// Player tapped a hint chip — it goes straight into the conversation as
  /// their next message rather than just populating the draft field.
  void selectHint(String hint) {
    dismissHint();
    sendMessage(hint);
  }

  void clearSceneChange() {
    _sceneJustChanged = false;
    _newSceneName = null;
    _pendingSceneMarkerName = null;
    notifyListeners();
  }

  void clearCompletion() {
    _justCompleted = false;
    notifyListeners();
  }

  void clearError() {
    _errorMessage = null;
    notifyListeners();
  }

  // Opens the socket ahead of time — meant to be called at app startup
  // (splash, after auth succeeds) and again whenever the app resumes from
  // the background, so the slow part (the actual cold TCP/TLS/websocket
  // handshake) happens quietly while the player is just browsing the
  // catalog, not at the exact moment they tap Begin Story. This is the
  // real fix for "first story-open always feels slow/fails, works after
  // waiting" — that wait was always the connection warming up; previously
  // it only started warming up once the player was already staring at a
  // loading spinner for it. connect() itself is a no-op if already
  // connected, so calling this liberally and often is cheap and safe.
  void ensureConnected(String token) {
    _lastToken = token;
    _socketService.connect(token);
  }

  // ── Initialize Conversation ─────────────────────────────────────────────────

  void initConversation(Story story, String token, Function(int) onCoinsUpdated) {
    _onCoinsUpdated = onCoinsUpdated;
    _lastToken = token;
    _currentStory = story;
    _conversationId = null;
    _errorMessage = null;
    _isGenerating = false;
    _cancelGenerationWatchdog();
    _currentStreamingText = '';
    _revealBuffer = '';
    _pendingEndData = null;
    _revealTicker?.cancel();
    _revealTicker = null;
    _messages.clear();
    _storyItems.clear();
    _justCompleted = false;
    _completionResult = 'active';
    _hasRetriedConnect = false;
    _hasMoreHistory = false;
    _loadingEarlierMessages = false;
    _activeHints = [];
    _pendingHintCallback = null;

    _progressValue = 0;
    _messagesRemaining = story.maxMessages;
    _winThreshold = story.winThreshold;
    _metricLabel = story.progressMetricLabel;
    _variablesConfig = story.variables;
    _activeCharacters = story.allCharacters;
    _currentVariables = {};
    _sceneObjective = null;
    _playerRoleName = story.playerRoleName;
    _playerRoleDescription = story.playerRoleDescription;
    _missionGoal = story.missionGoal;

    // Initialize variables to their initial values
    for (final v in story.variables) {
      _currentVariables[v.name] = v.initialValue;
    }

    notifyListeners();

    // Instant reopen: render whatever we last saw for this story from local
    // cache immediately, before the socket even connects. This is purely a
    // "flash of plausible content while the network catches up" — the real
    // story_intro below always arrives shortly after and overwrites it with
    // server truth, so a stale/wrong cache entry can never cause a lasting
    // bug, only a brief flicker.
    _loadCachedSnapshot(story);

    // ── Socket listeners ─────────────────────────────────────────────────────

    _socketService.onStoryIntro((data) {
      _applyStoryIntroPayload(story, data);
    });

    _socketService.onAIMessageStart((data) {
      _isGenerating = true;
      _currentStreamingText = '';
      _revealBuffer = '';
      _pendingEndData = null;
      _revealTicker?.cancel();
      _revealTicker = null;
      _errorMessage = null;
      // Restart (not just start) here so the watchdog window counts from
      // confirmed generation start, not from the earlier optimistic tap in
      // sendMessage() — avoids the client timer ever being tighter than it
      // looks like it should be from the user's perspective.
      _startGenerationWatchdog();
      notifyListeners();
    });

    _socketService.onAIMessageChunk((data) {
      _revealBuffer += data['chunk'] ?? '';
      _revealTicker ??= Timer.periodic(_revealTickInterval, (_) => _revealTick());
    });

    _socketService.onAIMessageEnd((data) {
      // Don't finalize immediately — the reveal ticker may still be a beat
      // or two behind _revealBuffer. Snap the buffer to the server's
      // authoritative full_text — ALWAYS, not just when it's longer. The
      // live-streamed raw text can end up longer than the final
      // parsed/consolidated text (the model overshooting its word budget,
      // or multiple same-character lines getting merged into one on the
      // server); if _revealBuffer only ever grew, the ticker would keep
      // "typing out" that extra raw content for several more seconds before
      // abruptly snapping to the shorter final version once finalized —
      // exactly the reported "grows huge, then suddenly shrinks" bug.
      // Snapping the buffer down here means the very next tick sees
      // _currentStreamingText already at (or past) the new, shorter target
      // length and finalizes right away instead of dragging out a reveal of
      // text that's about to be discarded anyway.
      final fullText = data['full_text'];
      if (fullText is String) {
        _revealBuffer = fullText;
      }
      _pendingEndData = Map<String, dynamic>.from(data);
      _revealTicker ??= Timer.periodic(_revealTickInterval, (_) => _revealTick());
      if (_currentStreamingText.length >= _revealBuffer.length) {
        _revealTick(); // already fully revealed (or buffer just shrank to meet it) — finalize on this frame
      }
    });

    // New: Scene changed event
    _socketService.onSceneChanged((data) {
      _currentScene = data['new_scene_name'] ?? _currentScene;
      _sceneJustChanged = true;
      _newSceneName = data['new_scene_name'];
      // Flagged here, consumed once in _finalizeTurn right after the
      // triggering AI turn is added to the feed — that ordering matters so
      // the permanent divider lands AFTER the message that caused the
      // transition, not before it (this event can arrive slightly ahead of
      // the turn actually finishing its reveal animation).
      _pendingSceneMarkerName = data['new_scene_name'];
      notifyListeners();
    });

    // New: Variables updated event
    _socketService.onVariablesUpdated((data) {
      if (data['variables'] != null) {
        final vars = data['variables'] as Map<String, dynamic>;
        _currentVariables = vars.map((k, v) => MapEntry(k, (v as num).toInt()));
        notifyListeners();
      }
    });

    _socketService.onSpamLock((data) {
      final remainingMs = (data['remaining_ms'] as num?)?.toInt() ?? 60000;
      _startSpamLock(remainingMs);
    });

    _socketService.onError((data) {
      // The server sends this exact message from one place only —
      // triggerAITurn's inFlightTurns lock check in chat.gateway.ts —
      // meaning a real reply genuinely IS still being generated right now
      // and this particular request was just the redundant one (a duplicate
      // join_conversation retry, a double-tap that slipped through, etc.).
      // This is NOT a failure of the actual in-progress turn. Treating it
      // like one — wiping the live streaming text, flipping isGenerating to
      // false, and popping a scary "Something went wrong" banner — is what
      // caused three compounding bugs: (1) a message that was rendering
      // correctly would suddenly blank out mid-stream ("compression/
      // shrinking" bug) even though the real turn was fine and about to
      // finish normally; (2) with isGenerating wrongly false, the error
      // banner's Retry button called regenerate() — starting a genuinely
      // SECOND turn on top of the still-running first one, which is exactly
      // how the same story beat ended up appearing twice ("repeated
      // content" bug); (3) tapping a hint chip right after silently no-oped
      // because sendMessage()'s isGenerating guard was now lying about
      // whether a turn was active. The correct handling for this specific
      // message is to do nothing at all — the real turn's own
      // ai_message_end (or, worst case, the generation watchdog below) will
      // resolve things normally on its own.
      if ((data['message']?.toString() ?? '').toLowerCase().contains('please wait for the current reply')) {
        return;
      }
      _cancelGenerationWatchdog();
      _isGenerating = false;
      // A turn that streamed some real partial content and THEN failed
      // (network blip, provider error) used to leave that partial text
      // sitting in _currentStreamingText/_revealBuffer indefinitely — it
      // only got cleared once a NEW attempt's ai_message_start eventually
      // reset it. In between, the player would see a stalled bubble of
      // partial content sitting above the error banner, and then watch it
      // vanish the moment they hit Retry — visually indistinguishable from
      // "response grows large, then suddenly shrinks," even though the
      // underlying streaming pipeline itself was behaving correctly. Wiping
      // it immediately here means the error banner is the only thing left
      // on screen for the failed turn — nothing stale to shrink away later.
      _revealTicker?.cancel();
      _revealTicker = null;
      _currentStreamingText = '';
      _revealBuffer = '';
      _pendingEndData = null;
      // data['message'] comes straight from the backend's socket 'error'
      // event — normally a clean message, but routed through the same
      // sanitizer as every other error path so an unexpected raw/technical
      // payload from the server can never reach the screen either.
      final errorMsg = data['message']?.toString() ?? '';
      if (errorMsg.contains('Session expired')) {
        if (AuthProvider.instance?.isAuthenticated == true) {
          AuthProvider.instance?.logout();
        }
        return;
      }
      _errorMessage = friendlyErrorMessage(errorMsg, action: 'the story');
      notifyListeners();
    });

    _socketService.onHintResponse((data) {
      final hintsRaw = data['hints'];
      if (hintsRaw is List && hintsRaw.isNotEmpty) {
        _activeHints = hintsRaw.map((h) => h.toString()).toList();
      } else if (data['hint_text'] != null) {
        _activeHints = [data['hint_text'].toString()];
      } else {
        _activeHints = [];
      }
      notifyListeners();
      final cb = _pendingHintCallback;
      _pendingHintCallback = null;
      cb?.call();
    });

    _socketService.onEarlierMessages((data) {
      _loadingEarlierMessages = false;
      _hasMoreHistory = data['has_more_history'] ?? false;
      final older = data['messages'];
      if (older is List && older.isNotEmpty) {
        final newMsgs = <Message>[];
        final newItems = <StoryMessageItem>[];
        for (final item in older) {
          final raw = item as Map<String, dynamic>;
          final msg = Message.fromJson(raw);
          newMsgs.add(msg);
          newItems.add(_storyItemFromHistoryRow(msg, raw));
        }
        _messages.insertAll(0, newMsgs);
        _storyItems.insertAll(0, newItems);
      }
      notifyListeners();
    });

    // Optimistic loading state: from the moment the player taps Begin/
    // Continue Story, show the typing indicator immediately rather than
    // waiting for ai_message_start — the socket handshake and server-side
    // dispatch (join_conversation processing, trigger check, LLM call
    // kickoff) all happen before that event and previously had zero visual
    // feedback. story_intro's handler above clears this back to false the
    // instant it learns no first-turn is actually coming (existing convo).
    _isGenerating = true;
    notifyListeners();

    // Connect & Join
    _socketService.connect(token);
    _socketService.joinStory(story.id);

    // Fast-fail path: a genuinely rejected handshake (server down, auth
    // rejected) reports back almost immediately — surface that right away
    // instead of waiting out the full timeout budget below.
    _socketService.onConnectError((_) => _onConnectTimeout(story, token, hardFailure: true));

    // Safety net: if story_intro never arrives at all, don't leave the
    // player staring at an infinite typing indicator. The VERY FIRST socket
    // connection of an app session pays a one-time cold-handshake cost
    // (fresh TCP/TLS/websocket upgrade) that every later story-open skips,
    // since the socket connection is a singleton reused for the rest of the
    // app session — so the first attempt genuinely needs more patience, not
    // a torn-down-and-restarted connection. We only ever wait longer /
    // re-send the join here; we never disconnect an in-flight handshake,
    // since doing so just discards progress and restarts the slow part.
    _connectTimeout?.cancel();
    _connectTimeout = Timer(const Duration(seconds: 15), () => _onConnectTimeout(story, token));
  }

  void _onConnectTimeout(Story story, String token, {bool hardFailure = false}) {
    if (_conversationId != null) return;

    if (!hardFailure && !_hasRetriedConnect) {
      _hasRetriedConnect = true;
      // Real root cause of the intermittent "Please wait for the current
      // reply to finish" error firing on a completely fresh story open (no
      // prior message ever sent): if the socket had already finished
      // connecting by the time this 15s timeout fired — genuinely likely,
      // since the socket is pre-warmed from the splash/catalog screens —
      // the ORIGINAL join_conversation emit already reached the server and
      // is simply waiting on a slower-than-usual response (a cold DB
      // connection, first-turn LLM generation taking longer than 15s,
      // etc.). Re-sending join_conversation in that case doesn't "retry" a
      // stuck connection — it dispatches a genuine SECOND
      // join_conversation to a server that's already mid-way through
      // handling the first one, which (for a brand-new conversation) can
      // trigger a second, redundant first-turn generation attempt that the
      // server correctly rejects via its inFlightTurns lock — but that
      // rejection used to surface to the player as a scary, confusing error
      // for what was actually a perfectly healthy in-progress turn. Only
      // re-emit the join here if the socket genuinely never finished
      // connecting; if it's already connected, just extend the wait — the
      // real story_intro (or the server's own turn watchdog, worst case) is
      // still coming.
      if (!_socketService.isConnected) {
        _socketService.joinStory(story.id);
      }
      _connectTimeout = Timer(const Duration(seconds: 20), () => _onConnectTimeout(story, token));
      return;
    }

    _connectTimeout?.cancel();
    _isGenerating = false;
    _errorMessage = 'Could not connect to the story engine. Check your connection and retry.';
    notifyListeners();
  }

  /// Used by the error banner's Retry action when there's no
  /// conversation yet to regenerate a turn for (i.e. the very first
  /// connection attempt failed outright). Re-runs the connect/join flow
  /// from scratch rather than silently doing nothing.
  void retryConnection() {
    if (_currentStory == null || _lastToken == null) return;
    _hasRetriedConnect = false;
    _errorMessage = null;
    _isGenerating = true;
    notifyListeners();

    final story = _currentStory!;
    final token = _lastToken!;
    _socketService.connect(token);
    _socketService.joinStory(story.id);
    _socketService.onConnectError((_) => _onConnectTimeout(story, token, hardFailure: true));

    _connectTimeout?.cancel();
    _connectTimeout = Timer(const Duration(seconds: 15), () => _onConnectTimeout(story, token));
  }

  /// Restarts this story from scratch — deletes the player's existing
  /// conversation server-side (restart_conversation) and lets the normal
  /// story_intro/ai_message_start/etc. listeners (already registered by the
  /// original initConversation call for this screen) repopulate everything
  /// exactly as if this were the player's first time opening the story:
  /// scene 1, initial variable values, full message budget. Local state is
  /// cleared immediately so the UI doesn't sit on stale messages/variables
  /// while waiting for the fresh intro to stream back in.
  void restartStory() {
    if (_currentStory == null || _lastToken == null) return;
    final story = _currentStory!;
    final token = _lastToken!;

    _conversationId = null;
    _errorMessage = null;
    _isGenerating = true;
    _cancelGenerationWatchdog();
    _currentStreamingText = '';
    _revealBuffer = '';
    _pendingEndData = null;
    _revealTicker?.cancel();
    _revealTicker = null;
    _messages.clear();
    _storyItems.clear();
    _justCompleted = false;
    _completionResult = 'active';
    _hasMoreHistory = false;
    _loadingEarlierMessages = false;
    _activeHints = [];
    _pendingHintCallback = null;
    _sceneJustChanged = false;
    _newSceneName = null;
    _pendingSceneMarkerName = null;

    _progressValue = 0;
    _messagesRemaining = story.maxMessages;
    _currentVariables = {};
    for (final v in story.variables) {
      _currentVariables[v.name] = v.initialValue;
    }
    _sceneObjective = null;

    notifyListeners();

    _socketService.connect(token);
    _socketService.restartStory(story.id);
    _socketService.onConnectError((_) => _onConnectTimeout(story, token, hardFailure: true));

    _connectTimeout?.cancel();
    _connectTimeout = Timer(const Duration(seconds: 15), () => _onConnectTimeout(story, token));
  }

  // ── Local cache (instant reopen) ──────────────────────────────────────────
  // PostgreSQL via the socket connection is always the source of truth —
  // this cache only exists to paint something plausible on screen the
  // instant a story reopens, while the real story_intro round trip is still
  // in flight. It's refreshed every time real data arrives and is never
  // treated as authoritative (conversation_id, in particular, is never
  // taken from the cache — only from a live server response).
  static const String _cachePrefix = 'story_cache_';

  Future<void> _loadCachedSnapshot(Story story) async {
    try {
      // Real root cause of "the initial message displays correctly, then
      // gets replaced/disappears shortly after": this read is deliberately
      // NOT awaited by initConversation() (it's meant to paint instantly
      // while the real socket round trip is still in flight), but
      // SharedPreferences.getInstance()/getString() still cross a platform
      // channel and can occasionally lose the race to an ALREADY-WARM
      // socket's real story_intro (the socket is pre-connected from the
      // splash/catalog screens specifically so it's fast). When that
      // happens, this stale cached snapshot would land AFTER the real one
      // and call _applyStoryIntroPayload again, which unconditionally
      // clears and rebuilds _messages/_storyItems — silently stomping fresh,
      // correct, live data with old cached data. Bail out if the real intro
      // already landed (it's the only thing that sets _conversationId).
      if (_conversationId != null) return;
      final prefs = await SharedPreferences.getInstance();
      if (_conversationId != null) return;
      final raw = prefs.getString('$_cachePrefix${story.id}');
      if (raw == null || _conversationId != null) return;
      final data = jsonDecode(raw) as Map<String, dynamic>;
      if (_conversationId != null) return;
      _applyStoryIntroPayload(story, data, isCache: true);
    } catch (_) {
      // Corrupt/incompatible cache entry — ignore. Real data is still coming.
    }
  }

  Future<void> _saveCachedSnapshot(String storyId, Map<String, dynamic> data) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('$_cachePrefix$storyId', jsonEncode(data));
    } catch (_) {
      // Best-effort — caching is a perf nicety, never load-bearing.
    }
  }

  /// Wipes every locally-cached story snapshot on this device. Called after
  /// "Erase Data" succeeds server-side — without this, a story the server
  /// just cleared would still flash its old cached snapshot the next time
  /// it's opened, for the ~1 round trip before the real (now-empty)
  /// story_intro arrives and overwrites it. Static + prefix-scanned since
  /// erasing is account-wide, not tied to whichever story happens to be
  /// open right now, and there's no client-side index of which story ids
  /// have a cache entry.
  static Future<void> clearAllLocalCaches() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final keys = prefs.getKeys().where((k) => k.startsWith(_cachePrefix)).toList();
      for (final key in keys) {
        await prefs.remove(key);
      }
    } catch (_) {
      // Best-effort — the server-side erase already succeeded either way.
    }
  }

  /// Applies a story_intro-shaped payload to provider state. Shared by the
  /// real socket event and the cached-snapshot fast path so there's exactly
  /// one place that knows how to interpret that payload shape.
  void _applyStoryIntroPayload(Story story, Map<String, dynamic> data, {bool isCache = false}) {
    final previousConversationId = _conversationId;
    if (!isCache) {
      _connectTimeout?.cancel();
      _conversationId = data['conversation_id'];
    }
    _chatBackgroundImageUrl = data['chat_background_image_url'] ?? story.chatBackgroundImageUrl;
    _progressValue = data['progress_value'] ?? _progressValue;
    _messagesRemaining = data['messages_remaining'] ?? story.maxMessages;
    _winThreshold = data['win_threshold'] ?? story.winThreshold;
    _metricLabel = data['metric_label'] ?? 'Points';
    _currentScene = data['current_scene'] ?? _currentScene;
    _sceneObjective = data['scene_objective'] ?? _sceneObjective;
    // Lets the chat screen show a clear "this story has ended" state the
    // instant a player reopens an already-completed conversation, instead
    // of only finding out once they try to send a message and get bounced.
    // Deliberately does NOT set _justCompleted — that flag drives the
    // one-time full-screen completion takeover, which should only happen
    // right when a story actually finishes, not every time it's reopened.
    if (data['is_completed'] == true) {
      _completionResult = data['result'] ?? 'completed';
    }
    if (data['player_role_name'] != null) _playerRoleName = data['player_role_name'];
    if (data['player_role_description'] != null) _playerRoleDescription = data['player_role_description'];
    if (data['mission_goal'] != null) _missionGoal = data['mission_goal'];

    if (data['story_variables_config'] != null) {
      final vars = data['story_variables_config'] as List<dynamic>;
      _variablesConfig = vars.map((v) => StoryVariable.fromJson(Map<String, dynamic>.from(v as Map))).toList();
    }

    if (data['current_variables'] != null) {
      final vars = Map<String, dynamic>.from(data['current_variables'] as Map);
      _currentVariables = vars.map((k, v) => MapEntry(k, (v as num).toInt()));
    }

    if (data['all_characters'] != null) {
      final chars = data['all_characters'] as List<dynamic>;
      _activeCharacters = chars.map((c) => Character.fromJson(Map<String, dynamic>.from(c as Map))).toList();
    }

    // Load history — one grouped StoryTurn per assistant row, prefers the
    // structured_content column when present, falls back to parsing the
    // plain-text `content` for rows saved before that column existed.
    final history = data['history'];
    final hasHistory = history != null && history is List && history.isNotEmpty;

    // A reconnect re-join of the SAME already-active conversation — not a
    // fresh open, not a restart, not the cache warm-up — sends this exact
    // story_intro shape again purely so the socket is re-registered
    // server-side. Its `history` is just a fresh DB read at that instant,
    // which is subject to a genuine eventual-consistency race against
    // whatever turn was in flight the moment the socket happened to
    // reconnect (e.g. a message the player just sent, or a reply that was
    // still streaming, neither of which may be durably committed yet).
    // Blindly clearing and rebuilding _messages/_storyItems from it on
    // every reconnect used to be able to overwrite locally-known-current
    // state with a stale pre-turn snapshot — that race, amplified by the
    // reconnect-storm bug fixed in socket_service.dart, is what made
    // messages and the Story Begins card appear to randomly disappear
    // mid-conversation. Only do the destructive rebuild for a genuinely
    // fresh view of this conversation (first open, cache warm-up, or a
    // just-restarted one) — locally-built state is always at least as
    // up to date as a resynced snapshot could be, so a same-conversation
    // reconnect just leaves it alone.
    final isSameConversationRejoin = !isCache &&
        previousConversationId != null &&
        previousConversationId == data['conversation_id'];

    if (history != null && history is List && !isSameConversationRejoin) {
      _messages.clear();
      _storyItems.clear();
      for (final item in history) {
        final raw = Map<String, dynamic>.from(item as Map);
        final msg = Message.fromJson(raw);
        _messages.add(msg);
        _addStoryItemFromHistoryRow(msg, raw);
      }
    }

    // initConversation() optimistically set isGenerating=true the moment
    // the player tapped Begin Story, so the typing indicator covers the
    // socket-connect + server-dispatch gap. Once we know for certain there's
    // existing history — whether from cache or the real server — no
    // first-turn is coming, so clear the optimistic flag immediately.
    if (hasHistory) _isGenerating = false;

    // Same reasoning as above — a reconnect re-join's has_more_history
    // reflects a fresh, unpaginated DB read, not how much history this
    // screen has actually already loaded locally (the player may have
    // tapped "Load earlier messages" several times already). Overwriting
    // it here would incorrectly re-show that button or hide it.
    if (!isSameConversationRejoin) {
      _hasMoreHistory = data['has_more_history'] ?? false;
    }

    if (!isCache) {
      _saveCachedSnapshot(story.id, data);
    }

    notifyListeners();
  }

  // ── Generation watchdog (client-side) ────────────────────────────────────

  void _startGenerationWatchdog() {
    _generationWatchdog?.cancel();
    _generationWatchdog = Timer(_generationWatchdogDuration, () {
      if (!_isGenerating) return; // already resolved normally — nothing to do
      _isGenerating = false;
      _revealTicker?.cancel();
      _revealTicker = null;
      _pendingEndData = null;
      _currentStreamingText = '';
      _revealBuffer = '';
      _errorMessage = 'That reply is taking longer than expected. Please try again.';
      notifyListeners();
    });
  }

  void _cancelGenerationWatchdog() {
    _generationWatchdog?.cancel();
    _generationWatchdog = null;
  }

  // ── Spam Prevention lock ──────────────────────────────────────────────────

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

  // ── Paced reveal ticker ───────────────────────────────────────────────────

  void _revealTick() {
    if (_currentStreamingText.length < _revealBuffer.length) {
      final remaining = _revealBuffer.length - _currentStreamingText.length;
      int chars = _revealCharsPerTick;
      if (remaining > 80) {
        chars = 8;
      } else if (remaining > 35) {
        chars = 4;
      } else if (remaining > 15) {
        chars = 2;
      } else {
        chars = 1;
      }
      final nextLen = (_currentStreamingText.length + chars)
          .clamp(0, _revealBuffer.length);
      final wasEmpty = _currentStreamingText.trim().isEmpty;
      _currentStreamingText = _revealBuffer.substring(0, nextLen);
      // Only the first visible text needs a full rebuild (typing dots ->
      // text bubble, and the list growing); later ticks reach just the
      // streaming bubble through streamingTextListenable.
      if (wasEmpty && _currentStreamingText.trim().isNotEmpty) {
        notifyListeners();
      }
      return;
    }
    if (_pendingEndData != null) {
      final data = _pendingEndData!;
      _pendingEndData = null;
      _revealTicker?.cancel();
      _revealTicker = null;
      _finalizeAiTurn(data);
    }
  }

  void _finalizeAiTurn(Map<String, dynamic> data) {
    _cancelGenerationWatchdog();
    _isGenerating = false;
    final fullText = data['full_text'] ?? _revealBuffer;
    final scoreDelta = data['score_delta'];

    _progressValue = data['progress_value'] ?? _progressValue;
    _messagesRemaining = data['messages_remaining'] ?? _messagesRemaining;
    _sceneObjective = data['scene_objective'] ?? _sceneObjective;

    // Update variables if backend sent updates
    if (data['updated_variables'] != null) {
      final vars = Map<String, dynamic>.from(data['updated_variables'] as Map);
      _currentVariables = vars.map((k, v) => MapEntry(k, (v as num).toInt()));
    }

    // Update user message score delta in existing messages
    if (_messages.isNotEmpty && _messages.last.role == 'user' && scoreDelta != null) {
      final lastUserMsg = _messages.last;
      _messages[_messages.length - 1] = Message(
        id: lastUserMsg.id,
        role: lastUserMsg.role,
        content: lastUserMsg.content,
        createdAt: lastUserMsg.createdAt,
        scoreDelta: scoreDelta,
      );
      // Update the corresponding storyItem score delta
      if (_storyItems.isNotEmpty && _storyItems.last.type == StoryMessageType.userMessage) {
        final last = _storyItems.last;
        _storyItems[_storyItems.length - 1] = StoryMessageItem.user(last.userText ?? '', scoreDelta: scoreDelta);
      }
    }

    // Add AI message to raw history list (used by challenge fallback view)
    final aiMsg = Message(
      id: 'ai_${DateTime.now().millisecondsSinceEpoch}',
      role: 'assistant',
      content: fullText,
      createdAt: DateTime.now(),
    );
    _messages.add(aiMsg);

    final choices = ((data['available_choices'] as List<dynamic>?) ?? [])
        .map((c) => StoryChoice.fromJson(Map<String, dynamic>.from(c as Map)))
        .toList();

    StructuredStoryResponse structured;
    if (data['structured_response'] != null) {
      try {
        structured = StructuredStoryResponse.fromJson(Map<String, dynamic>.from(data['structured_response'] as Map));
      } catch (_) {
        structured = StructuredStoryResponse(
          narration: StoryTurn.parseFromText(fullText).narration,
          dialogue: StoryTurn.parseFromText(fullText).dialogue,
        );
      }
    } else {
      final parsed = StoryTurn.parseFromText(fullText);
      structured = StructuredStoryResponse(narration: parsed.narration, dialogue: parsed.dialogue);
    }

    final turn = StoryTurn.fromStructured(
      structured,
      variableSnapshot: Map<String, int>.from(_currentVariables),
      progressValue: (_currentStory?.isChallenge ?? false) || _currentStory?.contentType == 'challenge' ? _progressValue : null,
      messagesRemaining: (_currentStory?.isChallenge ?? false) || _currentStory?.contentType == 'challenge' ? _messagesRemaining : null,
      choices: choices,
    );
    _storyItems.add(StoryMessageItem.aiTurn(turn));

    // Permanent scene-change divider — inserted right after the turn that
    // caused the transition, once, so scrolling back through the feed
    // always shows exactly where each scene began (complements the
    // transient toast banner, which fades after a few seconds).
    if (_pendingSceneMarkerName != null) {
      _storyItems.add(StoryMessageItem.sceneMarker(_pendingSceneMarkerName!));
      _pendingSceneMarkerName = null;
    }

    _currentStreamingText = '';
    _revealBuffer = '';

    if (data['updated_coins'] != null) {
      _onCoinsUpdated?.call(data['updated_coins']);
    }

    // Challenge resolution
    if (data['is_completed'] == true) {
      _justCompleted = true;
      _completionResult = data['result'] ?? 'active';
    }

    notifyListeners();
  }

  // ── Build a story item from a saved history row ──────────────────────────
  // Shared by the initial history load (appended in order) and
  // load-earlier pagination (prepended in order) — same row shape, two
  // different insertion points.

  StoryMessageItem _storyItemFromHistoryRow(Message msg, Map<String, dynamic> raw) {
    if (msg.role == 'user') {
      return StoryMessageItem.user(msg.content, scoreDelta: msg.scoreDelta);
    }

    final structuredRaw = raw['structured_content'];
    StoryTurn turn;
    if (structuredRaw != null && structuredRaw is Map<String, dynamic>) {
      final dialogueList = (structuredRaw['dialogue'] as List<dynamic>? ?? [])
          .map((d) => DialogueLine.fromJson(d as Map<String, dynamic>))
          .toList();
      turn = StoryTurn(
        narration: structuredRaw['narration'] ?? '',
        dialogue: dialogueList,
        timestamp: msg.createdAt,
      );
    } else {
      // Pre-migration row — fall back to parsing the stored plain text.
      turn = StoryTurn.parseFromText(msg.content);
    }
    return StoryMessageItem.aiTurn(turn);
  }

  void _addStoryItemFromHistoryRow(Message msg, Map<String, dynamic> raw) {
    _storyItems.add(_storyItemFromHistoryRow(msg, raw));
  }

  /// Fetches the next page of older messages, if any. Call when the player
  /// scrolls to the top of the feed (or taps a "load earlier" row) —
  /// join_conversation only ships the most recent page up front so long
  /// conversations don't force a huge payload on every reopen.
  void loadEarlierMessages() {
    if (_conversationId == null || !_hasMoreHistory || _loadingEarlierMessages) return;
    if (_messages.isEmpty) return;
    _loadingEarlierMessages = true;
    notifyListeners();
    final oldest = _messages.reduce((a, b) => a.createdAt.isBefore(b.createdAt) ? a : b);
    _socketService.loadEarlierMessages(_conversationId!, oldest.createdAt.toIso8601String());
  }

  // ── User Actions ─────────────────────────────────────────────────────────────

  void sendMessage(String text, {bool? useCoinsBypass}) {
    // Guard against double-sends (double-tap, spamming Enter while a reply
    // is still streaming) — without this a second turn could start before
    // the first finishes and their events would interleave on screen.
    //
    // Also guard against sending into an already-concluded conversation.
    // The server rejects this too (processTurn checks is_completed and
    // emits a proper error), but relying on that round-trip alone is what
    // produced the "unexpected responses after Dismiss" symptom — the
    // player dismisses the completion popup/error, the input is still
    // live, they type again, and get a confusing rejection instead of the
    // UI simply not letting them send in the first place. _completionResult
    // stays non-'active' for the rest of this conversation's lifetime once
    // set (unlike _justCompleted, which Dismiss/clearCompletion resets), so
    // it's the right persistent signal to check here.
    if (_conversationId == null || text.trim().isEmpty || _isGenerating) return;
    if (isSpamLocked) return;
    if (_completionResult != 'active') {
      _errorMessage = 'This story has already concluded. Start a new one from the catalog!';
      notifyListeners();
      return;
    }

    final msg = Message(
      id: 'user_${DateTime.now().millisecondsSinceEpoch}',
      role: 'user',
      content: text.trim(),
      createdAt: DateTime.now(),
    );

    _messages.add(msg);
    _storyItems.add(StoryMessageItem.user(text.trim()));
    // Optimistic, same reasoning as the Begin Story flow: previously
    // _isGenerating only flipped true once the server's ai_message_start
    // event came back, so there was a visible dead gap between tapping
    // Send and the typing indicator appearing — the exact "I sent it, does
    // nothing look like it's happening" feeling. It's set here instead, the
    // instant the message is dispatched, not after the round trip.
    _isGenerating = true;
    _startGenerationWatchdog();
    _socketService.sendMessage(_conversationId!, text.trim(), useCoinsBypass: useCoinsBypass);
    notifyListeners();
  }

  /// Tapping a choice chip just sends its text through the normal path —
  /// the server's intent engine resolves it back to the authored choice.
  void selectChoice(StoryChoice choice) => sendMessage(choice.text);

  /// Requests 2-3 short hint options. [onHintsReceived] fires once they've
  /// landed in [activeHints] (routed through the persistent onHintResponse
  /// listener registered in initConversation, not a one-off listener here —
  /// avoids stacking duplicate listeners across repeated hint requests).
  void requestHint(VoidCallback onHintsReceived) {
    if (_conversationId == null) return;
    _pendingHintCallback = onHintsReceived;
    _socketService.socket?.emit('request_hint', {'conversation_id': _conversationId});
  }

  void regenerate() {
    if (_conversationId == null || _isGenerating || isSpamLocked) return;
    _socketService.regenerate(_conversationId!);
  }

  // Throttling removed per explicit request — the same inFlightTurns lock
  // every other turn type goes through server-side still prevents two
  // overlapping Fast Forwards on one conversation from racing each other;
  // this just no longer adds extra pacing on top of that.
  void fastForward({bool? useCoinsBypass}) {
    if (_conversationId == null || _isGenerating || isSpamLocked) return;
    _socketService.fastForward(_conversationId!, useCoinsBypass: useCoinsBypass);
  }

  void clearErrorMessage() {
    _errorMessage = null;
    notifyListeners();
  }

  /// Cleans up state, active timers, and disconnects sockets on logout.
  void resetState() {
    _connectTimeout?.cancel();
    _revealTicker?.cancel();
    _generationWatchdog?.cancel();
    _spamLockCountdown?.cancel();
    _socketService.disconnect();
    _messages.clear();
    _storyItems.clear();
    _currentStory = null;
    _conversationId = null;
    _isGenerating = false;
    _currentStreamingText = '';
    _revealBuffer = '';
    _pendingEndData = null;
    _errorMessage = null;
    _chatBackgroundImageUrl = null;
    _spamLockRemainingSeconds = 0;
    _activeHints = [];
    _pendingHintCallback = null;
    _hasRetriedConnect = false;
    _hasMoreHistory = false;
    _loadingEarlierMessages = false;
    _onCoinsUpdated = null;
    _lastToken = null;
    _progressValue = 0;
    _messagesRemaining = 10;
    _winThreshold = 4;
    _metricLabel = 'Points';
    _justCompleted = false;
    _completionResult = 'active';
    _currentVariables = {};
    _variablesConfig = [];
    _activeCharacters = [];
    _currentScene = '';
    _sceneJustChanged = false;
    _newSceneName = null;
    _pendingSceneMarkerName = null;
    _sceneObjective = null;
    _playerRoleName = null;
    _playerRoleDescription = null;
    _missionGoal = null;
    notifyListeners();
  }

  @override
  void dispose() {
    _connectTimeout?.cancel();
    _revealTicker?.cancel();
    _generationWatchdog?.cancel();
    _spamLockCountdown?.cancel();
    _socketService.disconnect();
    streamingTextListenable.dispose();
    super.dispose();
  }
}
