import {
  Injectable,
  Logger,
  ServiceUnavailableException,
} from '@nestjs/common';
import { InjectRepository } from '@nestjs/typeorm';
import { Repository } from 'typeorm';
import * as crypto from 'crypto';
import { AdminSettingEntity } from '../database/entities/admin-setting.entity';
import { RazorpayAccountEntity } from '../database/entities/razorpay-account.entity';

// ─────────────────────────────────────────────────────────────────────────
// Dynamic Razorpay client — fetches credentials and webhook secrets
// dynamically from the database (admin_settings table or active accounts)
// falling back to environment variables if not present. Supports automated
// plan creation on Razorpay's API when subscription packs are registered.
// ─────────────────────────────────────────────────────────────────────────
@Injectable()
export class RazorpayService {
  private readonly logger = new Logger(RazorpayService.name);

  constructor(
    @InjectRepository(AdminSettingEntity)
    private readonly adminSettingRepo: Repository<AdminSettingEntity>,
    @InjectRepository(RazorpayAccountEntity)
    private readonly razorpayAccountRepo: Repository<RazorpayAccountEntity>,
  ) {}

  async getCredentials() {
    const activeAccount = await this.razorpayAccountRepo.findOne({ where: { is_active: true } });
    if (activeAccount) {
      return {
        keyId: activeAccount.key_id,
        keySecret: activeAccount.key_secret,
      };
    }

    const [keyIdSetting, keySecretSetting] = await Promise.all([
      this.adminSettingRepo.findOne({ where: { key: 'razorpay_key_id' } }),
      this.adminSettingRepo.findOne({ where: { key: 'razorpay_key_secret' } }),
    ]);
    const keyId = keyIdSetting?.value || process.env.RAZORPAY_KEY_ID || '';
    const keySecret = keySecretSetting?.value || process.env.RAZORPAY_KEY_SECRET || '';
    if (!keyId || !keySecret) {
      throw new ServiceUnavailableException(
        'Payments are not configured yet. Please configure them in the Admin Panel.',
      );
    }
    return { keyId, keySecret };
  }

  async authHeader() {
    const creds = await this.getCredentials();
    const token = Buffer.from(`${creds.keyId}:${creds.keySecret}`).toString(
      'base64',
    );
    return `Basic ${token}`;
  }

  // Creates a Razorpay Order — the mobile app's Razorpay Checkout SDK opens
  // against this order_id. `amountPaise` must be an integer.
  async createOrder(params: {
    amountPaise: number;
    currency?: string;
    receipt: string;
    notes?: Record<string, string>;
  }) {
    const startedAt = Date.now();
    const auth = await this.authHeader();
    let res: Response;
    try {
      res = await fetch('https://api.razorpay.com/v1/orders', {
        method: 'POST',
        headers: {
          'Content-Type': 'application/json',
          Authorization: auth,
        },
        body: JSON.stringify({
          amount: params.amountPaise,
          currency: params.currency || 'INR',
          receipt: params.receipt,
          notes: params.notes || {},
        }),
        signal: AbortSignal.timeout(8000),
      });
    } catch (err: any) {
      const ms = Date.now() - startedAt;
      const timedOut =
        err?.name === 'TimeoutError' || err?.name === 'AbortError';
      this.logger.error(
        `Razorpay order creation ${timedOut ? 'timed out' : 'failed to reach Razorpay'} after ${ms}ms: ${err?.message || err}`,
      );
      throw new ServiceUnavailableException(
        'Could not start payment. Please try again.',
      );
    }

    const data = await res.json().catch(() => ({}) as any);
    const ms = Date.now() - startedAt;
    if (ms > 3000) {
      this.logger.warn(
        `Razorpay order creation took ${ms}ms (order creation call to api.razorpay.com)`,
      );
    }
    if (!res.ok) {
      this.logger.error(
        `Razorpay order creation failed: ${res.status} ${JSON.stringify(data)}`,
      );
      throw new ServiceUnavailableException(
        'Could not start payment. Please try again.',
      );
    }
    return data as {
      id: string;
      amount: number;
      currency: string;
      status: string;
    };
  }

  // Verifies the signature Razorpay's Checkout SDK hands back to the client
  // on successful payment.
  async verifyPaymentSignature(params: {
    orderId: string;
    paymentId: string;
    signature: string;
  }): Promise<boolean> {
    const creds = await this.getCredentials();
    const expected = crypto
      .createHmac('sha256', creds.keySecret)
      .update(`${params.orderId}|${params.paymentId}`)
      .digest('hex');

    const expectedBuf = Buffer.from(expected, 'hex');
    const actualBuf = Buffer.from(params.signature || '', 'hex');
    if (expectedBuf.length !== actualBuf.length) return false;
    return crypto.timingSafeEqual(expectedBuf, actualBuf);
  }

  // Verifies the signature Razorpay's Checkout SDK hands back to the client
  // on successful subscription authorization.
  async verifySubscriptionSignature(params: {
    subscriptionId: string;
    paymentId: string;
    signature: string;
  }): Promise<boolean> {
    const creds = await this.getCredentials();
    const expected = crypto
      .createHmac('sha256', creds.keySecret)
      .update(`${params.paymentId}|${params.subscriptionId}`)
      .digest('hex');

    const expectedBuf = Buffer.from(expected, 'hex');
    const actualBuf = Buffer.from(params.signature || '', 'hex');
    if (expectedBuf.length !== actualBuf.length) return false;
    return crypto.timingSafeEqual(expectedBuf, actualBuf);
  }

  // Creates a Razorpay subscription mandate dynamically.
  async createSubscription(params: {
    planId: string;
    totalCount: number;
    startAt: number;
    addonAmount: number;
    notes?: Record<string, string>;
  }) {
    const startedAt = Date.now();
    const auth = await this.authHeader();
    let res: Response;
    try {
      const body: any = {
        plan_id: params.planId,
        total_count: params.totalCount,
        quantity: 1,
        customer_notify: true,
        start_at: params.startAt,
        notes: params.notes || {},
      };

      if (params.addonAmount > 0) {
        body.addons = [
          {
            item: {
              name: 'Authorization Setup Fee',
              amount: params.addonAmount,
              currency: 'INR',
            },
          },
        ];
      }

      res = await fetch('https://api.razorpay.com/v1/subscriptions', {
        method: 'POST',
        headers: {
          'Content-Type': 'application/json',
          Authorization: auth,
        },
        body: JSON.stringify(body),
        signal: AbortSignal.timeout(8000),
      });
    } catch (err: any) {
      const ms = Date.now() - startedAt;
      const timedOut =
        err?.name === 'TimeoutError' || err?.name === 'AbortError';
      this.logger.error(
        `Razorpay subscription creation ${timedOut ? 'timed out' : 'failed to reach Razorpay'} after ${ms}ms: ${err?.message || err}`,
      );
      throw new ServiceUnavailableException(
        'Could not start subscription. Please try again.',
      );
    }

    const data = await res.json().catch(() => ({}) as any);
    const ms = Date.now() - startedAt;
    if (ms > 3000) {
      this.logger.warn(
        `Razorpay subscription creation took ${ms}ms`,
      );
    }
    if (!res.ok) {
      this.logger.error(
        `Razorpay subscription creation failed: ${res.status} ${JSON.stringify(data)}`,
      );
      throw new ServiceUnavailableException(
        'Could not start subscription. Please try again.',
      );
    }
    return data as {
      id: string;
      plan_id: string;
      status: string;
      current_start: number | null;
      current_end: number | null;
    };
  }

  // Cancels a Razorpay subscription mandate — used by Admin Panel's
  // "Deactivate Subscription" action (see AdminService.deactivateUserSubscription)
  // so a subscription switched off by an admin actually stops billing the
  // user on Razorpay's side too, not just in our own DB. Best-effort by
  // design from the caller's side: Razorpay returns a 400 for a
  // subscription that's already cancelled/completed/expired, which the
  // admin action treats as a non-fatal "nothing left to cancel" rather than
  // blocking the local deactivation on it.
  async cancelSubscription(subscriptionId: string, cancelAtCycleEnd = false): Promise<{ id: string; status: string }> {
    const startedAt = Date.now();
    const auth = await this.authHeader();
    let res: Response;
    try {
      res = await fetch(
        `https://api.razorpay.com/v1/subscriptions/${subscriptionId}/cancel`,
        {
          method: 'POST',
          headers: {
            'Content-Type': 'application/json',
            Authorization: auth,
          },
          body: JSON.stringify({ cancel_at_cycle_end: cancelAtCycleEnd ? 1 : 0 }),
          signal: AbortSignal.timeout(8000),
        },
      );
    } catch (err: any) {
      const ms = Date.now() - startedAt;
      const timedOut = err?.name === 'TimeoutError' || err?.name === 'AbortError';
      this.logger.error(
        `Razorpay subscription cancellation ${timedOut ? 'timed out' : 'failed to reach Razorpay'} after ${ms}ms: ${err?.message || err}`,
      );
      throw new ServiceUnavailableException('Could not cancel the subscription on Razorpay. Please try again.');
    }

    const data = await res.json().catch(() => ({}) as any);
    if (!res.ok) {
      this.logger.warn(
        `Razorpay subscription cancellation for ${subscriptionId} returned ${res.status}: ${JSON.stringify(data)}`,
      );
      throw new ServiceUnavailableException(
        data?.error?.description || 'Could not cancel the subscription on Razorpay.',
      );
    }
    return { id: data.id, status: data.status };
  }

  // Verifies webhook server-to-server calls using dynamic webhook secret
  async verifyWebhookSignature(rawBody: string, signature: string): Promise<boolean> {
    const activeAccount = await this.razorpayAccountRepo.findOne({ where: { is_active: true } });
    let secret = '';
    if (activeAccount?.webhook_secret) {
      secret = activeAccount.webhook_secret;
    } else {
      const secretSetting = await this.adminSettingRepo.findOne({
        where: { key: 'razorpay_webhook_secret' },
      });
      secret = secretSetting?.value || process.env.RAZORPAY_WEBHOOK_SECRET || '';
    }
    if (!secret) return false;
    const expected = crypto
      .createHmac('sha256', secret)
      .update(rawBody)
      .digest('hex');
    const expectedBuf = Buffer.from(expected, 'hex');
    const actualBuf = Buffer.from(signature || '', 'hex');
    if (expectedBuf.length !== actualBuf.length) return false;
    return crypto.timingSafeEqual(expectedBuf, actualBuf);
  }

  // Dynamically registers a new Subscription Plan on Razorpay
  async createPlan(params: {
    name: string;
    amountPaise: number;
    description?: string;
  }) {
    const startedAt = Date.now();
    const auth = await this.authHeader();
    let res: Response;
    try {
      res = await fetch('https://api.razorpay.com/v1/plans', {
        method: 'POST',
        headers: {
          'Content-Type': 'application/json',
          Authorization: auth,
        },
        body: JSON.stringify({
          period: 'monthly',
          interval: 1,
          item: {
            name: params.name,
            amount: params.amountPaise,
            currency: 'INR',
            description: params.description || '',
          },
        }),
        signal: AbortSignal.timeout(8000),
      });
    } catch (err: any) {
      throw new ServiceUnavailableException('Could not create Razorpay plan: ' + err.message);
    }

    const data = await res.json().catch(() => ({}) as any);
    const ms = Date.now() - startedAt;
    if (ms > 3000) {
      this.logger.warn(`Razorpay plan creation took ${ms}ms`);
    }
    if (!res.ok) {
      this.logger.error(`Razorpay plan creation failed: ${res.status} ${JSON.stringify(data)}`);
      throw new ServiceUnavailableException('Razorpay plan creation failed.');
    }
    return data as { id: string };
  }
}
