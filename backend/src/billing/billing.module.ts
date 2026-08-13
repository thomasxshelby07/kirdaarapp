import { Module } from '@nestjs/common';
import { TypeOrmModule } from '@nestjs/typeorm';
import { UserEntity } from '../database/entities/user.entity';
import { TransactionEntity } from '../database/entities/transaction.entity';
import { CoinPackEntity } from '../database/entities/coin-pack.entity';
import { LimitedOfferEntity } from '../database/entities/limited-offer.entity';
import { PaymentOrderEntity } from '../database/entities/payment-order.entity';
import { BillingService } from './billing.service';
import { BillingController } from './billing.controller';
import { RazorpayService } from './razorpay.service';

@Module({
  imports: [
    TypeOrmModule.forFeature([UserEntity, TransactionEntity, CoinPackEntity, LimitedOfferEntity, PaymentOrderEntity]),
  ],
  controllers: [BillingController],
  providers: [BillingService, RazorpayService],
  exports: [BillingService],
})
export class BillingModule {}
