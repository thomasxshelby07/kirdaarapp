import { Injectable, Logger, ServiceUnavailableException, BadRequestException } from '@nestjs/common';
import { InjectRepository } from '@nestjs/typeorm';
import { Repository } from 'typeorm';
import { AdminSettingEntity } from '../database/entities/admin-setting.entity';

const GEMINI_MODEL = 'gemini-3.1-flash-lite';
const GEMINI_API_KEY_SETTING = 'gemini_api_key';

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
// ─────────────────────────────────────────────────────────────────────────

const STORY_GUIDE_SYSTEM_PROMPT = `You are a senior game designer and writer for "Kirdaar", an interactive AI chat-roleplay app. You generate complete, structured, engine-ready stories as JSON, strictly following the rules below — these are not suggestions, they are hard requirements the story engine depends on to run correctly.

LANGUAGE: Every player-facing and AI-facing text field (about, world_description, player_role_description, mission_goal, opening_narrator_prompt, initial_context, story_rules, scene descriptions/objectives, play_guide_text) must be written in natural, conversational Hinglish — Hindi in Roman script mixed naturally with English words, the way young urban Indians actually text. NEVER Devanagari script, NEVER full formal English sentences. Writing these fields in English is what causes the story engine's own narration to come out in English too, so this is a hard rule, not a style preference.

CHARACTER NAMING: Use natural, simple names for characters (e.g. "Rathore", "Ananya", "Dr. Malhotra") — titles/ranks are fine as part of a name but keep it short enough to use conversationally.

VARIABLES (2-4 per story): Always scale every variable 0-100, regardless of what it represents — never a narrow range like 0-10. Assign each variable a role: "progress" (moves the story toward success — trust, evidence, suraag), "risk" (moves toward failure — danger, khatra, suspicion), or optionally "resource" (depletes over time). Every variable's update_hint MUST describe what makes it rise AND what makes it fall — a hint covering only one direction produces a variable that in practice only ever moves one way, which is a real bug this engine has hit before. Write update_hint in Hinglish, in-character, e.g. "Rises when the player is honest and shares evidence. Falls if the player lies or withholds something he directly asked about."

SCENES (only when include_scenes is true — 4-6 scenes: one opening, 2-3 rising action, one or more flagged is_ending): Every scene needs a concrete, specific name (never "Scene 3"), a Hinglish objective written as an instruction to the AI ("Player ko X janna hai Y se pehle"), and a Hinglish description. Exit Conditions are a deterministic gate on top of the AI's own judgment of whether a scene's objective is met — leave exit_conditions: [] only for the opening scene and any scene with no further progression to gate; every OTHER non-ending scene, especially any scene leading directly into an ending, must have at least one exit_conditions entry (variable_gte, variable_lte, or message_count_gte) so the AI cannot skip the player ahead of the plot prematurely. Ending scenes always have exit_conditions: [].

TRIGGERS (only when include_scenes is true — deterministic, not AI-judged): Every trigger whose action_value points at an ending scene (is_ending: true) MUST have at least 2 AND'd conditions (the primary condition plus at least one more in its "conditions" array), ideally mixing a "progress" variable and a "risk" variable — never gate an ending behind a single condition, since one AI-judged variable can spike in a single turn. Author at least 3 endings when possible: a clean win, a costlier/messier win, and a forced loss — give the loss trigger a HIGHER priority number than the win trigger so loss outranks a same-turn tie. Always include at least one message_count_gte trigger somewhere in the middle of the story as a pacing safety valve, independent of variable state, so the story can never stall forever.

WHEN include_scenes IS FALSE: return scenes: [] and triggers: [] exactly — no scene-related data at all. The story instead relies entirely on story_rules, opening_narrator_prompt, and min_messages_before_ending for pacing and must never reference a "scene" or "objective" concept anywhere in its rule text.

STORY RULES (5-9 lines, story-specific only — the engine already enforces pacing/formatting/dialogue length automatically, so never author rules about turn structure, word counts, or formatting): must always include, in your own words tailored to this story: (1) a slow-burn pacing rule — do not let the story's core progress variable approach its ending threshold until the player has done real, specific, multi-turn engagement; (2) an explicit loop-prevention rule — once a clue/fact is revealed, characters must never repeat that discovery dialogue, they must build on it or pivot; (3) an active-steering rule — if the player seems stuck or repetitive, NPCs must introduce a new event, question, or location shift to move the plot forward; (4) a "show, don't tell" rule — describe physical reactions and sensory detail instead of naming emotions directly; (5) if there is more than one character, a multi-character chemistry rule — NPCs should interact with and interrupt each other, not just address the player.

ECONOMY: cost_per_message is always 9. max_messages is always 200. min_messages_before_ending must be 40-60 (never lower) when include_scenes is true, or 15-30 for a shorter no-scenes story. target_message_count should be roughly 1.5x min_messages_before_ending.

CHARACTERS (match the requested count, default 2-3 if unspecified; exactly one must have is_primary: true): persona_prompt is the highest-leverage field — 4-8 Hinglish-flavoured sentences covering who they are, what they want, how they carry themselves, and one memorable quirk. Give every character at least one concrete, enforceable hard_rule (never a vague personality note), 1-3 character_goals, and 1-3 character_memories (specific backstory facts, not generic). role_of_user is what this character calls/considers the player (e.g. "close dost", "suspect") — leave it generic since the player's own account name fills in the actual name at runtime, never invent or reference a fixed player name anywhere in any field.

OUTPUT: Return ONLY the JSON matching the provided schema. Every string field should read like real, finished, ready-to-ship content — never a placeholder, never "[insert X here]".`;

interface GenerateStoryParams {
  prompt: string;
  includeScenes: boolean;
}

@Injectable()
export class GeminiService {
  private readonly logger = new Logger(GeminiService.name);

  constructor(
    @InjectRepository(AdminSettingEntity)
    private readonly settingsRepo: Repository<AdminSettingEntity>,
  ) {}

  async getApiKey(): Promise<string | null> {
    const row = await this.settingsRepo.findOne({ where: { key: GEMINI_API_KEY_SETTING } });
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
    await this.settingsRepo.save(this.settingsRepo.create({ key: GEMINI_API_KEY_SETTING, value: trimmed }));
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

    const userPrompt = params.includeScenes
      ? `Generate a complete story for this request: "${params.prompt.trim()}"\n\ninclude_scenes: true — build the full scene graph (4-6 scenes) with exit conditions and deterministic triggers gating every ending, exactly as required above.`
      : `Generate a complete story for this request: "${params.prompt.trim()}"\n\ninclude_scenes: false — return scenes: [] and triggers: [] exactly. Rely entirely on story_rules, opening_narrator_prompt, and min_messages_before_ending for structure and pacing.`;

    const body = {
      contents: [{ role: 'user', parts: [{ text: userPrompt }] }],
      systemInstruction: { parts: [{ text: STORY_GUIDE_SYSTEM_PROMPT }] },
      generationConfig: {
        responseMimeType: 'application/json',
        responseSchema: STORY_RESPONSE_SCHEMA,
        temperature: 0.9,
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
      throw new ServiceUnavailableException('Could not reach the AI story generator. Please try again.');
    }

    const data: any = await res.json().catch(() => ({}));
    if (!res.ok) {
      // Logged in full server-side for diagnosis; the client only ever gets
      // a safe, generic message — never the raw Gemini error body (which
      // can, depending on the failure, echo back request details).
      this.logger.error(`Gemini API error: ${res.status} ${JSON.stringify(data)}`);
      const reason =
        res.status === 400
          ? 'The AI could not process that prompt. Try rephrasing it.'
          : res.status === 403
            ? 'The Gemini API key was rejected. Check the key in Admin Settings.'
            : 'The AI story generator is unavailable right now. Please try again.';
      throw new ServiceUnavailableException(reason);
    }

    const text: string | undefined = data?.candidates?.[0]?.content?.parts?.[0]?.text;
    if (!text) {
      this.logger.error(`Gemini response had no text content: ${JSON.stringify(data)}`);
      throw new ServiceUnavailableException('The AI did not return a story. Please try again.');
    }

    let parsed: any;
    try {
      parsed = JSON.parse(text);
    } catch (e) {
      this.logger.error(`Gemini response was not valid JSON: ${e}`);
      throw new ServiceUnavailableException('The AI returned an unexpected format. Please try again.');
    }

    return this.normalizeGeneratedStory(parsed, params.includeScenes);
  }

  // Defensive shaping — makes the response safe to hand straight to the
  // Admin Panel's openStoryModal()/saveStory() flow even if the model
  // omits an optional field or (despite the schema) includes scene data
  // when include_scenes was false.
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
      story_rules: arr(raw.story_rules).filter((r: any) => typeof r === 'string'),
      fast_forward_rules: str(raw.fast_forward_rules),
      hint_rules: str(raw.hint_rules),
      play_guide_text: str(raw.play_guide_text),
      genre_config: raw.genre_config && typeof raw.genre_config === 'object' ? raw.genre_config : null,
      cost_per_message: Number(raw.cost_per_message) || 9,
      max_messages: Number(raw.max_messages) || 200,
      min_messages_before_ending: Number(raw.min_messages_before_ending) || (includeScenes ? 45 : 20),
      target_message_count: Number(raw.target_message_count) || (includeScenes ? 70 : 30),
      progress_metric_label: str(raw.progress_metric_label) || 'Points',
      variables: arr(raw.variables).map((v: any) => ({
        name: str(v.name),
        label: str(v.label) || str(v.name),
        initial_value: Number.isFinite(Number(v.initial_value)) ? Number(v.initial_value) : 0,
        min: Number.isFinite(Number(v.min)) ? Number(v.min) : 0,
        max: Number.isFinite(Number(v.max)) ? Number(v.max) : 100,
        display: v.display !== false,
        update_hint: str(v.update_hint),
      })).filter((v: any) => v.name),
      scenes: includeScenes
        ? arr(raw.scenes).map((s: any) => ({
            id: str(s.id) || undefined,
            name: str(s.name),
            description: str(s.description),
            objective: str(s.objective),
            location: str(s.location),
            relevant_world_keys: [],
            active_character_ids: [],
            is_ending: Boolean(s.is_ending),
            exit_conditions: arr(s.exit_conditions).map((c: any) => ({
              type: str(c.type),
              variable: c.variable ? str(c.variable) : undefined,
              threshold: c.threshold !== undefined ? Number(c.threshold) : undefined,
              flag: c.flag ? str(c.flag) : undefined,
            })),
            choices: [],
          })).filter((s: any) => s.name)
        : [],
      triggers: includeScenes
        ? arr(raw.triggers).map((t: any) => ({
            id: str(t.id) || undefined,
            priority: Number.isFinite(Number(t.priority)) ? Number(t.priority) : 0,
            condition_type: str(t.condition_type) || 'variable_gte',
            variable: t.variable ? str(t.variable) : undefined,
            event_id: t.event_id ? str(t.event_id) : undefined,
            threshold: t.threshold !== undefined ? Number(t.threshold) : undefined,
            conditions: arr(t.conditions).map((c: any) => ({
              condition_type: str(c.condition_type) || 'variable_gte',
              variable: c.variable ? str(c.variable) : undefined,
              threshold: c.threshold !== undefined ? Number(c.threshold) : undefined,
            })),
            action_type: str(t.action_type) || 'scene_transition',
            action_value: str(t.action_value),
            once: t.once !== false,
          })).filter((t: any) => t.action_value)
        : [],
      characters: arr(raw.characters).map((c: any) => ({
        name: str(c.name),
        character_type: 'npc',
        is_primary: Boolean(c.is_primary),
        role_of_character: str(c.role_of_character),
        role_of_user: str(c.role_of_user),
        persona_prompt: str(c.persona_prompt),
        speaking_style: str(c.speaking_style),
        relationship_to_player: str(c.relationship_to_player),
        character_goals: arr(c.character_goals).filter((g: any) => typeof g === 'string'),
        character_memories: arr(c.character_memories).filter((g: any) => typeof g === 'string'),
        hard_rules: arr(c.hard_rules).filter((g: any) => typeof g === 'string'),
      })).filter((c: any) => c.name && c.persona_prompt),
    };
  }
}

// Gemini structured-output schema — mirrors the Story Creation form fields
// (see admin-panel/index.html's saveStory()/addVariable()/addScene()/
// addTrigger()) closely enough that the response can populate that form
// directly. Deliberately omits a few rarely-used fields (system_prompt,
// initial_world_state, scene relevant_world_keys/active_character_ids/
// choices) to keep the schema — and therefore the model's job — focused on
// what actually matters for a working story; those stay manually editable
// after generation for the rare story that needs them.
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
    fast_forward_rules: { type: 'STRING' },
    hint_rules: { type: 'STRING' },
    play_guide_text: { type: 'STRING' },
    genre_config: {
      type: 'OBJECT',
      properties: {
        max_delta_per_turn: { type: 'NUMBER' },
        pacing: { type: 'STRING' },
        tone_guardrails: { type: 'ARRAY', items: { type: 'STRING' } },
      },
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
          update_hint: { type: 'STRING' },
        },
        required: ['name', 'label', 'initial_value', 'min', 'max', 'update_hint'],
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
          exit_conditions: {
            type: 'ARRAY',
            items: {
              type: 'OBJECT',
              properties: {
                type: { type: 'STRING', enum: ['variable_gte', 'variable_lte', 'message_count_gte', 'flag_set'] },
                variable: { type: 'STRING' },
                threshold: { type: 'NUMBER' },
                flag: { type: 'STRING' },
              },
              required: ['type'],
            },
          },
        },
        required: ['id', 'name', 'description', 'objective', 'is_ending', 'exit_conditions'],
      },
    },
    triggers: {
      type: 'ARRAY',
      items: {
        type: 'OBJECT',
        properties: {
          id: { type: 'STRING' },
          priority: { type: 'NUMBER' },
          condition_type: { type: 'STRING', enum: ['variable_gte', 'variable_lte', 'message_count_gte', 'event_unlocked'] },
          variable: { type: 'STRING' },
          threshold: { type: 'NUMBER' },
          conditions: {
            type: 'ARRAY',
            items: {
              type: 'OBJECT',
              properties: {
                condition_type: { type: 'STRING', enum: ['variable_gte', 'variable_lte', 'message_count_gte', 'event_unlocked'] },
                variable: { type: 'STRING' },
                threshold: { type: 'NUMBER' },
              },
              required: ['condition_type'],
            },
          },
          action_type: { type: 'STRING', enum: ['scene_transition', 'variable_update'] },
          action_value: { type: 'STRING' },
          once: { type: 'BOOLEAN' },
        },
        required: ['id', 'priority', 'condition_type', 'action_type', 'action_value'],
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
          relationship_to_player: { type: 'STRING' },
          character_goals: { type: 'ARRAY', items: { type: 'STRING' } },
          character_memories: { type: 'ARRAY', items: { type: 'STRING' } },
          hard_rules: { type: 'ARRAY', items: { type: 'STRING' } },
        },
        required: ['name', 'is_primary', 'persona_prompt', 'hard_rules'],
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
    'cost_per_message',
    'max_messages',
    'min_messages_before_ending',
    'target_message_count',
    'variables',
    'scenes',
    'triggers',
    'characters',
  ],
};
