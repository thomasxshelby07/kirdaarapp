import 'dart:async';
import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import '../models/story.dart';
import '../models/popular_genre.dart';
import '../models/search_result.dart';
import '../models/wallet_models.dart';
import '../models/comment.dart';
import '../models/offer_banner.dart';

/// Thrown specifically on a 401 from an authenticated endpoint, so callers
/// can tell "the access token expired" apart from a generic network/server
/// failure and react by refreshing instead of just retrying the same
/// doomed request.
class UnauthorizedException implements Exception {
  final String message;
  UnauthorizedException([this.message = 'Session expired']);
  @override
  String toString() => message;
}

class ApiService {
  // The ONLY place the backend URL lives — socket services read it too.
  // After moving to the new Railway account, change just this line.
  static const String baseUrl = 'https://kirdaarapp-production.up.railway.app';

  // Username is no longer collected from the user — the backend derives a
  // unique one from `displayName` automatically (see AuthService.signup /
  // generateUniqueUsername). This is Step 1 (name + password) + Step 2
  // (age + gender) of the onboarding flow, submitted together as one call
  // once both steps are filled in.
  static Future<Map<String, dynamic>> signup(
    String password, {
    required String displayName,
    String? email,
    int? age,
    String? gender,
  }) async {
    final response = await http.post(
      Uri.parse('$baseUrl/auth/signup'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({
        'password': password,
        'display_name': displayName,
        if (email != null && email.isNotEmpty) 'email': email,
        if (age != null) 'age': age,
        if (gender != null) 'gender': gender,
      }),
    );

    final data = jsonDecode(response.body);
    if (response.statusCode == 201) {
      return data;
    } else {
      throw Exception(data['message'] ?? 'Signup failed');
    }
  }

  static Future<Map<String, dynamic>> login(String username, String password) async {
    final response = await http.post(
      Uri.parse('$baseUrl/auth/login'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({
        'username': username,
        'password': password,
      }),
    );

    final data = jsonDecode(response.body);
    if (response.statusCode == 201 || response.statusCode == 200) {
      return data;
    } else {
      throw Exception(data['message'] ?? 'Login failed');
    }
  }

  /// Phone-number login (no OTP). Creates the account on first use; the
  /// response carries `is_new_user` when onboarding is still needed.
  static Future<Map<String, dynamic>> loginWithPhone(String phone) async {
    final response = await http.post(
      Uri.parse('$baseUrl/auth/phone-login'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({'phone': phone}),
    );

    final data = jsonDecode(response.body);
    if (response.statusCode == 201 || response.statusCode == 200) {
      return data;
    } else {
      throw Exception(data['message'] ?? 'Login failed');
    }
  }

  static Future<void> logout(String token) async {
    try {
      await http.post(
        Uri.parse('$baseUrl/auth/logout'),
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $token',
        },
      );
    } catch (_) {
      // Best-effort — failure to reach the server on logout should not block local signout
    }
  }

  // ── Story metadata cache (instant Home-screen paint) ────────────────────
  // Story titles/covers/genres change rarely, so there's no reason a repeat
  // app open should sit on a spinner waiting for the network before showing
  // anything. Every successful catalog/featured fetch is mirrored to disk
  // as the raw JSON list; callers can read that back synchronously-ish on
  // next launch to paint instantly, then the real network fetch runs in the
  // background and silently replaces it once it lands. Postgres via the API
  // remains the source of truth — this is a purely cosmetic fast path.
  static const String _catalogCachePrefix = 'catalog_cache_';
  static const String _featuredCacheKey = 'catalog_cache_featured';

  static Future<void> _saveCatalogCache(String key, List list) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(key, jsonEncode(list));
    } catch (_) {
      // Best-effort — caching is a perf nicety, never load-bearing.
    }
  }

  static List<Story> _parseCachedList(String? raw) {
    if (raw == null) return [];
    try {
      final List list = jsonDecode(raw);
      return list.map((item) => Story.fromJson(Map<String, dynamic>.from(item))).toList();
    } catch (_) {
      return [];
    }
  }

  static Future<List<Story>> getCachedCatalog(String tab, {String? genre}) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return _parseCachedList(prefs.getString('$_catalogCachePrefix$tab${genre != null ? '_$genre' : ''}'));
    } catch (_) {
      return [];
    }
  }

  static Future<List<Story>> getCachedFeaturedStories() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return _parseCachedList(prefs.getString(_featuredCacheKey));
    } catch (_) {
      return [];
    }
  }

  // `tab` is the primary filter (for_you/new_release/top_rank/story/challenges).
  // `genre` is an optional secondary tag (English/Romance/Horror/etc.) that
  // filters within whichever primary tab is selected.
  static Future<List<Story>> getCatalog(String tab, {String? genre}) async {
    final uri = Uri.parse('$baseUrl/catalog').replace(queryParameters: {
      'tab': tab,
      if (genre != null && genre.isNotEmpty) 'genre': genre,
    });
    final response = await http.get(uri);
    if (response.statusCode == 200) {
      final data = jsonDecode(response.body);
      final List list = data is List
          ? data
          : (data is Map && data['stories'] != null ? data['stories'] : []);
      unawaited(_saveCatalogCache('$_catalogCachePrefix$tab${genre != null && genre.isNotEmpty ? '_$genre' : ''}', list));
      return list.map((item) => Story.fromJson(Map<String, dynamic>.from(item))).toList();
    } else {
      throw Exception('Failed to load catalog');
    }
  }

  // A dedicated, tab-independent list for the Featured carousel — it must
  // stay put while the user flips through New Release / Top Rank / genre
  // filters below it, not reshuffle along with the grid.
  static Future<List<Story>> getFeaturedStories() async {
    final response = await http.get(Uri.parse('$baseUrl/catalog/featured'));
    if (response.statusCode == 200) {
      final data = jsonDecode(response.body);
      final List list = data is List
          ? data
          : (data is Map && data['stories'] != null ? data['stories'] : []);
      unawaited(_saveCatalogCache(_featuredCacheKey, list));
      return list.map((item) => Story.fromJson(Map<String, dynamic>.from(item))).toList();
    } else {
      throw Exception('Failed to load featured stories');
    }
  }

  // Admin-managed Popular Genres (icon, name, order) for the Home page's
  // "Popular Genres" row — replaces what used to be a hardcoded list, so an
  // admin can add/reorder/re-icon genres with no app release needed.
  static Future<List<PopularGenre>> getPopularGenres() async {
    final response = await http.get(Uri.parse('$baseUrl/catalog/genres'));
    if (response.statusCode != 200) {
      throw Exception('Failed to load genres');
    }
    final List<dynamic> data = jsonDecode(response.body);
    return data.map((j) => PopularGenre.fromJson(Map<String, dynamic>.from(j))).toList();
  }

  // Admin-managed Home page offer banner. Returns null whenever there's no
  // enabled banner (or the request fails) — deliberately fails silently/
  // returns null rather than throwing, since this is a purely decorative
  // section: a broken or slow banner fetch should never hold up or error
  // out the rest of the Home page load.
  static Future<OfferBanner?> getOfferBanner() async {
    try {
      final response = await http.get(Uri.parse('$baseUrl/catalog/offer-banner'));
      if (response.statusCode != 200) return null;
      final body = response.body.trim();
      if (body.isEmpty || body == 'null') return null;
      final data = jsonDecode(body);
      if (data == null) return null;
      final banner = OfferBanner.fromJson(Map<String, dynamic>.from(data));
      return banner.enabled ? banner : null;
    } catch (_) {
      return null;
    }
  }

  // Unified Search — stories, challenges, and genres in one call. `query`
  // may be empty; the backend returns a "browse" result in that case
  // instead of nothing, so the Search page always has something to show.
  static Future<SearchResult> search(String query) async {
    final uri = Uri.parse('$baseUrl/catalog/search').replace(queryParameters: {'q': query});
    final response = await http.get(uri);
    if (response.statusCode != 200) {
      throw Exception('Search failed');
    }
    return SearchResult.fromJson(Map<String, dynamic>.from(jsonDecode(response.body)));
  }

  // ─── Story Comments ──────────────────────────────────────────────────────
  // Public read (no token needed — same as story details itself), JWT
  // required to post or like. beforeId implements "load older on scroll":
  // omitted for the first/latest page, then set to the id of the oldest
  // comment already loaded for every subsequent page.
  static Future<CommentsPage> getComments(String storyId, {String? beforeId, int limit = 20}) async {
    final params = {'limit': '$limit', if (beforeId != null) 'beforeId': beforeId};
    final uri = Uri.parse('$baseUrl/catalog/stories/$storyId/comments').replace(queryParameters: params);
    final response = await http.get(uri);
    if (response.statusCode != 200) {
      throw Exception('Could not load comments');
    }
    return CommentsPage.fromJson(Map<String, dynamic>.from(jsonDecode(response.body)));
  }

  static Future<StoryComment> postComment(String token, String storyId, String text) async {
    final response = await http.post(
      Uri.parse('$baseUrl/catalog/stories/$storyId/comments'),
      headers: {'Authorization': 'Bearer $token', 'Content-Type': 'application/json'},
      body: jsonEncode({'text': text}),
    );
    final data = response.body.isNotEmpty ? jsonDecode(response.body) : {};
    if (response.statusCode != 200 && response.statusCode != 201) {
      throw Exception(data['message'] ?? 'Could not post comment');
    }
    return StoryComment.fromJson(Map<String, dynamic>.from(data));
  }

  static Future<int> likeComment(String token, String commentId) async {
    // storyId isn't actually needed by the backend to look up a comment by
    // its own id, but the route lives nested under a story for consistency
    // with the rest of the Comments API — 0 is a harmless placeholder
    // segment the server ignores for this action.
    final response = await http.post(
      Uri.parse('$baseUrl/catalog/stories/0/comments/$commentId/like'),
      headers: {'Authorization': 'Bearer $token'},
    );
    final data = response.body.isNotEmpty ? jsonDecode(response.body) : {};
    if (response.statusCode != 200 && response.statusCode != 201) {
      throw Exception(data['message'] ?? 'Could not like comment');
    }
    return data['likeCount'] ?? 0;
  }

  // ─── Daily Bonus ─────────────────────────────────────────────────────────
  static Future<Map<String, dynamic>> getDailyBonusStatus(String token) async {
    final response = await http.get(
      Uri.parse('$baseUrl/users/me/daily-bonus'),
      headers: {'Authorization': 'Bearer $token'},
    );
    if (response.statusCode != 200) throw Exception('Could not check daily bonus');
    return Map<String, dynamic>.from(jsonDecode(response.body));
  }

  static Future<Map<String, dynamic>> claimDailyBonus(String token) async {
    final response = await http.post(
      Uri.parse('$baseUrl/users/me/daily-bonus/claim'),
      headers: {'Authorization': 'Bearer $token'},
    );
    final data = response.body.isNotEmpty ? jsonDecode(response.body) : {};
    if (response.statusCode != 200 && response.statusCode != 201) {
      throw Exception(data['message'] ?? 'Could not claim daily bonus');
    }
    return Map<String, dynamic>.from(data);
  }

  static Future<List<Story>> getActiveStories(String token) async {
    final response = await http.get(
      Uri.parse('$baseUrl/catalog/active'),
      headers: {'Authorization': 'Bearer $token'},
    );
    if (response.statusCode == 200) {
      final data = jsonDecode(response.body);
      final List list = data is List ? data : [];
      return list.map((item) => Story.fromJson(Map<String, dynamic>.from(item))).toList();
    } else if (response.statusCode == 401) {
      throw UnauthorizedException();
    } else {
      throw Exception('Failed to load active stories');
    }
  }

  /// Exchanges a still-valid refresh token for a new access/refresh pair.
  /// Backend rotates the refresh token on every call (see AuthService.refresh),
  /// so the old one must always be swapped out for the new one, never reused.
  static Future<Map<String, dynamic>> refreshToken(String refreshToken) async {
    final response = await http.post(
      Uri.parse('$baseUrl/auth/refresh'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({'refresh_token': refreshToken}),
    );
    final data = jsonDecode(response.body);
    if (response.statusCode == 200 || response.statusCode == 201) {
      return data;
    } else {
      throw UnauthorizedException(data['message'] ?? 'Refresh token expired');
    }
  }

  static Future<Story> getStoryDetail(String id) async {
    final response = await http.get(Uri.parse('$baseUrl/catalog/stories/$id'));
    if (response.statusCode == 200) {
      return Story.fromJson(jsonDecode(response.body));
    } else {
      throw Exception('Failed to load story details');
    }
  }

  // ─── Razorpay purchase flow ─────────────────────────────────────────────
  // Coins are never credited by this app directly — see BillingService on
  // the backend. This is a 2-step flow: create an order (server snapshots
  // the pack/offer's coins+price so the client can't alter them), open
  // Razorpay Checkout with that order, then send the resulting
  // payment_id/signature back to verifyRazorpayPayment, which only credits
  // coins if the signature checks out server-side.

  static Future<Map<String, dynamic>> createRazorpayOrder(String token, {String? packId, String? offerId}) async {
    final response = await http.post(
      Uri.parse('$baseUrl/store/razorpay/order'),
      headers: {
        'Content-Type': 'application/json',
        'Authorization': 'Bearer $token',
      },
      body: jsonEncode({
        if (packId != null) 'pack_id': packId,
        if (offerId != null) 'offer_id': offerId,
      }),
    );
    final data = jsonDecode(response.body);
    if (response.statusCode == 201 || response.statusCode == 200) {
      return data;
    } else {
      throw Exception(data['message'] ?? 'Could not start payment');
    }
  }

  static Future<Map<String, dynamic>> verifyRazorpayPayment(
    String token, {
    required String razorpayOrderId,
    required String razorpayPaymentId,
    required String razorpaySignature,
  }) async {
    final response = await http.post(
      Uri.parse('$baseUrl/store/razorpay/verify'),
      headers: {
        'Content-Type': 'application/json',
        'Authorization': 'Bearer $token',
      },
      body: jsonEncode({
        'razorpay_order_id': razorpayOrderId,
        'razorpay_payment_id': razorpayPaymentId,
        'razorpay_signature': razorpaySignature,
      }),
    );
    final data = jsonDecode(response.body);
    if (response.statusCode == 201 || response.statusCode == 200) {
      return data;
    } else {
      throw Exception(data['message'] ?? 'Payment verification failed');
    }
  }

  // Best-effort bookkeeping when Razorpay Checkout itself reports a
  // failure/cancellation — never credits anything, just keeps the
  // backend's payment_orders record accurate. Failures here are
  // swallowed by the caller (see coin_store_screen.dart) since the user
  // already sees Razorpay's own failure UI.
  static Future<void> markRazorpayFailed(String token, String razorpayOrderId) async {
    await http.post(
      Uri.parse('$baseUrl/store/razorpay/failed'),
      headers: {
        'Content-Type': 'application/json',
        'Authorization': 'Bearer $token',
      },
      body: jsonEncode({'razorpay_order_id': razorpayOrderId}),
    );
  }

  static Future<Map<String, dynamic>> createRazorpaySubscription(String token, String packId) async {
    final response = await http.post(
      Uri.parse('$baseUrl/store/razorpay/subscription/create'),
      headers: {
        'Content-Type': 'application/json',
        'Authorization': 'Bearer $token',
      },
      body: jsonEncode({
        'pack_id': packId,
      }),
    );
    final data = jsonDecode(response.body);
    if (response.statusCode == 201 || response.statusCode == 200) {
      return data;
    } else {
      throw Exception(data['message'] ?? 'Failed to start subscription');
    }
  }

  static Future<List<dynamic>> getSubscriptionPacks(String token) async {
    final response = await http.get(
      Uri.parse('$baseUrl/store/subscription/packs'),
      headers: {
        'Authorization': 'Bearer $token',
      },
    );
    final data = jsonDecode(response.body);
    if (response.statusCode == 200) {
      return data as List<dynamic>;
    } else {
      throw Exception(data['message'] ?? 'Failed to load subscription packs');
    }
  }

  static Future<Map<String, dynamic>> verifyRazorpaySubscription(
    String token, {
    required String razorpaySubscriptionId,
    required String razorpayPaymentId,
    required String razorpaySignature,
  }) async {
    final response = await http.post(
      Uri.parse('$baseUrl/store/razorpay/subscription/verify'),
      headers: {
        'Content-Type': 'application/json',
        'Authorization': 'Bearer $token',
      },
      body: jsonEncode({
        'razorpay_subscription_id': razorpaySubscriptionId,
        'razorpay_payment_id': razorpayPaymentId,
        'razorpay_signature': razorpaySignature,
      }),
    );
    final data = jsonDecode(response.body);
    if (response.statusCode == 201 || response.statusCode == 200) {
      return data;
    } else {
      throw Exception(data['message'] ?? 'Subscription verification failed');
    }
  }

  // Authoritative profile fetch — GET /users/me. Used on app cold-start to
  // refresh/repair the locally cached User (display_name, avatar_index,
  // age, gender) from the backend, since the backend is the source of
  // truth and the local SharedPreferences cache can go stale or predate a
  // field being added.
  static Future<Map<String, dynamic>> getProfile(String token) async {
    final response = await http.get(
      Uri.parse('$baseUrl/users/me'),
      headers: {'Authorization': 'Bearer $token'},
    );
    if (response.statusCode == 200) {
      return Map<String, dynamic>.from(jsonDecode(response.body));
    } else if (response.statusCode == 401) {
      throw UnauthorizedException();
    } else {
      throw Exception('Failed to load profile');
    }
  }

  // Profile Details edit — narrow on purpose, mirrors UsersService.updateProfile
  // on the backend (display_name/age/gender only, never username/password).
  static Future<Map<String, dynamic>> updateProfile(
    String token, {
    String? displayName,
    int? age,
    String? gender,
    int? avatarIndex,
  }) async {
    final response = await http.put(
      Uri.parse('$baseUrl/users/me'),
      headers: {
        'Content-Type': 'application/json',
        'Authorization': 'Bearer $token',
      },
      body: jsonEncode({
        if (displayName != null) 'display_name': displayName,
        if (age != null) 'age': age,
        if (gender != null) 'gender': gender,
        if (avatarIndex != null) 'avatar_index': avatarIndex,
      }),
    );
    final data = jsonDecode(response.body);
    if (response.statusCode == 200) {
      return data;
    } else {
      throw Exception(data['message'] ?? 'Failed to update profile');
    }
  }

  // Permanent account deletion — see UsersService.deleteAccount on the
  // backend. No response body payload beyond a confirmation message.
  static Future<void> deleteAccount(String token) async {
    final response = await http.delete(
      Uri.parse('$baseUrl/users/me'),
      headers: {'Authorization': 'Bearer $token'},
    );
    if (response.statusCode != 200) {
      final data = response.body.isNotEmpty ? jsonDecode(response.body) : {};
      throw Exception(data['message'] ?? 'Failed to delete account');
    }
  }

  // "Erase Data" — see UsersService.eraseData on the backend. Only clears
  // Story/Challenge chat history; the account, coin balance, and purchase
  // history are untouched. Returns how many conversations were cleared so
  // the confirmation UI can show a real result.
  static Future<Map<String, dynamic>> eraseData(String token) async {
    final response = await http.delete(
      Uri.parse('$baseUrl/users/me/data'),
      headers: {'Authorization': 'Bearer $token'},
    );
    final data = response.body.isNotEmpty ? jsonDecode(response.body) : {};
    if (response.statusCode != 200) {
      throw Exception(data['message'] ?? 'Failed to erase data');
    }
    return data;
  }

  // ─── Wallet: Coin Packs / Limited Offers / Transaction history ─────────
  // All three are fully Admin Panel-managed content, read through the
  // JWT-guarded /store/* routes (see BillingController).

  static Future<List<CoinPack>> getCoinPacks(String token) async {
    final response = await http.get(
      Uri.parse('$baseUrl/store/packs'),
      headers: {'Authorization': 'Bearer $token'},
    );
    if (response.statusCode != 200) throw Exception('Failed to load coin packs');
    final List<dynamic> data = jsonDecode(response.body);
    return data.map((j) => CoinPack.fromJson(Map<String, dynamic>.from(j))).toList();
  }

  static Future<List<LimitedOffer>> getLimitedOffers(String token) async {
    final response = await http.get(
      Uri.parse('$baseUrl/store/offers'),
      headers: {'Authorization': 'Bearer $token'},
    );
    if (response.statusCode != 200) throw Exception('Failed to load offers');
    final List<dynamic> data = jsonDecode(response.body);
    return data.map((j) => LimitedOffer.fromJson(Map<String, dynamic>.from(j))).toList();
  }

  // `type` is 'purchase' for Purchase History, 'spend' for Message History,
  // or omitted for the combined feed.
  static Future<List<CoinTransaction>> getTransactions(String token, {String? type}) async {
    final uri = Uri.parse('$baseUrl/store/transactions').replace(
      queryParameters: type != null ? {'type': type} : null,
    );
    final response = await http.get(uri, headers: {'Authorization': 'Bearer $token'});
    if (response.statusCode != 200) throw Exception('Failed to load transactions');
    final List<dynamic> data = jsonDecode(response.body);
    return data.map((j) => CoinTransaction.fromJson(Map<String, dynamic>.from(j))).toList();
  }

  // ─── 📚 Book Library Endpoints ──────────────────────────────────────────

  static Future<Map<String, dynamic>> getLibraryCatalog(String token) async {
    final response = await http.get(
      Uri.parse('$baseUrl/library/catalog'),
      headers: {'Authorization': 'Bearer $token'},
    );
    if (response.statusCode != 200) {
      throw Exception('Failed to load library catalog');
    }
    return jsonDecode(response.body);
  }

  static Future<Map<String, dynamic>> getBookDetail(String token, String bookId) async {
    final response = await http.get(
      Uri.parse('$baseUrl/library/books/$bookId'),
      headers: {'Authorization': 'Bearer $token'},
    );
    if (response.statusCode != 200) {
      throw Exception('Failed to load book details');
    }
    return jsonDecode(response.body);
  }

  static Future<Map<String, dynamic>> getChapterContent(String token, String bookId, int chapterNumber) async {
    final response = await http.get(
      Uri.parse('$baseUrl/library/books/$bookId/chapters/$chapterNumber'),
      headers: {'Authorization': 'Bearer $token'},
    );
    if (response.statusCode != 200) {
      throw Exception('Failed to load chapter content');
    }
    return jsonDecode(response.body);
  }

  static Future<void> toggleSavedBook(String token, String bookId, bool isSaved) async {
    final action = isSaved ? 'save' : 'unsave';
    final response = await http.post(
      Uri.parse('$baseUrl/library/books/$bookId/$action'),
      headers: {
        'Authorization': 'Bearer $token',
      },
    );
    if (response.statusCode != 201 && response.statusCode != 200) {
      throw Exception('Failed to update saved book status');
    }
  }

  static Future<void> saveReadingProgress(
    String token,
    String bookId,
    int currentChapter,
    double scrollPosition,
  ) async {
    final response = await http.post(
      Uri.parse('$baseUrl/library/books/$bookId/progress'),
      headers: {
        'Content-Type': 'application/json',
        'Authorization': 'Bearer $token',
      },
      body: jsonEncode({
        'chapter_number': currentChapter,
        'scroll_position': scrollPosition,
      }),
    );
    if (response.statusCode != 201 && response.statusCode != 200) {
      throw Exception('Failed to save reading progress');
    }
  }
}
