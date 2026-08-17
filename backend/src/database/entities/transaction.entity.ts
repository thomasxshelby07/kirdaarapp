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
import { ConversationEntity } from './conversation.entity';

@Entity('transactions')
@Index('idx_transactions_user', ['user_id', 'created_at'])
export class TransactionEntity {
  @PrimaryGeneratedColumn('increment', { type: 'bigint' })
  id: string;

  @Column({ type: 'bigint' })
  user_id: string;

  @ManyToOne(() => UserEntity, { onDelete: 'CASCADE' })
  @JoinColumn({ name: 'user_id' })
  user: UserEntity;

  @Column({ type: 'varchar', length: 16 }) // 'purchase' | 'spend' | 'refund'
  type: string;

  @Column({ type: 'integer' })
  amount: number;

  @Column({ type: 'varchar', length: 64, nullable: true })
  reason?: string;

  @Column({ type: 'bigint', nullable: true })
  conversation_id?: string;

  @ManyToOne(() => ConversationEntity, { onDelete: 'SET NULL', nullable: true })
  @JoinColumn({ name: 'conversation_id' })
  conversation?: ConversationEntity;

  @CreateDateColumn({ type: 'timestamptz' })
  created_at: Date;
}
