import {
  Entity,
  PrimaryGeneratedColumn,
  Column,
  ManyToOne,
  JoinColumn,
  CreateDateColumn,
  Index,
} from 'typeorm';
import { ChallengeEntity } from './challenge.entity';
import { UserEntity } from './user.entity';

// Independent from ConversationEntity on purpose — same reasoning as
// ChallengeEntity vs StoryEntity. A Challenge run doesn't have scenes,
// world state, discovered facts, or a variable map; it only ever tracks a
// single running score against a single opponent.
@Entity('challenge_conversations')
@Index('idx_challenge_conv_user_challenge', ['user_id', 'challenge_id'])
// challenge_id alone — same reasoning as idx_conv_story on
// ConversationEntity: ChallengeAdminService.getStats() and
// AdminService.getAnalytics()'s per-challenge GROUP BY both filter/group on
// challenge_id independent of user_id, which the composite index above
// can't serve on its own.
@Index('idx_challenge_conv_challenge', ['challenge_id'])
export class ChallengeConversationEntity {
  @PrimaryGeneratedColumn('increment', { type: 'bigint' })
  id: string;

  @Column({ type: 'bigint' })
  user_id: string;

  @ManyToOne(() => UserEntity, { onDelete: 'CASCADE' })
  @JoinColumn({ name: 'user_id' })
  user: UserEntity;

  @Column({ type: 'bigint' })
  challenge_id: string;

  @ManyToOne(() => ChallengeEntity, { onDelete: 'CASCADE' })
  @JoinColumn({ name: 'challenge_id' })
  challenge: ChallengeEntity;

  @Column({ type: 'integer', default: 0 })
  score: number;

  @Column({ type: 'integer', default: 10 })
  messages_remaining: number;

  @Column({ type: 'integer', default: 0 })
  message_count: number;

  @Column({ type: 'varchar', length: 16, default: 'active' }) // 'active' | 'win' | 'lose'
  result: string;

  @Column({ type: 'boolean', default: false })
  is_completed: boolean;

  @Column({ type: 'simple-json', nullable: true })
  current_options?: { text: string; score_delta: number }[];

  @CreateDateColumn({ type: 'timestamptz' })
  started_at: Date;

  @Column({ type: 'timestamptz', default: () => 'CURRENT_TIMESTAMP' })
  last_active: Date;
}
