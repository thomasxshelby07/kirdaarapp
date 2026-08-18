import {
  Controller,
  Post,
  Req,
  Headers,
  HttpCode,
  Logger,
} from '@nestjs/common';
import type { Request } from 'express';
import { RazorpayService } from './razorpay.service';
import { BillingService } from './billing.service';

// Server-to-server only — Razorpay calls this directly, there's no user JWT
// on this request, which is exactly why it lives in its own unauthenticated
// controller rather than under BillingController (whose entire class is
// @UseGuards(AuthGuard('jwt'))). Trust here comes from the
// X-Razorpay-Signature header instead (see RazorpayService.verifyWebhookSignature).
//
// Register this URL in the Razorpay Dashboard → Settings → Webhooks:
//   https://<your-production-domain>/store/razorpay/webhook
// Events to subscribe to: payment.captured, payment.failed, order.paid.
// The "Secret" set there must match RAZORPAY_WEBHOOK_SECRET in the backend
// .env — it is a separate value from RAZORPAY_KEY_SECRET.
@Controller('store/razorpay')
export class RazorpayWebhookController {
  private readonly logger = new Logger(RazorpayWebhookController.name);

  constructor(
    private readonly razorpay: RazorpayService,
    private readonly billing: BillingService,
  ) {}

  @Post('webhook')
  @HttpCode(200)
  async handleWebhook(
    @Req() req: Request & { rawBody?: Buffer },
    @Headers('x-razorpay-signature') signature: string,
  ) {
    // Signature is computed over the exact raw request bytes Razorpay sent —
    // NOT the re-serialized JSON object, which can byte-for-byte differ (key
    // order, whitespace) from what was actually signed. req.rawBody is
    // populated by Nest's `rawBody: true` bootstrap option (see main.ts).
    const rawBody = req.rawBody
      ? req.rawBody.toString('utf8')
      : JSON.stringify(req.body || {});

    if (
      !signature ||
      !(await this.razorpay.verifyWebhookSignature(rawBody, signature))
    ) {
      this.logger.warn(
        'Rejected Razorpay webhook — invalid or missing signature',
      );
      // 200, not 401/400 — Razorpay retries non-2xx responses on a backoff
      // schedule, and a bad signature will never become valid on retry, so
      // acknowledging (without acting on it) avoids pointless retry noise.
      return { received: true, processed: false };
    }

    let payload: any;
    try {
      payload = JSON.parse(rawBody);
    } catch {
      return { received: true, processed: false };
    }

    const event = payload?.event;
    try {
      if (event === 'payment.captured' || event === 'order.paid') {
        const paymentEntity = payload?.payload?.payment?.entity;
        const orderId =
          paymentEntity?.order_id || payload?.payload?.order?.entity?.id;
        const paymentId = paymentEntity?.id;
        if (orderId && paymentId) {
          const result = await this.billing.handleWebhookPaymentCaptured(
            orderId,
            paymentId,
          );
          this.logger.log(
            `Webhook ${event} for order ${orderId}: ${result.reason || (result.handled ? 'handled' : 'unhandled')}`,
          );
        }
      } else if (event === 'payment.failed') {
        const orderId = payload?.payload?.payment?.entity?.order_id;
        if (orderId) {
          await this.billing.handleWebhookPaymentFailed(orderId);
          this.logger.log(`Webhook payment.failed for order ${orderId}`);
        }
      } else if (event === 'subscription.authenticated') {
        const subscriptionId = payload?.payload?.subscription?.entity?.id;
        const paymentId = payload?.payload?.payment?.entity?.id;
        if (subscriptionId && paymentId) {
          const result = await this.billing.handleWebhookSubscriptionAuthenticated(
            subscriptionId,
            paymentId,
          );
          this.logger.log(`Webhook subscription.authenticated: ${JSON.stringify(result)}`);
        }
      } else if (event === 'subscription.charged') {
        const subscriptionId = payload?.payload?.subscription?.entity?.id;
        const paymentId = payload?.payload?.payment?.entity?.id;
        const currentEnd = payload?.payload?.subscription?.entity?.current_end;
        if (subscriptionId && paymentId && currentEnd) {
          const result = await this.billing.handleWebhookSubscriptionCharged(
            subscriptionId,
            currentEnd,
            paymentId,
          );
          this.logger.log(`Webhook subscription.charged: ${JSON.stringify(result)}`);
        }
      } else if (event === 'subscription.cancelled' || event === 'subscription.halted') {
        const subscriptionId = payload?.payload?.subscription?.entity?.id;
        if (subscriptionId) {
          const result = await this.billing.handleWebhookSubscriptionCancelled(subscriptionId);
          this.logger.log(`Webhook subscription cancelled/halted: ${JSON.stringify(result)}`);
        }
      }
      // Other events (refund.*, etc.) are acknowledged but not acted on —
      // there's no refund flow in the app yet to wire them to.
    } catch (e) {
      // Never let a processing error surface as a non-2xx — that just
      // triggers Razorpay's retry storm for an event that would fail the
      // same way every time (a bug, not a transient issue). Logged here for
      // investigation instead.
      this.logger.error(
        `Error processing Razorpay webhook (${event}): ${e?.message || e}`,
      );
    }

    return { received: true, processed: true };
  }
}
