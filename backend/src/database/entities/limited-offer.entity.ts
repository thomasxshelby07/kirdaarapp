import {
  Entity,
  PrimaryGeneratedColumn,
  Column,
  CreateDateColumn,
} from 'typeorm';

// Time-boxed promotional coin offers for the Wallet page's "Limited Offers"
// section — fully Admin Panel-managed, including the expiry, so an offer
// naturally stops showing once it lapses without any code change.
@Entity('limited_offers')
export class LimitedOfferEntity {
  @PrimaryGeneratedColumn('uuid')
  id: string;

  @Column({ type: 'varchar', length: 128 })
  title: string;

  @Column({ type: 'int' })
  coins: number;

  @Column({ type: 'decimal', precision: 10, scale: 2 })
  price: number;

  @Column({ type: 'decimal', precision: 10, scale: 2, nullable: true })
  original_price?: number;

  @Column({ type: 'int', nullable: true })
  discount_percent?: number;

  @Column({ type: 'text', nullable: true })
  image_url?: string;

  @Column({ type: 'timestamptz', nullable: true })
  expires_at?: Date;

  @Column({ type: 'boolean', default: true })
  is_active: boolean;

  @Column({ type: 'int', default: 0 })
  sort_order: number;

  @CreateDateColumn({ type: 'timestamptz' })
  created_at: Date;
}
