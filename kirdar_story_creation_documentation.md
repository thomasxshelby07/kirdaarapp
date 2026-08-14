# Kirdaar — Story Creation Documentation (Story Mode)

This document describes **every field** in the Admin Panel's Story Creation form and **every rule** the Story Engine actually enforces, so a story generated from this document alone is production-ready and works correctly the first time — including the completion system, which is the part most likely to go wrong without care.

**How to use this document:** give it to any AI along with a short brief (genre, premise, target length) and say: *"Generate a complete story by following this documentation and provide values for every field in the Story Creation form."* The AI should return values for every field in Part A, in the same order, with all player-facing content in natural Hinglish, ready to copy-paste directly into the Admin Panel — no code changes needed.

**Keeping this in sync:** this document is structured tab-by-tab to exactly match the Admin Panel's Story Creation form. If the form ever gains, removes, or renames a field, update the matching row here in the same pass — Part A's table headers use the exact same labels as the form so the two never drift apart silently. The live copy of this document is also viewable directly inside the Admin Panel under **📖 Story Guide**.

---

# PART A — Field Reference

## A.1 How the Story Engine actually works (read this first)

A story is built from five pieces that all work together:

**Variables** are numeric stats (trust, danger, evidence, sanity, whatever the story needs) that move up or down as the player chats. The AI judges most of these moves turn by turn, guided by your Story Rules text.

**Scenes** are named beats in the story (e.g. "The Hire", "First Clue", "The Confrontation"). The player is always "in" exactly one scene. One or more scenes can be flagged as an **ending scene** — reaching one closes the story out.

**Triggers** are deterministic (not AI-judged) rules: "when this condition is true, do this action." The two actions are moving the player to a new scene, or nudging a variable. Triggers are what actually fire a story's ending.

**Characters** are the NPCs — their persona, how they speak, what they want, and hard rules they must never break.

**The Engine itself** enforces some things automatically, regardless of what you configure — see Part B.2 for the full list. You don't need to author any of this; it's baked in. Your job is the story-specific content: world, characters, variables, scenes, and completion conditions.

**Scenes are live, not decorative.** Every turn, the engine injects the player's current scene's name, objective, and location directly into the LLM prompt (a `CURRENT SCENE` / `SCENE OBJECTIVE` / `SCENE LOCATION` block), and a scene's `active_character_ids` and `relevant_world_keys` actually filter which characters and world-state facts are included in that prompt — so scenes genuinely shape what the AI knows and does each turn, not just a label in the database. Scene transitions happen through two independent paths that both feed the same state: the AI can suggest a `scene_transition` when it judges the moment right, and the deterministic trigger system (Part B.4) can force one when a condition is met — either way, the player sees the scene name in the chat header and a short "— Scene: X —" divider the moment it changes, plus the scene's objective in a small strip below the header ("🎯 ...") for as long as they're in it.

**Active vs. Completed is always visible.** Once a conversation reaches an `is_ending` scene, the chat screen shows a persistent "Story Completed" banner (with a Restart Story action) for as long as that story stays open — including if the player leaves and reopens it later. There's exactly one conversation per player per story, so "Restart Story" is how a player plays the same story again: it deletes their existing playthrough and starts a genuinely fresh one (scene 1, initial variable values, full message budget), rather than trying to keep multiple parallel playthroughs of the same story.

## A.2 Basic Info tab

| Field | Required | What it's for | Guidance |
|---|---|---|---|
| Title | Yes | Story name shown everywhere | Short, evocative |
| Genres | No | Comma-separated tags for catalog filtering | e.g. `Crime, Thriller` |
| Featured Image / Story Card Image / Continue Story Image | No | Cover art at 3 aspect ratios (landscape, vertical, square) | Leave blank if no art yet — fallbacks exist. **The square image is what the in-chat header uses**, so upload it when possible |
| Story Gallery Images | No | Carousel on the story intro screen | Optional |
| About / Pitch | Recommended | 2-3 sentence hook shown on the catalog card | Written for the player — sell the premise |
| World & Setting Description | Recommended | Injected into every single LLM call | Load-bearing — time period, place, atmosphere, world rules the AI must respect all story long |
| Player Role Name | No | What the player's character is called in-story | Falls back to the player's real username if blank — usually best left blank |
| Player Role Description | Recommended | One line describing who the player is | e.g. "Private Investigator, hired on a hunch" |
| Mission / Primary Goal | Recommended | The player's headline objective, shown in the intro | See Part B.9 for how this should relate to scene objectives |

## A.3 Engine Config tab

| Field | Required | What it's for | Guidance |
|---|---|---|---|
| System Prompt Override | No | Replaces the entire default AI persona instruction | Leave blank almost always |
| Opening Narrator Prompt | Yes | The story's actual first message (turn 1) | Short italic narration + opening dialogue, Hinglish, ending on a hook |
| Initial Context | Recommended | Background facts the AI knows from turn 1 | The "case file" behind the opening |
| Story Rules | Yes | One rule per line — hard constraints for THIS story | See Part B.1 — focus on story-specific content, not formatting (the engine already handles formatting) |
| Formatting Rules | No | Extra formatting instructions | Almost never needed |
| Fast Forward Rules | Recommended | How the AI should advance time on Fast Forward | 1-2 sentences on what kind of beat to jump to |
| Hint Rules | Recommended | Guides the Hint button | See Part B.8 |
| Play Guide Text | Recommended | Tips shown before the player starts | 1-2 sentences of practical advice |
| Initial World State | No | JSON key/value pairs for `relevant_world_keys` | Only needed if scenes reference world facts like weather |
| Genre Config (JSON) | Recommended | `{"max_delta_per_turn": 10, "pacing": "slow_burn", "tone_guardrails": [...]}` | See Part B.3 — `8-12` is fine for almost every story regardless of variable scale |

## A.4 Variables tab

Each variable: `name`, `label`, `initial_value`, `min`, `max`, `display`, and **Update Hint** (`update_hint`) — a free-text rule describing what makes this specific variable rise AND what makes it fall, injected directly next to it in the live prompt. Full authoring rules in **Part B.3**.

## A.5 Scenes tab

Each scene contains:
- `id`: Unique identifier (e.g. `scene_start`, `scene_middle`).
- `name`: Display name shown in the chat header (e.g. `Pehla Kadam`).
- `description`: Internal context for the scene.
- `objective`: LLM-facing scene goal (e.g. "Player must find the police insignia").
- `location`: In-game setting location (e.g. "Shimla Police Station").
- `relevant_world_keys`: World state variables referenced in this scene.
- `active_character_ids`: IDs of characters present in this scene.
- **🏁 Mark as Ending Scene**: Set to true if reaching this scene completes/ends the story.
- **Authored Choices (Options)**: Pre-written actions/branching choices. Each choice has:
  * `id`: Unique identifier for the choice (e.g., `trust_rathore`).
  * `text`: The Hinglish action/dialogue text shown to the player (e.g., *"Rathore ko bharosa dilao"*).
  * `stat_effects`: JSON object describing how choosing this option updates variables (e.g., `{"bharosa": 5}`).
  * `leads_to_scene_id`: Scene ID to transition to if chosen (leave empty if it doesn't change the scene).

Full authoring rules in **Part B.5** and **Part B.8**.

## A.6 Triggers tab — completion rules

Each trigger: `id`, `priority`, one or more AND'd conditions (condition type + variable/event + threshold), action type, action value, action delta, fire-once. Full authoring rules in **Part B.4**.

## A.7 Economy & Scoring tab

| Field | Required | Guidance |
|---|---|---|
| Cost Per Message | Yes | `9` is the current standard |
| Max Messages per Session | Yes | Hard ceiling / coin cap — `200` is standard. Not the same as pacing |
| Min Messages Before Ending | Recommended | Hard engine floor — see Part B.4. Set 40-60 for a full-length story |
| Target Message Count | Recommended | Soft AI pacing guidance — see Part B.4. Set 60-100 |
| Win Threshold / Lose Threshold | Challenge mode only | Ignore for Story Mode |
| Progress Metric Label | No | Only relevant if you use `display: true` variables |
| Context Token Budget / Recent Messages K / Summarization Turn Ceiling | No | Leave at defaults (4000 / 8 / 25) |
| Scoring Instruction | Challenge mode only | Ignore for Story Mode |

## A.8 Feature Flags tab

Hint Button, Fast Forward, Suggested Replies, and L4 Character Memories all default to Enabled — leave them that way unless the story specifically shouldn't have one (e.g. hints would spoil a mystery).

## A.9 Characters (separate modal, one per NPC)

| Field | Required | Guidance |
|---|---|---|
| Name | Yes | In-story name |
| Type | Yes | `npc` for almost everyone |
| Role (Character) / Role (User) | Recommended | Short labels, e.g. "Police Inspector" / "Private Investigator" |
| Primary? | Yes | Exactly one character per story should be Primary |
| Persona Prompt | Yes | The real substance — see Part B.6 |
| Speaking Style | Recommended | Voice and tone only, e.g. "Curt, procedural, dry humor when he warms up" |
| Relationship to Player | Recommended | Starting dynamic |
| Character Goals | Recommended | One per line — what this NPC autonomously wants |
| Character Memories | Recommended | One per line — backstory the character already knows; wired directly into the live prompt |
| Hard Rules | Recommended | One per line — things this character must never do |
| Avatar URL | No | Character portrait (shown in message bubbles/character lists — **not** the chat header, which uses the story's square cover) |

## A.10 Checklist before pasting into the Admin Panel

- [ ] Every variable is scaled 0-100
- [ ] Every variable has an `update_hint` describing what raises it AND what lowers it
- [ ] At least one scene is flagged `is_ending: true`; multiple endings encouraged
- [ ] Every ending-scene trigger has 2+ AND'd conditions mixing a progress variable with a risk variable
- [ ] Priorities are set so a "loss" outranks a "win" if both could fire the same turn
- [ ] Min Messages Before Ending (40-60) and Target Message Count (60-100) are both set
- [ ] Story Rules includes the slow-burn pacing rule (Part B.1)
- [ ] Story Rules include explicit loop prevention constraints (never repeat clue discovery dialogues)
- [ ] Story Rules include active steering guidelines (NPCs pivot topic/introduce events if player stalls)
- [ ] World Description, Opening Narrator Prompt, and Mission Goal are all filled in
- [ ] Every character has a detailed Persona Prompt and at least one Hard Rule
- [ ] All player-facing text is natural Hinglish, not Devanagari, not full English sentences

## A.11 Prompt template — send this whole document to an AI with:

> "Using the Story Creation Documentation above, generate a complete production-ready story for Kirdaar. Genre: [your genre]. Premise: [your one-paragraph idea]. Target length: 60-100 messages. Follow every rule in Part B. Provide a value for every field listed in Part A, in the same order, with all content in natural Hinglish (Hindi in Roman script), ready for me to copy directly into the Admin Panel form."

---

# PART B — Rules the AI must follow when generating a story

This part is the actual rulebook. It exists because the Story Engine enforces real behavior at runtime — an AI generating story content that ignores these rules will produce a story that reads wrong, paces wrong, or breaks the completion system.

## B.1 Story Writing Rules

- **Language:** every piece of player-facing text — About, World Description, Opening Narrator Prompt, Initial Context, Mission Goal, scene descriptions/objectives, character personas and dialogue examples, Hint Rules, Play Guide Text — must be natural conversational Hinglish (Hindi in Roman script). Never Devanagari. Never a full English sentence. Technical/code-facing values (variable `name`, scene `id`, trigger config, field keys) stay in English/snake_case since those aren't shown to players.
- **Tone:** premium and cinematic, but chat-paced — this is a chat app, not a novel. Write narrative material with the same economy the engine enforces on live dialogue (see B.2): vivid but brief.
- **The four load-bearing fields:** every story needs a hook (About), a world (World Description), a why-now (Initial Context / Opening Narrator Prompt), and a want (Mission Goal). If any of these is generic or missing, the story feels flat no matter how good the scenes are.
- **Always include this pacing rule** in Story Rules, adapted to the story's own variable names: *"This is a slow-burn narrative. Do not let [progress variable] approach its threshold for [finale scene] until the player has done real, specific investigative/relational work across many turns — reward genuine engagement, not just message count."*
- **Loop Prevention (Loops Rokna):** Add a rule in Story Rules: *"Once a clue or fact is revealed (e.g., badge found, diary read), the character must never repeat the discovery dialogue. Build upon it, introduce new details, or change the topic to push the conversation forward."*
- **Active Steering & Pivot (Aage Badhna):** Add a rule in Story Rules: *"If the player is stuck or repeating their choices, NPCs must actively prompt the player with a new question, change the location, or trigger an external event (noise, entry, call) to break the loop and force the story forward."*

## B.2 Engine Rules (already enforced — do not re-author these)

The engine does the following automatically, on every story, with no configuration needed:

- Each character speaks **at most once per turn** (twice only in a rare, genuinely fast back-and-forth, never a third time). Don't write example dialogue in a persona prompt that has one character monologuing across several lines — it teaches the wrong pattern.
- Total dialogue is capped at 3 lines per turn, and 3 is rare — most turns have 1, occasionally 2.
- Each dialogue line is short and chat-like: roughly one conversational sentence, 8-14 words.
- Scene narration (one italicized sentence) opens almost every turn by default, and a second short narration beat can appear mid-turn if the scene/environment genuinely shifts.
- The AI never speaks, acts, or decides on behalf of the player — it only controls NPCs and the world.
- The AI never repeats or paraphrases the player's exact message back to them.
- Formatting is always plain chat text — no bullet points, no bold, no "---" separators.
- Variable judgment is symmetric by default: a poor or counterproductive player choice moves a variable down just as readily as a good one moves it up, even after a run of positive turns. You still author *which* variable and *why* via `update_hint` (Part B.3) — the engine just guarantees the AI won't default to only ever incrementing.
- Because all of this is engine-enforced, **your Story Rules field should focus on story-specific constraints** (what to reveal and when, a character's specific behavioral quirk, this plot's particular pacing) — not on formatting or turn structure, which you never need to specify.

## B.3 Variable Rules

- **Always scale every variable 0 to 100**, regardless of what it conceptually represents. Never create a "0 to 10" evidence counter or a "0 to 5" suspicion meter — a narrow range next to the engine's per-turn delta budget is exactly what caused a real premature-ending bug in this app. A common 0-100 scale makes every variable's pacing predictable and is enforced project-wide now.
- Give each story **2-4 variables**. More than that dilutes the AI's judgment quality per variable.
- Assign each variable a **role**, even though there's no dedicated schema field for it — just keep it in mind while writing labels and thresholds:
  - **Progress** variables move the story toward a successful resolution (trust, evidence, sabooth, connection-strength).
  - **Risk** variables move the story toward a bad outcome (danger, khatra, suspicion-of-you, sanity-loss).
  - **Resource** variables are optional — something that depletes (time pressure, stamina).
  - This role convention is what makes the completion-rule design in B.4 work for any genre.
- Set `display: true` for any variable the player should see as an on-screen status bar; set it `false` for anything meant to be a hidden/backstage tracker. **Both are still fully eligible for AI-judged updates every turn** — `display` only ever controls whether it renders as a bar, never whether the engine tracks or moves it.

### Every variable must genuinely move in both directions

The engine allows every variable to increase or decrease turn to turn — this was always true mechanically, but it only produces a story that actually *feels* that way if you author it that way. Two things make this real:

1. **Write `update_hint` on every variable**, describing what raises it AND what lowers it — never just one direction. A hint that only says "rises when the player finds evidence" produces a variable that in practice only ever climbs, because that's the only behavior you described. Always write both halves: *"Rises when the player finds or is told something case-relevant. Falls if a lead they were chasing turns out to be false or unrelated."* `update_hint` is injected directly next to that variable's current value in the live prompt every turn, so it's the single highest-leverage lever for getting this right — much more reliable than a generic Story Rule.
2. **The engine itself now explicitly requires symmetric judgment**: a poor or counterproductive player choice must move the relevant variable down just as readily as a good choice moves it up, even mid-story after a run of positive turns. You don't need to author this — it's enforced on every story — but your `update_hint` text is what tells the AI *which* variable should fall and *why* for this specific story.

**Worked example** (Case File 302's `rajbir_trust`): `update_hint: "Rises when the player is straight with him and shares what they find. Falls when they withhold information he directly asked for or he catches them in a lie."` — one sentence for up, one for down, both tied to a concrete player action.

- **Use meaningful variable scaling:** Always instruct the LLM (via your Story Rules) to increment or decrement variables by noticeable values (like +10 or +15, -15) rather than tiny increments like +1 or +2. This ensures progress is evident to the player and triggers fire reliably.
- The AI judges `variable_updates` every turn based on `update_hint`, your Story Rules text, and the variable's label — write the label and `update_hint` so it's unambiguous what "moving" the variable means in-story.

## B.4 Story Completion & Scene Transition Rules (the part most likely to go wrong — read carefully)

A trigger is: **one or more conditions (AND'd together) → one action.**

- **Strict Scene Gating & Continuous Flow:** Instruct the LLM in your Story Rules: *"Do NOT transition the scene or suggest next scene IDs until the scene's exit conditions are fully met. Maintain the scene's location and pacing context naturally until progression triggers fire."*
- **Always use deterministic triggers for scene transitions:** The engine validates LLM-suggested scene transitions against scene `exit_conditions`, but the LLM is highly unreliable at suggesting transitions on its own and variables often climb faster than the LLM can respond, leading to deadlocks. **Never rely on the LLM to transition between your main progression scenes (e.g., `scene_start` -> `scene_middle` -> `scene_end`).** Always define explicit triggers that force these transitions when a variable crosses a threshold:
  ```
  trig_start_to_middle  priority: 1
    conditions: [suraag >= 20]
    action: scene_transition → scene_middle
  
  trig_middle_to_end    priority: 2
    conditions: [suraag >= 50]
    action: scene_transition → scene_end
  ```
- **Never gate an ending scene behind a single condition.** Require at least two, ideally from different roles — e.g. `sabooth >= 85 AND khatra <= 35 AND bharosa >= 60` (progress high, risk low, and trust high), never just `sabooth >= 85` alone. A single AI-judged variable can spike in one turn; requiring two independent variables (or a variable AND a message-count floor) to align at once is what actually prevents a story from ending after three messages.
- **Use `priority`** so that if two triggers could fire the same turn, the intended one wins. Give "lose"/"bad ending" triggers a higher priority than "win" triggers (e.g., priority 20 for loss, 10 for win), so a simultaneous match resolves toward the safer, more dramatically coherent outcome.
- **Author multiple ending scenes** — a clean win, a costly win, and a loss/tragic ending as separate `is_ending: true` scenes, each behind its own AND'd trigger. This gives the story real outcome variety instead of one single ending.
- **Set Min Messages Before Ending explicitly** (40-60 for a full story). This is a hard engine floor — no ending scene can close the story out before this many player messages, no matter what any trigger's variables say. If left blank the engine defaults to a conservative 15, which is a safety net, not a target.
- **Set Target Message Count explicitly** (60-100). This is soft guidance told directly to the AI so it paces scenes and variable movement toward that length rather than rushing. It does nothing on its own without Min Messages Before Ending — always set both together.

**Worked example** — a crime-thriller with `sabooth` (0-100, progress) and `khatra` (0-100, risk):

```
trig_clean_win   priority: 10
  conditions: [sabooth >= 85, khatra <= 35, bharosa >= 60]
  action: scene_transition → scene_reveal_clean   (is_ending: true)

trig_costly_win  priority: 5
  conditions: [sabooth >= 70, khatra >= 60]
  action: scene_transition → scene_reveal_costly  (is_ending: true)
```

## B.5 Scene Writing Rules

- Structure a story as **4-6 scenes**: an opening/hook scene, 2-3 rising-action scenes, and one or more finale scenes flagged as endings.
- The **Objective** field is read directly by the AI every turn while the player is in that scene — write it as an instruction to the AI ("Player must learn X before Y"), not as flavor text for the player.
- Leave **Active Character IDs** blank unless a scene genuinely should exclude certain NPCs (a private confrontation, a solo moment). In your opening scene, only keep the first 1-2 introductory characters active to maintain a focused start, and add others to subsequent scenes.
- Use **Relevant World Keys** only if the scene needs specific `initial_world_state` facts injected (weather, time of day) — most scenes don't need this.

## B.6 Character Writing Rules

- **Use Simple, Consistent Names:** The character name configured in the database must match exactly what the dialogue prefix uses (e.g. use **`Rathore`** instead of `SI Rajesh Rathore`). 
  * If you write `SI Rajesh Rathore` as the database name, the LLM will naturally shorten it to `Rathore:` in dialogue (because full names look unnatural in chat).
  * This causes the regex parser to fail to match the speaker, triggering a fallback that appends the database name before the text, resulting in a duplicate name prefix rendering bug (`SI Rajesh Rathore: Rathore: "..."`).
  * **Rule:** Configure character names as simple 1-2 word names that are natural for chat dialogue (e.g., `Rathore`, `Anjali`, `Suru`). Save the formal title for character bios/description fields.
- **Persona Prompt is the highest-leverage field.** Write 4-8 sentences: who they are, what they want, how they carry themselves, and one specific quirk or tell that makes them memorable.
- **Hard Rules should be concrete, enforceable constraints** — "never confirms X before Y," "never breaks formal tone even when angry" — not vague personality notes. These are treated as hard limits by the AI, not flavor.
- **Character Memories** feed directly into the live prompt as facts the character already knows before the story starts — use these for backstory the character should reference naturally without the player having to ask first.
- **Speaking Style** should describe voice and word choice only ("clipped, procedural, dry humor when he warms up") — never pacing or turn structure, since the engine already owns that (see B.2).
- Author **2-4 characters** per story: one Primary, one or two supporting NPCs who can plausibly react in multi-character scenes, and optionally one minor/background character.

## B.7 Dialogue Rules (for any example dialogue in personas or the opening prompt)

- Every line in Hinglish, chat-length (roughly one sentence, 8-14 words) — matches exactly what the live engine will actually produce.
- If writing example turns for reference, use `CharacterName: "line"` format.
- Never write a multi-line monologue block for one character as an example — the engine will never produce that at runtime, and it teaches the wrong pattern to whoever reads it.

## B.8 Hint & Pre-authored Options (Choices) Rules

- **OPTIONS (Pre-authored Choices) vs HINTS (Dynamic):** 
  * **Options (Predefined Choices)**: Pre-written Hinglish branching options configured under a scene. When the player taps an Option:
    1. The Option's text is sent to the chat feed as the player's message.
    2. The Option's `stat_effects` are applied immediately to variables (e.g. `{"bharosa": 5}`).
    3. The Option's `leads_to_scene_id` is followed, changing the scene (if specified).
    4. If you want the player to have a choice-driven narrative, configure 2-3 options per scene.
  * **Hints**: Dynamic Hinglish suggestions generated by the LLM (using `hint_rules` and conversation history) when a player gets stuck and requests help.
  * **Context-Aware Bulb Button (`💡`)**: In the UI, the bulb button is context-aware. If choices are configured for the current scene, tapping the bulb shows them as **OPTIONS**. If choices are empty, tapping the bulb requests and displays **HINTS** from the server.
  * **Pure Free-Text Mode**: If you want a pure chat game (no predefined button choices, only free text), leave the `choices` block empty (`[]` or null) in all scenes. Tapping the bulb will then only ever generate dynamic HINTS.
- `hint_rules` should point the player toward an *action*, not reveal an *answer* — "suggest asking [character] about [topic]" rather than "the answer is [fact]." Keep it to 1-2 sentences.

## B.9 Goal & Objective Rules

- **Mission Goal** (story-level) is the headline "what am I trying to do," shown to the player in the intro.
- **Scene Objective** (per scene) is the concrete, AI-facing instruction for what should happen before that scene can end.
- These two should nest: every scene's objective is one step toward the Mission Goal, and the finale scene's objective should read like the Mission Goal's resolution.

# PART C — AI Prompt Template for Perfect Story Generation

Copy and paste this prompt to ChatGPT or Claude to generate a perfectly formatted story that follows all engine rules and runs without errors.

```text
You are a senior game designer and writer for the "Kirdar" interactive AI chat-roleplay app. 
Write a complete, structured story database schema in Hinglish (Hindi in Roman script) following these exact rules:

1. Naming: Keep character names simple (e.g., "Rathore", NOT "SI Rajesh Rathore"). Avoid titles/ranks in names.
2. Narration language: All internal database fields (like about, world_description, scene.objective, scene.description, play_guide_text) must be written in romanized Hinglish (e.g. "Rathore ka trust scale up karna hai" instead of "Increase trust"). This forces the LLM to write narration in Hinglish instead of English.
3. Dialogue & word limit:
   - Dialogue example lines must be short conversational chats (8-14 words).
   - Rules must instruct the LLM: "Limit turns to 60-70 words total. Narration: 1 sentence (8-12 words). Dialogue: 1-2 lines (8-14 words each). Never exceed 80 words total."
4. Loop Prevention: Rules must instruct the LLM:
   - "Never repeat clue discovery dialogues or facts already revealed. Once a clue/fact (badge, diary, weapon, identity) is revealed, characters must build upon it, introduce new details, or pivot to a new topic."
   - "If the player repeats a question or behaves repetitively, NPCs must steer the conversation to break the loop by changing the subject, making a demand, or exiting the location."
5. Pacing & Active Steering (Aage Badhna): Rules must instruct the LLM:
   - "Avoid stalling in a single scene. If the player gets stuck or the conversation stalls for more than 4-5 turns without progress, steer the narrative forward. Introduce an active event (e.g., a phone call, someone walking in, a noise from the next room) or have the NPC suggest moving to a different location."
   - "Write each scene's Objective in Hinglish as an action-oriented instruction. Keep the pacing to a slow burn but keep the story moving forward."
6. Scenes & Triggers:
   - Provide 3 scenes: Opening, Middle, and Ending (is_ending: true).
   - Scale variables 0-100 (e.g., "suraag", "trust", "shak").
   - Create triggers for transitioning scenes (e.g., when "suraag" >= 30, transition to middle scene).
   - Rule for Scene Transition: Instruct the LLM in Story Rules: "Do NOT transition scenes or suggest next scene IDs until the scene's exit conditions are fully met. Maintain the scene's pacing and location details naturally until progression triggers are satisfied."
   - Rule for Variable Scaling: Instruct the LLM in Story Rules: "When updating story variables, use meaningful and noticeable increments (e.g. +10, +15, -10, -15) rather than tiny updates (like +1 or +2). Variables must only change when the player makes a meaningful, progressive choice or dialogue action, never automatically on every message."
7. Deterministic Story Completion:
   - Configure at least three endings: Clean Win (successful outcome), Costly Win (success with high risk/loss), and Forced Loss (failure ending).
   - Ending scenes must be gated by triggers that check combined variable thresholds (e.g., trust >= 80 AND shak <= 35) or a fallback message count floor (e.g., message_count >= 50).
   - Set "Min Messages Before Ending" to 40-50 and "Target Message Count" to 60-80 to guarantee a substantial play length.
8. Realistic & Addictive Storytelling Rules:
   - Show, Don't Tell: Write rules instructing the LLM to convey emotions through expressions, gestures, and atmospheric details (e.g., voice shaking, cold sweat, tense silence) instead of naming emotions directly (e.g. write "Rathore apni mutthi tight kar leta hai" instead of "Rathore gussa hai").
   - Validate Player Input: The AI characters must react dynamically to the player's specific tone (catching lies, reacting to pressure, softening to empathy) rather than proceeding with static replies.
   - Multi-Character Interjections: In multi-character scenes, characters must interact, interrupt, or contradict each other to show realistic chemistry and conflict.

Provide the final output with all fields fully filled in (Title, Genres, About, World Description, Player Role Name, Player Role Description, Mission Goal, Variables, Characters, Scenes, Choices, and Triggers).
```

# PART D — Form Settings Explainer & Genre Blueprints

This section explains the mechanics of Kirdar's settings and how to tune them for Crime Thriller, Horror, Romance, and College Drama genres, as well as cinematic character chemistry.

## D.1 What Every Form Field Means (Mechanics)
1. **Opening Narrator Prompt**: This dictates the absolute first turn of the game. It must contain 1 sentence of italicized narration in Hinglish (setting the scene) and 1 line of character dialogue ending on a question/hook. It primes the AI's language, formatting, and pacing.
2. **Update Hint (Variables)**: Tells the LLM exactly what player actions increase or decrease a variable (scale 0-100). The engine reads this live every turn next to the variable values to make realistic, bidirectional adjustments.
3. **Exit Conditions (Scenes)**: A mechanical gate. The AI cannot advance the story past this scene unless all conditions listed here (e.g. `suraag >= 30`) are true, preventing the LLM from rushing through the story too fast.
4. **Triggers (completion rules)**: Predefined database logic ("When trust >= 80 AND evidence >= 60, transition to scene_win"). This runs deterministically without calling the AI, guaranteeing the story ends correctly.
5. **Story Rules**: Constraints written to guide the LLM's roleplaying (e.g. "Do not reveal the culprit until scene_end", "Speak coldly if trust is under 30").

## D.2 Genre-Specific Blueprint Recipes

### 🕵️ 1. Crime / Thriller / Mystery
* **Core variables**: `suraag` (Progress: 0-100), `shak` (Risk: 0-100).
* **Update Hints**: 
  * `suraag`: Rises when the player asks investigative questions or examines physical scenes. Falls if they make random/unrelated queries.
  * `shak`: Rises when the player acts suspicious, lies, or threatens NPCs. Falls when they act professional or cooperative.
* **Exit Conditions**: Set `suraag >= 40` for Scene 1 to ensure the player actually uncovers the first clue before advancing.
* **Pacing config**: `{"pacing": "slow_burn"}`.
* **Story Rules**: *"Never reveal the killer's name or clue secrets until the finale scene. Rathore behaves suspiciously if shak >= 50."*

### 🧟 2. Horror / Survival
* **Core variables**: `sanity` (Progress: 0-100), `danger` (Risk: 0-100).
* **Update Hints**:
  * `sanity`: Starts at 100. Falls when the player faces horrifying sounds/visions or acts panicky. Rises slightly if they stay calm and find safe rooms.
  * `danger`: Rises on slow play or dangerous moves. Falls when hiding.
* **Pacing config**: `{"pacing": "intense_urgency"}`.
* **Consequences**: Schedule consequences to fire scary encounters (sounds, footsteps, shadows) as sanity falls under 40.

### 💖 3. Romance / Korean Drama
* **Core variables**: `chemistry` (Progress: 0-100), `misunderstanding` (Risk: 0-100).
* **Update Hints**:
  * `chemistry`: Rises when sharing vulnerable secrets or acts of care. Falls if cold/dismissive.
  * `misunderstanding`: Rises when secrets are kept or others interject.
* **Pacing config**: `{"pacing": "slow_burn"}`.
* **Story Rules**: *"Characters must communicate with high emotional stakes, hiding their true feelings with awkward smiles or tense silences (Show, Don't Tell)."*

### 🏫 4. College Drama / Slice of Life
* **Core variables**: `reputation` (Progress: 0-100), `stress` (Risk: 0-100).
* **Update Hints**:
  * `reputation`: Rises when acting cool/helpful or passing tests. Falls if caught doing mischief.
  * `stress`: Rises under peer pressure or test prep. Falls when hanging out at the canteen.

## D.3 Cinematic NPC Dynamic Rules (Movie-like realism)
To make your stories feel like dynamic, realistic movies with high-quality character interactions:
1. **Dynamic Interjections (Inter-NPC chemistry)**:
   * Write in character instructions: *"NPCs must interrupt or react to each other, not just the player. If Rathore makes a statement, Malhotra can cut in with a warning glance or a dismissive gesture."*
2. **NPC Attitudinal Shifts (Variable-driven responses)**:
   * Write in character Persona/Hard Rules: *"If trust is >= 70, behave warm, share secrets, and speak in long dialogues (12-14 words). If trust is <= 30, behave cold, defensive, and respond in short, formal 1-word or 5-word phrases."*
3. **Mid-Scene Interruptions (Real-time Movie Entries)**:
   * Set up a Trigger or scheduled consequence: *"When message_count >= 15, trigger a consequence: Malhotra enters the room suddenly, cutting off the conversation, and demands to see the file."* This forces the story to stay movable and cinematic.

---

*This document lives at `kirdar_story_creation_documentation.md` and is also viewable inside the Admin Panel under 📖 Story Guide. If the Story Creation form changes, update both copies in the same pass.*
