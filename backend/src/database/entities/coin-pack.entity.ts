import { Entity, PrimaryGeneratedColumn, Column, CreateDateColumn } from 'typeorm';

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

  // Stored in the smallest currency unit's display form as a plain decimal
  // (e.g. 0.99, 3.99) — this app has no live payment gateway wired in yet,
  // so price is informational/display only, same as the old hardcoded map.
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
