import {
  Entity,
  PrimaryGeneratedColumn,
  Column,
  CreateDateColumn,
} from 'typeorm';

@Entity('razorpay_accounts')
export class RazorpayAccountEntity {
  @PrimaryGeneratedColumn('uuid')
  id: string;

  @Column({ type: 'varchar', length: 150 })
  label: string;

  @Column({ type: 'varchar', length: 100 })
  key_id: string;

  @Column({ type: 'varchar', length: 100 })
  key_secret: string;

  @Column({ type: 'varchar', length: 100, nullable: true })
  webhook_secret?: string;

  @Column({ type: 'boolean', default: false })
  is_active: boolean;

  @CreateDateColumn({ type: 'timestamptz' })
  created_at: Date;
}
