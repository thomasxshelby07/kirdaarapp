import {
  Injectable,
  Logger,
  ServiceUnavailableException,
  BadRequestException,
} from '@nestjs/common';
import { InjectRepository } from '@nestjs/typeorm';
import { Repository } from 'typeorm';
import { AdminSettingEntity } from '../database/entities/admin-setting.entity';

const GEMINI_MODEL = 'gemini-3.1-flash-lite';
const GEMINI_API_KEY_SETTING = 'gemini_api_key';

// Generation is retried automatically (not user-facing — the admin just
// waits a bit longer) when the model's own response comes back missing or
// visibly thin on required fields. Bounded at 2 total attempts so a bad
// run costs at most ~2x one call's latency instead of stalling the admin
// indefinitely. See assessCompleteness() for exactly what's checked.
const MAX_ATTEMPTS = 2;

// ─────────────────────────────────────────────────────────────────────────
// AI Story Generation — turns one admin-written prompt ("a crime thriller
// with three characters, suspense, dark atmosphere") into a complete,
// engine-ready story: every Basic Info / Engine Config / Economy field,
// 2-4 bidirectional Variables, a full Scene graph with Exit Conditions,
// deterministic multi-condition Triggers gating every ending, and a cast
// of Characters — all shaped exactly like the fields
// admin-panel/index.html's Story Creation form already collects, and
// admin.service.ts's createStory/addCharacter already accept, so nothing
// about how a story is actually saved or played needs to change.
//
// The system instruction below is a condensed, rule-complete transcription
// of the Story Creation Documentation tab (see admin-panel/index.html's
// #tab-storyguide) — every rule that page states as a hard requirement
// (0-100 variable scaling, 2+ AND'd conditions on every ending trigger,
// Min Messages Before Ending, loop prevention, Hinglish narration, "show
// don't tell", etc.) is repeated here so a generated story is held to the
// exact same bar as one an admin authors by hand, not a simplified
// approximation of it.
//
// First pass at this (earlier in this session) left several fields
// consistently blank — title included. Root cause, on review: the schema
// only marked a handful of fields `required`, and several real form fields
// (formatting_rules, fast_forward_rules, hint_rules, play_guide_text,
// scoring_instruction, genre_config) were never even described in the
// prompt, so the model had no guidance on what good content for them looks
// like and left them thin or empty. This version fixes both: every content
// field is both explained in the prompt AND marked required in the schema,
// plus a completeness check with one automatic retry (see
// assessCompleteness/generateStory below) so a genuinely incomplete
// response doesn't silently reach the admin.
// ─────────────────────────────────────────────────────────────────────────

// Every language mode shares the exact same story-design rules below — the
// ONLY thing that changes per story is which language the prose actually
// gets written in. {{LANGUAGE_INSTRUCTION}} carries the full LANGUAGE
// section (including a WRONG/RIGHT example pair in the right script), and
// every other literal mention of "Hinglish" elsewhere in the template is
// swapped for the chosen language's label by buildSystemPrompt() below —
// so a story generated in Tamil gets "6-10 Tamil-flavoured sentences",
// "written in Tamil", etc. throughout, not just in the LANGUAGE section.
interface LanguageProfile {
  /** How this language is referred to everywhere else in the prompt, e.g. "Tamil", "English". */
  label: string;
  /** Used in the OUTPUT section's final self-check line. */
  descriptor: string;
  /** The full LANGUAGE section paragraph + WRONG/RIGHT example, self-contained. */
  instruction: string;
}

const FIELD_LIST =
  "title, about, world_description, player_role_description, mission_goal, opening_narrator_prompt, initial_context, every line of story_rules, formatting_rules, fast_forward_rules, hint_rules, play_guide_text, scoring_instruction, every character's persona_prompt/speaking_style/relationship_to_player/character_goals/character_memories/hard_rules, every scene's name/description/objective/location";

const LANGUAGE_PROFILES: Record<string, LanguageProfile> = {
  hinglish: {
    label: 'Hinglish',
    descriptor: 'Hinglish (Hindi in Roman script)',
    instruction: `LANGUAGE — HARD RULE, NOT A PREFERENCE: Every single text field (${FIELD_LIST}) must be written in natural, conversational Hinglish — Hindi in Roman script, the way young urban Indians actually text on WhatsApp. This applies to 100% of the generated content, with zero exceptions — do not write even one field in plain formal English.
WRONG (pure English — never do this): "Rohan is a private investigator who has been hired to find out what happened to a missing student. He is sharp, observant, and doesn't trust easily."
RIGHT (Hinglish — always do this): "Rohan ek private investigator hai jise missing student ka pata lagane ke liye hire kiya gaya hai. Woh kaafi sharp aur observant hai, aasani se kisi pe trust nahi karta."
NEVER Devanagari script (न हिंदी लिपि में) — always Roman/English letters. genres, action_value/action_type/condition_type/scene id keys, and other pure technical identifiers stay in English since those are code keys, not prose — everything else is Hinglish.`,
  },
  hindi: {
    label: 'Hindi',
    descriptor: 'Hindi (Devanagari script)',
    instruction: `LANGUAGE — HARD RULE, NOT A PREFERENCE: Every single text field (${FIELD_LIST}) must be written in natural, everyday Hindi using proper Devanagari script (हिंदी लिपि) — no Hinglish, no English words mixed in, no Roman transliteration. Write the way a Hindi novel or a Hindi TV drama's dialogue reads: fluent, natural, emotionally expressive Hindi, not a stiff textbook translation.
WRONG (Hinglish/English mixing — never do this): "Rohan ek private investigator hai jise missing student ka pata lagane ke liye hire kiya gaya hai."
RIGHT (pure Hindi, Devanagari — always do this): "रोहन एक जासूस है जिसे एक लापता छात्र का पता लगाने के लिए नियुक्त किया गया है। वह बहुत सतर्क और चौकस है, आसानी से किसी पर भरोसा नहीं करता।"
Always Devanagari script. Character/place proper nouns may stay as-is. genres and technical identifier fields (action_value/action_type/condition_type/scene id keys) stay in English since those are code keys, not prose.`,
  },
  english: {
    label: 'English',
    descriptor: 'English',
    instruction: `LANGUAGE — HARD RULE, NOT A PREFERENCE: Every single text field (${FIELD_LIST}) must be written in natural, fluent, contemporary English — no Hindi, no Hinglish, no other language mixed in anywhere. Write dialogue the way native English speakers actually talk: natural rhythm, contractions, varied sentence length — not stiff or overly formal.
WRONG (Hinglish mixing — never do this): "Rohan ek private investigator hai jise missing student ka pata lagane ke liye hire kiya gaya hai."
RIGHT (plain, natural English — always do this): "Rohan is a private investigator who's been hired to find a missing student. He's sharp, watchful, and doesn't trust people easily."
genres and technical identifier fields (action_value/action_type/condition_type/scene id keys) stay in English regardless — they already are.`,
  },
  tamil: {
    label: 'Tamil',
    descriptor: 'Tamil (Tamil script)',
    instruction: `LANGUAGE — HARD RULE, NOT A PREFERENCE: Every single text field (${FIELD_LIST}) must be written in natural, everyday spoken Tamil using proper Tamil script (தமிழ் எழுத்து) — no Tanglish, no English mixed in, no Romanized Tamil.
WRONG (English — never do this): "Rohan is a private investigator who has been hired to find a missing student."
RIGHT (Tamil script — always do this): "ரோஹன் ஒரு தனியார் துப்பறியும் நபர், காணாமல் போன மாணவியைக் கண்டுபிடிக்க அவரை நியமித்துள்ளனர்."
Always Tamil script. Character/place proper nouns may stay as-is. genres and technical identifier fields (action_value/action_type/condition_type/scene id keys) stay in English since those are code keys, not prose.`,
  },
  telugu: {
    label: 'Telugu',
    descriptor: 'Telugu (Telugu script)',
    instruction: `LANGUAGE — HARD RULE, NOT A PREFERENCE: Every single text field (${FIELD_LIST}) must be written in natural, everyday spoken Telugu using proper Telugu script (తెలుగు లిపి) — no English mixed in, no Romanized Telugu.
WRONG (English — never do this): "Rohan is a private investigator who has been hired to find a missing student."
RIGHT (Telugu script — always do this): "రోహన్ ఒక ప్రైవేట్ డిటెక్టివ్, తప్పిపోయిన విద్యార్థిని కనుగొనడానికి నియమించబడ్డాడు."
Always Telugu script. Character/place proper nouns may stay as-is. genres and technical identifier fields (action_value/action_type/condition_type/scene id keys) stay in English since those are code keys, not prose.`,
  },
  kannada: {
    label: 'Kannada',
    descriptor: 'Kannada (Kannada script)',
    instruction: `LANGUAGE — HARD RULE, NOT A PREFERENCE: Every single text field (${FIELD_LIST}) must be written in natural, everyday spoken Kannada using proper Kannada script (ಕನ್ನಡ ಲಿಪಿ) — no English mixed in, no Romanized Kannada.
WRONG (English — never do this): "Rohan is a private investigator who has been hired to find a missing student."
RIGHT (Kannada script — always do this): "ರೋಹನ್ ಒಬ್ಬ ಖಾಸಗಿ ಪತ್ತೇದಾರ, ಕಾಣೆಯಾದ ವಿದ್ಯಾರ್ಥಿಯನ್ನು ಹುಡುಕಲು ಅವನನ್ನು ನೇಮಿಸಲಾಗಿದೆ."
Always Kannada script. Character/place proper nouns may stay as-is. genres and technical identifier fields (action_value/action_type/condition_type/scene id keys) stay in English since those are code keys, not prose.`,
  },
  bengali: {
    label: 'Bengali',
    descriptor: 'Bengali (Bengali script)',
    instruction: `LANGUAGE — HARD RULE, NOT A PREFERENCE: Every single text field (${FIELD_LIST}) must be written in natural, everyday spoken Bengali using proper Bengali script (বাংলা লিপি) — no English mixed in, no Romanized Bengali.
WRONG (English — never do this): "Rohan is a private investigator who has been hired to find a missing student."
RIGHT (Bengali script — always do this): "রোহন একজন প্রাইভেট গোয়েন্দা, যাকে একজন নিখোঁজ ছাত্রীকে খুঁজে বের করার জন্য নিয়োগ করা হয়েছে।"
Always Bengali script. Character/place proper nouns may stay as-is. genres and technical identifier fields (action_value/action_type/condition_type/scene id keys) stay in English since those are code keys, not prose.`,
  },
  marathi: {
    label: 'Marathi',
    descriptor: 'Marathi (Devanagari script)',
    instruction: `LANGUAGE — HARD RULE, NOT A PREFERENCE: Every single text field (${FIELD_LIST}) must be written in natural, everyday spoken Marathi using proper Devanagari script (मराठी लिपी) — no English mixed in, no Hinglish-style mixing.
WRONG (English — never do this): "Rohan is a private investigator who has been hired to find a missing student."
RIGHT (Marathi, Devanagari — always do this): "रोहन एक खाजगी गुप्तहेर आहे ज्याला बेपत्ता विद्यार्थिनीचा शोध घेण्यासाठी नियुक्त केले आहे."
Always Devanagari script. Character/place proper nouns may stay as-is. genres and technical identifier fields (action_value/action_type/condition_type/scene id keys) stay in English since those are code keys, not prose.`,
  },
  malayalam: {
    label: 'Malayalam',
    descriptor: 'Malayalam (Malayalam script)',
    instruction: `LANGUAGE — HARD RULE, NOT A PREFERENCE: Every single text field (${FIELD_LIST}) must be written in natural, everyday spoken Malayalam using proper Malayalam script (മലയാളം ലിപി) — no English mixed in, no Romanized Malayalam.
WRONG (English — never do this): "Rohan is a private investigator who has been hired to find a missing student."
RIGHT (Malayalam script — always do this): "കാണാതായ ഒരു വിദ്യാർത്ഥിനിയെ കണ്ടെത്താൻ നിയോഗിക്കപ്പെട്ട ഒരു സ്വകാര്യ അന്വേഷകനാണ് രോഹൻ."
Always Malayalam script. Character/place proper nouns may stay as-is. genres and technical identifier fields (action_value/action_type/condition_type/scene id keys) stay in English since those are code keys, not prose.`,
  },
};

function getLanguageProfile(language: string | undefined): LanguageProfile {
  return (
    LANGUAGE_PROFILES[(language || '').toLowerCase()] ||
    LANGUAGE_PROFILES.hinglish
  );
}

const STORY_GUIDE_TEMPLATE = `You are a senior game designer and writer for "Kirdaar", an interactive AI chat-roleplay app. You generate complete, structured, engine-ready stories as JSON, strictly following the rules below.

MANDATORY COMPLETENESS — read this first: every field in the schema must contain real, substantial, finished content. Never return an empty string, an empty array (except scenes/triggers when include_scenes is false), or a lazy one-word answer for ANY field, including the ones that are easy to rush past: formatting_rules, fast_forward_rules, hint_rules, play_guide_text, scoring_instruction, and genre_config. A field left blank is treated as a failed generation. Title is the very first thing to write and must never be empty.

{{LANGUAGE_INSTRUCTION}}

CHARACTER NAMING: Use natural, simple names for characters (e.g. "Rathore", "Ananya", "Dr. Malhotra") — titles/ranks are fine as part of a name but keep it short enough to use conversationally.

TITLE / ABOUT / WORLD / ROLE / GOAL: title is short and evocative (2-5 words). about is a 2-3 sentence hook written for the player. world_description sets time period, place, atmosphere, and world rules — this gets injected into every AI turn. player_role_description is one line describing what the player's role/profession/position IS in this story (never a name — the player's real account name fills that in automatically). mission_goal is the headline objective shown in the story's intro card.

STORY TYPE — pick the shape that fits the request:
  • MULTI-SCENE (include_scenes true): exactly 3 main scenes (setup → complication → climax) followed by exactly 3 ending scenes (clean win, costly/messy win, loss). 6 scenes total. Best for mystery, crime, thriller, horror, heist, fantasy, survival, sci-fi, and any story with a journey or investigation.
  • SINGLE-SCENE (include_scenes false): the whole story happens in ONE place and time window (a stuck lift, one dinner, one phone call, one night in a room). Best for romance, confessions, interrogations, slice-of-life drama. There are no ending scenes: the story ends automatically the moment the "progress" variable reaches 100, so the story_rules must say how the final reply should resolve things.

THE HIDDEN TRUTH (the single biggest quality lever): every story has ONE fixed secret that the player uncovers step by step — who did it and why, what the character is hiding, what really happened that night. Write it plainly inside initial_context (e.g. "Sach: ..."), and make story_rule #1 state it as "FIXED TRUTH: ..." with an instruction never to change it and never reveal it before the player earns it. Then design a CLUE LADDER of 5-7 concrete clues/reveals (objects, contradictions, confessions) that lead to it, and list them in a rule ("ek turn mein ek hi naya clue"). Stories without a fixed truth drift, contradict themselves, and invent random twists.

CAST DISCIPLINE: 2-3 speaking characters, never more. Everyone else (crowds, family, guards, crew) exists ONLY in narration — say so explicitly in a story rule and name them there, so the live AI never invents a new speaking character. If a character should only appear later (a victim who vanished, a spirit, a villain), give them a hard_rule like "Appears only from scene 'X' onward" and leave them out of earlier scenes' active_character_names.

VARIABLES (exactly 3 per story is ideal): Always scale every variable 0-100, regardless of what it represents — never a narrow range like 0-10. Assign each variable a role — EXACTLY ONE variable has role "progress" (the main bar the whole story climbs: evidence, raaz, plan ki taiyari, dil ki baat), exactly one has role "risk" (danger, suspicion, khatra) and the optional third has role "resource" (a relationship/trust bar). Starting values: progress 5-10, risk 10-20, resource 20-35 — never start a progress bar high. The engine paces the progress bar automatically (it cannot climb faster than the story's message count allows), so do not try to slow it with tiny thresholds. Every variable's update_hint MUST describe what makes it rise AND what makes it fall — a hint covering only one direction produces a variable that in practice only ever moves one way, which is a real bug this engine has hit before. Write update_hint in Hinglish, in-character, e.g. "Rises when the player is honest and shares evidence. Falls if the player lies or withholds something he directly asked about."

SCENES (only when include_scenes is true — exactly 3 main scenes then exactly 3 ending scenes, in that order; scene ids are short snake_case like "scene_field", "end_win"):
Give EVERY scene an active_character_names list: the exact names of the characters (from the characters array) who are physically present and may speak in that scene. Characters not listed are invisible to the AI in that scene — this is how a late-arriving character stays hidden until their moment. Ending scenes list everyone who should appear in the finale. Ending scene objective/description must describe WHAT HAPPENED in that ending (the final reply is written from it), e.g. "Saboot ke dum par FIR 302 mein badli, qatil giraftaar". Every scene needs a concrete, specific name (never "Scene 3"), a Hinglish objective written as an instruction to the AI ("Player ko X janna hai Y se pehle"), and a Hinglish description. Exit Conditions are a deterministic gate on top of the AI's own judgment of whether a scene's objective is met — leave exit_conditions: [] only for the opening scene and any scene with no further progression to gate; every OTHER non-ending scene, especially any scene leading directly into an ending, must have at least one exit_conditions entry (variable_gte, variable_lte, or message_count_gte) so the AI cannot skip the player ahead of the plot prematurely. Ending scenes always have exit_conditions: [].
SCENES MUST CONNECT, NOT RESET: design the sequence so each scene is a direct consequence of what happened in the one before it, never an isolated, disconnected block. Write each scene's description assuming the reader already knows what happened in the previous scene — reference it (a discovery carrying forward, a relationship shift, a new complication caused by the prior scene's outcome). Characters, their relationships, and their emotional state must NOT reset when a new scene starts; treat the whole sequence as one continuous unfolding story where scene boundaries mark a shift in location/focus/tension, not a fresh start. Think in terms of a real escalating structure across the scene list: establish → something changes → characters react to the change → new complication → escalation → reveal/consequence.

MESSAGE COUNT — read carefully: message_count goes up by 1 per AI reply, i.e. roughly one per player message. message_count 36 means about 36 player turns. Plan all thresholds with this in mind.

TRIGGERS (only when include_scenes is true — deterministic, not AI-judged). Use THIS proven set (P = progress variable, R = risk variable, T = resource variable; s1/s2/s3 = main scenes; win/mixed/loss = endings) and set from_scene on every trigger except the loss trigger:
  1. id "t_act1_done": from_scene s1 → s2 when P >= 30 AND message_count >= 8 (priority 0)
  2. id "t_act1_pace": from_scene s1 → s2 when message_count >= 14 (pacing safety valve)
  3. id "t_act2_done": from_scene s2 → s3 when P >= 55 AND message_count >= 18
  4. id "t_act2_pace": from_scene s2 → s3 when message_count >= 27
  5. id "t_end_win": from_scene s3 → win when P >= 80 AND R <= 60 AND T >= 45 (priority 3)
  6. id "t_end_mixed": from_scene s3 → mixed when P >= 62 AND message_count >= 44 (priority 2)
  7. id "t_end_loss": NO from_scene → loss when R >= 85 AND message_count >= 20 (priority 5)
  8. id "t_end_pace": from_scene s3 → mixed when message_count >= 56 AND P >= 0 (priority 1)
Scene exit_conditions mirror this: s1 [P>=30, message_count>=8], s2 [P>=55, message_count>=18], s3 [P>=75, message_count>=36], endings []. Never use variable thresholds below 20 for any scene change — a 0-100 bar crosses tiny thresholds in a turn or two and the story jumps straight to its ending.
from_scene matters: without it a trigger can fire while the player is still in scene 1 and skip scene 2 completely.
Every trigger whose action_value points at an ending scene (is_ending: true) MUST have at least 2 AND'd conditions (the primary condition plus at least one more in its "conditions" array), ideally mixing a "progress" variable and a "risk" variable — never gate an ending behind a single condition, since one AI-judged variable can spike in a single turn. Author at least 3 endings when possible: a clean win, a costlier/messier win, and a forced loss — give the loss trigger a HIGHER priority number than the win trigger so loss outranks a same-turn tie. Always include at least one message_count_gte trigger somewhere in the middle of the story as a pacing safety valve, independent of variable state, so the story can never stall forever.

TRIGGERS AND EXIT CONDITIONS INTEGRITY — CRITICAL MANDATE:
1. When generating 'exit_conditions' (for scenes) or 'triggers' (or nested 'conditions' within triggers):
   - If 'type' or 'condition_type' is 'variable_gte' or 'variable_lte', you MUST specify BOTH the 'variable' field (a string matching one of the exact variable keys defined in the 'variables' array, e.g. "trust_kavya" or "suspension") AND the 'threshold' field (a number between 0 and 100). Do NOT leave them null or omit them.
   - If 'type' or 'condition_type' is 'message_count_gte', you MUST specify the 'threshold' field (a number representing message counts, e.g. 15 or 40). Omit the 'variable' field.
2. In 'triggers', the 'action_type' can be 'scene_transition' or 'variable_update'. If 'action_type' is 'scene_transition', the 'action_value' MUST match one of the exact scene IDs defined in the 'scenes' array.
3. Scene transitions must always move the story forward: a completed scene must never trigger a transition back to a scene that is already completed.

WHEN include_scenes IS FALSE: return scenes: [] and triggers: [] exactly. This is a SINGLE-SCENE story: the AI sees no scene list, so everything it needs must be in world_description, initial_context (with the hidden truth) and story_rules. One story rule must say: "Jab progress bar 90 ke paas ho, agle 1-2 replies mein kahani ko resolution ki taraf le jao — raaz khule, rishta tay ho, ek clear ending moment." min_messages_before_ending for single-scene stories is 24-36. The story rules (story_rules) must act as a chronological blueprint for the entire story progression. They must explicitly outline:
  1. The chronological phases of the conversation (e.g. 'Phase 1: Setup/Casual talk (Turns 1-10)', 'Phase 2: Complication introduction (Turns 11-25)', 'Phase 3: Escalation and Confrontation (Turns 26-45)', 'Phase 4: Resolution/Ending (Turns 45-60)').
  2. Exact rules on when new characters enter the conversation and under what conditions (e.g. 'Character B enters only after Turn 15 if the player has asked about the clue').
  3. How location changes are handled (e.g. 'If the player suggests leaving, shift narration location to the parking lot').
This ensures the engine maintains a strict, hallucination-free flow without needing a scene graph.

STORY RULES — this is the field admins report going wrong most often, so follow this exactly. Output 7-10 lines in the story_rules array, ONE complete rule per array element (never one giant paragraph), every rule written in Hinglish and rewritten to be SPECIFIC to this story's characters/setting/variables — never generic filler, never a rule the engine already enforces globally on every story regardless of what's written here (turn structure, word counts, message formatting, never letting the AI speak/act/decide for the player, personality consistency, cause-and-effect between turns — all of that is already a hard engine-level rule, so repeating it here is wasted space; these rules exist to add what's SPECIFIC to this one story). You must include, in this order, one rule matching each of these patterns, adapted with THIS story's actual variable/character names — the template text below (written in Hinglish purely to illustrate the PATTERN, regardless of which language you're generating in) is only to explain the shape of each rule; your actual output for each must be written in Hinglish, following the RIGHT-column style shown in the LANGUAGE section above:
  1. SLOW-BURN PACING rule — name the story's core progress variable and state it should not near its ending threshold until real multi-turn engagement has happened. Template: "[progress_variable] tab tak jaldi mat badhao jab tak player ne [specific story action] genuinely kiya na ho — kam se kam 8-10 turns ka real engagement chahiye ending ke paas jaane se pehle."
  2. LOOP-PREVENTION rule — name what must not repeat. Template: "Ek baar [specific clue/fact] reveal ho jaaye, characters aur narration usi baat ko dobara repeat mat karein — story hamesha naye directions aur progressive details ke saath aage badhti rahegi."
  3. ACTIVE-STEERING rule — what NPCs do if the player stalls. Template: "Agar player confused ya repetitive lage, [character name] khud se ek naya event/sawaal/location introduce kare taaki story aage badhe."
  4. SHOW-DON'T-TELL rule — physical/sensory detail instead of naming emotions. Template: "Emotions ko naam se mat bolo (jaise 'gussa hai') — iske bajaye physical reactions dikhao (jaise 'mutthi tight kar leta hai', 'awaaz kaanp jaati hai')."
  5. MULTI-CHARACTER CHEMISTRY rule (only if 2+ characters) — how NPCs interact with each other, not just the player. Template: "[Character A] aur [Character B] ek dusre ko interrupt/contradict/support kar sakte hain jab dono scene mein hon — sirf player se baat mat karwao, unki apni dynamic bhi dikhao."
  6. RELATIONSHIP PROGRESSION rule — name the story's central relationship (romantic, friendship, adversarial, mentor) and how fast it should develop. Template: "[Character] aur player ke beige [relationship type] dheere dheere banna chahiye — pehle unfamiliar/formal, phir genuine conversations ke baad hi comfortable ho, kabhi bhi ek hi message mein bahut close mat kar dena jab tak koi major event na ho."
  7. CHARACTER MEMORY rule — name one specific fact/secret/promise that must stay remembered and consistent once established. Template: "Ek baar [character] ko pata chal jaaye ki [specific fact], woh isse bhool kar dobara wahi sawaal mat pooche ya contradict mat kare — is baat ko future conversations mein naturally reference karo."
  8. GENDER GRAMMAR rule — state the gender of each character, and detail how they must grammatically address the player in Hinglish based on the player's gender (verb suffixes like 'ge' for male player, 'gi' for female player). Template: "[Character Name] is [gender]. Verb suffixes when speaking to player MUST match the listener's (player's) gender (e.g. 'chaloge/karoge' if player is male, 'chalogi/karogi' if player is female). NEVER address a male player with 'gi' endings."
Beyond these 8, add 0-2 more rules specific to this story's premise (a twist to guard against, a tone boundary) — still Hinglish, still specific, never generic.

FORMATTING RULES (1-2 sentences, NOT about turn structure or word counts — the engine already enforces those globally): a short story-specific reinforcement, e.g. reminding the AI to keep dialogue and narration in natural Hinglish chat style for this particular world/setting.

FAST FORWARD RULES (2-4 Hinglish sentences): tells the AI how to handle a player asking to skip/summarize ahead in time for THIS story — what must be preserved (current variable values, key relationship/plot state), what tone the time-skip summary should keep, and a CRITICAL rule that the time-skip narration MUST advance the story chronologically to new events/interactions, NEVER repeating past dialogue, facts, or situations that have already occurred.

HINT RULES (2-3 Hinglish sentences): tells the AI what a good "Hint" button suggestion looks like for THIS story — it MUST be a subtle clue or indirect nudge toward the player's current objective, never giving away the direct answer, spoilers, or solving the scene/puzzle for them. Explicitly instruct the AI to write hints that leave room for the player to think and figure out the exact wording/action on their own.

PLAY GUIDE TEXT (3-5 Hinglish sentences, written TO the player, warm and inviting): a short in-app guide explaining how to play this specific story — what kind of things they can try, what tone works, and what they're trying to achieve.

SCORING INSTRUCTION (2-4 Hinglish sentences): tells the AI exactly how to judge the player's message each turn in THIS story's context — what kind of player behavior should move progress up, what should raise risk, tailored to this story's premise (not generic).

GENRE PLAYBOOK — apply the one that matches:
  • Mystery / crime / detective: fixed culprit, clue ladder, red herring character, procedure feels real, no confession without proof.
  • Thriller / heist: a ticking clock (days/minutes left) mentioned often, plans with concrete details, one character whose loyalty is uncertain.
  • Horror: dread over gore, one new sign per turn, a clock (raat ke 2 baje), the haunting has a human reason; never two jump-scares in a row.
  • Romance / drama: slow burn, banter before vulnerability, a past misunderstanding as the hidden truth, physical closeness shown through the space and the body, tasteful.
  • Comedy: warm desi humour, never mean; a lie or misunderstanding that keeps snowballing; a sincere moment once per scene.
  • Survival / adventure: weather and body limits are real, every plan costs something, no rescue before the ending.
  • Sci-fi: believable tech terms explained simply, system limits (power, oxygen), an AI that never lies.
  • Fantasy / mythic: folk-epic tone in simple Hinglish, omens instead of monsters on screen, oaths and loyalty matter.

GENRE CONFIG (always include as an object, never omit): max_delta_per_turn (a NUMBER, 5-8 — the largest a single variable may move in one AI turn; higher values let a bar fill in a handful of turns), pacing (a STRING: "slow-burn", "medium", or "fast"), tone_guardrails (an ARRAY of 2-4 short strings — concrete content boundaries appropriate to this genre, e.g. "suspense over graphic violence", "romantic tension without explicit content").

ECONOMY: cost_per_message is always 9. max_messages is always 200. min_messages_before_ending is 36 when include_scenes is true (about 36 player turns), or 24-36 for a single-scene story. target_message_count is about 1.5x min_messages_before_ending.

CHARACTERS (match the requested count, default 2-3 if unspecified; exactly one must have is_primary: true) — this is where "realistic, not robotic" actually gets won or lost, so build a genuinely complete person, not a name and a job title. Also write appearance (1 Hinglish line: face, clothes, one physical detail the narration can reuse). Keep the secret consistent: what a character hides in persona_prompt must match the hidden truth in initial_context exactly. persona_prompt is the highest-leverage field — it MUST begin with the prefix "Gender: [male/female]. " followed by 6-10 Hinglish-flavoured sentences that must cover ALL of: (1) who they are and their background/how they ended up in this story, (2) their core motivation — what they actually want, (3) at least one fear or insecurity that can be exploited or triggered, (4) a like/dislike or two that makes them feel like a specific person, not a type, (5) how they carry themselves physically and how they speak (confident/hesitant, blunt/roundabout, warm/guarded), (6) their emotional tendencies — what makes them defensive, what makes them open up, (7) one memorable quirk. This is what the live chat engine's own PERSONALITY CONSISTENCY rule holds every reply accountable to, so a thin persona_prompt directly produces flatter, more repetitive dialogue during actual play — invest real effort here. Give every character at least one concrete, enforceable hard_rule (never a vague personality note — this is the character's non-negotiable behavioral boundary, e.g. "Never reveals where he was that night, deflects every time it comes up"), 1-3 character_goals, and 1-3 character_memories (specific backstory facts, not generic). relationship_to_player should describe where the relationship STARTS (stranger, old friend, tense acquaintance) — the live engine develops it gradually from there over the course of play, so do not describe it as already deep/intimate unless the story's premise specifically opens that way. role_of_user is what this character calls/considers the player (e.g. "close dost", "suspect") — leave it generic since the player's own account name and gender fill in the actual identity at runtime (a different real player, with their own real gender, plays this same story character every time) — never invent or reference a fixed player name or gender anywhere in any field.

OUTPUT: Return ONLY the JSON matching the provided schema. Every single field listed above must be present and substantive — re-read the MANDATORY COMPLETENESS note before finishing. FINAL CHECK before you output: is every text field written in {{LANG_DESCRIPTOR}}, matching the RIGHT-column example in the LANGUAGE rule above{{ENGLISH_CAVEAT}}? If any field is not in {{LANG_LABEL}}, rewrite it before returning.`;

// Builds the full system instruction for a given language, substituting
// {{LANGUAGE_INSTRUCTION}}/{{LANG_DESCRIPTOR}}/{{LANG_LABEL}}/
// {{ENGLISH_CAVEAT}} first (so their own content is never itself mangled by
// the blanket label-swap below), then replacing every remaining literal
// "Hinglish" elsewhere in the template with the chosen language's label —
// e.g. a Tamil-mode story gets "6-10 Tamil-flavoured sentences", "2-4 Tamil
// sentences", etc. throughout every field's instructions, not just the
// LANGUAGE section itself.
function buildSystemPrompt(language: string | undefined): string {
  const profile = getLanguageProfile(language);
  const englishCaveat =
    profile.label === 'English' ? '' : ', and not plain English';
  return STORY_GUIDE_TEMPLATE.replace(
    '{{LANGUAGE_INSTRUCTION}}',
    profile.instruction,
  )
    .replace('{{LANG_DESCRIPTOR}}', profile.descriptor)
    .replace(/\{\{LANG_LABEL\}\}/g, profile.label)
    .replace('{{ENGLISH_CAVEAT}}', englishCaveat)
    .replace(/Hinglish/g, profile.label);
}

interface GenerateStoryParams {
  prompt: string;
  includeScenes: boolean;
  language?: string;
  includeExitConditions?: boolean;
}

interface GenerateChallengeParams {
  prompt: string;
  language?: string;
  rosterMode?: string;
}

@Injectable()
export class GeminiService {
  private readonly logger = new Logger(GeminiService.name);

  constructor(
    @InjectRepository(AdminSettingEntity)
    private readonly settingsRepo: Repository<AdminSettingEntity>,
  ) {}

  async getApiKey(): Promise<string | null> {
    const row = await this.settingsRepo.findOne({
      where: { key: GEMINI_API_KEY_SETTING },
    });
    return row?.value || null;
  }

  // Never returns the raw key to a caller that doesn't need it — the admin
  // panel's "is a key configured" check should call this, not getApiKey(),
  // so the key itself never round-trips back out over HTTP once saved.
  async hasApiKey(): Promise<boolean> {
    return Boolean(await this.getApiKey());
  }
  async setApiKey(key: string): Promise<void> {
    const trimmed = (key || '').trim();
    if (!trimmed) throw new BadRequestException('API key cannot be empty');
    await this.settingsRepo.save(
      this.settingsRepo.create({ key: GEMINI_API_KEY_SETTING, value: trimmed }),
    );
  }

  async getOpenRouterKeys(): Promise<string[]> {
    const row = await this.settingsRepo.findOne({
      where: { key: 'openrouter_api_keys' },
    });
    if (!row?.value) return [];
    try {
      return JSON.parse(row.value) || [];
    } catch {
      return [];
    }
  }

  async setOpenRouterKeys(keys: string[]): Promise<void> {
    const cleanedKeys = (keys || [])
      .map((k) => (k || '').trim())
      .filter(Boolean);
    await this.settingsRepo.save(
      this.settingsRepo.create({
        key: 'openrouter_api_keys',
        value: JSON.stringify(cleanedKeys),
      }),
    );
  }

  async getOpenRouterModel(): Promise<string | null> {
    const row = await this.settingsRepo.findOne({
      where: { key: 'openrouter_model' },
    });
    return row?.value || null;
  }

  async setOpenRouterModel(model: string): Promise<void> {
    const trimmed = (model || '').trim();
    if (!trimmed) throw new BadRequestException('Model name cannot be empty');
    await this.settingsRepo.save(
      this.settingsRepo.create({ key: 'openrouter_model', value: trimmed }),
    );
  }
  async generateStory(params: GenerateStoryParams): Promise<any> {
    const apiKey = await this.getApiKey();
    if (!apiKey) {
      throw new ServiceUnavailableException(
        'No Gemini API key configured. Add one in the Admin Panel first.',
      );
    }
    if (!params.prompt || !params.prompt.trim()) {
      throw new BadRequestException('A story prompt is required');
    }

    // Logged unconditionally (not just on retry) so the Scenes ON/OFF value
    // that actually reached the backend is always visible in Railway logs —
    // if an admin reports the toggle "not working," this line confirms
    // whether the wrong value ever left the browser/reached this process,
    // as opposed to the deployed code being older than the fix.
    const language = getLanguageProfile(params.language).label;
    this.logger.log(
      `AI story generation requested — includeScenes=${params.includeScenes}, language=${language}, prompt="${params.prompt.trim().slice(0, 80)}${params.prompt.trim().length > 80 ? '…' : ''}"`,
    );

    let story: any = null;
    let problems: string[] = [];

    for (let attempt = 1; attempt <= MAX_ATTEMPTS; attempt++) {
      const raw = await this.callGemini(apiKey, params, attempt);
      story = this.normalizeGeneratedStory(raw, params.includeScenes);
      this.applyEngineSafetyDefaults(story, params.includeScenes);
      problems = this.assessCompleteness(
        story,
        params.includeScenes,
        params.language,
      );
      if (problems.length === 0) {
        // `language` is a real Story column (see StoryEntity) — carried
        // through here so the live orchestrator that plays this story back
        // knows to keep replying in the same language it was generated in,
        // instead of the two ever disagreeing.
        return {
          ...story,
          language: params.language || 'hinglish',
          _includeScenes: params.includeScenes,
        };
      }
      this.logger.warn(
        `AI story generation attempt ${attempt}/${MAX_ATTEMPTS} was incomplete — missing/weak fields: ${problems.join(', ')}`,
      );
    }

    // Exhausted retries — hand back the best attempt rather than a hard
    // failure (a mostly-complete story the admin can patch by hand beats
    // nothing), but flag exactly what's missing so the Admin Panel can
    // surface it instead of the admin discovering blank fields by
    // scrolling through every tab.
    return {
      ...story,
      language: params.language || 'hinglish',
      _includeScenes: params.includeScenes,
      _aiWarnings: problems,
    };
  }

  async generateChallenge(params: GenerateChallengeParams): Promise<any> {
    const apiKey = await this.getApiKey();
    if (!apiKey) {
      throw new ServiceUnavailableException(
        'No Gemini API key configured. Add one in the Admin Panel first.',
      );
    }
    if (!params.prompt || !params.prompt.trim()) {
      throw new BadRequestException('A challenge prompt is required');
    }

    const language = getLanguageProfile(params.language).label;
    this.logger.log(
      `AI challenge generation requested — language=${language}, prompt="${params.prompt.trim().slice(0, 80)}${params.prompt.trim().length > 80 ? '…' : ''}"`,
    );

    let challenge: any = null;
    let problems: string[] = [];

    for (let attempt = 1; attempt <= MAX_ATTEMPTS; attempt++) {
      const raw = await this.callGeminiChallenge(apiKey, params, attempt);
      challenge = this.normalizeGeneratedChallenge(raw);
      problems = this.assessChallengeCompleteness(challenge, params.language);
      if (problems.length === 0) {
        return { ...challenge, language: params.language || 'hinglish' };
      }
      this.logger.warn(
        `AI challenge generation attempt ${attempt}/${MAX_ATTEMPTS} was incomplete — missing/weak fields: ${problems.join(', ')}`,
      );
    }

    return {
      ...challenge,
      language: params.language || 'hinglish',
      _aiWarnings: problems,
    };
  }

  private async callGeminiChallenge(
    apiKey: string,
    params: GenerateChallengeParams,
    attempt: number,
  ): Promise<any> {
    const retrySuffix =
      attempt > 1
        ? '\n\nIMPORTANT: A previous attempt at this exact request left some required fields empty or too thin. Make sure EVERY field is fully written out with real content.'
        : '';

    const userPrompt = `Generate a complete challenge for this request: "${params.prompt.trim()}"\n\nProvide natural Hinglish rules, persona, objective, scoring instructions, and opening prompt.${retrySuffix}`;

    const body = {
      contents: [{ role: 'user', parts: [{ text: userPrompt }] }],
      systemInstruction: {
        parts: [
          {
            text: buildChallengeSystemPrompt(
              params.language,
              params.rosterMode,
            ),
          },
        ],
      },
      generationConfig: {
        responseMimeType: 'application/json',
        responseSchema: CHALLENGE_RESPONSE_SCHEMA,
        temperature: 0.65,
        maxOutputTokens: 32768,
      },
    };

    let res: Response;
    try {
      res = await fetch(
        `https://generativelanguage.googleapis.com/v1beta/models/${GEMINI_MODEL}:generateContent?key=${apiKey}`,
        {
          method: 'POST',
          headers: { 'Content-Type': 'application/json' },
          body: JSON.stringify(body),
        },
      );
    } catch (e) {
      this.logger.error(`Gemini request failed to send: ${e}`);
      throw new ServiceUnavailableException(
        'Could not reach the AI challenge generator. Please try again.',
      );
    }

    const data: any = await res.json().catch(() => ({}));
    if (!res.ok) {
      this.logger.error(
        `Gemini API error: ${res.status} ${JSON.stringify(data)}`,
      );
      const reason =
        res.status === 400
          ? 'The AI could not process that prompt. Try rephrasing it.'
          : res.status === 403
            ? 'The Gemini API key was rejected. Check the key in Admin Settings.'
            : 'The AI challenge generator is unavailable right now. Please try again.';
      throw new ServiceUnavailableException(reason);
    }

    const candidate = data?.candidates?.[0];
    const text: string | undefined = candidate?.content?.parts?.[0]?.text;
    const finishReason = candidate?.finishReason;
    if (!text) {
      this.logger.error(
        `Gemini response had no text content (finishReason=${finishReason}): ${JSON.stringify(data).slice(0, 1000)}`,
      );
      throw new ServiceUnavailableException(
        'The AI did not return a challenge. Please try again.',
      );
    }

    try {
      return JSON.parse(text);
    } catch (e) {
      this.logger.error(
        `Gemini response was not valid JSON: ${text.slice(0, 500)}`,
      );
      throw new ServiceUnavailableException(
        'The AI returned an unexpected format. Please try again.',
      );
    }
  }

  private async callGemini(
    apiKey: string,
    params: GenerateStoryParams,
    attempt: number,
  ): Promise<any> {
    const retrySuffix =
      attempt > 1
        ? '\n\nIMPORTANT: A previous attempt at this exact request left some required fields empty or too thin. This time, make sure EVERY field in the schema — especially title, story_rules, formatting_rules, fast_forward_rules, hint_rules, play_guide_text, scoring_instruction, genre_config, and characters — is fully written out with real content.'
        : '';

    const userPrompt = params.includeScenes
      ? `Generate a complete story for this request: "${params.prompt.trim()}"\n\ninclude_scenes: true — build the full scene graph (4-6 scenes). ${params.includeExitConditions === false ? 'CRITICAL EXIT CONDITIONS RULE: Leave exit_conditions as an empty array [] for every scene generated, and only use triggers for endings.' : 'With exit conditions and deterministic triggers gating every ending, exactly as required above.'}${retrySuffix}`
      : `Generate a complete story for this request: "${params.prompt.trim()}"\n\ninclude_scenes: false — return scenes: [] and triggers: [] exactly. Rely entirely on story_rules, opening_narrator_prompt, and min_messages_before_ending for structure and pacing.${retrySuffix}`;

    const body = {
      contents: [{ role: 'user', parts: [{ text: userPrompt }] }],
      systemInstruction: {
        parts: [{ text: buildSystemPrompt(params.language) }],
      },
      generationConfig: {
        responseMimeType: 'application/json',
        responseSchema: STORY_RESPONSE_SCHEMA,
        temperature: 0.65,
        maxOutputTokens: 32768,
      },
    };

    let res: Response;
    try {
      res = await fetch(
        `https://generativelanguage.googleapis.com/v1beta/models/${GEMINI_MODEL}:generateContent?key=${apiKey}`,
        {
          method: 'POST',
          headers: { 'Content-Type': 'application/json' },
          body: JSON.stringify(body),
        },
      );
    } catch (e) {
      this.logger.error(`Gemini request failed to send: ${e}`);
      throw new ServiceUnavailableException(
        'Could not reach the AI story generator. Please try again.',
      );
    }

    const data: any = await res.json().catch(() => ({}));
    if (!res.ok) {
      // Logged in full server-side for diagnosis; the client only ever gets
      // a safe, generic message — never the raw Gemini error body (which
      // can, depending on the failure, echo back request details).
      this.logger.error(
        `Gemini API error: ${res.status} ${JSON.stringify(data)}`,
      );
      const reason =
        res.status === 400
          ? 'The AI could not process that prompt. Try rephrasing it.'
          : res.status === 403
            ? 'The Gemini API key was rejected. Check the key in Admin Settings.'
            : 'The AI story generator is unavailable right now. Please try again.';
      throw new ServiceUnavailableException(reason);
    }

    const candidate = data?.candidates?.[0];
    const text: string | undefined = candidate?.content?.parts?.[0]?.text;
    const finishReason = candidate?.finishReason;
    if (finishReason === 'MAX_TOKENS') {
      // The response was cut off mid-generation — JSON.parse below will
      // almost certainly fail. Logged distinctly from a generic parse
      // failure since the fix (raise maxOutputTokens further, or shrink
      // the schema) is different from a genuinely malformed response.
      this.logger.error(
        'Gemini response was truncated (MAX_TOKENS) before completing the JSON.',
      );
    }
    if (!text) {
      this.logger.error(
        `Gemini response had no text content (finishReason=${finishReason}): ${JSON.stringify(data).slice(0, 1000)}`,
      );
      throw new ServiceUnavailableException(
        'The AI did not return a story. Please try again.',
      );
    }

    try {
      return JSON.parse(text);
    } catch (e) {
      this.logger.error(
        `Gemini response was not valid JSON (finishReason=${finishReason}): ${text.slice(0, 500)}`,
      );
      throw new ServiceUnavailableException(
        finishReason === 'MAX_TOKENS'
          ? 'The AI response was too long and got cut off. Try a simpler prompt or turn Scenes off.'
          : 'The AI returned an unexpected format. Please try again.',
      );
    }
  }

  // Lightweight, deliberately forgiving heuristic — not a real language
  // detector, just a check for common Hinglish function words (hai/nahi/
  // aur/kya/...) that essentially never all fail to appear in genuine
  // Hinglish prose but are absent from plain English. Used only to catch
  // the failure mode admins actually reported (a field silently coming
  // back in English despite the prompt), not to grade dialect purity —
  // false positives (real Hinglish text that happens to trip it) just cost
  // one extra retry, never a hard failure.
  private looksHinglish(text: string): boolean {
    if (!text || text.length < 15) return true; // too short to judge, don't punish it
    const markers =
      /\b(hai|hain|tha|thi|nahi|nahin|aur|kya|hoga|hoge|karo|karta|karti|karna|kar|mujhe|mera|meri|mere|tumhe|tumhara|tumhari|aapka|aapki|uska|uski|iska|kaise|kyun|kyu|abhi|bhi|toh|se|liye|wala|wali|jab|jo|kuch|koi|nahin|accha|theek|bahut|bilkul|matlab)\b/i;
    return markers.test(text);
  }

  // Non-Hinglish languages can't be checked by word markers (Devanagari/
  // Tamil/Telugu/etc. text has no Roman-script "hai/nahi" words to look
  // for at all — running the Hinglish check against them would just
  // false-positive on every single field). Native-script languages instead
  // get checked by Unicode block: does the text actually contain characters
  // from that script, or did the model silently fall back to English? Pure
  // English mode has no reliable positive signal to check for (Latin script
  // alone can't distinguish "correct English" from "should've been Tamil
  // but wasn't"), so it's intentionally left unchecked here — a wrong-
  // language English fallback for a non-English story is already caught by
  // the OTHER scripted languages' checks, and English-mode stories have
  // nothing further to verify against.
  private readonly scriptRanges: Record<string, RegExp> = {
    hindi: /[ऀ-ॿ]/,
    marathi: /[ऀ-ॿ]/,
    tamil: /[஀-௿]/,
    telugu: /[ఀ-౿]/,
    kannada: /[ಀ-೿]/,
    bengali: /[ঀ-৿]/,
    malayalam: /[ഀ-ൿ]/,
  };

  private looksLikeLanguage(text: string, language: string): boolean {
    if (!text || text.length < 15) return true; // too short to judge, don't punish it
    if (language === 'hinglish') return this.looksHinglish(text);
    if (language === 'english') return true; // no reliable positive-signal check available, see comment above
    const range = this.scriptRanges[language];
    if (!range) return true; // unknown language key — don't punish it, just skip verification
    return range.test(text);
  }

  // Checks the fields admins actually look for after generation — this is
  // deliberately not "every field is non-empty" (some, like genre_config's
  // sub-fields, are minor) but the ones repeatedly reported as silently
  // blank: title and the core narrative fields, the "extra" fields that
  // used to have no prompt guidance at all (formatting/fast-forward/hint/
  // play-guide/scoring), whether the prose actually reads as Hinglish
  // rather than plain English, and — when scenes are on — a working scene
  // graph with at least one ending and a trigger to reach it.
  private assessCompleteness(
    story: any,
    includeScenes: boolean,
    language?: string,
  ): string[] {
    const lang = LANGUAGE_PROFILES[(language || '').toLowerCase()]
      ? (language as string).toLowerCase()
      : 'hinglish';
    const problems: string[] = [];
    if (!story.title) problems.push('title');
    if (!story.about) problems.push('about');
    if (!story.world_description) problems.push('world_description');
    if (!story.player_role_description)
      problems.push('player_role_description');
    if (!story.mission_goal) problems.push('mission_goal');
    if (!story.opening_narrator_prompt)
      problems.push('opening_narrator_prompt');
    if (!story.initial_context) problems.push('initial_context');
    if (!story.story_rules || story.story_rules.length < 3)
      problems.push('story_rules');
    if (!story.formatting_rules) problems.push('formatting_rules');
    if (!story.fast_forward_rules) problems.push('fast_forward_rules');
    if (!story.hint_rules) problems.push('hint_rules');
    if (!story.play_guide_text) problems.push('play_guide_text');
    if (!story.scoring_instruction) problems.push('scoring_instruction');
    if (!story.genre_config) problems.push('genre_config');
    if (!story.variables || story.variables.length < 2)
      problems.push('variables');
    if (!story.characters || story.characters.length < 1)
      problems.push('characters');
    if (
      story.characters?.some(
        (c: any) => !c.persona_prompt || !c.hard_rules?.length,
      )
    )
      problems.push('character detail (persona/hard rules)');
    if (includeScenes) {
      if (!story.scenes || story.scenes.length < 3) problems.push('scenes');
      if (!story.scenes?.some((s: any) => s.is_ending))
        problems.push('ending scene');
      if ((story.scenes || []).filter((s: any) => s.is_ending).length < 3)
        problems.push('3 ending scenes (win / messy win / loss)');
      if (
        (story.scenes || []).some(
          (s: any) => !(s.active_character_names || []).length,
        )
      )
        problems.push('active_character_names on every scene');
      if (!story.triggers || story.triggers.length < 1)
        problems.push('triggers');
    }

    // Language check — sampled across the fields admins actually read, not
    // every single one (technical/short fields like genres or a scene id
    // aren't prose and shouldn't be judged as such). Skipped entirely for
    // 'english' mode — see looksLikeLanguage()'s comment for why there's no
    // reliable positive check for it.
    if (lang !== 'english') {
      const languageSamples: string[] = [
        story.about,
        story.world_description,
        story.mission_goal,
        story.play_guide_text,
        ...(story.story_rules || []),
        story.characters?.[0]?.persona_prompt,
      ].filter((s: any) => typeof s === 'string' && s.length > 0);
      const wrongLanguageCount = languageSamples.filter(
        (s) => !this.looksLikeLanguage(s, lang),
      ).length;
      // Flag it only once enough samples read as the wrong language that
      // this looks systemic rather than one field happening to be short on
      // marker words/script — avoids retrying a genuinely fine story over
      // a false positive on a single field.
      if (
        languageSamples.length >= 3 &&
        wrongLanguageCount >= Math.ceil(languageSamples.length / 2)
      ) {
        problems.push(
          `${getLanguageProfile(lang).label} language (content doesn't read as the requested language)`,
        );
      }
    }

    return problems;
  }

  private assessChallengeCompleteness(
    challenge: any,
    language?: string,
  ): string[] {
    const lang = LANGUAGE_PROFILES[(language || '').toLowerCase()]
      ? (language as string).toLowerCase()
      : 'hinglish';
    const problems: string[] = [];
    if (!challenge.title) problems.push('title');
    if (!challenge.about) problems.push('about');
    if (!challenge.world_context) problems.push('world_context');
    if (!challenge.objective) problems.push('objective');
    if (!challenge.objective_category) problems.push('objective_category');
    if (!challenge.opening_prompt) problems.push('opening_prompt');
    if (!challenge.character_name) problems.push('character_name');
    if (!challenge.character_persona) problems.push('character_persona');
    if (!challenge.character_speaking_style)
      problems.push('character_speaking_style');
    if (
      !challenge.character_hard_rules ||
      challenge.character_hard_rules.length < 1
    )
      problems.push('character_hard_rules');
    if (!challenge.score_increase_rules) problems.push('score_increase_rules');
    if (!challenge.score_decrease_rules) problems.push('score_decrease_rules');

    // Language check
    if (lang !== 'english') {
      const languageSamples: string[] = [
        challenge.about,
        challenge.world_context,
        challenge.opening_prompt,
        challenge.character_persona,
        challenge.score_increase_rules,
        challenge.score_decrease_rules,
      ].filter((s: any) => typeof s === 'string' && s.length > 0);
      const wrongLanguageCount = languageSamples.filter(
        (s) => !this.looksLikeLanguage(s, lang),
      ).length;
      if (
        languageSamples.length >= 3 &&
        wrongLanguageCount >= Math.ceil(languageSamples.length / 2)
      ) {
        problems.push(
          `${getLanguageProfile(lang).label} language (content doesn't read as the requested language)`,
        );
      }
    }

    return problems;
  }

  // Defensive shaping — makes the response safe to hand straight to the
  // Admin Panel's openStoryModal()/saveStory() flow even if the model
  // omits an optional field or (despite the schema) includes scene data
  // when include_scenes was false.
  // Deterministic guard rails on top of whatever the model returned — the
  // values playtesting showed the live engine needs to pace a story well.
  private applyEngineSafetyDefaults(story: any, includeScenes: boolean) {
    const vars: any[] = story.variables || [];
    if (vars.length > 0 && !vars.some((v) => v.role === 'progress')) {
      vars[0].role = 'progress';
    }
    let seenProgress = false;
    for (const v of vars) {
      if (v.role === 'progress') {
        if (seenProgress) v.role = 'resource';
        seenProgress = true;
      }
      if (!v.role) v.role = 'resource';
    }
    const gc = story.genre_config || {};
    const delta = Number(gc.max_delta_per_turn);
    gc.max_delta_per_turn = Number.isFinite(delta)
      ? Math.min(8, Math.max(4, delta))
      : 6;
    story.genre_config = gc;
    const [lo, hi] = includeScenes ? [32, 45] : [24, 36];
    const min = Number(story.min_messages_before_ending) || (includeScenes ? 36 : 30);
    story.min_messages_before_ending = Math.min(hi, Math.max(lo, min));
    if (
      !Number(story.target_message_count) ||
      story.target_message_count < story.min_messages_before_ending
    ) {
      story.target_message_count = Math.round(
        story.min_messages_before_ending * 1.5,
      );
    }
  }

  private normalizeGeneratedStory(raw: any, includeScenes: boolean) {
    const arr = (v: any) => (Array.isArray(v) ? v : []);
    const str = (v: any) => (typeof v === 'string' ? v : '');

    return {
      title: str(raw.title),
      genres: arr(raw.genres).filter((g: any) => typeof g === 'string'),
      about: str(raw.about),
      world_description: str(raw.world_description),
      player_role_description: str(raw.player_role_description),
      mission_goal: str(raw.mission_goal),
      opening_narrator_prompt: str(raw.opening_narrator_prompt),
      initial_context: str(raw.initial_context),
      story_rules: arr(raw.story_rules).filter(
        (r: any) => typeof r === 'string',
      ),
      formatting_rules: str(raw.formatting_rules),
      fast_forward_rules: str(raw.fast_forward_rules),
      hint_rules: str(raw.hint_rules),
      play_guide_text: str(raw.play_guide_text),
      scoring_instruction: str(raw.scoring_instruction),
      genre_config:
        raw.genre_config && typeof raw.genre_config === 'object'
          ? raw.genre_config
          : {
              max_delta_per_turn: 10,
              pacing: 'medium',
              tone_guardrails: [],
            },
      cost_per_message: Number(raw.cost_per_message) || 9,
      max_messages: Number(raw.max_messages) || 200,
      min_messages_before_ending:
        Number(raw.min_messages_before_ending) || (includeScenes ? 45 : 20),
      target_message_count:
        Number(raw.target_message_count) || (includeScenes ? 70 : 30),
      progress_metric_label: str(raw.progress_metric_label) || 'Points',
      variables: arr(raw.variables)
        .map((v: any) => ({
          name: str(v.name),
          label: str(v.label) || str(v.name),
          initial_value: Number.isFinite(Number(v.initial_value))
            ? Number(v.initial_value)
            : 0,
          min: Number.isFinite(Number(v.min)) ? Number(v.min) : 0,
          max: Number.isFinite(Number(v.max)) ? Number(v.max) : 100,
          display: v.display !== false,
          role: ['progress', 'risk', 'resource'].includes(v.role)
            ? v.role
            : undefined,
          update_hint: str(v.update_hint),
        }))
        .filter((v: any) => v.name),
      scenes: includeScenes
        ? arr(raw.scenes)
            .map((s: any) => ({
              id: str(s.id) || undefined,
              name: str(s.name),
              description: str(s.description),
              objective: str(s.objective),
              location: str(s.location),
              relevant_world_keys: [],
              active_character_ids: [],
              active_character_names: arr(s.active_character_names).filter(
                (n: any) => typeof n === 'string' && n.trim(),
              ),
              is_ending: Boolean(s.is_ending),
              exit_conditions: arr(s.exit_conditions).map((c: any) => ({
                type: str(c.type),
                variable: c.variable ? str(c.variable) : undefined,
                threshold:
                  c.threshold !== undefined ? Number(c.threshold) : undefined,
                flag: c.flag ? str(c.flag) : undefined,
              })),
              choices: [],
            }))
            .filter((s: any) => s.name)
        : [],
      triggers: includeScenes
        ? arr(raw.triggers)
            .map((t: any) => ({
              id: str(t.id) || undefined,
              priority: Number.isFinite(Number(t.priority))
                ? Number(t.priority)
                : 0,
              condition_type: str(t.condition_type) || 'variable_gte',
              variable: t.variable ? str(t.variable) : undefined,
              event_id: t.event_id ? str(t.event_id) : undefined,
              threshold:
                t.threshold !== undefined ? Number(t.threshold) : undefined,
              conditions: arr(t.conditions).map((c: any) => ({
                condition_type: str(c.condition_type) || 'variable_gte',
                variable: c.variable ? str(c.variable) : undefined,
                threshold:
                  c.threshold !== undefined ? Number(c.threshold) : undefined,
              })),
              action_type: str(t.action_type) || 'scene_transition',
              action_value: str(t.action_value),
              ...(str(t.from_scene) ? { from_scene: str(t.from_scene) } : {}),
              once: t.once !== false,
            }))
            .filter((t: any) => t.action_value)
        : [],
      characters: arr(raw.characters)
        .map((c: any) => ({
          name: str(c.name),
          character_type: 'npc',
          is_primary: Boolean(c.is_primary),
          role_of_character: str(c.role_of_character),
          role_of_user: str(c.role_of_user),
          persona_prompt: str(c.persona_prompt),
          speaking_style: str(c.speaking_style),
          appearance: str(c.appearance),
          relationship_to_player: str(c.relationship_to_player),
          character_goals: arr(c.character_goals).filter(
            (g: any) => typeof g === 'string',
          ),
          character_memories: arr(c.character_memories).filter(
            (g: any) => typeof g === 'string',
          ),
          hard_rules: arr(c.hard_rules).filter(
            (g: any) => typeof g === 'string',
          ),
        }))
        .filter((c: any) => c.name && c.persona_prompt),
    };
  }

  private normalizeGeneratedChallenge(raw: any) {
    const arr = (v: any) => (Array.isArray(v) ? v : []);
    const str = (v: any) => (typeof v === 'string' ? v : '');

    return {
      title: str(raw.title),
      genres: arr(raw.genres).filter((g: any) => typeof g === 'string'),
      about: str(raw.about),
      world_context: str(raw.world_context),
      objective: str(raw.objective),
      objective_category: str(raw.objective_category),
      opening_prompt: str(raw.opening_prompt),
      character_name: str(raw.character_name),
      character_persona: str(raw.character_persona),
      character_speaking_style: str(raw.character_speaking_style),
      character_hard_rules: arr(raw.character_hard_rules).filter(
        (r: any) => typeof r === 'string',
      ),
      score_increase_rules: str(raw.score_increase_rules),
      score_decrease_rules: str(raw.score_decrease_rules),
      win_score: Number.isFinite(Number(raw.win_score))
        ? Number(raw.win_score)
        : 3,
      lose_score: Number.isFinite(Number(raw.lose_score))
        ? Number(raw.lose_score)
        : -5,
      progress_metric_label: str(raw.progress_metric_label) || 'Points',
      cost_per_message: Number.isFinite(Number(raw.cost_per_message))
        ? Number(raw.cost_per_message)
        : 9,
      max_messages: Number.isFinite(Number(raw.max_messages))
        ? Number(raw.max_messages)
        : 10,
    };
  }

  async generateBookOutline(params: {
    prompt: string;
    language?: string;
    chaptersCount?: number;
    tone?: string;
    targetAudience?: string;
    customCharacters?: string;
    plotPoints?: string;
  }): Promise<any> {
    const apiKey = await this.getApiKey();
    if (!apiKey) {
      throw new ServiceUnavailableException('No Gemini API key configured. Add one in the Admin Panel first.');
    }
    const profile = getLanguageProfile(params.language);
    const systemPrompt = `You are a professional novelist. Given a book theme/prompt, generate a book outline in ${profile.descriptor} containing the book title, synopsis, genres list, and a list of exactly ${params.chaptersCount || 5} chapters (each with chapter_number, title, and synopsis). The story arc must span all ${params.chaptersCount || 5} chapters, and the narrative must progress in a flow such that the plot reaches a complete, satisfying final conclusion/ending exactly in the last chapter (chapter ${params.chaptersCount || 5}). It should not feel open-ended or cut short.`;
    
    let userPrompt = `Generate a book outline for: "${params.prompt.trim()}"`;
    if (params.tone) {
      userPrompt += `\nTone/Mood: ${params.tone}`;
    }
    if (params.targetAudience) {
      userPrompt += `\nTarget Audience: ${params.targetAudience}`;
    }
    if (params.customCharacters) {
      userPrompt += `\nInclude these key characters: ${params.customCharacters}`;
    }
    if (params.plotPoints) {
      userPrompt += `\nInclude these key plot points or twists: ${params.plotPoints}`;
    }

    const body = {
      contents: [{ role: 'user', parts: [{ text: userPrompt }] }],
      systemInstruction: { parts: [{ text: systemPrompt }] },
      generationConfig: {
        responseMimeType: 'application/json',
        responseSchema: BOOK_OUTLINE_SCHEMA,
        temperature: 0.75,
      },
    };
    const res = await fetch(
      `https://generativelanguage.googleapis.com/v1beta/models/${GEMINI_MODEL}:generateContent?key=${apiKey}`,
      {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify(body),
      },
    );
    if (!res.ok) {
      const err = await res.json().catch(() => ({}));
      this.logger.error(`Gemini API error: ${JSON.stringify(err)}`);
      throw new ServiceUnavailableException('AI book outline generation failed.');
    }
    const data = await res.json();
    const text = data?.candidates?.[0]?.content?.parts?.[0]?.text;
    if (!text) throw new ServiceUnavailableException('No content returned.');
    return JSON.parse(text);
  }

  async generateChapterContent(params: {
    bookTitle: string;
    synopsis: string;
    chapterNumber: number;
    chapterTitle: string;
    chapterSummary: string;
    language?: string;
    totalChapters?: number;
    previousChapters?: Array<{
      chapter_number: number;
      title?: string;
      synopsis?: string;
      content?: string;
    }>;
  }): Promise<any> {
    const apiKey = await this.getApiKey();
    if (!apiKey) {
      throw new ServiceUnavailableException('No Gemini API key configured. Add one in the Admin Panel first.');
    }
    const profile = getLanguageProfile(params.language);
    const continuityBlock = buildContinuityBlock(params.chapterNumber, params.previousChapters);
    const isOpeningChapter = continuityBlock === '';

    const systemPrompt = `You are a professional novelist writing one chapter of a single continuous, multi-chapter book — not a standalone piece. Write the full text content of this chapter in natural ${profile.descriptor} prose. Keep the descriptions rich, dialogue detailed, and atmosphere strong. The text must be substantial (at least 2000-3000 words) to provide a complete reading experience.

PARAGRAPH FORMATTING — HARD RULE: Break the chapter into MANY short, well-formed paragraphs — never one giant block of text. Each paragraph should cover a single beat, moment, or idea and typically run 3-6 sentences (roughly 60-120 words). Start a new paragraph for every shift in scene, time, speaker, or focus, and always give dialogue its own paragraph — one speaker's line(s) per paragraph. Separate every paragraph from the next with a double newline (\n\n). A response that comes back as one long paragraph, or as only two or three paragraphs for 2000+ words, is a failed response — aim for roughly 15-30 paragraphs across the chapter.
${isOpeningChapter ? '' : `
CONTINUITY — HARD RULE, NOT A SUGGESTION: This is NOT the start of the book. It is chapter ${params.chapterNumber}${params.totalChapters ? ` of ${params.totalChapters}` : ''} of an already-ongoing story, and you are handed exactly where the story left off below. Continue DIRECTLY from that point — same characters, same immediate situation, same tone. Do NOT re-introduce the world, the premise, or any character who has already appeared, as if for the first time. Do NOT re-open with a fresh "establishing" scene that restates who everyone is or what the story is about. Do NOT repeat any scene, line of dialogue, or beat that already happened in an earlier chapter — move the story forward, never retell it. Only recap earlier events if a character would naturally and briefly reference them in dialogue or thought — never as narration re-explaining the plot to the reader.
`}
Do not use asterisks or markdown styling. Return only the JSON object with the "content" property.`;

    const userPrompt = `Book Title: "${params.bookTitle}"
Book Synopsis: "${params.synopsis}"
${continuityBlock}
Now write Chapter ${params.chapterNumber}: "${params.chapterTitle}"
This chapter's intended beats: "${params.chapterSummary}"

Generate the complete, detailed reading text for THIS chapter only (minimum 2000 words), written as many short paragraphs per the formatting rule above${isOpeningChapter ? '' : ', continuing directly and seamlessly from the end of the previous chapter shown above'}.`;

    const body = {
      contents: [{ role: 'user', parts: [{ text: userPrompt }] }],
      systemInstruction: { parts: [{ text: systemPrompt }] },
      generationConfig: {
        responseMimeType: 'application/json',
        responseSchema: CHAPTER_CONTENT_SCHEMA,
        temperature: 0.65,
      },
    };
    const res = await fetch(
      `https://generativelanguage.googleapis.com/v1beta/models/${GEMINI_MODEL}:generateContent?key=${apiKey}`,
      {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify(body),
      },
    );
    if (!res.ok) {
      const err = await res.json().catch(() => ({}));
      this.logger.error(`Gemini API error: ${JSON.stringify(err)}`);
      throw new ServiceUnavailableException('AI chapter generation failed.');
    }
    const data = await res.json();
    const text = data?.candidates?.[0]?.content?.parts?.[0]?.text;
    if (!text) throw new ServiceUnavailableException('No content returned.');
    const parsed = JSON.parse(text);
    if (parsed && typeof parsed.content === 'string') {
      parsed.content = normalizeChapterParagraphs(parsed.content);
    }
    return parsed;
  }
}

// Gemini structured-output schema — mirrors the Story Creation form fields
// (see admin-panel/index.html's saveStory()/addVariable()/addScene()/
// addTrigger()) closely enough that the response can populate that form
// directly. Every content field the admin actually fills in by hand is
// both in this schema's `required` list AND explained in the system
// prompt above — a field being merely "in the schema" without prompt
// guidance is exactly what produced blank fields in the first version of
// this feature. Still deliberately omits pure engine-tuning knobs
// (system_prompt, initial_world_state, win/lose thresholds, context-window
// sizing, scene relevant_world_keys/active_character_ids/choices) — those
// have sensible engine defaults and aren't "story content" a prompt-driven
// generator should be guessing at; they stay manually editable after
// generation for the rare story that needs them tuned.
const STORY_RESPONSE_SCHEMA = {
  type: 'OBJECT',
  properties: {
    title: { type: 'STRING' },
    genres: { type: 'ARRAY', items: { type: 'STRING' } },
    about: { type: 'STRING' },
    world_description: { type: 'STRING' },
    player_role_description: { type: 'STRING' },
    mission_goal: { type: 'STRING' },
    opening_narrator_prompt: { type: 'STRING' },
    initial_context: { type: 'STRING' },
    story_rules: { type: 'ARRAY', items: { type: 'STRING' } },
    formatting_rules: { type: 'STRING' },
    fast_forward_rules: { type: 'STRING' },
    hint_rules: { type: 'STRING' },
    play_guide_text: { type: 'STRING' },
    scoring_instruction: { type: 'STRING' },
    genre_config: {
      type: 'OBJECT',
      properties: {
        max_delta_per_turn: { type: 'NUMBER' },
        pacing: { type: 'STRING' },
        tone_guardrails: { type: 'ARRAY', items: { type: 'STRING' } },
      },
      required: ['max_delta_per_turn', 'pacing', 'tone_guardrails'],
    },
    cost_per_message: { type: 'NUMBER' },
    max_messages: { type: 'NUMBER' },
    min_messages_before_ending: { type: 'NUMBER' },
    target_message_count: { type: 'NUMBER' },
    progress_metric_label: { type: 'STRING' },
    variables: {
      type: 'ARRAY',
      items: {
        type: 'OBJECT',
        properties: {
          name: { type: 'STRING' },
          label: { type: 'STRING' },
          initial_value: { type: 'NUMBER' },
          min: { type: 'NUMBER' },
          max: { type: 'NUMBER' },
          display: { type: 'BOOLEAN' },
          role: { type: 'STRING', enum: ['progress', 'risk', 'resource'] },
          update_hint: { type: 'STRING' },
        },
        required: [
          'name',
          'label',
          'initial_value',
          'min',
          'max',
          'role',
          'update_hint',
        ],
      },
    },
    scenes: {
      type: 'ARRAY',
      items: {
        type: 'OBJECT',
        properties: {
          id: { type: 'STRING' },
          name: { type: 'STRING' },
          description: { type: 'STRING' },
          objective: { type: 'STRING' },
          location: { type: 'STRING' },
          is_ending: { type: 'BOOLEAN' },
          active_character_names: { type: 'ARRAY', items: { type: 'STRING' } },
          exit_conditions: {
            type: 'ARRAY',
            items: {
              type: 'OBJECT',
              properties: {
                type: {
                  type: 'STRING',
                  enum: [
                    'variable_gte',
                    'variable_lte',
                    'message_count_gte',
                    'flag_set',
                  ],
                },
                variable: { type: 'STRING' },
                threshold: { type: 'NUMBER' },
                flag: { type: 'STRING' },
              },
              required: ['type'],
            },
          },
        },
        required: [
          'id',
          'name',
          'description',
          'objective',
          'is_ending',
          'active_character_names',
          'exit_conditions',
        ],
      },
    },
    triggers: {
      type: 'ARRAY',
      items: {
        type: 'OBJECT',
        properties: {
          id: { type: 'STRING' },
          priority: { type: 'NUMBER' },
          condition_type: {
            type: 'STRING',
            enum: [
              'variable_gte',
              'variable_lte',
              'message_count_gte',
              'event_unlocked',
            ],
          },
          variable: { type: 'STRING' },
          threshold: { type: 'NUMBER' },
          conditions: {
            type: 'ARRAY',
            items: {
              type: 'OBJECT',
              properties: {
                condition_type: {
                  type: 'STRING',
                  enum: [
                    'variable_gte',
                    'variable_lte',
                    'message_count_gte',
                    'event_unlocked',
                  ],
                },
                variable: { type: 'STRING' },
                threshold: { type: 'NUMBER' },
              },
              required: ['condition_type'],
            },
          },
          action_type: {
            type: 'STRING',
            enum: ['scene_transition', 'variable_update'],
          },
          action_value: { type: 'STRING' },
          from_scene: { type: 'STRING' },
          once: { type: 'BOOLEAN' },
        },
        required: [
          'id',
          'priority',
          'condition_type',
          'action_type',
          'action_value',
        ],
      },
    },
    characters: {
      type: 'ARRAY',
      items: {
        type: 'OBJECT',
        properties: {
          name: { type: 'STRING' },
          is_primary: { type: 'BOOLEAN' },
          role_of_character: { type: 'STRING' },
          role_of_user: { type: 'STRING' },
          persona_prompt: { type: 'STRING' },
          speaking_style: { type: 'STRING' },
          appearance: { type: 'STRING' },
          relationship_to_player: { type: 'STRING' },
          character_goals: { type: 'ARRAY', items: { type: 'STRING' } },
          character_memories: { type: 'ARRAY', items: { type: 'STRING' } },
          hard_rules: { type: 'ARRAY', items: { type: 'STRING' } },
        },
        required: [
          'name',
          'is_primary',
          'role_of_character',
          'role_of_user',
          'persona_prompt',
          'speaking_style',
          'relationship_to_player',
          'character_goals',
          'character_memories',
          'hard_rules',
        ],
      },
    },
  },
  required: [
    'title',
    'genres',
    'about',
    'world_description',
    'player_role_description',
    'mission_goal',
    'opening_narrator_prompt',
    'initial_context',
    'story_rules',
    'formatting_rules',
    'fast_forward_rules',
    'hint_rules',
    'play_guide_text',
    'scoring_instruction',
    'genre_config',
    'cost_per_message',
    'max_messages',
    'min_messages_before_ending',
    'target_message_count',
    'progress_metric_label',
    'variables',
    'scenes',
    'triggers',
    'characters',
  ],
};

function buildChallengeSystemPrompt(
  language: string | undefined,
  rosterMode: string | undefined,
): string {
  const profile = getLanguageProfile(language);
  const englishCaveat =
    profile.label === 'English' ? '' : ', and not plain English';

  let characterModeInstruction = '';
  if (rosterMode === 'multiple') {
    characterModeInstruction = `
CHARACTERS MODE: MULTIPLE CHARACTERS INVOLVED
- The challenge should feature MULTIPLE characters (a roster/group) instead of just one single NPC.
- Set character_name to the main group name or the primary contact name representing the group (e.g. "Rohan & Kabir" or "The Gang" or "Security Guards").
- Inside character_persona, describe the multiple characters involved in the scene (their names, backgrounds, specific relationships to the player, and how they play off each other).
- The chat engine will speak for this group collectively, or alternate characters in dialogue. Make sure the opening prompt and persona outline how the different characters speak and participate in the challenge scene.`;
  } else {
    characterModeInstruction = `
CHARACTERS MODE: SINGLE CHARACTER (ONE-ON-ONE)
- The challenge features exactly ONE single character.
- Set character_name to the NPC's actual name.
- Inside character_persona, define their individual persona, triggers, and speaking style.`;
  }

  const promptTemplate = CHALLENGE_GUIDE_TEMPLATE.replace(
    '{{CHARACTER_MODE_INSTRUCTION}}',
    characterModeInstruction,
  );

  return promptTemplate
    .replace('{{LANGUAGE_INSTRUCTION}}', profile.instruction)
    .replace('{{LANG_DESCRIPTOR}}', profile.descriptor)
    .replace(/\{\{LANG_LABEL\}\}/g, profile.label)
    .replace('{{ENGLISH_CAVEAT}}', englishCaveat)
    .replace(/Hinglish/g, profile.label);
}

const CHALLENGE_GUIDE_TEMPLATE = `You are a senior game designer and writer for "Kirdaar", an interactive AI chat-roleplay app. You generate complete, structured, engine-ready challenges as JSON, strictly following the rules below.

MANDATORY COMPLETENESS — read this first: every field in the schema must contain real, substantial, finished content. Never return an empty string, an empty array, or a lazy one-word answer for ANY field. Title is the very first thing to write and must never be empty.

{{LANGUAGE_INSTRUCTION}}

TITLE / ABOUT / WORLD / OBJECTIVE / SCORING:
- title: short and evocative (2-5 words).
- about: a 2-3 sentence hook written for the player.
- world_context: brief scenario setup — internal reference injected into the prompt, not necessarily shown verbatim to the player.
- objective: the measurable goal — "Convince the driver to let you out", "Prove your innocence", etc.
- objective_category: tag for filtering (e.g. negotiation, escape, persuasion, mystery, trust, argument).
- opening_prompt: the opening message(s) that start the conversation (e.g. "*Gaadi ek sunsaan gali mein mud jaati hai...*").
- score_increase_rules: a specific, detailed rubric of the exact player actions, arguments, or strategic choices that earn positive progress (typically +15% or +20%) in this challenge. You must specify 3-4 concrete in-scenario examples (e.g. "Staying calm and suggesting a compromise like paying the deposit in parts", "Offering to show receipts or concrete proof of transaction"). Written in clear Hinglish.
- score_decrease_rules: a specific, detailed rubric of the exact player mistakes, lies, or aggressive tone shifts that cause negative progress (typically -10% or -15%) in this challenge. You must specify 3-4 concrete, challenge-specific mistakes (e.g. "Lying about having paid the rent when confronted with bank statements", "Threatening legal action too early or using aggressive language"). Written in clear Hinglish.
- win_score: must be exactly 100 (representing 100% cooperation or progress toward the goal).
- lose_score: must be exactly 0 (representing 0% cooperation, causing early failure).
- progress_metric_label: must be exactly "%" (the percent symbol), which binds the challenge to a premium 0-100% progress gauge in the UI.
- cost_per_message: defaults to 9.
- max_messages: defaults to 10.

CHARACTER DETAILS:
{{CHARACTER_MODE_INSTRUCTION}}
- character_name: name of the NPC (or group of NPCs) the player is talking to.
- character_persona: it MUST begin with the prefix "Gender: [male/female]. " followed by 4-6 sentences defining who they are, their role, motivations, and emotional triggers.
- character_speaking_style: how they talk, written as a dynamic progression that responds directly to the player's score. Explain how their speaking style changes when score is positive (e.g. cooperative, calm) versus when it is negative (e.g. defensive, stuttering, evasive).
- character_hard_rules: 3-5 specific, enforceable rules the NPC must follow (e.g. "Never confirms or denies bad intent", "Reacts defensively to accusations"). Specify exactly what happens when the score hits win/loss boundaries. Include a GENDER rule: "[Character Name] is [gender]. Verb suffixes when speaking to player MUST match the listener's (player's) gender (e.g. use 'chaloge/karoge' if player is male, 'chalogi/karogi' if player is female). NEVER address a male player with 'gi' endings."

OUTPUT: Return ONLY the JSON matching the provided schema. Every single field listed above must be present and substantive.`;

const CHALLENGE_RESPONSE_SCHEMA = {
  type: 'OBJECT',
  properties: {
    title: { type: 'STRING' },
    genres: { type: 'ARRAY', items: { type: 'STRING' } },
    about: { type: 'STRING' },
    world_context: { type: 'STRING' },
    objective: { type: 'STRING' },
    objective_category: { type: 'STRING' },
    opening_prompt: { type: 'STRING' },
    character_name: { type: 'STRING' },
    character_persona: { type: 'STRING' },
    character_speaking_style: { type: 'STRING' },
    character_hard_rules: { type: 'ARRAY', items: { type: 'STRING' } },
    score_increase_rules: { type: 'STRING' },
    score_decrease_rules: { type: 'STRING' },
    win_score: { type: 'NUMBER' },
    lose_score: { type: 'NUMBER' },
    progress_metric_label: { type: 'STRING' },
    cost_per_message: { type: 'NUMBER' },
    max_messages: { type: 'NUMBER' },
  },
  required: [
    'title',
    'genres',
    'about',
    'world_context',
    'objective',
    'objective_category',
    'opening_prompt',
    'character_name',
    'character_persona',
    'character_speaking_style',
    'character_hard_rules',
    'score_increase_rules',
    'score_decrease_rules',
    'win_score',
    'lose_score',
    'progress_metric_label',
    'cost_per_message',
    'max_messages',
  ],
};

const BOOK_OUTLINE_SCHEMA = {
  type: 'OBJECT',
  properties: {
    title: { type: 'STRING' },
    synopsis: { type: 'STRING' },
    genres: { type: 'ARRAY', items: { type: 'STRING' } },
    chapters: {
      type: 'ARRAY',
      items: {
        type: 'OBJECT',
        properties: {
          chapter_number: { type: 'NUMBER' },
          title: { type: 'STRING' },
          synopsis: { type: 'STRING' },
        },
        required: ['chapter_number', 'title', 'synopsis'],
      },
    },
  },
  required: ['title', 'synopsis', 'genres', 'chapters'],
};

const CHAPTER_CONTENT_SCHEMA = {
  type: 'OBJECT',
  properties: {
    content: { type: 'STRING' },
  },
  required: ['content'],
};

// ─────────────────────────────────────────────────────────────────────────
// Chapter continuity — without this, generateChapterContent had no idea
// what any earlier chapter actually said, so every chapter (including
// chapter 2, 3, ...) got generated as if it were the opening of the book,
// which is exactly why chapters were silently "restarting" the story. This
// builds one prompt block carrying: the immediately preceding chapter's own
// ending (verbatim, so the model can pick up the exact scene/line it left
// off on) plus a condensed synopsis of every chapter before that (so
// earlier plot points aren't contradicted or re-discovered from scratch).
// Returns '' when there is nothing to continue from (chapter 1 / no prior
// chapters supplied) — callers treat that as "this genuinely is the
// opening chapter."
const PREV_CHAPTER_TAIL_CHARS = 3500; // ~600-700 words of the previous
// chapter's ending — enough for the model to see exactly where the scene,
// characters, and tone were, without resending the entire book every call.

function buildContinuityBlock(
  chapterNumber: number,
  previousChapters?: Array<{
    chapter_number: number;
    title?: string;
    synopsis?: string;
    content?: string;
  }>,
): string {
  if (!previousChapters || previousChapters.length === 0) return '';
  const prior = previousChapters
    .filter((c) => c && c.chapter_number < chapterNumber && (c.content || c.synopsis))
    .sort((a, b) => a.chapter_number - b.chapter_number);
  if (prior.length === 0) return '';

  const immediatelyPrevious = prior[prior.length - 1];
  const earlierOnes = prior.slice(0, -1);

  let block = '\n--- STORY SO FAR (context only — do not repeat any of this, continue past it) ---\n';

  if (earlierOnes.length > 0) {
    block += earlierOnes
      .map((c) => {
        const summary = c.synopsis || (c.content ? c.content.slice(0, 400) : '');
        return `Chapter ${c.chapter_number}${c.title ? ` ("${c.title}")` : ''} summary: ${summary}`;
      })
      .join('\n');
    block += '\n';
  }

  if (immediatelyPrevious.content) {
    const tail =
      immediatelyPrevious.content.length > PREV_CHAPTER_TAIL_CHARS
        ? `...${immediatelyPrevious.content.slice(-PREV_CHAPTER_TAIL_CHARS)}`
        : immediatelyPrevious.content;
    block += `\nEnd of Chapter ${immediatelyPrevious.chapter_number}${immediatelyPrevious.title ? ` ("${immediatelyPrevious.title}")` : ''} — the new chapter must continue directly from this exact point:\n"""\n${tail}\n"""\n`;
  } else if (immediatelyPrevious.synopsis) {
    block += `\nChapter ${immediatelyPrevious.chapter_number} (immediately before this one) covered: ${immediatelyPrevious.synopsis}\n`;
  }

  block += '--- END STORY SO FAR ---\n';
  return block;
}

// ─────────────────────────────────────────────────────────────────────────
// Paragraph formatting safety net — even with the formatting rule in the
// system prompt above, a model response can still come back as one giant
// paragraph (the exact bug reported: "almost the entire story in a single
// paragraph"). This normalizes stray single-newline breaks into real
// paragraph breaks and, as a last resort, force-splits any paragraph that
// is still too long on sentence boundaries, so the reader never sees an
// unreadable wall of text regardless of what the model actually returned.
const MAX_PARAGRAPH_CHARS = 700; // ~110-130 words — longer than this reads
// as a wall of text on a phone screen no matter the font size.

function splitIntoSentences(text: string): string[] {
  // Splits on sentence-ending punctuation followed by whitespace, keeping
  // the punctuation with the sentence it ends. Keys off ASCII . ! ? plus
  // the Hindi purna viram '।' so it works across every language this app
  // generates content in (Hinglish, Hindi/Devanagari, English, etc.)
  // without needing a language-specific tokenizer.
  const matches = text.match(/[^.!?।]+[.!?।]+(\s+|$)|[^.!?।]+$/g);
  return (matches || [text]).map((s) => s.trim()).filter(Boolean);
}

function rewrapLongParagraph(paragraph: string): string[] {
  if (paragraph.length <= MAX_PARAGRAPH_CHARS) return [paragraph];
  const sentences = splitIntoSentences(paragraph);
  if (sentences.length <= 1) return [paragraph]; // nothing to split on
  const out: string[] = [];
  let current = '';
  for (const sentence of sentences) {
    const candidate = current ? `${current} ${sentence}` : sentence;
    if (current && candidate.length > MAX_PARAGRAPH_CHARS) {
      out.push(current);
      current = sentence;
    } else {
      current = candidate;
    }
  }
  if (current) out.push(current);
  return out;
}

// Exported (not just used internally) so admin.service.ts can run the same
// normalization over chapter content saved/edited directly through the
// admin panel (AI-generated or hand-typed), keeping every chapter's
// formatting consistent regardless of how it was created.
export function normalizeChapterParagraphs(raw: string): string {
  const normalized = raw.replace(/\r\n/g, '\n').trim();
  let paragraphs = normalized
    .split(/\n{2,}/)
    .map((p) => p.replace(/\n/g, ' ').replace(/\s+/g, ' ').trim())
    .filter(Boolean);

  // If the model returned effectively one block (no blank-line breaks at
  // all), fall back to single newlines as paragraph breaks before giving up.
  if (paragraphs.length <= 1) {
    const bySingle = normalized.split(/\n/).map((p) => p.trim()).filter(Boolean);
    if (bySingle.length > 1) paragraphs = bySingle;
  }

  const finalParagraphs: string[] = [];
  for (const p of paragraphs) {
    finalParagraphs.push(...rewrapLongParagraph(p));
  }
  return finalParagraphs.join('\n\n');
}

@Injectable()
export class GeminiServiceBookExtension {
  // Methods will be appended to the existing GeminiService class directly,
  // we do not need a separate class wrapper. The class is extended in gemini.service.ts.
}

