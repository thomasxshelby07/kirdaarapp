import {
  Entity,
  PrimaryGeneratedColumn,
  Column,
  CreateDateColumn,
  Index,
} from 'typeorm';

@Entity('users')
export class UserEntity {
  @PrimaryGeneratedColumn('increment', { type: 'bigint' })
  id: string;

  @Index('idx_users_username', { unique: true })
  @Column({ type: 'varchar', length: 32, unique: true })
  username: string;

  @Column({ type: 'varchar', length: 32, nullable: true, unique: true })
  phone?: string;

  @Column({ type: 'text', nullable: true })
  password_hash?: string;

  @Column({ type: 'varchar', length: 255, nullable: true, unique: true })
  email?: string;

  @Column({ type: 'varchar', length: 64, nullable: true })
  display_name?: string;

  @Column({ type: 'text', nullable: true })
  avatar_url?: string;

  // Index into the app's 7 predefined avatar images (see
  // KirdaarAssets.avatars on the mobile side) — null means the user hasn't
  // picked one yet, and every "show the user's avatar" call site falls
  // back to a colored circle with the first letter of their display name.
  // This is also the source of truth Comments render from (see
  // CommentsService.resolveAvatarIndex) — a comment's avatar is expected to
  // match this real Profile avatar, including after the user changes it.
  @Column({ type: 'integer', nullable: true })
  avatar_index?: number;

  // Collected at signup. `gender` is never shown back to the user anywhere
  // in-app — it exists purely so Stories/Challenges can eventually be
  // targeted (see StoryEntity/ChallengeEntity target_gender) and so Admin
  // Panel recommendation logic has a signal to filter on.
  @Column({ type: 'integer', nullable: true })
  age?: number;

  @Column({ type: 'varchar', length: 16, nullable: true })
  gender?: string; // 'male' | 'female' | 'other'

  @Column({ type: 'integer', default: 100 })
  coin_balance: number;

  @CreateDateColumn({ type: 'timestamptz' })
  created_at: Date;

  @Column({ type: 'varchar', length: 16, default: 'none' })
  subscription_plan: string; // 'none' | '199' | '299'

  @Column({ type: 'varchar', length: 16, default: 'inactive' })
  subscription_status: string; // 'inactive' | 'trial' | 'active'

  @Column({ type: 'timestamptz', nullable: true })
  subscription_ends_at?: Date;

  @Column({ type: 'integer', default: 0 })
  daily_messages_sent: number;

  @Column({ type: 'integer', default: 0 })
  subscription_limit: number;

  @Column({ type: 'timestamptz', nullable: true })
  last_message_reset_at?: Date;

  @Column({ type: 'timestamptz', nullable: true })
  last_active?: Date;

  @Column({ type: 'varchar', length: 16, default: 'active' })
  status: string; // 'active' | 'suspended'

  // Daily Bonus — rolling 24h window, not "since local midnight." A
  // calendar-day reset would need to know the user's timezone (which this
  // app doesn't collect) and gets exploitable near a UTC day boundary
  // (claim at 23:59, claim again at 00:01 — two bonuses two minutes apart).
  // "24 hours since your last claim" has neither problem and is simple
  // enough that the eligibility check is just one comparison — see
  // UsersService.getDailyBonusStatus/claimDailyBonus.
  @Column({ type: 'timestamptz', nullable: true })
  last_daily_bonus_at?: Date;
}
