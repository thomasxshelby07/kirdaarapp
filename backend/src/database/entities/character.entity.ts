import {
  Entity,
  PrimaryGeneratedColumn,
  Column,
  ManyToOne,
  JoinColumn,
  Index,
  UpdateDateColumn,
} from 'typeorm';
import { StoryEntity } from './story.entity';

@Entity('characters')
export class CharacterEntity {
  @PrimaryGeneratedColumn('increment', { type: 'bigint' })
  id: string;

  // Filtered on every single turn (characterRepo.find({ where: { story_id } })
  // in orchestrator.service.ts) and on every join_conversation — previously
  // unindexed.
  @Index('idx_characters_story')
  @Column({ type: 'bigint' })
  story_id: string;

  @ManyToOne(() => StoryEntity, { onDelete: 'CASCADE' })
  @JoinColumn({ name: 'story_id' })
  story: StoryEntity;

  // ─── Identity ──────────────────────────────────────────────────────────
  @Column({ type: 'varchar', length: 64 })
  name: string;

  /** 'npc' | 'narrator' | 'side' | 'antagonist' */
  @Column({ type: 'varchar', length: 20, default: 'npc' })
  character_type: string;

  /** True for the main/primary NPC shown in chat header */
  @Column({ type: 'boolean', default: false })
  is_primary: boolean;

  // ─── LLM Persona ───────────────────────────────────────────────────────
  /** Full persona prompt for LLM */
  @Column({ type: 'text' })
  persona_prompt: string;

  @Column({ type: 'varchar', length: 128, nullable: true })
  role_of_character?: string;

  @Column({ type: 'varchar', length: 128, nullable: true })
  role_of_user?: string;

  @Column({ type: 'text', nullable: true })
  speaking_style?: string;

  @Column({ type: 'text', array: true, default: '{}' })
  personality_traits: string[];

  @Column({ type: 'text', array: true, default: '{}' })
  hard_rules: string[];

  // ─── Character Depth ───────────────────────────────────────────────────
  /** Physical/visual appearance description for context */
  @Column({ type: 'text', nullable: true })
  appearance?: string;

  /** How this character relates to the player at story start */
  @Column({ type: 'text', nullable: true })
  relationship_to_player?: string;

  /** NPC's own goals — used to make them feel autonomous */
  @Column({ type: 'text', array: true, default: '{}' })
  character_goals: string[];

  /** Backstory facts the character "remembers" from the start */
  @Column({ type: 'text', array: true, default: '{}' })
  character_memories: string[];

  /**
   * Time-based behavior schedule for Fast Forward simulation.
   * Schema: [{time: "08:00", location: string, activity: string}]
   */
  @Column({ type: 'jsonb', nullable: true })
  schedule?: Record<string, any>[];

  // ─── Assets ────────────────────────────────────────────────────────────
  @Column({ type: 'text', nullable: true })
  avatar_url?: string;

  // Cache-busting version stamp for avatar_url — same purpose as
  // ChallengeEntity.updated_at (see that entity's comment). Also doubles as
  // the signal that invalidates CatalogService's cached story detail/list
  // reads: see AdminService.createCharacter/updateCharacter/deleteCharacter,
  // which now call invalidateCatalogCache() on every write.
  @UpdateDateColumn({ type: 'timestamptz' })
  updated_at: Date;
}
