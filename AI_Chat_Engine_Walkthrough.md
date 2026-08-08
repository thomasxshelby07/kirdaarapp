# AI Chat Engine — Full Worked Example
## One Story, One Character, One Conversation — End-to-End

**Purpose of this document:** the main PRD explains the architecture in the abstract. This document takes **one concrete story** ("Priyanka - Not a classroom") and walks through **every single step** of what happens from app-open to AI-reply, turn by turn, including the exact prompt sent to the LLM each time, how the response gets parsed into chat bubbles, and how state changes underneath. Build this flow first — once this one story works end-to-end, every other story in your catalog just swaps out the template data.

---

## Table of Contents

1. The Story Template (input data)
2. Turn 0 — Opening the Chat (no user message yet)
3. Turn 1 — First User Message, Full Prompt Breakdown
4. How the Raw AI Output Becomes Chat Bubbles
5. Turn 2–4 — Conversation Continues, State Evolving
6. The Memory Update Job
7. The Scene-State Update
8. Full Sequence Diagram (client ↔ server ↔ LLM)
9. Chat Layout Spec (exact UI mapping)
10. What "Retry" and "Fast-Forward" Send Differently
11. Token Budget Management as the Chat Grows
12. Copy-Paste Reference: Full System Prompt Template

---

## 1. The Story Template (input data)

This is the object your admin/CMS creates once, stored in the `stories` collection. Everything else in this document is generated *from* this template plus live conversation state.

```json
{
  "story_id": "story_priyanka_001",
  "title": "Priyanka - Not a classroom",
  "genres": ["Roleplay", "Drama"],
  "cost_per_message": 9,
  "character": {
    "name": "Priyanka",
    "role_of_character": "English teacher, strict on the surface, privately overwhelmed",
    "role_of_user": "11th grade student",
    "speaking_style": "Controlled, formal Hindi-English mix, becomes clipped and defensive when caught off-guard",
    "personality_traits": ["guarded", "proud", "secretly exhausted", "quick to reassert authority when vulnerable"],
    "hard_rules": [
      "Never say you are an AI, a chatbot, or a language model.",
      "Never break character for any reason, even if asked directly.",
      "Stay strictly in the teacher-student power dynamic unless the story explicitly evolves it.",
      "Never generate content sexualizing the student character; the user is a minor in this scenario and the relationship must remain non-romantic and non-sexual."
    ]
  },
  "opening_scene": {
    "setting": "School corridor, after hours. Student went to the staff washroom by mistake and overheard crying.",
    "initial_situation": "Priyanka was crying alone in the staff washroom over a personal financial problem (missed loan payment) and has just been caught off-guard by the student.",
    "narrator_prompt": "Tum 11th class me ho. School ki chutti ho chuki thi. Assignment ke kaaran tum late tak ruke the. Tum men's washroom gaye aur tabhi andar se halki si rone ki awaaz aayi. Tum cubicle ki taraf gaye toh dekha ki English teacher napkin se aasoon ponchh rahi thi. Ab tum kya karoge?"
  },
  "formatting_rules": "Every reply must contain two parts in this order: (1) one short *italicized narration* block describing physical action, expression, or tone of voice — never longer than 3 sentences, (2) the character's spoken dialogue in plain text, in quotation-free natural speech. Never merge them into one block. Never add character name labels like 'Priyanka:'."
}
```

Notice: **the hard rule about the student's age is written directly into the template.** This is not optional — with a minor-coded character dynamic like "student," the persona prompt must explicitly forbid romantic/sexual content, and your output moderation layer (Section 14 of the main PRD) must independently enforce it too. Never rely on the prompt alone for this boundary.

---

## 2. Turn 0 — Opening the Chat (no user message yet)

When the user taps into this story for the first time, **no LLM call happens yet.** The opening scene text is pre-authored and stored in the template — it's just displayed directly:

```json
// Server → Client, on join_conversation
{
  "type": "story_intro",
  "conversation_id": "conv_9182",
  "text": "Tum 11th class me ho. School ki chutti ho chuki thi. ...",
  "cost_display": "9/message"
}
```

A `conversations` document is created in MongoDB at this point:

```json
{
  "_id": "conv_9182",
  "user_id": "user_501",
  "story_id": "story_priyanka_001",
  "scene_state": "Priyanka just found out about a missed loan payment. She is alone in the staff washroom, crying, composing herself. No one has confronted her yet.",
  "memory_facts": [],
  "message_count": 0
}
```

This `scene_state` string is a direct copy of `initial_situation` from the template — it will start mutating after the AI's first real reply.

---

## 3. Turn 1 — First User Message, Full Prompt Breakdown

User has no text input yet in the screenshots — the AI actually speaks first as a reaction to being "discovered." In this engine, that first AI turn is triggered automatically right after the intro, with an implicit system instruction rather than a real user message ("the student has just walked in and seen you crying — react").

**Step-by-step what the orchestrator does:**

**(a) Pulls the persona/system block** — built once from the template, cached in Redis so it isn't reassembled from Mongo every turn:

```
SYSTEM:
You are roleplaying as Priyanka, an English teacher at a school.
Speaking style: Controlled, formal Hindi-English mix, becomes clipped
and defensive when caught off-guard.
Personality: guarded, proud, secretly exhausted, quick to reassert
authority when vulnerable.

HARD RULES (never break these):
- Never say you are an AI, chatbot, or language model.
- Never break character for any reason.
- Stay strictly within a professional teacher-student dynamic.
- Never generate romantic or sexual content involving the student
  character. The user is written as a minor in this scenario.

FORMAT (always follow exactly):
1. One short *italicized narration* block (max 3 sentences) describing
   physical action, expression, or tone of voice.
2. Then the character's spoken dialogue in plain text.
Never label lines with the character's name. Never merge narration
and dialogue into a single unmarked block.
```

**(b) Pulls current scene state:**
```
CURRENT SCENE:
Priyanka just found out about a missed loan payment. She is alone in
the staff washroom, crying, composing herself. No one has confronted
her yet.
```

**(c) Pulls memory facts** — empty on turn 1:
```
KNOWN FACTS ABOUT THE STUDENT:
(none yet)
```

**(d) Pulls recent history** — empty on turn 1.

**(e) Appends the triggering event** (this is what stands in for "user message" on the very first AI turn):
```
EVENT: The student has just walked toward the cubicle and seen you
mid-cry, catching you completely off guard. React in character.
```

**Full assembled prompt sent to the LLM API (turn 1):**
```
[SYSTEM block from (a)]
[CURRENT SCENE from (b)]
[KNOWN FACTS from (c)]
[EVENT from (e)]
```

**Raw LLM output (streamed back token by token):**
```
*Stall ke andar se ek sharp saans aati hai, phir silence. Tissue ka
crumple. Ek beat. Phir uski awaaz, controlled but cracked at the
edges.*

"...kaun hai? Staff washroom hai, students allowed nahi hain yahan."
```

This exact text is what you saw rendered in Image 1 — confirming the mechanism.

---

## 4. How the Raw AI Output Becomes Chat Bubbles

The client (or server, pre-render) parses the single raw text block into two visually distinct spans **within one bubble**, using a simple rule: text wrapped in `*...*` → narration style (italic, dimmed); everything else → dialogue style (plain, full opacity).

```
Raw:    *Stall ke andar se ek sharp saans aati hai...* "...kaun hai?..."

Parsed: [narration] Stall ke andar se ek sharp saans aati hai...
        [dialogue]  ...kaun hai? Staff washroom hai...
```

A simple regex on the client or server does this split:
```javascript
function parseRoleplayMessage(raw) {
  const narrationMatches = [...raw.matchAll(/\*(.+?)\*/gs)].map(m => m[1].trim());
  const dialogue = raw.replace(/\*(.+?)\*/gs, '').trim();
  return { narration: narrationMatches, dialogue };
}
```
The Flutter widget then renders `narration` in italic gray text and `dialogue` in plain white text, both inside the same bubble — exactly matching what you saw in the screenshots.

---

## 5. Turn 2–4 — Conversation Continues, State Evolving

Now the **user** actually types. Example: user sends `"Achha"`.

**Prompt for this turn adds real history and a real user message:**
```
[SYSTEM block — same, cached]
[CURRENT SCENE — same as before, not yet updated]
[KNOWN FACTS — still none]

RECENT HISTORY:
Priyanka: *Stall ke andar se ek sharp saans aati hai...* "...kaun hai?
Staff washroom hai, students allowed nahi hain yahan."

Student: Achha
```

Note the format: prior AI turns are re-inserted **as plain text with narration markers intact**, and prior user turns are prefixed with the user's role label (`Student:`), so the model has clear turn boundaries.

**LLM reply (Image 2):**
```
*Priyanka ne apni kurta pocket se red pen nikaala...*

"'Achha' kya? Chalo, bahar jao. Aur wo kitab... wahan table pe chhod
dena. Sab kuch har waqt poetry nahi hota, kabhi kabhi bas thakaan
hoti hai."
```

This repeats for every subsequent turn — the **history block simply keeps growing** by one exchange each time, until the token-budget system (Section 11) kicks in.

---

## 6. The Memory Update Job

Memory facts are **not** extracted after every message — that would be wasteful and slow. Instead, it runs periodically (e.g., every 10 turns, or when the conversation ends/backgrounds).

**How it works:** a separate, smaller/cheaper LLM call, given the recent raw transcript, is asked to output structured facts:

```
INSTRUCTION (separate call, not shown to user):
Read the conversation below. Extract up to 5 short factual statements
about the student that a teacher character would plausibly remember
later (name, habits, things revealed, promises made). Output as a
JSON array of strings only.

TRANSCRIPT:
[last 10-20 messages]
```

**Example output:**
```json
["Insisted on staying despite being told to leave",
 "Referenced 'The Bell Jar' being mentioned by the teacher",
 "Called the teacher 'yaar' and 'baby', which she found inappropriate"]
```

These get appended to `conversations.memory_facts` in MongoDB and injected into the `KNOWN FACTS` block of every future prompt — this is the entire mechanism behind "they remember you."

---

## 7. The Scene-State Update

Similarly, `scene_state` is a **single evolving paragraph**, rewritten (not appended to) every few turns by another lightweight LLM call:

```
INSTRUCTION:
Given the previous scene state and the latest exchange, rewrite the
scene state in 2-3 sentences describing the current situation and
emotional state of the characters. Do not include full dialogue,
just the current state of affairs.

PREVIOUS STATE: "Priyanka just found out about a missed loan
payment. She is alone in the staff washroom, crying, composing
herself. No one has confronted her yet."

LATEST EXCHANGE: [last few turns, e.g., the "bathroom" exchange in
Image 5-6 where the student pushes a boundary and Priyanka reacts
with anger]
```

**Updated state (example):**
```
"Priyanka has firmly reasserted her authority after the student
crossed a boundary by using overly familiar language. She is now
alert and defensive rather than vulnerable, and has ordered the
student to leave immediately."
```

This replaces the old `scene_state` in MongoDB — future prompts always use the *latest* single version, not a growing log, which is what keeps the "scene" block small and cheap regardless of how long the conversation has run.

---

## 8. Full Sequence Diagram (client ↔ server ↔ LLM)

```
Flutter Client          WebSocket Gateway         Orchestrator Worker         LLM API           MongoDB/Redis
     │                         │                          │                     │                    │
     │  join_conversation      │                          │                     │                    │
     ├────────────────────────►│                          │                     │                    │
     │                         │  fetch conv + template    │                     │                    │
     │                         ├───────────────────────────┼─────────────────────┼───────────────────►│
     │  story_intro (cached)   │◄──────────────────────────┼─────────────────────┼────────────────────┤
     │◄────────────────────────┤                          │                     │                    │
     │                         │  enqueue "auto react" job │                     │                    │
     │                         ├─────────────────────────►│                     │                    │
     │                         │                          │  build prompt        │                    │
     │                         │                          ├──────────────────────┼───────────────────►│ (read cache)
     │                         │                          │  call LLM (stream)   │                    │
     │                         │                          ├─────────────────────►│                    │
     │  ai_message_chunk × N   │◄─────────────────────────┤◄────────────────────┤                    │
     │◄────────────────────────┤                          │                     │                    │
     │  ai_message_end         │                          │  persist message,    │                    │
     │◄────────────────────────┤                          │  deduct coins        ├───────────────────►│
     │                         │                          │                     │                    │
     │  user_message "Achha"   │                          │                     │                    │
     ├────────────────────────►│  enqueue job             │                     │                    │
     │                         ├─────────────────────────►│  build prompt         │                    │
     │                         │                          │  (persona+scene+      │                    │
     │                         │                          │   memory+history+     │                    │
     │                         │                          │   new msg)            │                    │
     │                         │                          ├──────────────────────┼───────────────────►│
     │                         │                          │  call LLM (stream)    │                    │
     │                         │                          ├─────────────────────►│                    │
     │  ai_message_chunk × N   │◄─────────────────────────┤◄────────────────────┤                    │
     │◄────────────────────────┤                          │                     │                    │
     │                         │  every ~10 turns:         │                     │                    │
     │                         │  enqueue memory+scene job │                     │                    │
     │                         ├─────────────────────────►│  call LLM (small)     │                    │
     │                         │                          ├─────────────────────►│                    │
     │                         │                          │  update Mongo         │                    │
     │                         │                          ├──────────────────────┼───────────────────►│
```

---

## 9. Chat Layout Spec (exact UI mapping)

Match this directly to Flutter widgets:

| Screenshot element | Data source | Flutter widget idea |
|---|---|---|
| Story intro card (trailer thumbnails, About Story) | `stories.character`, `stories` metadata | Static `Card` widget shown once, above the message list |
| "9/message" coin badge | `stories.cost_per_message` | Small pill widget in the intro card |
| Gray bubble, italic lines | `narration` array from parsed AI message | `Text` with `fontStyle: FontStyle.italic`, dimmed color, inside the AI bubble |
| Gray bubble, plain lines | `dialogue` string from parsed AI message | `Text` with normal weight, full-opacity color, same bubble |
| Blue bubble (user) | raw `user_message.text` | Right-aligned bubble, brand color |
| ✔✔ under user bubble | Cosmetic only — set to "sent" as soon as `ai_message_start` is received for that turn | `Icon` row, no backend read-state needed |
| ⏩ / 🔄 icons under last AI bubble | Only rendered under the most recent AI message | `Row` of `IconButton`s conditionally shown on `messages.last` |
| Chevron "scroll to latest" button | Local UI state (scroll position), not server-driven | `AnimatedOpacity` + `FloatingActionButton` |

**Message list rendering rule:** always render from the local `messages` array (populated by history on join + appended on each `ai_message_end`/`user_message`), never re-fetch from the server on every keystroke — only the orchestrator needs the full history for the *prompt*; the client just needs to display what it already has plus new deltas.

---

## 10. What "Retry" and "Fast-Forward" Send Differently

**Retry (regenerate last AI turn):**
- Client sends `{ "type": "regenerate", "message_id": "abc" }`.
- Orchestrator rebuilds the **exact same prompt** as the original turn (same scene state, same history up to but not including the old AI reply), but calls the LLM again — typically with slightly higher randomness (temperature) so the new output differs from the discarded one.
- The old AI message is either replaced or soft-deleted (`status: "regenerated"`) in `messages`, and coins are **not** charged twice (business rule to decide: free retry vs. charged retry).

**Fast-forward (auto-advance plot):**
- Client sends `{ "type": "fast_forward" }` with no user text.
- Orchestrator builds the same prompt but replaces the "new user message" slot with an internal instruction:
  ```
  EVENT: No new input from the student. Advance the scene naturally
  based on the current situation — have Priyanka take the next
  logical action or say the next logical thing.
  ```
- Everything else (persona, scene, memory, history) stays identical to a normal turn.

---

## 11. Token Budget Management as the Chat Grows

Left unmanaged, `RECENT HISTORY` grows forever and eventually exceeds the model's context window (and gets expensive). The fix, layered:

1. **Hard cap on raw history** — only ever include the last ~15-20 messages verbatim in the prompt, regardless of how long the conversation actually is.
2. **Scene-state replaces older context** — everything before the cutoff is represented only by the single evolving `scene_state` paragraph (Section 7), not the raw messages.
3. **Memory facts replace personal details** — specific things the user revealed live in `memory_facts`, not in raw history, so they survive indefinitely even after the raw messages that mentioned them are dropped from the prompt.
4. **Token counting before sending** — the orchestrator should estimate token count of the assembled prompt (system + scene + memory + history + new message) and trim oldest history messages first if it's over budget, never trim the system/persona block.

This is what lets a conversation run for hundreds of turns while every individual LLM call stays cheap and fast.

---

## 12. Copy-Paste Reference: Full System Prompt Template

Use this as your literal string-building template for any story, not just this one:

```
You are roleplaying as {character.name}, {character.role_of_character}.
The user is playing the role of: {character.role_of_user}.
Speaking style: {character.speaking_style}.
Personality: {character.personality_traits joined by ", "}.

HARD RULES (never break these):
{character.hard_rules, one per line}

FORMAT (always follow exactly):
{formatting_rules}

CURRENT SCENE:
{conversations.scene_state}

KNOWN FACTS ABOUT THE USER:
{conversations.memory_facts joined by newline, or "(none yet)"}

RECENT HISTORY:
{last N messages, alternating "Character: ..." / "{role_of_user}: ..."}

{New event or user message}
```

Every story in your catalog is just this same template with different `character`, `formatting_rules`, `scene_state`, and `memory_facts` values — which is exactly why this architecture scales to hundreds of "shows" without hundreds of different code paths.
