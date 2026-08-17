import {
  Injectable,
  Logger,
  ServiceUnavailableException,
} from '@nestjs/common';
import * as crypto from 'crypto';

// ─────────────────────────────────────────────────────────────────────────
// Thin Razorpay client — deliberately built on Node's built-in `fetch` +
// `crypto` instead of the `razorpay` npm package, so this integration needs
// zero new dependencies installed before it can be wired up. Talks directly
// to Razorpay's REST API (https://api.razorpay.com/v1/...) using HTTP Basic
// Auth with key_id:key_secret, which is exactly what the official SDK does
// under the hood for order creation.
//
// Credentials come from RAZORPAY_KEY_ID / RAZORPAY_KEY_SECRET (see
// .env.example) — both are blank until the real keys are added, at which
// point this starts working with no code changes. Every method fails loudly
// with a clear message if the keys aren't configured yet, rather than
// silently no-op'ing or crediting coins some other way.
@Injectable()
export class RazorpayService {
  private readonly logger = new Logger(RazorpayService.name);

  private get keyId() {
    return process.env.RAZORPAY_KEY_ID || '';
  }

  private get keySecret() {
    return process.env.RAZORPAY_KEY_SECRET || '';
  }

  isConfigured(): boolean {
    return Boolean(this.keyId && this.keySecret);
  }

  private assertConfigured() {
    if (!this.isConfigured()) {
      throw new ServiceUnavailableException(
        'Payments are not configured yet. Please try again later.',
      );
    }
  }

  private authHeader() {
    const token = Buffer.from(`${this.keyId}:${this.keySecret}`).toString(
      'base64',
    );
    return `Basic ${token}`;
  }

  // Creates a Razorpay Order — the mobile app's Razorpay Checkout SDK opens
  // against this order_id. `amountPaise` must be an integer (paise, INR's
  // smallest unit — ₹1 = 100 paise). `receipt` is an internal reference
  // (our own PaymentOrderEntity id) so Razorpay's dashboard can be
  // cross-referenced back to our records if support ever needs it.
  async createOrder(params: {
    amountPaise: number;
    currency?: string;
    receipt: string;
    notes?: Record<string, string>;
  }) {
    this.assertConfigured();
    const startedAt = Date.now();
    let res: Response;
    try {
      res = await fetch('https://api.razorpay.com/v1/orders', {
        method: 'POST',
        headers: {
          'Content-Type': 'application/json',
          Authorization: this.authHeader(),
        },
        body: JSON.stringify({
          amount: params.amountPaise,
          currency: params.currency || 'INR',
          receipt: params.receipt,
          notes: params.notes || {},
        }),
        // Without an explicit timeout, Node's fetch will happily hang
        // indefinitely if Razorpay's API is slow to respond or the
        // connection stalls — from the user's side that reads as "Buy Now
        // does nothing" with no error and no way out except backing out of
        // the screen. 8s is generous for a same-shape API call that
        // normally completes in a few hundred ms; failing fast past that
        // point and surfacing a clear retryable error is strictly better
        // than an unbounded wait.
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
      // Not an error — just makes a genuinely slow Razorpay round trip
      // (vs. a slow DB query elsewhere in this endpoint) visible in
      // Railway logs instead of the whole "Buy Now" delay being a black box.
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
  // on successful payment. This is THE security boundary of the whole
  // integration: signature = HMAC_SHA256(order_id + "|" + payment_id,
  // key_secret). Only Razorpay and our own backend ever know key_secret, so
  // a client cannot forge a valid signature for a payment that didn't
  // actually happen — this is what makes it safe to trust "signature
  // matches" as "payment genuinely succeeded," instead of trusting whatever
  // status the client claims.
  verifyPaymentSignature(params: {
    orderId: string;
    paymentId: string;
    signature: string;
  }): boolean {
    this.assertConfigured();
    const expected = crypto
      .createHmac('sha256', this.keySecret)
      .update(`${params.orderId}|${params.paymentId}`)
      .digest('hex');

    const expectedBuf = Buffer.from(expected, 'hex');
    const actualBuf = Buffer.from(params.signature || '', 'hex');
    if (expectedBuf.length !== actualBuf.length) return false;
    // Constant-time comparison — a naive === here would leak timing
    // information an attacker could use to guess the signature byte by
    // byte, defeating the point of verifying it at all.
    return crypto.timingSafeEqual(expectedBuf, actualBuf);
  }

  // Verifies the signature Razorpay sends on a server-to-server webhook
  // call (X-Razorpay-Signature header) against the raw request body, using
  // a separate webhook secret (configured in the Razorpay dashboard, not
  // the same as key_secret). Not wired to a route yet since no webhook
  // endpoint is registered with Razorpay until credentials/dashboard setup
  // happens, but provided so the webhook path is a drop-in addition later
  // rather than a redesign — most production Razorpay setups use the
  // webhook as a durable backstop alongside the client-side verify call,
  // in case the client's verify request never arrives (app killed, network
  // drop) after a payment genuinely succeeded.
  verifyWebhookSignature(rawBody: string, signature: string): boolean {
    const secret = process.env.RAZORPAY_WEBHOOK_SECRET || '';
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
}
