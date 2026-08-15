// Mirrors OrchestratorService.normalizeSpeakerName on the backend — this
// client-side parser is only used for the live-streaming preview (parsing
// the growing raw text turn-by-turn as it arrives) and as a fallback for
// history rows saved before the structured_content column existed, so it
// can see the model's raw "Aman says:" formatting slip before the backend's
// own normalization has had a chance to apply to that same buffer. Without
// this, the live preview would flash "Aman says:" for a moment even though
// the final saved message (parsed backend-side) is already clean.
final _reportingVerbs = <String>{
  'says', 'say', 'said', 'asks', 'ask', 'asked', 'replies', 'reply', 'replied',
  'shouts', 'shout', 'shouted', 'whispers', 'whisper', 'whispered',
  'exclaims', 'exclaim', 'exclaimed', 'adds', 'add', 'added',
  'continues', 'continue', 'continued', 'mutters', 'mutter', 'muttered',
  'responds', 'respond', 'responded', 'yells', 'yell', 'yelled',
  'snaps', 'snap', 'snapped', 'interrupts', 'interrupt', 'interrupted',
  'sighs', 'sigh', 'sighed', 'laughs', 'laugh', 'laughed',
};

String _normalizeSpeakerName(String rawName) {
  final trimmed = rawName.trim();
  final words = trimmed.split(RegExp(r'\s+'));
  if (words.length < 2) return trimmed;
  final lastWord = words.last.toLowerCase().replaceAll(RegExp(r'[.,!?]+$'), '');
  if (_reportingVerbs.contains(lastWord)) {
    final withoutVerb = words.sublist(0, words.length - 1).join(' ').trim();
    return withoutVerb.isNotEmpty ? withoutVerb : trimmed;
  }
  return trimmed;
}

class DialogueLine {
  final String character;
  final String text;

  const DialogueLine({required this.character, required this.text});

  factory DialogueLine.fromJson(Map<String, dynamic> json) {
    return DialogueLine(
      character: json['character'] ?? 'Unknown',
      text: json['text'] ?? '',
    );
  }
}

class StructuredStoryResponse {
  final String narration;
  final List<DialogueLine> dialogue;

  const StructuredStoryResponse({
    required this.narration,
    required this.dialogue,
  });

  factory StructuredStoryResponse.fromJson(Map<String, dynamic> json) {
    final dialogueList = json['dialogue'] as List<dynamic>? ?? [];
    return StructuredStoryResponse(
      narration: json['narration'] ?? '',
      dialogue: dialogueList.map((d) => DialogueLine.fromJson(d as Map<String, dynamic>)).toList(),
    );
  }

  bool get hasNarration => narration.trim().isNotEmpty;
  bool get hasDialogue => dialogue.isNotEmpty;
}

/// A tappable, pre-authored reply option surfaced above the input bar
/// (Kavana's "OPTION TO CHOOSE" pattern). Tapping one just sends its text
/// through the normal free-text path — the server resolves it back to the
/// authored choice via its own intent matching.
class StoryChoice {
  final String id;
  final String text;

  const StoryChoice({required this.id, required this.text});

  factory StoryChoice.fromJson(Map<String, dynamic> json) {
    return StoryChoice(
      id: (json['id'] ?? json['text'] ?? '').toString(),
      text: json['text'] ?? '',
    );
  }
}

/// One complete AI turn — narration + every character who spoke, grouped as
/// a single unit exactly like Kavana renders it (one card per turn, never
/// one bubble per character). Optionally carries a snapshot of the live
/// game-state (variables / challenge progress) so the HUD can be rendered
/// inline on the turn itself, not just in a separate sticky bar.
class StoryTurn {
  final String narration;
  final List<DialogueLine> dialogue;
  final Map<String, int>? variableSnapshot;
  final int? progressValue;
  final int? messagesRemaining;
  final List<StoryChoice> choices;
  final DateTime timestamp;

  const StoryTurn({
    required this.narration,
    required this.dialogue,
    this.variableSnapshot,
    this.progressValue,
    this.messagesRemaining,
    this.choices = const [],
    required this.timestamp,
  });

  bool get hasNarration => narration.trim().isNotEmpty;
  // Only challenge-mode progress renders inline now — story variables live
  // exclusively in the persistent top HUD bar (see story_message_bubble.dart).
  bool get hasHud => progressValue != null;

  factory StoryTurn.fromStructured(
    StructuredStoryResponse structured, {
    Map<String, int>? variableSnapshot,
    int? progressValue,
    int? messagesRemaining,
    List<StoryChoice> choices = const [],
  }) {
    return StoryTurn(
      narration: structured.narration,
      dialogue: structured.dialogue,
      variableSnapshot: variableSnapshot,
      progressValue: progressValue,
      messagesRemaining: messagesRemaining,
      choices: choices,
      timestamp: DateTime.now(),
    );
  }

  /// Best-effort parse of the new plain-text turn format ("*narration*" +
  /// `Name: "line"` per line) into a StoryTurn. Used for: (a) a live preview
  /// while a reply is still streaming in, since the backend now streams that
  /// exact plain text token-by-token, and (b) as a fallback when loading
  /// history rows saved before the `structured_content` column existed.
  factory StoryTurn.parseFromText(String text, {List<StoryChoice> choices = const []}) {
    var processedText = text;
    final starCount = '*'.allMatches(text).length;
    if (starCount % 2 != 0) {
      processedText = '$text*';
    }

    final narrationMatches = RegExp(r'\*([^*]+)\*').allMatches(processedText).map((m) => m.group(1)!.trim());
    final narration = narrationMatches.join(' ');
    final withoutNarration = processedText.replaceAll(RegExp(r'\*([^*]+)\*'), '').trim();

    final dialogue = <DialogueLine>[];
    // character (lowercased) -> index into `dialogue` of that speaker's
    // first line — a repeat appearance later in the same text gets merged
    // into that same block instead of becoming a second one. Mirrors the
    // server-side consolidation in orchestrator.service.ts's
    // consolidateAndBudget(); this path only runs for legacy rows saved
    // before structured_content existed (new rows already arrive
    // pre-consolidated), plus the live-streaming preview, so the same
    // "a character never speaks twice in one message" guarantee needs to
    // hold here too rather than relying solely on the backend.
    final blockIndexByCharacter = <String, int>{};
    // Tolerates an in-progress (not-yet-closed) quote so live streaming text
    // still renders its last, still-arriving line instead of hiding it.
    // Also tolerates a missing opening quote during token streaming by making it optional.
    final lineRegex = RegExp(r'^\s*([\p{L}][\p{L}0-9\x27 .-]{0,40}):\s*["“]?([^"”]*)["”]?\s*$', multiLine: true, unicode: true);
    for (final m in lineRegex.allMatches(withoutNarration)) {
      final name = _normalizeSpeakerName(m.group(1)?.trim() ?? '');
      final line = m.group(2)?.trim() ?? '';
      if (name.isEmpty) continue;
      final key = name.toLowerCase();
      final existingIndex = blockIndexByCharacter[key];
      if (existingIndex != null) {
        final existing = dialogue[existingIndex];
        dialogue[existingIndex] = DialogueLine(character: existing.character, text: '${existing.text} $line'.trim());
      } else {
        blockIndexByCharacter[key] = dialogue.length;
        dialogue.add(DialogueLine(character: name, text: line));
      }
    }

    return StoryTurn(
      narration: narration,
      dialogue: dialogue,
      choices: choices,
      timestamp: DateTime.now(),
    );
  }
}

/// Represents a single displayable item in the story feed: either a grouped
/// AI turn, or the player's own message. (Narration/dialogue are no longer
/// separate feed items — they live inside `aiTurn` now.)
// sceneMarker is a permanent divider inserted into the feed the moment a
// scene transition happens — unlike the transient toast banner (which fades
// after a few seconds and can be missed), this stays in the scroll history
// forever, so a player scrolling back can always see exactly where each
// scene began.
enum StoryMessageType { aiTurn, userMessage, sceneMarker }

class StoryMessageItem {
  final StoryMessageType type;
  final StoryTurn? turn;
  final String? userText;
  final DateTime timestamp;
  final int? scoreDelta;
  final String? sceneMarkerName;

  const StoryMessageItem({
    required this.type,
    this.turn,
    this.userText,
    required this.timestamp,
    this.scoreDelta,
    this.sceneMarkerName,
  });

  factory StoryMessageItem.aiTurn(StoryTurn turn) {
    return StoryMessageItem(
      type: StoryMessageType.aiTurn,
      turn: turn,
      timestamp: turn.timestamp,
    );
  }

  factory StoryMessageItem.user(String text, {int? scoreDelta}) {
    return StoryMessageItem(
      type: StoryMessageType.userMessage,
      userText: text,
      timestamp: DateTime.now(),
      scoreDelta: scoreDelta,
    );
  }

  factory StoryMessageItem.sceneMarker(String sceneName) {
    return StoryMessageItem(
      type: StoryMessageType.sceneMarker,
      sceneMarkerName: sceneName,
      timestamp: DateTime.now(),
    );
  }
}
