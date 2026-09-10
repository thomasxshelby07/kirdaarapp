import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/user.dart';
import '../services/api_service.dart';
import '../services/deep_link_service.dart';
import '../services/socket_service.dart';
import '../services/challenge_socket_service.dart';
import '../screens/auth_screen.dart';
import '../utils/page_transitions.dart';
import 'chat_provider.dart';
import 'challenge_provider.dart';
import 'catalog_provider.dart';
import 'library_provider.dart';
import 'package:provider/provider.dart';
import 'package:firebase_auth/firebase_auth.dart' hide AuthProvider, User;

class AuthProvider with ChangeNotifier {
  static AuthProvider? _instance;
  static AuthProvider? get instance => _instance;

  AuthProvider() {
    _instance = this;
  }

  User? _user;
  String? _accessToken;
  String? _refreshToken;
  bool _isLoading = false;

  User? get user => _user;
  String? get accessToken => _accessToken;
  bool get isAuthenticated => _accessToken != null;
  bool get isLoading => _isLoading;

  // ── Profile persistence (avatar, display name, age, gender) ────────────
  // Root cause of the "avatar disappears after restart" bug: init() only
  // ever rebuilt _user from 3 SharedPreferences keys (username/user_id/
  // coin_balance), so every cold start silently threw away avatarIndex
  // (and displayName/age/gender) even though updateProfile() had already
  // saved them to the backend — it just never wrote them back to prefs.
  // _persistUser() below is the single place that mirrors the full User
  // into SharedPreferences, called everywhere _user is set from a server
  // response (login/signup/updateProfile/background refresh) so local
  // cache and backend state can't drift apart again.
  Future<void> _persistUser(User user) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('username', user.username);
    await prefs.setString('user_id', user.id);
    await prefs.setInt('coin_balance', user.coinBalance);
    if (user.avatarIndex != null) {
      await prefs.setInt('avatar_index', user.avatarIndex!);
    } else {
      await prefs.remove('avatar_index');
    }
    if (user.displayName != null) {
      await prefs.setString('display_name', user.displayName!);
    } else {
      await prefs.remove('display_name');
    }
    if (user.age != null) {
      await prefs.setInt('age', user.age!);
    } else {
      await prefs.remove('age');
    }
    if (user.gender != null) {
      await prefs.setString('gender', user.gender!);
    } else {
      await prefs.remove('gender');
    }
    if (user.subscriptionPlan != null) {
      await prefs.setString('subscription_plan', user.subscriptionPlan!);
    } else {
      await prefs.remove('subscription_plan');
    }
    if (user.subscriptionStatus != null) {
      await prefs.setString('subscription_status', user.subscriptionStatus!);
    } else {
      await prefs.remove('subscription_status');
    }
    if (user.subscriptionEndsAt != null) {
      await prefs.setString('subscription_ends_at', user.subscriptionEndsAt!.toIso8601String());
    } else {
      await prefs.remove('subscription_ends_at');
    }
    await prefs.setInt('daily_messages_sent', user.dailyMessagesSent);
    if (user.lastMessageResetAt != null) {
      await prefs.setString('last_message_reset_at', user.lastMessageResetAt!.toIso8601String());
    } else {
      await prefs.remove('last_message_reset_at');
    }
  }

  Future<void> init() async {
    final prefs = await SharedPreferences.getInstance();
    _accessToken = prefs.getString('access_token');
    _refreshToken = prefs.getString('refresh_token');
    final username = prefs.getString('username');
    final userId = prefs.getString('user_id');
    final coinBalance = prefs.getInt('coin_balance') ?? 100;
    final avatarIndex = prefs.getInt('avatar_index');
    final displayName = prefs.getString('display_name');
    final age = prefs.getInt('age');
    final gender = prefs.getString('gender');
    final subscriptionPlan = prefs.getString('subscription_plan') ?? 'none';
    final subscriptionStatus = prefs.getString('subscription_status') ?? 'inactive';
    final subscriptionEndsAtStr = prefs.getString('subscription_ends_at');
    final dailyMessagesSent = prefs.getInt('daily_messages_sent') ?? 0;
    final lastMessageResetAtStr = prefs.getString('last_message_reset_at');

    if (_accessToken != null && username != null && userId != null) {
      // Restore instantly from the local cache first — this is what makes
      // the avatar/name paint immediately on cold start with no network
      // round-trip needed.
      _user = User(
        id: userId,
        username: username,
        coinBalance: coinBalance,
        avatarIndex: avatarIndex,
        displayName: displayName,
        age: age,
        gender: gender,
        subscriptionPlan: subscriptionPlan,
        subscriptionStatus: subscriptionStatus,
        subscriptionEndsAt: subscriptionEndsAtStr != null ? DateTime.tryParse(subscriptionEndsAtStr) : null,
        dailyMessagesSent: dailyMessagesSent,
        lastMessageResetAt: lastMessageResetAtStr != null ? DateTime.tryParse(lastMessageResetAtStr) : null,
      );
      notifyListeners();

      // Then reconcile with the backend — the authoritative source — in
      // the background. Covers profile edits made before this cache
      // existed, on another device, or any other way the local copy could
      // have gone stale, without blocking startup on the network.
      unawaited(_refreshProfileFromServer());
      startProfilePolling();
      startTokenFreshnessTimer();
    }
  }

  Timer? _profilePollTimer;
  final _coinsAddedController = StreamController<int>.broadcast();
  Stream<int> get coinsAddedStream => _coinsAddedController.stream;

  void startProfilePolling() {
    _profilePollTimer?.cancel();
    _profilePollTimer = Timer.periodic(const Duration(seconds: 10), (_) => refreshProfile());
  }

  void stopProfilePolling() {
    _profilePollTimer?.cancel();
    _profilePollTimer = null;
  }

  Future<void> refreshProfile() async {
    await _refreshProfileFromServer();
  }

  Future<void> _refreshProfileFromServer() async {
    try {
      final token = await getValidAccessToken();
      if (token == null) return;
      final res = await ApiService.getProfile(token);
      final newUser = User.fromJson({...res});

      if (_user != null && newUser.coinBalance > _user!.coinBalance) {
        final diff = newUser.coinBalance - _user!.coinBalance;
        _coinsAddedController.add(diff);
      }

      _user = newUser;
      await _persistUser(_user!);
      notifyListeners();
    } catch (_) {
      // Best-effort — offline or a transient failure just means the
      // locally cached profile restored in init() stays as-is.
    }
  }

  @override
  void dispose() {
    stopProfilePolling();
    stopTokenFreshnessTimer();
    _coinsAddedController.close();
    super.dispose();
  }

  // ── Proactive token freshness ───────────────────────────────────────────
  // Everything below this used to be 100% reactive — the access token only
  // ever got refreshed at the moment something needed it (an HTTP call, or
  // a socket disconnect/reconnect_attempt/connect_error). That's fine for a
  // session with normal back-and-forth activity, but it has a real gap: a
  // player who opens a story and just sits on the Chat screen with a
  // healthy, never-disconnected socket can have their access token quietly
  // cross its expiry while nothing on the client ever notices — Socket.IO
  // only re-checks auth at the START of a NEW handshake (see
  // chat.gateway.ts's handleConnection), not on an already-open connection.
  // The token only gets used again the next time *something* forces a
  // reconnect — a network blip, or the whole backend restarting on a
  // Railway redeploy, which drops every connected client at once. If the
  // token had already gone stale by then, that reconnect races an expired
  // token, and if the refresh attempt itself hits any trouble (very
  // plausible in the few seconds right after a redeploy, while the backend
  // is still settling), the old code fell back to the same stale token and
  // could keep failing until something else jarred it loose — this is what
  // the repeated "Connection rejected: Invalid/expired token" bursts in the
  // logs actually were.
  //
  // This timer closes that gap by checking well before any of that can
  // happen, independent of whether the socket ever disconnects.
  Timer? _tokenFreshnessTimer;

  void startTokenFreshnessTimer() {
    _tokenFreshnessTimer?.cancel();
    _tokenFreshnessTimer = Timer.periodic(
      const Duration(minutes: 10),
      (_) => unawaited(_proactivelyRefreshIfNeeded()),
    );
  }

  void stopTokenFreshnessTimer() {
    _tokenFreshnessTimer?.cancel();
    _tokenFreshnessTimer = null;
  }

  Future<void> _proactivelyRefreshIfNeeded() async {
    final token = _accessToken;
    if (token == null) return;
    // A much wider margin than the reactive 60s check used elsewhere — the
    // point of this timer is to refresh WAY ahead of actual expiry (checked
    // every 10 minutes, so a 1-hour margin means several chances to catch
    // it even if an individual attempt fails) rather than cut it close.
    if (!_isExpiringSoon(token, marginSeconds: 60 * 60)) return;
    try {
      final refreshed = await refreshAccessToken();
      if (refreshed) {
        _pushTokenToLiveSockets();
      }
      // A refresh failure here is not escalated to logout — this is a
      // best-effort background check; the reactive path (still fully
      // intact) remains the fallback exactly as before this timer existed.
    } catch (_) {}
  }

  /// Pushes the current access token into any already-connected Story/
  /// Challenge sockets so their NEXT handshake (whenever it happens, for
  /// whatever reason) uses a token that was refreshed proactively rather
  /// than whichever one happened to be baked in when the socket was first
  /// created. Safe to call even if no socket is currently connected.
  void _pushTokenToLiveSockets() {
    final token = _accessToken;
    if (token == null) return;
    SocketService().updateAuthToken(token);
    ChallengeSocketService().updateAuthToken(token);
  }

  // ── Token expiry / refresh ──────────────────────────────────────────────
  // The access token is short-lived (30 minutes server-side) and, until now,
  // nothing on the client ever refreshed it — the backend's /auth/refresh
  // endpoint and the refresh_token it issues on login were never even
  // stored. Every authenticated HTTP call (getActiveStories in particular)
  // started silently failing with 401 the moment 30 minutes of a testing
  // session passed, while the chat socket kept working because its own
  // auth check tolerates an unverifiable token. That split — "chat works,
  // Continue Story doesn't" — is exactly what a dead access token with no
  // refresh path looks like.

  /// Best-effort decode of a JWT's `exp` claim (seconds since epoch).
  /// Returns null if the token is malformed rather than throwing — a
  /// decode failure should fall through to "treat as expired, try to
  /// refresh" rather than crash the caller.
  int? _expiryOf(String token) {
    try {
      final parts = token.split('.');
      if (parts.length != 3) return null;
      var payload = parts[1];
      payload = payload.padRight((payload.length + 3) ~/ 4 * 4, '=');
      final decoded = utf8.decode(base64Url.decode(payload));
      final map = jsonDecode(decoded) as Map<String, dynamic>;
      return map['exp'] as int?;
    } catch (_) {
      return null;
    }
  }

  bool _isExpiringSoon(String token, {int marginSeconds = 60}) {
    final exp = _expiryOf(token);
    if (exp == null) return true;
    final expiresAt = DateTime.fromMillisecondsSinceEpoch(exp * 1000);
    return DateTime.now().isAfter(expiresAt.subtract(Duration(seconds: marginSeconds)));
  }

  /// Unlike [_isExpiringSoon] (a proactive margin), this checks whether the
  /// token's `exp` has actually already passed. A token that's merely
  /// "expiring soon" is still safe to fall back to if a refresh attempt
  /// fails; a token that's genuinely dead is not — presenting it anywhere
  /// is guaranteed to be rejected (401 over HTTP, or now a hard socket
  /// disconnect — see chat.gateway.ts's handleConnection, which used to
  /// silently accept an unverifiable token via decode() and now correctly
  /// rejects it).
  bool _isActuallyExpired(String token) {
    final exp = _expiryOf(token);
    if (exp == null) return true;
    return DateTime.now().isAfter(DateTime.fromMillisecondsSinceEpoch(exp * 1000));
  }

  /// Returns the best access token available — proactively refreshing it
  /// first if it looks expired or about to be. Every call site (HTTP
  /// fetches, socket connect) should go through this instead of reading
  /// [accessToken] directly.
  ///
  /// A refresh attempt failing doesn't automatically mean giving up: if the
  /// current token is merely "expiring soon" but not actually dead yet, it
  /// falls back to that (still-valid) token rather than returning null —
  /// this is what fixed Begin Story silently doing nothing on sessions that
  /// predate refresh_token support. But if the token has ACTUALLY expired
  /// and there's genuinely no way to refresh it (a session with no stored
  /// refresh_token, or a refresh_token that's itself dead), continuing to
  /// hand that token to callers is pointless — it will be rejected by both
  /// the HTTP API and, since the gateway was hardened, the chat socket too.
  /// In that specific case this signs the user out cleanly instead of
  /// looping on a token that can never work, which is what the repeated
  /// "Connection rejected: Invalid/expired token" log spam was.
  Future<String?> getValidAccessToken({bool force = false}) async {
    if (_accessToken == null) return null;
    if (force || _isExpiringSoon(_accessToken!)) {
      try {
        final refreshed = await refreshAccessToken();
        if (!refreshed && _isActuallyExpired(_accessToken!)) {
          await logout();
          return null;
        }
      } on UnauthorizedException {
        // Refresh token itself is dead (expired/revoked) on the server —
        // sign out cleanly.
        await logout();
        return null;
      } catch (e) {
        // Network error or other transient issue — do NOT log out.
        // Return the current access token. The subsequent HTTP or socket
        // connection attempt will fail naturally and show a connection error.
        return _accessToken;
      }
    }
    return _accessToken;
  }

  // In-flight refresh de-duplication. The backend rotates refresh tokens on
  // every use (auth.service.ts's refresh() revokes the old refresh_token the
  // moment a new pair is issued), so two overlapping calls to
  // refreshAccessToken() racing on the SAME stale refresh_token is a genuine
  // failure mode, not just wasted work: whichever request loses the race
  // gets "revoked or expired" back from the server and, upstream in
  // getValidAccessToken(), that UnauthorizedException triggers a logout —
  // even though the winner's refresh succeeded moments earlier and the user
  // is actually still validly signed in. This was a real source of the
  // intermittent "Session Disconnected" reports: any two near-simultaneous
  // API/socket calls that both noticed an expiring token would each try to
  // refresh independently. Coalescing concurrent callers onto one shared
  // Future ensures only one actual network refresh happens at a time.
  Future<bool>? _refreshInFlight;

  Future<bool> refreshAccessToken() {
    final existing = _refreshInFlight;
    if (existing != null) return existing;
    final future = _doRefreshAccessToken();
    _refreshInFlight = future;
    future.whenComplete(() {
      if (identical(_refreshInFlight, future)) {
        _refreshInFlight = null;
      }
    });
    return future;
  }

  Future<bool> _doRefreshAccessToken() async {
    if (_refreshToken == null) return false;
    Object? lastError;
    // Up to 2 attempts, one short retry in between. This specifically
    // covers the narrow window right after a backend redeploy where a
    // burst of clients all reconnect at once and the very first refresh
    // call can land while the server is still finishing startup, even
    // though a retry a couple seconds later would succeed fine. A refresh
    // token that's actually dead (UnauthorizedException) short-circuits
    // immediately below — retrying that would never help.
    for (int attempt = 0; attempt < 2; attempt++) {
      try {
        final res = await ApiService.refreshToken(_refreshToken!);
        _accessToken = res['access_token'];
        _refreshToken = res['refresh_token'];
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString('access_token', _accessToken!);
        await prefs.setString('refresh_token', _refreshToken!);
        notifyListeners();
        _pushTokenToLiveSockets();
        return true;
      } on UnauthorizedException {
        // Refresh token is definitely dead/invalid — retrying won't help.
        return false;
      } catch (e) {
        lastError = e;
        if (attempt == 0) {
          await Future.delayed(const Duration(seconds: 2));
        }
      }
    }
    // Both attempts failed with a network/transient error — rethrow so
    // getValidAccessToken() knows not to sign the user out over this.
    throw lastError!;
  }

  Future<bool> signup(
    String password, {
    required String displayName,
    int? age,
    String? gender,
  }) async {
    _isLoading = true;
    notifyListeners();
    try {
      final res = await ApiService.signup(
        password,
        displayName: displayName,
        age: age,
        gender: gender,
      );
      _accessToken = res['access_token'];
      _refreshToken = res['refresh_token'];
      _user = User.fromJson(res['user']);

      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('access_token', _accessToken!);
      if (_refreshToken != null) await prefs.setString('refresh_token', _refreshToken!);
      await _persistUser(_user!);

      _isLoading = false;
      notifyListeners();
      startProfilePolling();
      startTokenFreshnessTimer();
      return true;
    } catch (e) {
      _isLoading = false;
      notifyListeners();
      rethrow;
    }
  }

  Future<bool> login(String username, String password) async {
    _isLoading = true;
    notifyListeners();
    try {
      final res = await ApiService.login(username, password);
      _accessToken = res['access_token'];
      _refreshToken = res['refresh_token'];
      _user = User.fromJson(res['user']);

      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('access_token', _accessToken!);
      if (_refreshToken != null) await prefs.setString('refresh_token', _refreshToken!);
      await _persistUser(_user!);

      _isLoading = false;
      notifyListeners();
      startProfilePolling();
      startTokenFreshnessTimer();
      return true;
    } catch (e) {
      _isLoading = false;
      notifyListeners();
      rethrow;
    }
  }

  Future<bool> updateProfile({String? displayName, int? age, String? gender, int? avatarIndex}) async {
    final token = await getValidAccessToken();
    if (token == null) return false;
    try {
      final res = await ApiService.updateProfile(token, displayName: displayName, age: age, gender: gender, avatarIndex: avatarIndex);
      if (_user != null) {
        _user = User.fromJson({...res});
        await _persistUser(_user!);
        notifyListeners();
      }
      return true;
    } catch (e) {
      rethrow;
    }
  }

  Future<bool> signInWithFirebase({required String idToken, String? displayName}) async {
    _isLoading = true;
    notifyListeners();
    try {
      final res = await ApiService.loginWithFirebase(idToken, displayName: displayName);
      _accessToken = res['access_token'];
      _refreshToken = res['refresh_token'];
      _user = User.fromJson(res['user']);

      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('access_token', _accessToken!);
      if (_refreshToken != null) await prefs.setString('refresh_token', _refreshToken!);
      await _persistUser(_user!);

      final isNewUser = res['is_new_user'] == true;
      _isLoading = false;
      notifyListeners();

      if (!isNewUser) {
        startProfilePolling();
        startTokenFreshnessTimer();
      }
      return isNewUser; // Return true if onboarding is required
    } catch (e) {
      _isLoading = false;
      notifyListeners();
      rethrow;
    }
  }

  Future<bool> completeOnboarding({required String displayName, required int age, required String gender, required int avatarIndex}) async {
    _isLoading = true;
    notifyListeners();
    try {
      final success = await updateProfile(displayName: displayName, age: age, gender: gender, avatarIndex: avatarIndex);
      if (success) {
        startProfilePolling();
        startTokenFreshnessTimer();
      }
      _isLoading = false;
      notifyListeners();
      return success;
    } catch (e) {
      _isLoading = false;
      notifyListeners();
      rethrow;
    }
  }

  void updateUserCoins(int newBalance) async {
    if (_user != null) {
      _user = _user!.copyWith(coinBalance: newBalance);
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt('coin_balance', newBalance);
      notifyListeners();
    }
  }

  Future<void> logout() async {
    stopProfilePolling();
    stopTokenFreshnessTimer();

    // 1. Revoke refresh token on backend (best effort)
    final currentToken = _accessToken;
    if (currentToken != null) {
      try {
        await ApiService.logout(currentToken);
      } catch (e) {
        debugPrint('Error revoking token on server during logout: $e');
      }
    }

    // 2. Disconnect persistent WebSockets cleanly so they don't hold stale tokens
    try {
      SocketService().disconnect();
    } catch (e) {
      debugPrint('Error disconnecting SocketService: $e');
    }
    try {
      ChallengeSocketService().disconnect();
    } catch (e) {
      debugPrint('Error disconnecting ChallengeSocketService: $e');
    }

    // 3. Reset other provider states if BuildContext is available
    final currentContext = DeepLinkService.navigatorKey?.currentContext;
    if (currentContext != null) {
      try {
        Provider.of<ChatProvider>(currentContext, listen: false).resetState();
      } catch (_) {}
      try {
        Provider.of<ChallengeProvider>(currentContext, listen: false).resetState();
      } catch (_) {}
      try {
        Provider.of<CatalogProvider>(currentContext, listen: false).clearUserData();
      } catch (_) {}
      try {
        Provider.of<LibraryProvider>(currentContext, listen: false).clearUserData();
      } catch (_) {}
    }

    // 4. Firebase sign-out
    try {
      await FirebaseAuth.instance.signOut();
    } catch (e) {
      debugPrint('Error signing out of Firebase: $e');
    }

    // 5. Clear local storage and tokens
    _accessToken = null;
    _refreshToken = null;
    _user = null;
    final prefs = await SharedPreferences.getInstance();
    await prefs.clear();
    notifyListeners();

    // 6. Navigate cleanly to AuthScreen
    final nav = DeepLinkService.navigatorKey?.currentState;
    if (nav != null) {
      nav.pushAndRemoveUntil(
        fastRoute(const AuthScreen()),
        (route) => false,
      );
    }
  }

  /// Permanently deletes the account server-side, then clears all local
  /// session state exactly like logout() — there's nothing to keep around
  /// once the account itself is gone.
  Future<void> deleteAccount() async {
    final token = await getValidAccessToken();
    if (token == null) throw Exception('Session expired');
    await ApiService.deleteAccount(token);
    await logout();
  }

  /// Clears Story/Challenge chat history server-side only — coin balance,
  /// purchase history, and the account itself are untouched (see
  /// ApiService.eraseData). Unlike deleteAccount, this does NOT log the
  /// user out; the session and every non-chat setting stay exactly as they
  /// were.
  Future<Map<String, dynamic>> eraseData() async {
    final token = await getValidAccessToken();
    if (token == null) throw Exception('Session expired');
    return ApiService.eraseData(token);
  }
}
