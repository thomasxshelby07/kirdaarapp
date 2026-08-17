import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../models/challenge.dart';
import '../providers/auth_provider.dart';
import '../services/challenge_api_service.dart';
import '../theme/app_theme.dart';
import '../widgets/challenge_card.dart';
import 'challenge_chat_screen.dart';
import 'challenge_detail_screen.dart';
import '../utils/page_transitions.dart';

// The catalog entry point for the new, independent Challenge Mode system —
// separate from the Story/legacy-Challenge catalog grid in
// catalog_screen.dart, reading from ChallengeApiService (the new
// `challenges` table), not CatalogProvider (which only ever serves
// `stories` rows, including legacy is_challenge ones).
class ChallengeModeCatalogScreen extends StatefulWidget {
  const ChallengeModeCatalogScreen({super.key});

  @override
  State<ChallengeModeCatalogScreen> createState() => _ChallengeModeCatalogScreenState();
}

class _ChallengeModeCatalogScreenState extends State<ChallengeModeCatalogScreen> {
  List<Challenge> _challenges = [];
  Map<String, Challenge> _activeState = {};
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final challenges = await ChallengeApiService.getChallenges();
      final auth = context.read<AuthProvider>();
      final token = await auth.getValidAccessToken();
      final active = token != null ? await ChallengeApiService.getActiveChallengeState(token) : <String, Challenge>{};
      if (!mounted) return;
      setState(() {
        _challenges = challenges;
        _activeState = active;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = 'Could not load challenges right now.';
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.background,
      appBar: AppBar(
        backgroundColor: AppTheme.background,
        elevation: 0,
        title: const Text('Challenge Mode', style: TextStyle(color: AppTheme.textHigh, fontSize: 17, fontWeight: FontWeight.w800)),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator(color: AppTheme.primary))
          : _error != null
              ? Center(child: Text(_error!, style: const TextStyle(color: AppTheme.textMuted)))
              : RefreshIndicator(
                  color: AppTheme.primary,
                  onRefresh: _load,
                  child: GridView.builder(
                    padding: const EdgeInsets.all(16),
                    gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: 2,
                      childAspectRatio: 0.70,
                      crossAxisSpacing: 12,
                      mainAxisSpacing: 12,
                    ),
                    itemCount: _challenges.length,
                    itemBuilder: (context, index) {
                      final base = _challenges[index];
                      final active = _activeState[base.id];
                      final challenge = active != null
                          ? base.copyWithActiveState(
                              challengeConversationId: active.challengeConversationId!,
                              currentScore: active.currentScore ?? 0,
                              currentMessagesRemaining: active.currentMessagesRemaining ?? base.maxMessages,
                              isCompleted: active.isCompleted,
                              result: active.result,
                            )
                          : base;
                      return ChallengeCard(challenge: challenge, onTap: () {
                        final inProgress = challenge.challengeConversationId != null && !challenge.isCompleted;
                        Navigator.push(
                          context,
                          fastRoute(inProgress ? ChallengeChatScreen(challenge: challenge) : ChallengeDetailScreen(challenge: challenge)),
                        ).then((_) {
                          _load();
                        });
                      });
                    },
                  ),
                ),
    );
  }
}
