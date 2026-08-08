import { Controller, Post, Get, Body, Query, UseGuards, Req } from '@nestjs/common';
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

  @Post('purchase')
  async purchaseCoins(
    @Req() req: any,
    @Body('pack_id') packId: string,
    @Body('offer_id') offerId: string,
  ) {
    return this.billingService.purchaseCoins(req.user.id, packId, offerId);
  }

  @Get('transactions')
  async getTransactions(@Req() req: any, @Query('type') type?: string) {
    return this.billingService.getTransactions(req.user.id, type);
  }
}
