# Story Completion System — Design Plan

No code has been written for this yet, per your request. This is the design for review before implementation starts.

## The key finding: most of the plumbing already exists

The engine already has a deterministic trigger system (`checkTriggers` in `orchestrator.service.ts`) that runs after every turn, checks conditions against story variables, message count, and unlocked events, and dispatches actions. Right now it only knows two actions: `scene_transition` and `variable_update`. It already supports the condition types a completion system needs — `variable_gte`, `variable_lte`, `message_count_gte`, `event_unlocked` — because that's exactly what drives the scene transitions in Vanished Heiress, Ransom Line, etc. today.

`ConversationEntity` also already has `is_completed`, `result` ('active'/'win'/'lose'), `hidden_flags`, `timeline`, and `message_count` — built for challenge mode, but the shape is right for story mode too.

So this isn't a new engine. It's a third action type on a system that's already running, plus one new screen, plus a couple of schema fields.

## 1. Story lifecycle & states

Every conversation moves through: `not_started` → `active` → one of `completed_success` / `completed_failure` / `completed_neutral`. "Neutral" covers endings that are neither win nor lose — a romance that fizzles without a dramatic failure, a mystery that closes with an ambiguous truth.

`ConversationEntity.result` already stores this shape (`active`/`win`/`lose`) — it just needs its allowed values widened, and a new `ending_id` column so the client knows *which* specific ending (not just win/lose) to render.

## 2. Per-story completion rules (config, not code)

Add one new JSONB column to `StoryEntity`: `endings`. Schema:

```
endings: [{
  id: string,
  title: string,               // "The Truth Comes Out", "Ishaan Comes Home Safe"
  type: 'success' | 'failure' | 'neutral',
  narrative_summary: string,   // Hinglish closing text shown to the player
  condition: {
    type: 'variable_gte' | 'variable_lte' | 'flag_set' | 'message_count_gte',
    variable?: string, threshold?: number, flag?: string
  }
}]
```

This reuses the exact condition vocabulary the trigger system already speaks. A story can define as many endings as it wants — that's how "multiple/branching endings" falls out for free, no special-casing per genre.

Genre differences are just different `endings` configs:
- **Time-based** (a horror story that must resolve by "Day 45"): one ending with `condition: { type: 'message_count_gte', threshold: N }`, or a `days_elapsed` story variable the AI increments, checked the same way.
- **Goal-based** (romance: build the relationship): `condition: { type: 'variable_gte', variable: 'love', threshold: 85 }`.
- **Outcome-based** (crime thriller: solve or fail the case): two endings — success on `case_progress >= 90`, failure on `message_count_gte` with case_progress still low.

No genre-specific code anywhere. It's all data on the story row.

## 3. The trigger engine gets one new action type

In `checkTriggers`, add:

```ts
case 'complete_story': {
  const ending = (story.endings || []).find(e => e.id === trigger.action_value);
  if (ending) completedEnding = ending;
  break;
}
```

Same evaluation loop that already runs every turn, same place scene transitions happen. `processTurn` picks up `completedEnding`, sets `conversation.is_completed = true`, `conversation.result = ending.type`, `conversation.ending_id = ending.id`, and the existing `onEnd` payload (which already has `is_completed`/`result` fields wired to the client since Phase 3) carries it through unchanged.

## 4. Where the AI fits in

Two tiers, not one:

**Deterministic (primary):** the trigger check above. Reliable, testable, doesn't depend on the model noticing anything. This should be what actually ends most stories.

**AI-assisted (secondary, for judgment calls a number can't capture):** add one new optional field to the STATE JSON schema — `narrative_complete: { ending_id: string, reason: string }` — that the model can set when it judges the scene has organically reached a natural conclusion (e.g. the mystery's "reveal" scene has played out over several turns and the conversation has nowhere left to go). The server treats this as a *suggestion*, not an automatic trigger: it only honors it if a matching entry exists in the story's `endings` array, so the AI can't invent an ending state the story didn't define. This keeps the model from being the sole authority on when a story ends, while still letting it recognize "the story naturally wrapped up" in ways a pure threshold can miss.

The AI already gets fed the current scene, current variables, and story rules every turn — extending that block to also list "possible endings and their conditions" (a few lines, same pattern as the existing STORY VARIABLES block) lets it write toward a resolution instead of stalling forever, without it being in control of *when* the ending actually fires.

## 5. What changes on screen

A new `StoryCompleteScreen` (this already exists in spirit — `ChallengeResultScreen` does win/lose for challenges). Generalize it: title, the ending's narrative text, a success/failure/neutral visual treatment, and two actions — "Play Again" and "Back to Library." `chat_screen.dart` already has `justCompleted`/`completionResult` wired from Phase 3; it needs to navigate to the generalized screen and pass `ending_id` + `narrative_summary` instead of assuming win/lose.

## 6. The gap that has to be solved for "replay"

`conversations` has a unique index on `(user_id, story_id)` — one conversation per user per story, ever. As it stands, once a story completes, there's no way to start a fresh run of the same story; `join_conversation` would just reload the finished one.

Two options:
- **Archive-and-restart:** on replay, mark the completed conversation `status: 'archived'` and create a new row. Past playthroughs stay queryable (a "past runs" list becomes possible later almost for free).
- **Drop the unique constraint, add `is_active`:** multiple conversation rows per story, exactly one flagged active at a time.

I'd lean toward archive-and-restart — smaller migration, and it gives you playthrough history as a side effect.

## 7. Rollout scope if you approve this

1. Migration: `story.endings` JSONB column, `conversation.ending_id` column, widen `result` values, add `conversation.status = 'archived'` support.
2. `checkTriggers`: add `complete_story` action type (~15 lines).
3. Prompt: add the "possible endings" block + `narrative_complete` STATE field.
4. Gateway/provider: thread `ending_id` + narrative text through the existing `onEnd`/`ai_message_end` payload (fields already exist for is_completed/result, this is additive).
5. New `StoryCompleteScreen` (generalized from `ChallengeResultScreen`).
6. Replay flow: archive-and-restart on the "Play Again" action.
7. Author `endings` config for all 5 current stories.

Steps 2-4 touch the same files this session already modified extensively, so risk is low. Step 5 is new UI. Step 6 is the one genuinely new piece of infrastructure (multi-run-per-story).

This stays entirely inside the existing stack — Flutter, NestJS, TypeORM/Postgres, no new dependencies.
