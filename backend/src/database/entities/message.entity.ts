import {
  Entity,
  PrimaryGeneratedColumn,
  Column,
  CreateDateColumn,
  Index,
  ManyToOne,
  JoinColumn,
} from 'typeorm';
import { ConversationEntity } from './conversation.entity';

@Entity('messages')
@Index('idx_messages_conv_created', ['conversation_id', 'created_at'])
export class MessageEntity {
  @PrimaryGeneratedColumn('increment', { type: 'bigint' })
  id: string;

  @Column({ type: 'bigint' })
  conversation_id: string;

  @ManyToOne(() => ConversationEntity, { onDelete: 'CASCADE' })
  @JoinColumn({ name: 'conversation_id' })
  conversation: ConversationEntity;

  @Column({ type: 'varchar', length: 10 }) // 'user' | 'assistant'
  role: string;

  @Column({ type: 'text' })
  content: string;

  /**
   * Structured { narration, dialogue: [{character, text}] } for this turn,
   * saved alongside `content` so the client can render/reload a turn without
   * regex-parsing the display string. Null for user messages and for
   * assistant turns saved before this column existed.
   */
  @Column({ type: 'jsonb', nullable: true })
  structured_content?: Record<string, any>;

  @Column({ type: 'integer', nullable: true })
  token_count?: number;

  @Column({ type: 'integer', nullable: true })
  score_delta?: number;

  @CreateDateColumn({ type: 'timestamptz' })
  created_at: Date;
}
