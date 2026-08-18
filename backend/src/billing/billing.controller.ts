import {
  Controller,
  Post,
  Get,
  Body,
  Query,
  UseGuards,
  Req,
} from '@nestjs/common';
import { AuthGuard } from '@nestjs/passport';
import { BillingService } from './billing.service';

@Controller('store')
@UseGuards(AuthGuard('jwt'))
export class BillingController {
  constructor(private readonly billingService: BillingService) {}

  @Get('packs')
  async getCoinPacks() {
    return this.billingService.getCoinPacks();
  }

  @Get('offers')
  async getLimitedOffers() {
    return this.billingService.getLimitedOffers();
  }

  // ── Razorpay: create order, then verify + credit ────────────────────────
  // The old single-call POST /store/purchase (credited coins immediately,
  // no payment involved) has been removed — it was a direct hole a client
  // could hit to grant itself free coins. Every purchase now has to go
  // through create -> (pay via Razorpay Checkout) -> verify.

  @Post('razorpay/order')
  async createRazorpayOrder(
    @Req() req: any,
    @Body('pack_id') packId: string,
    @Body('offer_id') offerId: string,
  ) {
    return this.billingService.createRazorpayOrder(
      req.user.id,
      packId,
      offerId,
    );
  }

  @Post('razorpay/verify')
  async verifyRazorpayPayment(
    @Req() req: any,
    @Body('razorpay_order_id') razorpayOrderId: string,
    @Body('razorpay_payment_id') razorpayPaymentId: string,
    @Body('razorpay_signature') razorpaySignature: string,
  ) {
    return this.billingService.verifyAndCreditPayment(req.user.id, {
      razorpay_order_id: razorpayOrderId,
      razorpay_payment_id: razorpayPaymentId,
      razorpay_signature: razorpaySignature,
    });
  }

  @Get('subscription/packs')
  async getSubscriptionPacks() {
    return this.billingService.getActiveSubscriptionPacks();
  }

  @Post('razorpay/subscription/create')
  async createSubscription(
    @Req() req: any,
    @Body('pack_id') packId: string,
  ) {
    return this.billingService.createRazorpaySubscription(req.user.id, packId);
  }

  @Post('razorpay/subscription/verify')
  async verifySubscription(
    @Req() req: any,
    @Body('razorpay_subscription_id') razorpaySubscriptionId: string,
    @Body('razorpay_payment_id') razorpayPaymentId: string,
    @Body('razorpay_signature') razorpaySignature: string,
  ) {
    return this.billingService.verifyAndActivateSubscription(req.user.id, {
      razorpay_subscription_id: razorpaySubscriptionId,
      razorpay_payment_id: razorpayPaymentId,
      razorpay_signature: razorpaySignature,
    });
  }

  @Post('razorpay/failed')
  async markRazorpayFailed(
    @Req() req: any,
    @Body('razorpay_order_id') razorpayOrderId: string,
  ) {
    return this.billingService.markPaymentFailed(req.user.id, razorpayOrderId);
  }

  @Get('transactions')
  async getTransactions(@Req() req: any, @Query('type') type?: string) {
    return this.billingService.getTransactions(req.user.id, type);
  }
}
