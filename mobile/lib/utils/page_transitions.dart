import 'package:flutter/material.dart';

/// A single, shared "quick" page transition — a fast fade combined with a
/// subtle upward slide (12px), used in place of the platform-default push
/// (which on Android is a comparatively slow, heavy slide-from-right) for
/// primary in-app navigation (story details, profile, chat). Tuned to feel
/// snappy rather than decorative: 220ms with an easeOutCubic curve reads as
/// "immediate" without being an abrupt cut.
///
/// Usage: `Navigator.push(context, fastRoute(const ProfileScreen()));`
PageRouteBuilder<T> fastRoute<T>(Widget page) {
  return PageRouteBuilder<T>(
    pageBuilder: (_, __, ___) => page,
    transitionDuration: const Duration(milliseconds: 220),
    reverseTransitionDuration: const Duration(milliseconds: 180),
    transitionsBuilder: (_, animation, __, child) {
      final curved = CurvedAnimation(parent: animation, curve: Curves.easeOutCubic);
      return FadeTransition(
        opacity: curved,
        child: SlideTransition(
          position: Tween<Offset>(
            begin: const Offset(0, 0.02),
            end: Offset.zero,
          ).animate(curved),
          child: child,
        ),
      );
    },
  );
}
