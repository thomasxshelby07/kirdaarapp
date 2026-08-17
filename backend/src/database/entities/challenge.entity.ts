import {
  Entity,
  PrimaryGeneratedColumn,
  Column,
  CreateDateColumn,
  UpdateDateColumn,
} from 'typeorm';

// Independent from StoryEntity on purpose — Challenge Mode is a separate
// game mode from Story Mode (single-arena, score-driven, one NPC) and does
// not need scenes, triggers, a variable system, or a multi-character
// roster. Keeping it as its own entity/table means the Challenge Engine
// never has to reason about Story Engine concepts, and vice versa.
@Entity('challenges')
export class ChallengeEntity {
  @PrimaryGeneratedColumn('increment', { type: 'bigint' })
  id: string;

  // ─── Basic Info ────────────────────────────────────────────────────
  @Column({ type: 'varchar', length: 120 })
  title: string;

  @Column({ type: 'text', array: true, default: '{}' })
  genres: string[];

  /** Legacy landscape cover — kept for backward compatibility, superseded by card_image_vertical_url below for actual card rendering */
  @Column({ type: 'text', nullable: true })
  cover_url?: string;

  /** Card Image (Vertical) — the only image shown on Challenge cards (catalog grid, Search results, For You's Challenges row). Falls back to cover_url if unset. */
  @Column({ type: 'text', nullable: true })
  card_image_vertical_url?: string;

  /** Square Image — shown at the top of the Challenge chat screen once opened, replacing the NPC's character_avatar_url there. Falls back to character_avatar_url, then a generic icon. */
  @Column({ type: 'text', nullable: true })
  square_image_url?: string;

  /** Short blurb shown on the catalog card */
  @Column({ type: 'text', nullable: true })
  about?: string;

  /** Brief scenario setup — internal reference injected into the prompt, not necessarily shown verbatim to the player */
  @Column({ type: 'text', nullable: true })
  world_context?: string;

  // ─── Objective ─────────────────────────────────────────────────────
  /** The measurable goal — "Convince Tara you're not the blackmailer", "Prove your innocence in court", etc. */
  @Column({ type: 'text' })
  objective: string;

  /** Optional tag for browsing/filtering: negotiation | escape | persuasion | mystery | trust | argument */
  @Column({ type: 'varchar', length: 40, nullable: true })
  objective_category?: string;

  /** The opening message(s) that start the conversation */
  @Column({ type: 'text' })
  opening_prompt: string;

  // ─── Embedded NPC — challenges are one-on-one by design, so a single
  // character lives directly on the challenge rather than a separate table ──
  @Column({ type: 'varchar', length: 64 })
  character_name: string;

  @Column({ type: 'text' })
  character_persona: string;

  @Column({ type: 'text', nullable: true })
  character_speaking_style?: string;

  @Column({ type: 'text', array: true, default: '{}' })
  character_hard_rules: string[];

  @Column({ type: 'text', nullable: true })
  character_avatar_url?: string;

  // ─── Scoring ───────────────────────────────────────────────────────
  /**
   * Legacy single-field rubric — kept nullable for backward compatibility
   * with challenges created before the score_increase_rules/
   * score_decrease_rules split below. New challenges should use the two
   * split fields instead; this stays as a fallback the engine reads only
   * when both of those are empty. Cramming "when to add points" and "when
   * to subtract points" into one field made it easy for the model to
   * follow one half and drift on the other — splitting them gives each
   * direction its own unambiguous instruction.
   */
  @Column({ type: 'text', nullable: true })
  scoring_instruction?: string;

  /** Explicit rubric for when the AI should award +1 this turn — e.g. "Player stays calm, offers a concrete plan, or shows genuine empathy." */
  @Column({ type: 'text', nullable: true })
  score_increase_rules?: string;

  /** Explicit rubric for when the AI should award -1 this turn — e.g. "Player panics, lies, threatens the character, or goes off-topic." */
  @Column({ type: 'text', nullable: true })
  score_decrease_rules?: string;

  @Column({ type: 'integer', default: 3 })
  win_score: number;

  @Column({ type: 'integer', default: -5 })
  lose_score: number;

  @Column({ type: 'varchar', length: 30, default: 'Points' })
  progress_metric_label: string;

  // ─── Economy ───────────────────────────────────────────────────────
  @Column({ type: 'integer', default: 9 })
  cost_per_message: number;

  @Column({ type: 'integer', default: 10 })
  max_messages: number;

  @Column({ type: 'integer', default: 4000 })
  max_context_tokens: number;

  // ─── Feature Flags ─────────────────────────────────────────────────
  @Column({ type: 'boolean', default: true })
  hint_enabled: boolean;

  @Column({ type: 'boolean', default: true })
  is_active: boolean;

  /** Surfaces this challenge in the Home page's "Challenges" row (For You tab) and boosts it to the front of the Challenges tab, mirroring StoryEntity.is_featured */
  @Column({ type: 'boolean', default: false })
  is_featured: boolean;

  @Column({ type: 'int', nullable: true })
  featured_order?: number;

  @Column({ type: 'varchar', length: 30, default: '0' })
  play_count: string;

  // Admin-only targeting signal, same as StoryEntity.target_gender — never
  // shown to end users, reserved for future recommendation/filtering logic.
  @Column({ type: 'varchar', length: 16, default: 'everyone' })
  target_gender: string;

  /** Turn countdown timer in seconds. Default is 30. */
  @Column({ type: 'integer', default: 30 })
  turn_timer_seconds: number;

  /** Custom vertical background image for the challenge's chat screen. Nullable. */
  @Column({ type: 'text', nullable: true })
  chat_background_image_url?: string;

  @CreateDateColumn({ type: 'timestamptz' })
  created_at: Date;

  // Used by the mobile app as a cache-busting version stamp for
  // character_avatar_url (see CachedNetworkImage usage in
  // challenge_chat_screen.dart / challenge_detail_screen.dart) — appending
  // this timestamp as a query param forces a fresh image fetch the moment
  // an admin updates the character's photo, without disabling caching for
  // every other load in between.
  @UpdateDateColumn({ type: 'timestamptz' })
  updated_at: Date;
}
