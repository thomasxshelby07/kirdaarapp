import {
  Entity,
  PrimaryGeneratedColumn,
  Column,
  CreateDateColumn,
  Index,
  ManyToOne,
  JoinColumn,
} from 'typeorm';
import { ChallengeConversationEntity } from './challenge_conversation.entity';

@Entity('challenge_messages')
@Index('idx_challenge_messages_conv_created', [
  'challenge_conversation_id',
  'created_at',
])
export class ChallengeMessageEntity {
  @PrimaryGeneratedColumn('increment', { type: 'bigint' })
  id: string;

  @Column({ type: 'bigint' })
  challenge_conversation_id: string;

  @ManyToOne(() => ChallengeConversationEntity, { onDelete: 'CASCADE' })
  @JoinColumn({ name: 'challenge_conversation_id' })
  challengeConversation: ChallengeConversationEntity;

  @Column({ type: 'varchar', length: 10 }) // 'user' | 'assistant'
  role: string;

  @Column({ type: 'text' })
  content: string;

  /**
   * Structured { dialogue: [{character, text}] } for this turn,
   * saved alongside `content` so the client can render/reload a turn without
   * regex-parsing the display string. Null for user messages.
   */
  @Column({ type: 'jsonb', nullable: true })
  structured_content?: Record<string, any>;

  @Column({ type: 'integer', nullable: true })
  score_delta?: number;

  @CreateDateColumn({ type: 'timestamptz' })
  created_at: Date;
}
