import {
  Entity,
  PrimaryGeneratedColumn,
  Column,
  CreateDateColumn,
  UpdateDateColumn,
  Index,
} from 'typeorm';

@Entity('user_subscriptions')
@Index('idx_user_subscriptions_user', ['user_id', 'created_at'])
export class UserSubscriptionEntity {
  @PrimaryGeneratedColumn('uuid')
  id: string;

  @Column({ type: 'bigint' })
  user_id: string;

  @Index('idx_user_subscriptions_razorpay_sub', { unique: true })
  @Column({ type: 'varchar', length: 64 })
  razorpay_subscription_id: string;

  @Column({ type: 'varchar', length: 64, nullable: true })
  razorpay_payment_id?: string;

  @Column({ type: 'varchar', length: 64 })
  plan_id: string;

  @Column({ type: 'varchar', length: 32, default: 'created' }) // 'created' | 'authenticated' | 'active' | 'cancelled' | 'expired'
  status: string;

  @Column({ type: 'timestamptz', nullable: true })
  trial_ends_at?: Date;

  @Column({ type: 'timestamptz', nullable: true })
  current_period_end?: Date;

  @CreateDateColumn({ type: 'timestamptz' })
  created_at: Date;

  @UpdateDateColumn({ type: 'timestamptz' })
  updated_at: Date;
}
