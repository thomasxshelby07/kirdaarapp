import {
  Entity,
  PrimaryGeneratedColumn,
  Column,
  CreateDateColumn,
} from 'typeorm';

// Fully Admin Panel-managed coin packs for the Wallet/Store screen — replaces
// the old hardcoded pack_100/pack_500/... switch statement in
// BillingService.purchaseCoins, so adding, re-pricing, or hiding a pack is a
// content change, not a deploy.
@Entity('coin_packs')
export class CoinPackEntity {
  @PrimaryGeneratedColumn('uuid')
  id: string;

  @Column({ type: 'int' })
  coins: number;

  // Price in whole Indian Rupees (INR) — e.g. 99, 199. This is what's
  // actually charged via Razorpay (converted to paise — the smallest INR
  // unit — at order-creation time; see BillingService.createRazorpayOrder),
  // not just a display value.
  @Column({ type: 'decimal', precision: 10, scale: 2 })
  price: number;

  // Optional strike-through "was" price, used to show a discount badge.
  @Column({ type: 'decimal', precision: 10, scale: 2, nullable: true })
  original_price?: number;

  @Column({ type: 'boolean', default: false })
  is_popular: boolean;

  @Column({ type: 'boolean', default: true })
  is_active: boolean;

  @Column({ type: 'int', default: 0 })
  sort_order: number;

  @CreateDateColumn({ type: 'timestamptz' })
  created_at: Date;
}
