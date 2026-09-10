import 'package:flutter/material.dart';
import '../models/story.dart';
import '../models/popular_genre.dart';
import '../models/offer_banner.dart';
import '../services/api_service.dart';
import '../utils/friendly_error.dart';
import 'auth_provider.dart';

class CatalogProvider with ChangeNotifier {
  List<Story> _stories = [];
  // Primary navigation filter: for_you / new_release / top_rank / story / challenges.
  String _selectedTab = 'for_you';
  // Secondary category tag (English/Romance/Horror/etc.), independent of and
  // layered on top of the primary tab. Null = no secondary filter applied.
  String? _selectedGenre;
  bool _isLoading = false;
  String? _errorMessage;

  // Real in-progress conversations, fetched from the server — replaces a
  // previous in-memory-only "active story" flag that lived purely in the
  // app's session state and forgot everything on restart. That's what made
  // players' progress look like it had vanished: it was always safe on the
  // server, the client just never asked for it.
  List<Story> _activeStories = [];
  bool _activeStoriesLoading = false;

  // Featured carousel data — deliberately kept separate from `_stories`.
  // `_stories` gets overwritten every time the category tab changes (New
  // Release / Top Rank / genre filters), but the Featured section is meant
  // to stay fixed at the top regardless of which filter is active below it.
  List<Story> _featuredStories = [];

  // For You page preview sections — each independent of `_stories` for the
  // same reason as Featured: they must stay put while the user browses
  // other primary tabs, and they reuse the exact same cached endpoints
  // those tabs already fetch (new_release / top_rank), so switching to that
  // tab afterward is instant, not a second network round trip.
  List<Story> _newReleasesPreview = [];
  List<Story> _topRankedPreview = [];

  // Admin-managed Popular Genres — replaces the old hardcoded genre list so
  // the Home page's genre row is fully configurable from the Admin Panel.
  List<PopularGenre> _popularGenres = [];

  // Admin-managed Home offer banner — null whenever no banner is enabled
  // (or the fetch hasn't completed/failed silently), in which case the Home
  // page simply omits the section. See OfferBanner + ApiService.getOfferBanner.
  OfferBanner? _offerBanner;

  List<Story> get stories => _stories;
  List<Story> get featuredStories => _featuredStories.isNotEmpty ? _featuredStories : _stories;
  List<Story> get newReleasesPreview => _newReleasesPreview;
  List<Story> get topRankedPreview => _topRankedPreview;
  List<PopularGenre> get popularGenres => _popularGenres;
  String get selectedTab => _selectedTab;
  String? get selectedGenre => _selectedGenre;
  bool get isLoading => _isLoading;
  String? get errorMessage => _errorMessage;

  List<Story> get regularStories =>
      _stories.where((s) => s.contentType != 'challenge' && !s.isChallenge).toList();

  List<Story> get challenges =>
      _stories.where((s) => s.contentType == 'challenge' || s.isChallenge).toList();

  List<Story> get activeStories => _activeStories;
  bool get activeStoriesLoading => _activeStoriesLoading;
  OfferBanner? get offerBanner => _offerBanner;

  // Fire-and-forget by design — see ApiService.getOfferBanner's own
  // "never throw" contract. Called alongside fetchFeaturedStories() so the
  // banner is ready by the time the For You tab first paints, without ever
  // blocking or slowing that paint if this particular call is slow.
  Future<void> fetchOfferBanner() async {
    final banner = await ApiService.getOfferBanner();
    _offerBanner = banner;
    notifyListeners();
  }


  // The real root cause of "active chats disappear after restart": the
  // access token expires after 30 minutes and nothing on the client ever
  // refreshed it. getActiveStories is the one JWT-guarded endpoint on this
  // screen, so once the token died this call started failing with 401 on
  // every load while chat kept working (the socket's auth check is more
  // lenient) — exactly the split symptom reported. [auth] now gives us a
  // token that's proactively refreshed if it's stale, plus a reactive
  // refresh-and-retry if a 401 slips through anyway (clock skew, a token
  // that expired mid-request). Two plain-failure retries remain underneath
  // for genuine transient/cold-start hiccups.
  Future<void> fetchActiveStories(AuthProvider auth) async {
    final token = await auth.getValidAccessToken();
    if (token == null) return;

    _activeStoriesLoading = true;
    notifyListeners();

    const maxAttempts = 3;
    var currentToken = token;
    for (var attempt = 1; attempt <= maxAttempts; attempt++) {
      try {
        _activeStories = await ApiService.getActiveStories(currentToken);
        break;
      } on UnauthorizedException {
        final refreshed = await auth.refreshAccessToken();
        if (!refreshed || auth.accessToken == null) break;
        currentToken = auth.accessToken!;
        // Don't count this against the attempt budget below — retry
        // immediately with the fresh token.
      } catch (e) {
        debugPrint('Error fetching active stories (attempt $attempt): $e');
        if (attempt == maxAttempts) break;
        await Future.delayed(Duration(milliseconds: 600 * attempt));
      }
    }

    _activeStoriesLoading = false;
    notifyListeners();
  }

  // Instant paint from disk — call this first, before the network calls,
  // so a repeat app open shows real titles/covers immediately instead of a
  // blank spinner. The subsequent fetchCatalog/fetchFeaturedStories calls
  // silently replace this with live data once the network responds.
  Future<void> loadFromCache(String tab, {String? genre}) async {
    final cachedCatalog = await ApiService.getCachedCatalog(tab, genre: genre);
    final cachedFeatured = await ApiService.getCachedFeaturedStories();
    final cachedNewReleases = await ApiService.getCachedCatalog('new_release');
    final cachedTopRanked = await ApiService.getCachedCatalog('top_rank');
    if (cachedCatalog.isNotEmpty) _stories = cachedCatalog;
    if (cachedFeatured.isNotEmpty) _featuredStories = cachedFeatured;
    if (cachedNewReleases.isNotEmpty) _newReleasesPreview = cachedNewReleases;
    if (cachedTopRanked.isNotEmpty) _topRankedPreview = cachedTopRanked;
    if (cachedCatalog.isNotEmpty || cachedFeatured.isNotEmpty || cachedNewReleases.isNotEmpty || cachedTopRanked.isNotEmpty) {
      notifyListeners();
    }
  }

  // Fetched once (not per-tab) so the Featured carousel never reshuffles
  // just because the user tapped a different category filter below it.
  Future<void> fetchFeaturedStories() async {
    try {
      _featuredStories = await ApiService.getFeaturedStories();
      notifyListeners();
    } catch (e) {
      debugPrint('Error fetching featured stories: $e');
      // Leave _featuredStories empty — the getter falls back to _stories.
    }
  }

  // Powers the For You page's "New Releases" and "Top 10 This Week"
  // preview strips. Uses the same ApiService.getCatalog(tab) calls (and
  // therefore the same on-disk cache) as switching to those primary tabs
  // directly does — no separate/duplicate caching to keep in sync.
  Future<void> fetchHomePreviews() async {
    try {
      _newReleasesPreview = await ApiService.getCatalog('new_release');
      notifyListeners();
    } catch (e) {
      debugPrint('Error fetching new releases preview: $e');
    }
    try {
      _topRankedPreview = await ApiService.getCatalog('top_rank');
      notifyListeners();
    } catch (e) {
      debugPrint('Error fetching top ranked preview: $e');
    }
  }

  Future<void> fetchPopularGenres() async {
    try {
      final genres = await ApiService.getPopularGenres();
      if (genres.isNotEmpty) {
        _popularGenres = genres;
        notifyListeners();
      }
    } catch (e) {
      debugPrint('Error fetching popular genres: $e');
      // Leave _popularGenres empty — the widget falls back to its own
      // built-in default set so Home never shows a blank row.
    }
  }

  // `genre` defaults to "keep whatever secondary filter is already active"
  // (pass explicitly to change or clear it) so switching primary tabs alone
  // doesn't silently drop a genre tag the user picked, and vice versa.
  Future<void> fetchCatalog(String tab, {String? genre, bool clearGenre = false}) async {
    _selectedTab = tab;
    _selectedGenre = clearGenre ? null : (genre ?? _selectedGenre);
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    const maxAttempts = 3;
    for (var attempt = 1; attempt <= maxAttempts; attempt++) {
      try {
        _stories = await ApiService.getCatalog(tab, genre: _selectedGenre);
        _errorMessage = null;
        break;
      } catch (e) {
        debugPrint('Error fetching catalog (attempt $attempt): $e');
        if (attempt == maxAttempts) {
          _errorMessage = friendlyErrorMessage(e, action: 'the catalog');
        } else {
          await Future.delayed(Duration(milliseconds: 600 * attempt));
        }
      }
    }

    _isLoading = false;
    notifyListeners();
  }

  Future<void> refresh() async {
    await fetchCatalog(_selectedTab, genre: _selectedGenre);
  }

  void clearUserData() {
    _activeStories = [];
    _activeStoriesLoading = false;
    notifyListeners();
  }
}
