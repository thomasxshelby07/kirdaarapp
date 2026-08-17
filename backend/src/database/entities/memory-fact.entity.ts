import {
  Entity,
  PrimaryGeneratedColumn,
  Column,
  CreateDateColumn,
  ManyToOne,
  JoinColumn,
} from 'typeorm';
import { ConversationEntity } from './conversation.entity';

@Entity('memory_facts')
export class MemoryFactEntity {
  @PrimaryGeneratedColumn('increment', { type: 'bigint' })
  id: string;

  @Column({ type: 'bigint' })
  conversation_id: string;

  @ManyToOne(() => ConversationEntity, { onDelete: 'CASCADE' })
  @JoinColumn({ name: 'conversation_id' })
  conversation: ConversationEntity;

  @Column({ type: 'text' })
  fact: string;

  /**
   * L3 memory: scene tags that filter when this fact is injected.
   * If empty, the fact is always injected.
   * Matched against the current scene's id/name.
   */
  @Column({ type: 'text', array: true, default: '{}' })
  scene_tags: string[];

  /**
   * L4 memory: if set, this fact is a character-specific notable moment
   * and is only injected when that character is present in the current scene.
   * e.g. "player lied to Aarohi on day 3"
   */
  @Column({ type: 'varchar', length: 64, nullable: true })
  character_key?: string;

  /**
   * Turn number when this fact was added (for ordering and L4 character memory context).
   */
  @Column({ type: 'integer', default: 0 })
  added_at_turn: number;

  @CreateDateColumn({ type: 'timestamptz' })
  added_at: Date;
}
