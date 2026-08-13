import 'package:flutter/material.dart';
import '../models/story.dart';
import '../models/challenge.dart';
import '../services/api_service.dart';
import '../services/challenge_api_service.dart';
import '../theme/app_theme.dart';
import '../utils/page_transitions.dart';
import 'story_detail_screen.dart';
import 'challenge_detail_screen.dart';

/// Landing spot for a tapped share link (kirdaar://story/<id> or
/// kirdaar://challenge/<id>) — see DeepLinkService, which pushes this
/// screen with the parsed type+id. StoryDetailScreen/ChallengeDetailScreen
/// both take a fully-loaded model object rather than a bare id (same as
/// every other navigation path in the app), so this screen's only job is:
/// fetch that object by id, then hand off — or, if the id no longer
/// resolves to anything (the content was deleted, or the link was just
/// malformed), show a clean "not available" state instead of a raw error
/// or a silent crash. This is the "handle invalid/deleted links gracefully"
/// requirement.
class DeepLinkResolverScreen extends StatefulWidget {
  final String type; // 'story' | 'challenge'
  final String id;

  const DeepLinkResolverScreen({super.key, required this.type, required this.id});

  @override
  State<DeepLinkResolverScreen> createState() => _DeepLinkResolverScreenState();
}

class _DeepLinkResolverScreenState extends State<DeepLinkResolverScreen> {
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _resolve());
  }

  Future<void> _resolve() async {
    try {
      if (widget.type == 'challenge') {
        final Challenge challenge = await ChallengeApiService.getChallengeById(widget.id);
        if (!mounted) return;
        Navigator.pushReplacement(context, fastRoute(ChallengeDetailScreen(challenge: challenge)));
      } else {
        final Story story = await ApiService.getStoryDetail(widget.id);
        if (!mounted) return;
        Navigator.pushReplacement(context, fastRoute(StoryDetailScreen(story: story)));
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _failed = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.background,
      body: Center(
        child: _failed
            ? Padding(
                padding: const EdgeInsets.all(28),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      widget.type == 'challenge' ? Icons.gavel_rounded : Icons.auto_stories_rounded,
                      color: AppTheme.textFaint,
                      size: 40,
                    ),
                    const SizedBox(height: 14),
                    Text(
                      widget.type == 'challenge' ? 'Challenge not found' : 'Story not found',
                      style: const TextStyle(color: AppTheme.textHigh, fontSize: 16, fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 6),
                    const Text(
                      'This link may be broken, or the content has been removed.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: AppTheme.textMuted, fontSize: 13),
                    ),
                    const SizedBox(height: 20),
                    OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        side: const BorderSide(color: AppTheme.primary),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                      onPressed: () => Navigator.of(context).popUntil((route) => route.isFirst),
                      child: const Text('Go to Home', style: TextStyle(color: AppTheme.primary, fontWeight: FontWeight.w700)),
                    ),
                  ],
                ),
              )
            : const CircularProgressIndicator(color: AppTheme.primary),
      ),
    );
  }
}
