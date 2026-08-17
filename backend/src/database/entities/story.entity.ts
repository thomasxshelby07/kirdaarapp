import {
  Entity,
  PrimaryGeneratedColumn,
  Column,
  CreateDateColumn,
  UpdateDateColumn,
} from 'typeorm';

@Entity('stories')
export class StoryEntity {
  @PrimaryGeneratedColumn('increment', { type: 'bigint' })
  id: string;

  // ─── Basic Info ────────────────────────────────────────────────────
  @Column({ type: 'varchar', length: 120 })
  title: string;

  @Column({ type: 'varchar', length: 20, default: 'story' }) // 'story' | 'challenge'
  content_type: string;

  @Column({ type: 'boolean', default: false })
  is_challenge: boolean;

  @Column({ type: 'text', array: true, default: '{}' })
  genres: string[];

  // ─── Images ─────────────────────────────────────────────────────────
  /** Landscape/card thumbnail shown in catalog grids */
  @Column({ type: 'text', nullable: true })
  cover_url?: string;

  /** Portrait/vertical cover shown on story detail intro and vertical/browse card layouts */
  @Column({ type: 'text', nullable: true })
  vertical_cover_url?: string;

  /** Square cover shown in small cards/lists (Continue Your Story, etc.) — falls back to cover_url if unset */
  @Column({ type: 'text', nullable: true })
  square_cover_url?: string;

  /** Extra gallery images shown as carousel in story intro */
  @Column({ type: 'text', array: true, default: '{}' })
  gallery_image_urls: string[];

  // ─── Home Page Curation ────────────────────────────────────────────
  // Previously Featured/New Releases/Top Rank were entirely computed on
  // the fly (message_count DESC / created_at DESC) with no admin control
  // at all. These flags let an admin explicitly curate each Home section;
  // catalog.service.ts boosts flagged+ordered stories to the front while
  // still falling back to the old computed ordering underneath, so the
  // Home page never goes empty before an admin has curated anything.
  /** Shown in the Featured carousel when true, ordered by featured_order */
  @Column({ type: 'boolean', default: false })
  is_featured: boolean;

  /** Lower sorts first within Featured. Nullable — falls back to message_count. */
  @Column({ type: 'int', nullable: true })
  featured_order?: number;

  /** Boosted to the front of the New Releases section when true */
  @Column({ type: 'boolean', default: false })
  is_new_release: boolean;

  @Column({ type: 'int', nullable: true })
  new_release_order?: number;

  /** Boosted to the front of the Top Rank / Top 10 This Week section when true */
  @Column({ type: 'boolean', default: false })
  is_top_rank: boolean;

  @Column({ type: 'int', nullable: true })
  top_rank_order?: number;

  /**
   * Free-form tags for arbitrary admin-defined Home page sections/category
   * rows beyond the fixed Featured/New Releases/Top Rank/genre sections
   * (e.g. "editors_pick", "trending_now") — a story can belong to any
   * number of them. Not yet rendered by a specific Flutter section by
   * default; exists so new Home sections can be added from the Admin Panel
   * without a further schema change.
   */
  @Column({ type: 'text', array: true, default: '{}' })
  home_sections: string[];

  // Admin-only targeting signal — never surfaced to end users anywhere in
  // the app UI. Reserved for future recommendation/filtering logic keyed
  // off the gender collected at signup (see UserEntity.gender).
  // 'everyone' | 'male' | 'female'
  @Column({ type: 'varchar', length: 16, default: 'everyone' })
  target_gender: string;

  // ─── Story Narrative ─────────────────────────────────────────────────
  /**
   * The language the ENTIRE story is generated and played in — narration,
   * every character's dialogue, and the player's own expected replies.
   * 'hinglish' (default, preserves pre-existing behavior for every story
   * created before this field existed) mixes Hindi and English the way
   * Indian conversational speech naturally does. 'hindi' is pure
   * Devanagari-leaning Hindi with no English mixing. 'english' is plain
   * English with no Hindi/Hinglish at all. The remaining values are pure
   * single-language modes for that language, no English or Hindi mixing.
   * Read by both gemini.service.ts (story generation) and
   * orchestrator.service.ts (live per-turn chat) so the whole pipeline
   * stays in the same language instead of generation and live chat
   * disagreeing with each other.
   */
  @Column({ type: 'varchar', length: 20, default: 'hinglish' })
  // 'hinglish' | 'hindi' | 'english' | 'tamil' | 'telugu' | 'kannada' | 'bengali' | 'marathi' | 'malayalam'
  language: string;

  /** Short description shown on catalog card */
  @Column({ type: 'text', nullable: true })
  about?: string;

  /** World/setting context injected into every LLM prompt */
  @Column({ type: 'text', nullable: true })
  world_description?: string;

  /** The opening scene narration that starts the story (AI first turn) */
  @Column({ type: 'text', nullable: true })
  opening_narrator_prompt?: string;

  /** Static initial context injected as scene state for first turn */
  @Column({ type: 'text', nullable: true })
  initial_context?: string;

  // ─── Player / User Configuration ─────────────────────────────────────
  /** What the player's character is called in the story (e.g., "Rahul") */
  @Column({ type: 'varchar', length: 64, nullable: true })
  player_role_name?: string;

  /** Description of the player's role shown in intro */
  @Column({ type: 'text', nullable: true })
  player_role_description?: string;

  /** Primary mission objective shown in intro */
  @Column({ type: 'text', nullable: true })
  mission_goal?: string;

  // ─── LLM Engine Configuration ─────────────────────────────────────────
  /** Master system prompt override — overrides default persona instruction */
  @Column({ type: 'text', nullable: true })
  system_prompt?: string;

  /** Hard rules enforced on every LLM call */
  @Column({ type: 'text', array: true, default: '{}' })
  story_rules: string[];

  /** Formatting instructions sent to LLM */
  @Column({ type: 'text', nullable: true })
  formatting_rules?: string;

  /** Instructions for Fast Forward mode narration */
  @Column({ type: 'text', nullable: true })
  fast_forward_rules?: string;

  /** Instructions for generating hints */
  @Column({ type: 'text', nullable: true })
  hint_rules?: string;

  // ─── v2 Context Budget ────────────────────────────────────────────────
  /**
   * Maximum token budget for the dynamic context tail (not the cached static prefix).
   * Context Builder uses this to decide what to trim and when to trigger summarization.
   */
  @Column({ type: 'integer', default: 4000 })
  max_context_tokens: number;

  /**
   * Turn ceiling for adaptive summarization — summarize if turns_since_last_summary >= this,
   * OR if token budget is 70%+ full (whichever fires first).
   */
  @Column({ type: 'integer', default: 25 })
  summarization_turn_ceiling: number;

  /**
   * Number of recent messages to include in the dynamic context (L1 layer).
   */
  @Column({ type: 'integer', default: 8 })
  recent_messages_k: number;

  /** Enable L4 per-character memory injection */
  @Column({ type: 'boolean', default: true })
  l4_character_memories_enabled: boolean;

  // ─── Dynamic Variable System ──────────────────────────────────────────
  /**
   * Array of variable definitions.
   * Schema: [{name: string, label: string, initial_value: number, min: number, max: number, display: boolean, update_hint?: string}]
   * Example: [{name:"love",label:"Love",initial_value:0,min:-100,max:100,display:true,update_hint:"Rises when the player is honest and attentive; falls when they're dismissive or break a promise."}]
   *
   * update_hint is optional but strongly recommended on every variable — it's
   * injected directly next to that variable in the live prompt (see
   * orchestrator.service.ts's STORY VARIABLES block) so the AI has an
   * explicit, variable-specific rule for BOTH directions of movement, not
   * just a generic instruction to "update variables." Every variable should
   * be able to move both up and down depending on the player's actual
   * choices — a hint that only describes what raises it produces one-way
   * variables in practice, even though the engine's delta clamp always
   * allows negative values.
   */
  @Column({ type: 'jsonb', nullable: true })
  variables?: Record<string, any>[];

  // ─── Scene System ─────────────────────────────────────────────────────
  /**
   * Ordered list of scenes.
   * Schema:
   * [{
   *   id: string,
   *   name: string,
   *   description: string,
   *   objective: string,
   *   location: string,
   *   relevant_world_keys?: string[],
   *   exit_conditions?: [{type: 'variable_gte'|'variable_lte'|'flag_set'|'message_count_gte', variable?: string, flag?: string, value?: any, threshold?: number}],
   *   unlock_condition?: string,
   *   active_character_ids?: string[],
   *   choices?: [{id: string, text: string, stat_effects?: Record<string,number>, flag_effects?: Record<string,any>, leads_to_scene_id?: string}],
   *   is_ending?: boolean,  // once the player reaches this scene, the conversation is marked complete
   *   scene_type?: 'main' | 'side',  // optional — defaults to 'main' when absent, so existing stories need no changes. 'side' marks an optional detour that isn't required to progress the main story.
   *   return_to_scene_id?: string  // only meaningful when scene_type is 'side' — which scene to scene_transition back to once this side scene is finished (see orchestrator.service.ts's SCENE ROADMAP prompt block). If unset on a side scene, the engine falls back to guiding the model back to whatever main scene was current before the detour.
   * }]
   */
  @Column({ type: 'jsonb', nullable: true })
  scenes?: Record<string, any>[];

  // ─── Trigger System ───────────────────────────────────────────────────
  /**
   * Event triggers checked deterministically before each LLM call.
   * Schema: [{
   *   id: string,
   *   condition_type: string, variable?: string, threshold?: number, event_id?: string,  // legacy single-condition form (still fully supported)
   *   conditions?: [{condition_type: string, variable?: string, threshold?: number, event_id?: string}],  // optional multi-condition form — ALL must be true (AND) for the trigger to fire. If present, this takes precedence over the single condition_type/variable/threshold fields above.
   *   action_type: string, action_value?: string, action_variable?: string, action_delta?: number,
   *   once: boolean,
   *   priority?: number  // when two+ triggers would fire on the same turn, the highest priority wins (default 0). Use this to make sure e.g. a "lose" ending outranks a "win" ending if both conditions are somehow true at once.
   * }]
   * condition_type: 'variable_gte' | 'variable_lte' | 'message_count_gte' | 'event_unlocked'
   * action_type: 'scene_transition' | 'variable_update'
   *
   * IMPORTANT for any trigger whose action_type is 'scene_transition' into a scene with is_ending:true —
   * prefer requiring 2+ AND'd conditions (e.g. a "progress" variable high AND a "risk" variable still low)
   * rather than a single variable crossing one threshold. A single AI-judged variable can spike in one turn;
   * requiring multiple independent variables to align is what keeps an ending from firing prematurely.
   */
  @Column({ type: 'jsonb', nullable: true })
  triggers?: Record<string, any>[];

  // ─── Pacing / Completion Safety ────────────────────────────────────────
  /**
   * Universal floor: no scene with is_ending:true can be reached (via trigger OR
   * LLM-suggested scene transition) until conversation.message_count reaches this
   * number, regardless of what any trigger's variable conditions say. This is the
   * engine's hard guarantee against a story ending too quickly. If left unset, the
   * engine applies a conservative default floor on its own (see orchestrator.service.ts).
   * For a "full length" story (~60-100 messages), set this around 40-60.
   */
  @Column({ type: 'integer', nullable: true })
  min_messages_before_ending?: number;

  /**
   * Soft pacing guidance only (not enforced by the engine) — injected into the LLM
   * prompt so the AI paces scene/variable progression toward roughly this many
   * messages before a natural ending, rather than rushing. Purely advisory.
   */
  @Column({ type: 'integer', nullable: true })
  target_message_count?: number;

  // ─── World State Config ───────────────────────────────────────────────
  /**
   * Initial world state key/value pairs for this story.
   * Example: {"weather": "sunny", "time_of_day": "morning", "festival_active": false}
   */
  @Column({ type: 'jsonb', nullable: true })
  initial_world_state?: Record<string, any>;

  // ─── Genre Config ────────────────────────────────────────────────────
  /**
   * Genre-level engine defaults. Story can inherit from genre or override.
   * Schema: {genre: string, max_delta_per_turn: number, pacing: string, tone_guardrails: string[]}
   */
  @Column({ type: 'jsonb', nullable: true })
  genre_config?: Record<string, any>;

  // ─── Challenge / Scoring ──────────────────────────────────────────────
  @Column({ type: 'integer', default: 10 })
  max_messages: number;

  @Column({ type: 'integer', default: 4 })
  win_threshold: number;

  @Column({ type: 'integer', default: -5 })
  lose_threshold: number;

  @Column({ type: 'varchar', length: 30, default: 'Points' }) // 'Points' | 'Trust' | 'Evidence'
  progress_metric_label: string;

  @Column({ type: 'text', nullable: true })
  scoring_instruction?: string;

  // ─── Economy ─────────────────────────────────────────────────────────
  @Column({ type: 'integer', default: 9 })
  cost_per_message: number;

  // ─── Feature Flags ────────────────────────────────────────────────────
  @Column({ type: 'boolean', default: true })
  suggested_replies_enabled: boolean;

  @Column({ type: 'boolean', default: true })
  hint_enabled: boolean;

  @Column({ type: 'boolean', default: true })
  fast_forward_enabled: boolean;

  // ─── Stats ────────────────────────────────────────────────────────────
  @Column({ type: 'varchar', length: 30, default: '0' })
  message_count: string;

  /**
   * Admin-configurable override for the "N Plays" / "Most Played" number
   * shown to end users in the catalog and story detail (see
   * CatalogService.attachPlayCounts). Null (the default) means "show the
   * real computed count" — set this to make the DISPLAYED number something
   * else (e.g. to avoid a brand-new story showing "0 Plays"), without
   * touching the real underlying analytics anywhere: admin's own Story
   * Stats view (AdminService.getContentStats / GET /admin/stories/:id/stats)
   * always reads the real, unoverridden count from the conversations table,
   * completely independent of this field, so the two never get confused
   * with each other on the admin side.
   */
  @Column({ type: 'integer', nullable: true })
  display_play_count_override?: number | null;

  @Column({ type: 'text', nullable: true })
  play_guide_text?: string;

  /** Custom vertical background image for the story's chat screen. Nullable. */
  @Column({ type: 'text', nullable: true })
  chat_background_image_url?: string;

  @CreateDateColumn({ type: 'timestamptz' })
  created_at: Date;

  // Used purely as a cache-invalidation signal (orchestrator.service.ts
  // memoizes the "static" per-turn prompt block — world description,
  // character roster text, story rules — keyed partly on this timestamp so
  // an Admin Panel edit is picked up on the next turn instead of serving a
  // stale cached block for however long the process stays warm).
  @UpdateDateColumn({ type: 'timestamptz' })
  updated_at: Date;
}
