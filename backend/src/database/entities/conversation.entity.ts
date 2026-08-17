import {
  Entity,
  PrimaryGeneratedColumn,
  Column,
  CreateDateColumn,
  Index,
  ManyToOne,
  JoinColumn,
} from 'typeorm';
import { UserEntity } from './user.entity';
import { StoryEntity } from './story.entity';

@Entity('conversations')
@Index('idx_conv_user_story', ['user_id', 'story_id'], { unique: true })
// Speeds up getActiveStories() (Continue Story), which filters on exactly
// these three columns on every catalog load — previously an unindexed
// sequential scan over the whole conversations table for every request.
@Index('idx_conv_user_completed', ['user_id', 'is_completed', 'player_engaged'])
// story_id alone — idx_conv_user_story above is (user_id, story_id), which
// Postgres can't use for a query that filters on story_id without also
// filtering on user_id. getContentStats() (Admin Panel's per-story stat
// bar) and getAnalytics()'s per-story engagement GROUP BY (see
// admin.service.ts) both do exactly that, across every conversation for a
// story — without this they're a sequential scan over the whole table.
@Index('idx_conv_story', ['story_id'])
export class ConversationEntity {
  @PrimaryGeneratedColumn('increment', { type: 'bigint' })
  id: string;

  @Column({ type: 'bigint' })
  user_id: string;

  @ManyToOne(() => UserEntity, { onDelete: 'CASCADE' })
  @JoinColumn({ name: 'user_id' })
  user: UserEntity;

  @Column({ type: 'bigint' })
  story_id: string;

  @ManyToOne(() => StoryEntity, { onDelete: 'CASCADE' })
  @JoinColumn({ name: 'story_id' })
  story: StoryEntity;

  // ─── Scene Tracking ────────────────────────────────────────────────────
  /** Current scene state description (legacy, kept for backwards compat) */
  @Column({ type: 'text', nullable: true })
  scene_state?: string;

  /** ID of the current scene from the story's scenes[] array */
  @Column({ type: 'varchar', length: 128, nullable: true })
  current_scene_id?: string;

  /** Current scene name (denormalized for quick access) */
  @Column({ type: 'varchar', length: 128, nullable: true })
  current_scene?: string;

  /** Active objective in the current scene */
  @Column({ type: 'text', nullable: true })
  scene_objective?: string;

  /**
   * Every scene id this conversation has already passed through (in the
   * order they were left), tracked so the engine can (a) tell the model
   * which scenes are already done — see the SCENE ROADMAP prompt block in
   * orchestrator.service.ts — and (b) refuse an LLM-suggested
   * scene_transition back into one of them. Deterministic, admin-authored
   * triggers are NOT blocked by this list — a story author jumping the
   * player backward on purpose is a deliberate design choice, not the
   * hallucinated repeat-scene bug this exists to prevent.
   */
  @Column({ type: 'text', array: true, default: '{}' })
  completed_scene_ids: string[];

  /** Current location within the story world */
  @Column({ type: 'varchar', length: 128, nullable: true })
  current_location?: string;

  // ─── Dynamic Variable Values ───────────────────────────────────────────
  /**
   * Runtime values of all story variables.
   * Schema: {variableName: number} e.g. {love: 35, trust: 20, day: 1}
   */
  @Column({ type: 'jsonb', nullable: true })
  current_variables?: Record<string, number>;

  // ─── v2 World State ─────────────────────────────────────────────────────
  /**
   * Runtime world state — updated by LLM `world_state_updates` and triggers.
   * Example: {"weather": "rain", "time_of_day": "evening", "festival_active": "diwali"}
   * The Context Builder injects only keys listed in the current scene's `relevant_world_keys`.
   */
  @Column({ type: 'jsonb', default: '{}' })
  world_state: Record<string, any>;

  // ─── v2 Character Runtime State ────────────────────────────────────────
  /**
   * Per-character runtime state keyed by character name.
   * Updated each turn from LLM's character_state_updates output.
   * Schema: {
   *   "Aarohi": {mood: "nervous", trust: 42, fear: 10, energy: 80, goal: "learn player's secret", secrets: ["knows about the letter"]}
   * }
   * Context Builder injects only characters present in current scene.
   */
  @Column({ type: 'jsonb', default: '{}' })
  character_runtime_state: Record<string, any>;

  // ─── v2 Memory: L2 Rolling Summary ────────────────────────────────────
  /**
   * L2 memory layer: compressed history of all events before the current
   * recent-messages window. Updated by the adaptive summarization step.
   * Always injected into every prompt.
   */
  @Column({ type: 'text', nullable: true })
  rolling_summary?: string;

  /**
   * Number of turns since the last summarization. Used for adaptive
   * summarization trigger alongside token budget threshold.
   */
  @Column({ type: 'integer', default: 0 })
  turns_since_last_summary: number;

  // ─── v2 Memory: L3 Tagged Facts ───────────────────────────────────────
  /**
   * Tagged discovered facts (L3 memory layer).
   * Schema: [{fact: string, scene_tags: string[], character_key?: string, added_at_turn: number}]
   * Context Builder injects only facts whose scene_tags overlap with the current scene.
   */
  @Column({ type: 'jsonb', default: '[]' })
  discovered_facts_tagged: Record<string, any>[];

  // ─── v2 Consequence Queue ──────────────────────────────────────────────
  /**
   * Deferred consequences checked deterministically after every turn.
   * Schema: [{
   *   id: string,
   *   created_at_turn: number,
   *   trigger_type: 'turn_number' | 'scene_entered' | 'stat_threshold',
   *   trigger_value: {turn?: number, scene_key?: string, stat?: string, lte?: number, gte?: number},
   *   fact_key: string,
   *   consequence_text: string,
   *   fired: boolean,
   *   fired_at_turn?: number
   * }]
   */
  @Column({ type: 'jsonb', default: '[]' })
  scheduled_consequences: Record<string, any>[];

  // ─── Story Progress Tracking ───────────────────────────────────────────
  /**
   * IDs of triggers that have already fired (for once:true triggers).
   */
  @Column({ type: 'text', array: true, default: '{}' })
  fired_trigger_ids: string[];

  /**
   * IDs/names of events that have been unlocked/completed.
   */
  @Column({ type: 'text', array: true, default: '{}' })
  unlocked_events: string[];

  /**
   * Per-character relationship scores.
   * Schema: {characterId: score} e.g. {"1": 45, "2": 30}
   */
  @Column({ type: 'jsonb', nullable: true })
  relationship_scores?: Record<string, number>;

  /**
   * Arbitrary story-specific boolean/string flags.
   * Schema: {flagName: value} e.g. {secret_revealed: true, ending_flag: "A"}
   */
  @Column({ type: 'jsonb', nullable: true })
  hidden_flags?: Record<string, any>;

  /**
   * Major story milestones/events timeline.
   * Schema: [{turn: number, event: string, timestamp: string}]
   */
  @Column({ type: 'jsonb', nullable: true })
  timeline?: Record<string, any>[];

  // ─── Legacy / Challenge Fields ─────────────────────────────────────────
  @Column({ type: 'integer', default: 50 })
  trust_score: number;

  @Column({ type: 'jsonb', nullable: true })
  story_state_data?: Record<string, any>;

  @Column({ type: 'integer', default: 0 })
  progress_value: number;

  @Column({ type: 'integer', default: 10 })
  messages_remaining: number;

  @Column({ type: 'boolean', default: false })
  is_completed: boolean;

  /**
   * True once the player has sent at least one real message in this
   * conversation — as opposed to merely having opened the story and
   * received the auto-generated opening turn. This is the actual
   * "Active Story" signal: getActiveStories() (Continue Your Story / Chats)
   * only lists conversations where this is true, so glancing at a story's
   * intro and backing out no longer makes it show up as something the
   * player is "in the middle of."
   */
  @Column({ type: 'boolean', default: false })
  player_engaged: boolean;

  @Column({ type: 'varchar', length: 16, default: 'active' }) // 'active' | 'win' | 'lose' | 'completed'
  result: string;

  @Column({ type: 'integer', default: 0 })
  message_count: number;

  @CreateDateColumn({ type: 'timestamptz' })
  started_at: Date;

  @Column({ type: 'timestamptz', default: () => 'CURRENT_TIMESTAMP' })
  last_active: Date;

  @Column({ type: 'varchar', length: 16, default: 'active' })
  status: string;
}
