import {
  Injectable,
  BadRequestException,
  NotFoundException,
  OnModuleInit,
  Logger,
} from '@nestjs/common';
import { InjectRepository } from '@nestjs/typeorm';
import { LessThan, IsNull, MoreThan, Repository } from 'typeorm';
import * as crypto from 'crypto';
import { UserEntity } from '../database/entities/user.entity';
import { TransactionEntity } from '../database/entities/transaction.entity';
import { CoinPackEntity } from '../database/entities/coin-pack.entity';
import { LimitedOfferEntity } from '../database/entities/limited-offer.entity';
import { PaymentOrderEntity } from '../database/entities/payment-order.entity';
import { RazorpayService } from './razorpay.service';

@Injectable()
export class BillingService implements OnModuleInit {
  private readonly logger = new Logger(BillingService.name);

  constructor(
    @InjectRepository(UserEntity)
    private readonly userRepo: Repository<UserEntity>,
    @InjectRepository(TransactionEntity)
    private readonly transactionRepo: Repository<TransactionEntity>,
    @InjectRepository(CoinPackEntity)
    private readonly coinPackRepo: Repository<CoinPackEntity>,
    @InjectRepository(LimitedOfferEntity)
    private readonly limitedOfferRepo: Repository<LimitedOfferEntity>,
    @InjectRepository(PaymentOrderEntity)
    private readonly paymentOrderRepo: Repository<PaymentOrderEntity>,
    private readonly razorpay: RazorpayService,
  ) {}

  // One-time cleanup on every boot — createRazorpayOrder used to insert a
  // PaymentOrderEntity row with a placeholder razorpay_order_id: '' BEFORE
  // calling Razorpay, then filled in the real id afterward. razorpay_order_id
  // has a UNIQUE, NOT NULL constraint, so the very first time that second
  // step didn't happen (a Razorpay API hiccup, a deploy restart mid-request,
  // anything interrupting the two-step save), a permanent row with
  // razorpay_order_id = '' was left behind — and because the column is
  // unique, EVERY subsequent purchase attempt's own placeholder insert then
  // collided with that one orphaned row and failed with "duplicate key value
  // violates unique constraint idx_payment_orders_razorpay_order". That
  // matches the "Something went wrong" on every single Buy tap exactly.
  // createRazorpayOrder below no longer creates placeholder rows at all
  // (it calls Razorpay first, then does one INSERT with the real id), so
  // this can never recur — but any row already stuck at '' from before this
  // fix would keep blocking every future purchase forever if left in place,
  // so it's swept on startup. Completely safe to delete: these rows never
  // reached Razorpay, were never paid, and status is still 'created'.
  async onModuleInit() {
    try {
      const result = await this.paymentOrderRepo.delete({
        razorpay_order_id: '',
        status: 'created',
      });
      if (result.affected) {
        this.logger.warn(
          `Cleaned up ${result.affected} orphaned payment_orders row(s) with an empty razorpay_order_id (pre-existing bug — see createRazorpayOrder comment).`,
        );
      }
    } catch (e) {
      this.logger.error(
        `Orphaned payment_orders cleanup failed (non-fatal): ${e}`,
      );
    }
  }

  // ─── Wallet page content — fully Admin Panel-managed ───────────────────

  async getCoinPacks() {
    return this.coinPackRepo.find({
      where: { is_active: true },
      order: { sort_order: 'ASC' } as any,
    });
  }

  async getLimitedOffers() {
    const now = new Date();
    const [withExpiry, noExpiry] = await Promise.all([
      this.limitedOfferRepo.find({
        where: { is_active: true, expires_at: MoreThan(now) },
        order: { sort_order: 'ASC' } as any,
      }),
      this.limitedOfferRepo.find({
        where: { is_active: true, expires_at: IsNull() },
        order: { sort_order: 'ASC' } as any,
      }),
    ]);
    return [...withExpiry, ...noExpiry].sort(
      (a, b) => a.sort_order - b.sort_order,
    );
  }

  // Kept for admin-side cleanup/visibility, not currently exposed publicly.
  async getExpiredOffersCount() {
    return this.limitedOfferRepo.count({
      where: { expires_at: LessThan(new Date()) },
    });
  }

  // ─── Purchases (Razorpay) ───────────────────────────────────────────────
  // Two-step flow, split deliberately so coins are NEVER credited off
  // anything the client says:
  //
  //   1. createRazorpayOrder — looks up the pack/offer server-side, snap-
  //      shots its coins + price into a new PaymentOrderEntity row, and
  //      asks Razorpay for an order_id. Returns just enough for the mobile
  //      Razorpay Checkout SDK to open (order_id, amount, currency, our
  //      public key_id) — no client input here decides how many coins get
  //      credited.
  //   2. verifyAndCreditPayment — takes the (razorpay_order_id,
  //      razorpay_payment_id, razorpay_signature) triple Razorpay's SDK
  //      hands the client after a successful payment, re-derives the
  //      expected signature server-side with the secret key, and ONLY if
  //      it matches does it credit `coins` — read back from our own
  //      PaymentOrderEntity row from step 1, never from the request body.
  //      A forged/missing/mismatched signature, or a payment that was
  //      cancelled/failed client-side (so this endpoint is never called),
  //      credits nothing.
  //
  // This is what makes "coins cannot be credited simply by manipulating
  // the client-side response" true: the only way to reach the crediting
  // code path at all is a signature only Razorpay + this backend can
  // produce, tied to an order whose coin amount was fixed before payment
  // ever started.

  async createRazorpayOrder(userId: string, packId?: string, offerId?: string) {
    if (!packId && !offerId) {
      throw new BadRequestException('pack_id or offer_id is required');
    }

    let coins: number;
    let price: number;
    let label: string;

    // The pack/offer lookup and the user lookup don't depend on each
    // other's result, so run them concurrently instead of one-after-
    // another — shaves one full DB round trip off the "Buy Now -> Razorpay
    // opens" delay, which matters here since this endpoint is on the
    // critical path the user actually waits on (unlike most reads, which
    // can hide behind a cache).
    const [packOrOffer, user] = await Promise.all([
      packId
        ? this.coinPackRepo.findOne({ where: { id: packId, is_active: true } })
        : this.limitedOfferRepo.findOne({
            where: { id: offerId, is_active: true },
          }),
      this.userRepo.findOne({ where: { id: userId } }),
    ]);

    if (packId) {
      const pack = packOrOffer as CoinPackEntity | null;
      if (!pack) throw new BadRequestException('Invalid coin package');
      coins = pack.coins;
      price = Number(pack.price);
      label = `Coin pack (${pack.coins} coins)`;
    } else {
      const offer = packOrOffer as LimitedOfferEntity | null;
      if (!offer) throw new BadRequestException('Invalid or expired offer');
      if (offer.expires_at && offer.expires_at < new Date()) {
        throw new BadRequestException('This offer has expired');
      }
      coins = offer.coins;
      price = Number(offer.price);
      label = `Limited offer: ${offer.title}`;
    }

    if (!user) throw new NotFoundException('User not found');

    // INR's smallest unit is paise (₹1 = 100 paise) — Razorpay's Orders API
    // always takes amount in the smallest unit. Rounded to the nearest
    // paisa to avoid floating-point remainders like 4.989999999999999.
    const amountPaise = Math.round(price * 100);

    // Call Razorpay FIRST, then do exactly one INSERT with the real,
    // already-unique razorpay_order_id. This used to insert our own row
    // FIRST with a placeholder razorpay_order_id: '' and fill in the real
    // id afterward — but that column is UNIQUE and NOT NULL, so any
    // interruption between the two saves (a Razorpay API hiccup, a deploy
    // restart mid-request) left a permanent row stuck at '' that then
    // collided with every future purchase attempt's own placeholder insert
    // (Postgres: "duplicate key value violates unique constraint
    // idx_payment_orders_razorpay_order") — i.e. one bad request could
    // permanently block ALL future purchases for ALL users until that row
    // was cleaned up (see onModuleInit above, which sweeps any such row
    // left over from before this fix). Calling Razorpay first means: if it
    // fails, nothing is ever written to our DB, so there's no partial state
    // to ever collide with later — the receipt reference is a fresh random
    // id rather than our own row's id, since that row doesn't exist yet at
    // this point.
    const receipt = crypto.randomUUID();
    const razorpayOrder = await this.razorpay.createOrder({
      amountPaise,
      currency: 'INR',
      receipt,
      notes: { user_id: String(user.id), label },
    });

    await this.paymentOrderRepo.save(
      this.paymentOrderRepo.create({
        user_id: user.id,
        razorpay_order_id: razorpayOrder.id,
        pack_id: packId,
        offer_id: offerId,
        coins,
        amount_paise: amountPaise,
        currency: 'INR',
        status: 'created',
        label,
      }),
    );

    return {
      order_id: razorpayOrder.id,
      amount: amountPaise,
      currency: 'INR',
      key_id: process.env.RAZORPAY_KEY_ID || '',
      coins,
      label,
    };
  }

  async verifyAndCreditPayment(
    userId: string,
    params: {
      razorpay_order_id: string;
      razorpay_payment_id: string;
      razorpay_signature: string;
    },
  ) {
    const { razorpay_order_id, razorpay_payment_id, razorpay_signature } =
      params;
    if (!razorpay_order_id || !razorpay_payment_id || !razorpay_signature) {
      throw new BadRequestException('Missing payment verification details');
    }

    const order = await this.paymentOrderRepo.findOne({
      where: { razorpay_order_id, user_id: userId },
    });
    if (!order) throw new NotFoundException('Payment order not found');

    // Idempotent — a retried verify call (client re-submitting after a
    // dropped response, for example) for an order already credited must
    // never credit coins a second time. Same short-circuit the webhook path
    // below relies on, so however the "this order is paid" signal arrives
    // first (client verify call or Razorpay webhook), whichever arrives
    // second is a safe no-op.
    if (order.status === 'verified') {
      const user = await this.userRepo.findOne({ where: { id: userId } });
      return {
        message: 'Coins credited successfully',
        coin_balance: user?.coin_balance ?? 0,
        purchased_amount: order.coins,
      };
    }

    const isValid = this.razorpay.verifyPaymentSignature({
      orderId: razorpay_order_id,
      paymentId: razorpay_payment_id,
      signature: razorpay_signature,
    });

    if (!isValid) {
      order.status = 'failed';
      order.razorpay_payment_id = razorpay_payment_id;
      await this.paymentOrderRepo.save(order);
      throw new BadRequestException('Payment verification failed');
    }

    const user = await this.creditOrder(order, razorpay_payment_id);
    return {
      message: 'Coins credited successfully',
      coin_balance: user.coin_balance,
      purchased_amount: order.coins,
    };
  }

  // Shared by both crediting paths — the client's own verify call
  // (verifyAndCreditPayment above) AND the Razorpay webhook
  // (handleWebhookPaymentCaptured below). Whichever one reaches here FIRST
  // for a given order does the actual crediting; the other is a no-op
  // because the order is already 'verified' by the time it checks. This is
  // what makes "coins cannot be credited twice for the same payment" true
  // even when both paths fire for the same payment (normal — the client
  // verify call and the webhook are two independent, racing confirmations
  // of the same event, not two different events).
  private async creditOrder(
    order: PaymentOrderEntity,
    razorpayPaymentId: string,
  ) {
    const user = await this.userRepo.findOne({ where: { id: order.user_id } });
    if (!user) throw new NotFoundException('User not found');

    user.coin_balance += order.coins;
    await this.userRepo.save(user);

    order.status = 'verified';
    order.razorpay_payment_id = razorpayPaymentId;
    await this.paymentOrderRepo.save(order);

    await this.transactionRepo.save(
      this.transactionRepo.create({
        user_id: user.id,
        type: 'purchase',
        amount: order.coins,
        reason:
          `${order.label || 'Coin purchase'} (₹${(order.amount_paise / 100).toFixed(0)})`.slice(
            0,
            64,
          ),
      }),
    );

    return user;
  }

  // ─── Razorpay webhook (server-to-server, no user JWT) ───────────────────
  // A durable backstop alongside the client's own verify call — the client
  // call can be lost (app killed right after payment, network drops before
  // the response), in which case a payment genuinely succeeded on
  // Razorpay's side but the wallet never got credited. The webhook is
  // Razorpay proactively telling us the same thing from its side, so the
  // wallet gets credited either way. Both paths funnel through creditOrder()
  // above, which is what keeps this idempotent no matter which one fires
  // first — see RazorpayWebhookController for the signature verification
  // that has to happen before either of these is ever called.

  async handleWebhookPaymentCaptured(
    razorpayOrderId: string,
    razorpayPaymentId: string,
  ) {
    const order = await this.paymentOrderRepo.findOne({
      where: { razorpay_order_id: razorpayOrderId },
    });
    if (!order) {
      // Not necessarily an error — could be a webhook for an order created
      // by a different environment/testing session. Logged by the caller.
      return { handled: false, reason: 'order_not_found' };
    }
    if (order.status === 'verified') {
      return { handled: true, reason: 'already_verified' };
    }
    await this.creditOrder(order, razorpayPaymentId);
    return { handled: true, reason: 'credited' };
  }

  async handleWebhookPaymentFailed(razorpayOrderId: string) {
    const order = await this.paymentOrderRepo.findOne({
      where: { razorpay_order_id: razorpayOrderId },
    });
    // Never downgrade an already-verified (credited) order because of a
    // late/out-of-order failure event — once coins are credited, a
    // subsequent 'payment.failed' webhook (e.g. for a separate retried
    // payment attempt on the same order) must not silently mark a
    // successful purchase as failed in our own records.
    if (!order || order.status === 'verified') {
      return { handled: false };
    }
    order.status = 'failed';
    await this.paymentOrderRepo.save(order);
    return { handled: true };
  }

  // Marks an order as failed when the client reports a cancelled/failed
  // Razorpay checkout (PaymentFailureResponse). Best-effort bookkeeping
  // only — no coins are credited on this path either way, this just keeps
  // the payment_orders table accurate for support/reconciliation instead
  // of leaving abandoned orders stuck at 'created' forever.
  async markPaymentFailed(userId: string, razorpayOrderId: string) {
    const order = await this.paymentOrderRepo.findOne({
      where: { razorpay_order_id: razorpayOrderId, user_id: userId },
    });
    if (order && order.status === 'created') {
      order.status = 'failed';
      await this.paymentOrderRepo.save(order);
    }
    return { message: 'Payment marked as failed' };
  }

  // `type` filters to just 'purchase' (Purchase History) or 'spend'/'refund'
  // (Message History — every coin-spending action: story turns, challenge
  // turns, any other coin-metered activity). Omit it for the combined feed.
  async getTransactions(userId: string, type?: string) {
    return this.transactionRepo.find({
      where: type ? { user_id: userId, type } : { user_id: userId },
      order: { created_at: 'DESC' },
      take: 100,
    });
  }
}
