import '../models/story.dart';
import '../models/challenge.dart';

/// Central place for the Share feature's deep link scheme — every screen
/// that shares a Story or Challenge, and DeepLinkService (which parses
/// incoming links back into a screen), both go through here, so the two
/// sides can never drift out of sync with each other.
///
/// `kirdaar://story/<id>` / `kirdaar://challenge/<id>` — a custom URL
/// scheme rather than an HTTPS universal/app link, since those require a
/// real hosted domain serving verification files (assetlinks.json /
/// apple-app-site-association) that this project doesn't have set up yet.
/// This works today for "share to someone who already has Kirdaar
/// installed" with zero extra infrastructure, and the parsing logic here
/// is written path-first (scheme/host aside, it's just "story"/"challenge"
/// + an id) so switching to a real https://kirdaar.app/... domain later is
/// a one-line change, not a rewrite.
const String kDeepLinkScheme = 'kirdaar';

String storyDeepLink(String id) => '$kDeepLinkScheme://story/$id';

String challengeDeepLink(String id) => '$kDeepLinkScheme://challenge/$id';

String buildStoryShareText(Story story) {
  return 'Check out "${story.title}" on KIRDAAR — an interactive story where your choices shape what happens next.\n\n${storyDeepLink(story.id)}';
}

String buildChallengeShareText(Challenge challenge) {
  return 'Think you can handle this? "${challenge.title}" on KIRDAAR — ${challenge.objective}\n\n${challengeDeepLink(challenge.id)}';
}
