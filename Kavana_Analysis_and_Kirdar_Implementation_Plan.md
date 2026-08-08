# Kavana Teardown & Kirdar Implementation Plan

**Scope:** analysis only, no code changed. Written after reading all 20 Kavana screenshots (Stories + Challenges) and the full Kirdar codebase (`backend/src`, `mobile/lib`, and both existing design docs — `AI_Roleplay_Chat_App_PRD.md` and `AI_Chat_Engine_Walkthrough.md`).

**One correction up front:** the project instructions say "keep Next.js" as part of the stack, but Kirdar's actual client is a Flutter mobile app (`mobile/`) talking to a NestJS backend (`backend/`) — there is no Next.js anywhere in the repo. I've treated Flutter + NestJS + PostgreSQL as the real stack to preserve, since that's what's actually built. Flag if that's wrong and there's a separate web client I haven't seen.

**The good news first:** Kirdar's backend (`orchestrator.service.ts`) is already far more sophisticated than it needs to be for what's broken. It already has scenes, triggers, consequences, per-character runtime state, rolling summarization, and — critically — it already asks the LLM for **multi-character structured dialogue** (`dialogue: [{character, text}]`) and already flattens that into **one stored message** per turn (`formatStructuredResponseForDisplay`). The "characters as separate chat participants" bug and the "not fast" problem are not backend/data-model problems. They're a client-rendering bug and a response-format bug, respectively. That materially changes the size of this project — this is a fix-and-extend job, not a rebuild.

---

## 1. How Kavana's chat actually works (from the screenshots)

### 1.1 Story mode — the message stream

Every Kavana screen is a single vertical chat feed, WhatsApp-style. There is exactly one AI-controlled lane and one player lane — never one lane per character. Look at the "Ghar" story screenshots: Maa, Lucky, Jassi, Gannu Chachu, and Preet Bua all speak in the same scene, and every one of them appears inside the **same grey card**, stacked as:

```
Maa (rote hue): "Jatin...Beta...teri behen abhi tak ghar nahi aayi!"
Gannu Chachu: "Subah se dhoondh rahe hain... uska phone bhi band aa raha hai."
Preet Bua: "Arre vo ladki jhali hai...raasta bhool gayi hogi."
*Tumhaara chota bhai Lucky, ladkhadata hua andar aata hai.*
```

There's no per-character avatar, no per-character bubble border, no separate "sender." It reads like a movie script: name, colon, quote — occasionally interleaved with a centered/italic narration line for stage direction. One card = one AI turn, however many characters speak in it.

Above that card, nearly every turn also carries a small compact HUD line:

```
📅 Days Left: 60/60
🔍 Finding my Sister: 0/100
```

This isn't a one-time header — it's re-rendered at the top of *every single AI turn card* through the whole "Ghar" screenplay, so the player's state is always visible without scrolling up. Other stories use the same pattern with different labels: `❤️ Love: X/100` + `⚔️ Rivalry: Y/100` ("I Love My Enemy"), `❤️ Her Trust: X/100` + `🗓️ Day: Y/50` ("My College Crush", "New Girl In College"), `🔍 Evidence: X/100` ("Me Hun Paapi"). It's always framed as a live scoreboard glued to the story, not a separate screen.

The player's own messages are a right-aligned blue bubble with a read-receipt checkmark, no name label needed since there's only one player.

At the very top, before any chat happens, there's a static "About Story" card: 2–3 cover thumbnails in a strip, a one-line hook, and a coin-cost pill ("9/message"). That's shown once, then the actual opening narration/dialogue starts as the first turn in the same feed.

### 1.2 Challenge mode

Structurally identical chat feed, but the HUD is replaced by a points meter (`Points -3/4`) and the character has a clear adversarial framing. Points deltas are attached directly to the *player's* message as a small red/green chip (`-1 Point`), which is exactly the mechanic already in `chat_bubble.dart` and `story_message_bubble.dart` today (`scoreDelta` badge) — this part of Kirdar is already right.

Before the chat opens, there's a distinct pre-chat screen ("Naina - Isse strategy churani h."): full-bleed character photo, "Your mission" card with a one-line objective, a Points/Messages stat pair, and a single "START CHALLENGE" button. Kirdar already has this almost exactly — `mission_briefing_screen.dart` is structurally the same screen. What's missing on the Kirdar side is what happens *after* the challenge ends (see §3.4).

The catalog view for challenges shows a grid of character portraits with "0 Points • 10 Msg left" and an "ACCEPT" button — again, close to what `catalog_screen.dart` + `mission_briefing_screen.dart` already do.

### 1.3 Why it feels instant

Nothing in the screenshots proves this directly, but the behavioral signature is telling: text visibly builds character-by-character/word-by-word from the very first character of the reply, including inside the narration line, and the HUD numbers update the moment the message finishes — not before, not with a visible "parsing" delay. That's only possible if what's being streamed to the client **is** the display text, with no client-side or server-side step that has to wait for the full response before showing anything. Any bookkeeping (score deltas, relationship points) is either handled by a cheap side-channel/heuristic, or appended *after* the human-readable text rather than wrapping the whole reply in a blocking JSON envelope. Section 3.1 shows this is exactly where Kirdar currently loses all its speed.

---

## 2. Kirdar today: what's actually wrong, file by file

### 2.1 The "characters as separate participants" bug is 100% client-side

The backend is already doing the right thing. `orchestrator.service.ts` prompts the LLM for:

```json
{
  "narration": "...",
  "dialogue": [
    {"character": "Rahul", "text": "..."},
    {"character": "Ananya", "text": "..."}
  ],
  "storySuggestions": { ... }
}
```

...and `formatStructuredResponseForDisplay()` (line ~1139) already collapses that into **one string, one DB row** per turn:

```
*narration*

**Rahul:** "..."

**Ananya:** "..."
```

One `messages` row, `role = 'assistant'`. This is correct and exactly matches what Kavana's screenshots show being stored conceptually. The problem is entirely in how the Flutter client *displays* that one turn.

`chat_provider.dart` (`_addStoryItemsFromMessage`, and the live path in `onAIMessageEnd`) explodes the structured response into **N separate `StoryMessageItem`s** — one for narration, one per dialogue line. `story_message_bubble.dart`'s `_buildDialogue()` then renders each of those items as its own row: circular avatar, character-colored border, name label above a bordered speech bubble. Visually, that's indistinguishable from a multi-person group chat — which is exactly the complaint. The fix is not "stop treating characters as separate users" in the data layer (they already aren't); it's "stop giving each dialogue line its own avatar-and-bubble treatment in the widget layer" and instead render one turn = one unbordered card containing narration + all name-prefixed lines stacked as script text, per §3.2.

### 2.2 The "not fast" problem: JSON streaming silently swallows the stream

This is the more serious bug, in `orchestrator.service.ts`, `processTurn()`, the `streamLLMResponse` chunk handler (~line 243):

```ts
rawResponse = await this.streamLLMResponse(prompt, (chunk) => {
  streamBuffer += chunk;
  if (!jsonStarted && !streamBuffer.includes('{')) {
    onChunk(chunk);              // <-- only path that ever reaches the client mid-stream
  } else if (!jsonStarted && streamBuffer.includes('{')) {
    jsonStarted = true;
    const jsonIdx = streamBuffer.indexOf('{');
    const preJson = streamBuffer.substring(0, jsonIdx);
    if (preJson && !preJson.includes('[SCORE_DELTA:')) onChunk(preJson);
  }
});
```

Both LLM calls (`callOpenRouterStreaming`, `callOpenAIStreaming`) request `response_format: { type: 'json_object' }`. That forces the model's very first emitted token to be `{`. The moment the first chunk arrives, `streamBuffer.includes('{')` is already true, so `onChunk` is only ever called once, with an empty (or near-empty) `preJson`. Every token after that is accumulated into `streamBuffer` and never forwarded — `onChunk` is simply not called again for the rest of the response.

Net effect: `ai_message_chunk` fires once with nothing useful in it, the Flutter typing indicator sits on its dot animation (or an empty `currentStreamingText`) for the *entire* LLM generation time, and the whole turn — narration, every character's line, HUD updates — pops in all at once when `ai_message_end` finally arrives. There is no bug in the transport (WebSocket streaming is wired correctly end-to-end: gateway → chunk events → provider chunk events → `chat_provider.dart` appends to `_currentStreamingText`). The bug is that the payload contract (strict JSON) is fundamentally incompatible with incremental display, so the pipe is open but nothing flows through it until the very end. This alone plausibly explains most of the "Kavana feels instant, ours doesn't" gap — Kavana's underlying reply text is very likely *not* JSON-wrapped for exactly this reason.

Two smaller amplifiers on top of this:
- No caching of the static per-story prompt prefix (character personas, hard rules, output schema) — `storyRepo.findOne` + `characterRepo.find` run on every single turn, and the ~40–60 lines of static persona/rules text gets re-sent to the LLM provider every turn with no prompt-caching hookup, which most providers can otherwise discount for both latency and cost.
- No queue (BullMQ/Redis), despite being called out as "non-negotiable at scale" in the PRD (§9) — `chat.gateway.ts` calls `orchestratorService.processTurn()` directly off the socket handler. Irrelevant to single-user perceived speed right now, but worth flagging since it's explicitly in your own PRD and not yet built.

### 2.3 Smaller gaps vs. the Kavana screenshots

- **No branching-choice chips.** The engine already resolves authored choices server-side (`runIntentEngine`, scene `choices[]`), but nothing in `chat_screen.dart` surfaces them to the player as tappable chips — Kavana's "OPTION TO CHOOSE" pattern (seen in the "Ghar" screenshots) has no equivalent today; the player can only free-type.
- **No per-turn HUD snapshot.** Kirdar shows variables/progress in a *sticky top bar* only (`_buildVariableBar`, `_buildChallengeProgressBar`), updated globally. Kavana re-renders the state line inside every turn card. The data already exists per-turn in the `ai_message_end` payload (`updated_variables`, `progress_value`, `messages_remaining`) — it's just not being attached to the turn item that gets rendered.
- **No challenge win/lose screen.** `conversation.is_completed` / `conversation.result` ('win'/'lose') are tracked server-side, but the only client-side reaction is a generic error string ("This story has concluded...") once `messages_remaining` hits 0. Kavana's flow implies a clear resolution moment; Kirdar currently just goes silent.
- **Fragile history reconstruction.** On reload, `_addStoryItemsFromMessage` regex-parses the stored `**Name:** "text"` string back into structured items. It works today because the display formatter is consistent, but it's a lossy round-trip (e.g. it can't distinguish "Character" as a literal fallback name from a real unnamed line) and will break the moment formatting is touched. This should be a stored structured column, not a re-parsed string.

---

## 3. The redesign

### 3.1 Fix the response contract so streaming is real (highest priority)

Replace the strict-JSON envelope with a **plain-text-first, delimiter-segmented format** that keeps the parts that need to arrive in order for the reader, and pushes the machine-readable bookkeeping to the very end, outside anything that has to be parsed before display:

```
*narration text, if any*

Rahul: "first line of dialogue"
Ananya: "second line of dialogue"
§§STATE§§{"memories":["..."],"variable_updates":{"trust":2},"scene_transition":null}§§END§§
```

Orchestrator-side change to the chunk handler: forward every chunk to `onChunk` as it arrives **until** the `§§STATE§§` marker is seen in the accumulated buffer; buffer and withhold only what comes after that marker, then parse it once the full response lands (mirrors what you already do for `[SCORE_DELTA: ...]` in challenge mode today — this generalizes that exact trick to the whole structured payload instead of just the score tag). This is a small, contained change: same two provider call sites, same `onChunk`/`onStart`/`onEnd` shape, no new dependency, no schema migration required for it to work. The narration + all character lines start appearing on the client within the first token instead of after the full generation — this is the single highest-leverage change in this whole plan for matching Kavana's "instant" feel.

Secondary latency work, roughly in priority order: cache the static per-story prompt prefix (persona/rules/output-schema block, which only changes when the story template changes) in-process with a TTL or in Redis, instead of rebuilding it from three DB round-trips every turn; check whether your LLM provider supports prompt/prefix caching and enable it for that same static block; and treat the BullMQ/Redis queue from your own PRD as the next milestone once you're past single-device testing, since it's a scale/resilience item rather than a perceived-speed one at current volume.

### 3.2 Fix the message rendering so one turn = one card

Data model stays the same shape (`narration` + `dialogue[]` per turn) — this only touches `mobile/lib`.

- Introduce a `StoryTurn` model that wraps the narration string + full `List<DialogueLine>` for one AI turn (or one `ai_message_end` event / one history row), instead of flattening into independent `StoryMessageItem`s at ingestion time. Keep `StoryMessageItem` only for the player's own message (that one genuinely is a distinct, right-aligned bubble, matching Kavana).
- Replace `_buildDialogue()`'s per-line avatar/bordered-bubble treatment with a single `StoryTurnCard` widget: centered italic narration at the top (reuse the existing `_buildNarration` styling, it's already correct and matches Kavana's cinematic look), then each dialogue line rendered as `**Name**` (bold, small caps or accent-colored per character — keep the existing `_colorForCharacter` hashing for name-color variety, that part is good) immediately followed by `"quoted text"` in plain weight, stacked with tight vertical spacing inside one shared card background — no per-line border, no per-line avatar circle.
- Update `chat_provider.dart`: on `onAIMessageEnd`, build one `StoryTurn` from `structured_response` and append it as a single list item; on history load, do the same per history row instead of the current regex explosion (see §3.4 for why this also needs a schema change).
- Update `_computeItemCount` / `_buildListItem` in `chat_screen.dart` to iterate turns instead of exploded items — this shrinks the list rather than growing it, so scroll performance improves slightly as a side effect.

### 3.3 Add the per-turn HUD strip

Since `ai_message_end` already carries `updated_variables`, `progress_value`, and `messages_remaining` for that specific turn, attach a lightweight snapshot (`Map<String,int>` + `progressValue` + `messagesRemaining`) to the `StoryTurn` object at construction time and render a compact single-line pill row (reuse the icon+label+value styling already in `_buildVariableBar`/`_buildChallengeProgressBar`, just condensed to fit inline) at the top of `StoryTurnCard`. Keep the sticky top bar too — Kavana doesn't strictly need it since the HUD is inline, but it doesn't hurt and gives you a persistent glance-target while scrolled mid-conversation.

### 3.4 Store structured content, stop regex-parsing history

Add `messages.structured_content JSONB NULL` (TypeORM migration on `MessageEntity`), populated with the same `{narration, dialogue}` object already produced by `parseStructuredResponse` — write it alongside the existing `content` text column when saving the assistant message in `processTurn`. Keep `content` as-is (it's still needed as the plain-text turn representation fed back into `RECENT HISTORY` on later prompts). On `join_conversation`, include `structured_content` in the emitted `history` array; on the Flutter side, build `StoryTurn` directly from that column when present, falling back to the regex parser only for old rows saved before this migration. This removes the fragile round-trip described in §2.3 without touching anything about how prompts are built.

### 3.5 Surface authored choices as reply chips

Backend: in `triggerAITurn`'s `onEnd` (chat.gateway.ts), include `available_choices: currentSceneData?.choices ?? []` in the `ai_message_end` payload (the data's already computed server-side in `getCurrentSceneData`/`buildContext`, just not sent to the client today). Frontend: new `ChoiceChipsBar` widget rendered above `_buildBottomBar` whenever the latest turn carries choices; tapping a chip calls the existing `chat.sendMessage(choice.text)` path unchanged — no new socket event needed, since `runIntentEngine`'s similarity match already resolves it back to the authored choice server-side.

### 3.6 Challenge resolution screen

Add a `ChallengeResultScreen` (win/lose variants, reusing the visual language already established in `mission_briefing_screen.dart`) that `chat_screen.dart` navigates to when `ai_message_end`'s `progress_value`/`messages_remaining` indicates `is_completed` (the backend already computes and could include `is_completed` + `result` directly in the `ai_message_end` payload — currently it computes both but only returns `progressValue`/`messagesRemaining` to the gateway; add the two missing fields to `TurnResult` and the gateway payload). Screen shows the final score, a one-line verdict tied to `story.scoring_instruction`'s spirit, and two actions: replay (new conversation) or back to catalog.

---

## 4. What stays exactly as-is

Flutter, NestJS, TypeORM, PostgreSQL, Socket.IO — unchanged. No new services, no new infra dependency for the core fix (§3.1–3.2 are the two things that actually resolve your two stated complaints, and neither needs anything beyond editing existing files). Redis/BullMQ remains a good idea per your own PRD but is scoped as a later scale milestone, not part of this fix. The scene/trigger/consequence/variable/summarization engine in `orchestrator.service.ts` is already well beyond what the Kavana screenshots demonstrate needing — nothing there needs to change for this plan.

---

## 5. Suggested build order

1. **Streaming contract fix** (§3.1) — backend only, one file, immediately testable by watching whether text now appears token-by-token in the existing UI even before any Flutter changes.
2. **Turn-card rendering fix** (§3.2) — Flutter only, directly resolves the "characters as separate participants" complaint.
3. **Structured-content column** (§3.4) — small migration + one write path change, unblocks a cleaner §3.2 and removes the regex fragility.
4. **Per-turn HUD** (§3.3) and **choice chips** (§3.5) — additive UI/payload work, no risk to the above.
5. **Challenge result screen** (§3.6) — closes the loop on challenges, independent of the rest.

Each step is independently testable and shippable — you don't need to do all five before you can see/feel a difference; step 1 alone should be a dramatic, immediately-visible change in how "fast" the app feels.
