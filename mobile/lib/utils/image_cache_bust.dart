/// Cache-busting helper for character/NPC portrait images.
///
/// Root cause of "updated character image doesn't appear immediately":
/// `CachedNetworkImage` (via `flutter_cache_manager`) caches an image on
/// disk keyed by its exact URL string. Re-uploading a character's photo
/// from the Admin Panel is *expected* to get a brand-new Cloudinary URL
/// (their unsigned upload preset generates a fresh public_id per upload),
/// which alone would already bypass the cache — but that behavior depends
/// entirely on Cloudinary's account/preset configuration never changing to
/// something that reuses a public_id (e.g. filename-based, overwrite-on
/// uploads), and there's no way to guarantee that from this codebase. Fully
/// disabling caching isn't right either — every OTHER load of the same
/// unchanged image would then re-download it for no reason.
///
/// The fix: always append a version query parameter derived from the
/// character/challenge row's own `updated_at`, which the backend bumps on
/// every edit (see CharacterEntity.updated_at / ChallengeEntity.updated_at,
/// and AdminService.updateCharacter now calling invalidateCatalogCache() so
/// the API itself stops serving a stale cached row too). This makes the
/// full string handed to CachedNetworkImage change exactly when — and only
/// when — the underlying row was actually edited, which is precisely what
/// "cache normally, but always show the latest update" requires:
///   - Image unchanged -> same URL+version -> same cache key -> served from
///     disk cache instantly, no re-download.
///   - Image updated -> `updated_at` changed -> different cache key -> old
///     entry is never touched again, new bytes fetched and cached fresh.
String? versionedImageUrl(String? url, DateTime? version) {
  if (url == null || url.isEmpty) return url;
  if (version == null) return url;
  final v = version.millisecondsSinceEpoch;
  final separator = url.contains('?') ? '&' : '?';
  return '$url${separator}v=$v';
}
