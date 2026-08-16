import 'dart:async';
import 'package:flutter/material.dart';
import 'package:app_links/app_links.dart';
import '../screens/deep_link_resolver_screen.dart';
import '../utils/share_links.dart';

/// Listens for kirdaar://story/<id> and kirdaar://challenge/<id> links
/// (see utils/share_links.dart for the scheme) and routes them to
/// DeepLinkResolverScreen, which fetches the real content and opens the
/// right detail screen — or a friendly "not found" state if the id no
/// longer resolves to anything.
///
/// Covers both ways a link can arrive:
///   - Cold start: the app wasn't running, the OS launched it because the
///     user tapped a kirdaar:// link. getInitialLink() surfaces that.
///   - Already running (foreground or resumed from background): a link
///     tapped while Kirdaar is already open/backgrounded. uriLinkStream
///     surfaces that.
/// Both paths funnel through the same _handleUri, so "sharing works
/// correctly after reopening the app" holds for every app state, not just
/// whichever one happened to be tested.
class DeepLinkService {
  DeepLinkService._();
  static final DeepLinkService instance = DeepLinkService._();
  static GlobalKey<NavigatorState>? get navigatorKey => instance._navigatorKey;

  final AppLinks _appLinks = AppLinks();
  StreamSubscription<Uri>? _sub;
  GlobalKey<NavigatorState>? _navigatorKey;

  Future<void> init(GlobalKey<NavigatorState> navigatorKey) async {
    _navigatorKey = navigatorKey;

    // Cold start — app was launched fresh via a tapped link.
    try {
      final initialUri = await _appLinks.getInitialLink();
      if (initialUri != null) await _handleUri(initialUri);
    } catch (_) {
      // Best-effort — a malformed or unreadable initial link should never
      // block normal app startup.
    }

    // Already running — link tapped while Kirdaar is open or backgrounded.
    _sub = _appLinks.uriLinkStream.listen(
      (uri) => _handleUri(uri),
      onError: (_) {},
    );
  }

  void dispose() {
    _sub?.cancel();
  }

  Future<void> _handleUri(Uri uri) async {
    if (uri.scheme != kDeepLinkScheme) return;

    // kirdaar://story/<id>  -> host='story',    pathSegments=['<id>']
    // kirdaar://challenge/<id> -> host='challenge', pathSegments=['<id>']
    final type = uri.host;
    if (type != 'story' && type != 'challenge') return;
    if (uri.pathSegments.isEmpty) return;
    final id = uri.pathSegments.first;
    if (id.isEmpty) return;

    // The navigator may not be mounted yet in the first instant after a
    // true cold start (Flutter engine warming up while the OS already
    // delivered the link) — wait briefly rather than silently dropping it.
    NavigatorState? nav = _navigatorKey?.currentState;
    var attempts = 0;
    while (nav == null && attempts < 20) {
      await Future.delayed(const Duration(milliseconds: 100));
      nav = _navigatorKey?.currentState;
      attempts++;
    }
    if (nav == null) return;

    nav.push(
      MaterialPageRoute(builder: (_) => DeepLinkResolverScreen(type: type, id: id)),
    );
  }
}
