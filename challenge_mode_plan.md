# Challenge Mode — Independence Plan

## 1. What the screenshots show

These are your own app's current Challenge mode (not Kavana — the branding, "Points X/4," and gavel-break failure screen are all Kirdaar's), which is useful: it means the target UX is already mostly right, and this is an architecture problem, not a design-from-zero problem. Reading through them:

- **Catalog card**: cover image, title, a running state line ("0 Points • 10 Msg left" or "-3 Points • 6 Msg left" for a challenge already in progress), and a button that reads ACCEPT (not started) or CONTINUE (in progress).
- **Chat entry**: an "About Challenge" card at the top of the conversation — a short mission paragraph, a cost-per-message badge, "Powered by AI." Shown once, at the start.
- **Running state**: a persistent "POINTS -2/4" header with a progress bar, visible above the chat at all times.
- **Per-message feedback**: player messages that hurt their case get a small red "-1 Point" pip inline on the bubble. Good/neutral messages get nothing or a positive pip.
- **Resolution**: a full-width red card appended in-line at the bottom of the conversation on failure — broken-gavel icon, "Challenge Failed," the losing condition spelled out ("You lose when you reach -5 points or have no messages left"), the final score, and two buttons — Go Home / Play Again.

Everything about this UX is sound. The problem, confirmed by tracing the actual code, is underneath it.

## 2. Current state — why "separate" isn't optional here

Challenge mode today isn't a second system — it's an `if` branch inside Story mode, at every layer:

- **Database**: challenges are rows in the `stories` table (`is_challenge: true`). Conversations are rows in the same `conversations` table. There is no `challenges` table.
- **Backend engine**: `orchestrator.service.ts` (1,782 lines) has `isChallenge` checks scattered through the single `processTurn()` method — different score parsing, different win/lose logic, a different prompt schema, all interleaved with the story-mode code path in the same function.
- **Admin Panel**: a second modal exists (`#challengeModal`), but it's a trimmed copy of the Story modal, still writing into the same `stories` table via the same entity.
- **Mobile**: `chat_screen.dart` is the single heaviest file in the app specifically because it's rendering two different experiences from one widget tree, branching on `isChallenge` in a dozen places.

Two more things worth knowing before I design the split:
- `content_type` and `is_challenge` are two separate flags meant to say the same thing, checked with `OR` logic everywhere. That's already a latent bug source (they can drift out of sync) and needs to not survive into the new schema.
- There are no seeded example challenges — every one that exists was created live via the Admin Panel. That matters for the migration question below.

## 3. Target architecture

### Database — two new, independent tables
- **`challenges`**: its own entity, not a variant of `StoryEntity`. Fields: `title`, `cover_url`, `objective` (the mission text — "Convince someone," "Prove your innocence," etc.), `objective_category` (optional tag for filtering/browsing — negotiation / escape / persuasion / mystery / trust), `opening_prompt`, `character` (single antagonist NPC, embedded — challenges don't need a multi-character roster), `cost_per_message`, `max_messages`, `win_score` (defaults to **3**, per your spec), `lose_score`, `scoring_instruction` (the rubric the AI scores against), `genres`/tags for catalog filtering. No `scenes`, no `triggers`, no `variables`, no `genre_config` — those are Story Engine concepts and challenges don't need a scene graph; they're single-arena, score-driven by design.
- **`challenge_conversations`**: its own table — `user_id`, `challenge_id`, `messages_remaining`, `score`, `result` (`active`/`win`/`lose`), `message_count`, timestamps. Not a repurposed `ConversationEntity`.

### Backend — a separate, smaller engine
- New `ChallengeEngineService` (own file, not a branch inside `orchestrator.service.ts`). Its `processTurn` is intentionally simpler than the Story Engine's: no scene graph, no trigger evaluation, no variable clamping — just build the prompt from `objective` + `scoring_instruction` + recent messages, call the LLM, parse `{reply, score_delta}`, clamp `score_delta` to [-1, 1] per your spec (correct/poor/neutral → +1/-1/0), update `score`, check `score >= win_score` / `score <= lose_score` / `messages_remaining <= 0`.
- New `ChallengeModule` with its own controller (`/challenges`, `/admin/challenges` moved off the shared `admin.service.ts` onto their own service) and its own WebSocket gateway namespace, separate from `chat.gateway.ts`.
- The only backend code I'd still share on purpose: the raw LLM API client wrapper and the Cloudinary upload helper. Those are infrastructure, not game logic — duplicating an HTTP client wrapper doesn't make the two engines any more independent, it just doubles maintenance for zero benefit. Everything that decides what happens in a turn is fully separate.

### Admin Panel — its own section, not a modal
- A dedicated top-level "Challenges" nav item (matching Stories' own nav item), with its own page and its own create/edit form bound to the new `challenges` table — not a modal sharing the Story creator's shell. Fields: the ones listed under Database above, nothing borrowed from the Story form that doesn't apply.

### Mobile — its own provider and screen
- New `ChallengeProvider` (separate from `ChatProvider`) — owns score, messages-remaining, result state; no `isStoryMode` branching inside it because it only ever handles one mode.
- New `challenge_chat_screen.dart` — its own layout built for this UX specifically (objective card, score meter, per-message pips, gavel-style resolution), not `chat_screen.dart` with `if (isChallenge)` sprinkled through it.
- `challenge_result_screen.dart` already exists as a standalone screen — keeps its role as-is.
- The catalog (`story_card.dart`, `catalog_screen.dart`) keeps the minimum unavoidable touchpoint: knowing whether a tapped card is a challenge, so it can route to `challenge_chat_screen.dart` instead of `chat_screen.dart`. That's a navigation fork, not shared game logic — it stays.

## 4. Scoring model (per your spec)

- Win score: **3** (down from the current default of 4/5).
- Per-message delta: **+1** good response, **-1** poor response, **0** neutral — clamped to that range server-side regardless of what the model proposes, same defensive pattern the current engine already uses for its wider [-3, 3] range.
- Lose condition stays configurable per challenge (`lose_score`, e.g. -5) or messages running out — both already proven UX in your screenshots.

## 5. The one decision I can't make for you: existing challenge data

You currently have live challenges (Tara, Naina, Gaitonde, Aanya, Anushka, the courtroom one, the "convince your dad" one) sitting in the `stories` table with real player conversations against them. Once `challenges` becomes its own table, those rows need a home. Three options, trade-offs below — I'll ask you directly rather than guess, since this is a data-loss-risk decision:

- **A. Migrate them**: a one-time script copies each `is_challenge:true` story row (and its conversations) into the new tables, preserving titles/content/player progress. Safest for content you've already tuned, but the old schema (multi-scene, variables, etc.) doesn't map 1:1 onto the new leaner schema, so some fields get dropped in the move (scenes, triggers — which the current Challenge form barely uses anyway per the audit).
- **B. Recreate fresh**: leave the old rows alone (they simply stop being reachable once the app points at the new table), and I rebuild a small starter set of challenges directly in the new format. Cleanest schema, but loses whatever hand-editing you've done on the current ones and any in-progress player scores on them.
- **C. Run both temporarily**: keep the old `is_challenge` rows live and readable for a transition window while new challenges go into the new table, cut over fully later. Safest for continuity, but is exactly the kind of dual-system complexity you said you want to avoid — I'd only recommend this if you're mid-way through something with real users on the old challenges right now.

## 6. Build order

1. Backend: `ChallengeEntity`, `ChallengeConversationEntity`, `ChallengeEngineService`, `ChallengeModule`, controller + gateway.
2. Migration script (once you pick A/B/C above).
3. Admin Panel: new Challenges section + form, wired to the new entity.
4. Mobile: `ChallengeProvider`, `challenge_chat_screen.dart`, catalog routing fork.
5. Retire the old `is_challenge` code paths from `orchestrator.service.ts`, `chat_screen.dart`, and the old `#challengeModal` once the new path is verified working end to end.
6. Verification pass (tsc, brace balance, a manual walkthrough of accept → chat → win and accept → chat → lose).

Step 5 is deliberately last — the old path keeps working for existing users until the new one is proven, rather than a risky simultaneous cutover.
