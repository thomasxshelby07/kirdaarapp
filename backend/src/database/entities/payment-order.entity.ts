import {
  Entity,
  PrimaryGeneratedColumn,
  Column,
  CreateDateColumn,
  UpdateDateColumn,
  Index,
} from 'typeorm';

// ─────────────────────────────────────────────────────────────────────────
// Razorpay payment orders — the server-side anchor that makes the whole
// coin-purchase flow tamper-proof.
//
// Why this table has to exist: the coins-to-credit and the price both come
// from the Admin Panel-managed CoinPack/LimitedOffer tables, decided at
// ORDER-CREATION time (createOrder), and are snapshotted into this row
// (coins/amount_paise/pack_id/offer_id). Verification (verifyPayment) then
// only ever credits `coins` off THIS row — it never trusts anything the
// client sends about how many coins a payment was "for". Without this
// snapshot, a client could create a Razorpay order for a cheap pack, pay
// for it, then call the verify endpoint claiming a different/bigger pack's
// id and get over-credited; with it, the pack/coins are fixed the moment
// the order is created and can't be swapped mid-flow.
//
// `status` lifecycle: created -> verified (credited) | failed. A row that's
// already `verified` short-circuits any repeat verify call for the same
// razorpay_order_id (e.g. a retried webhook, or the client re-submitting
// after a network hiccup) so coins can never be double-credited.
@Entity('payment_orders')
@Index('idx_payment_orders_user', ['user_id', 'created_at'])
export class PaymentOrderEntity {
  @PrimaryGeneratedColumn('uuid')
  id: string;

  @Column({ type: 'bigint' })
  user_id: string;

  @Index('idx_payment_orders_razorpay_order', { unique: true })
  @Column({ type: 'varchar', length: 64 })
  razorpay_order_id: string;

  @Column({ type: 'varchar', length: 64, nullable: true })
  razorpay_payment_id?: string;

  @Column({ type: 'uuid', nullable: true })
  pack_id?: string;

  @Column({ type: 'uuid', nullable: true })
  offer_id?: string;

  // Coins to credit — snapshotted from the pack/offer at order-creation
  // time, never recomputed from client input at verification time.
  @Column({ type: 'int' })
  coins: number;

  // Amount in paise (INR's smallest unit) — what was actually sent to
  // Razorpay's Orders API. Kept for reconciliation/support, not used to
  // decide crediting (coins above is what's credited).
  @Column({ type: 'int' })
  amount_paise: number;

  @Column({ type: 'varchar', length: 8, default: 'INR' })
  currency: string;

  @Column({ type: 'varchar', length: 16, default: 'created' }) // 'created' | 'verified' | 'failed'
  status: string;

  @Column({ type: 'text', nullable: true })
  label?: string;

  @CreateDateColumn({ type: 'timestamptz' })
  created_at: Date;

  @UpdateDateColumn({ type: 'timestamptz' })
  updated_at: Date;
}
