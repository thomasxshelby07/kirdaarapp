import { Module } from '@nestjs/common';
import { TypeOrmModule } from '@nestjs/typeorm';
import { UserEntity } from '../database/entities/user.entity';
import { TransactionEntity } from '../database/entities/transaction.entity';
import { CoinPackEntity } from '../database/entities/coin-pack.entity';
import { LimitedOfferEntity } from '../database/entities/limited-offer.entity';
import { PaymentOrderEntity } from '../database/entities/payment-order.entity';
import { UserSubscriptionEntity } from '../database/entities/user-subscription.entity';
import { AdminSettingEntity } from '../database/entities/admin-setting.entity';
import { SubscriptionPackEntity } from '../database/entities/subscription-pack.entity';
import { RazorpayAccountEntity } from '../database/entities/razorpay-account.entity';
import { BillingService } from './billing.service';
import { BillingController } from './billing.controller';
import { RazorpayWebhookController } from './razorpay-webhook.controller';
import { RazorpayService } from './razorpay.service';

@Module({
  imports: [
    TypeOrmModule.forFeature([
      UserEntity,
      TransactionEntity,
      CoinPackEntity,
      LimitedOfferEntity,
      PaymentOrderEntity,
      UserSubscriptionEntity,
      AdminSettingEntity,
      SubscriptionPackEntity,
      RazorpayAccountEntity,
    ]),
  ],
  controllers: [BillingController, RazorpayWebhookController],
  providers: [BillingService, RazorpayService],
  exports: [BillingService, RazorpayService],
})
export class BillingModule {}
