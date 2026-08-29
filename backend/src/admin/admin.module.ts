import { Module } from '@nestjs/common';
import { TypeOrmModule } from '@nestjs/typeorm';
import { AdminController } from './admin.controller';
import { AdminService } from './admin.service';
import { StoryEntity } from '../database/entities/story.entity';
import { CharacterEntity } from '../database/entities/character.entity';
import { ConversationEntity } from '../database/entities/conversation.entity';
import { MessageEntity } from '../database/entities/message.entity';
import { UserEntity } from '../database/entities/user.entity';
import { TransactionEntity } from '../database/entities/transaction.entity';
import { PopularGenreEntity } from '../database/entities/popular-genre.entity';
import { CoinPackEntity } from '../database/entities/coin-pack.entity';
import { LimitedOfferEntity } from '../database/entities/limited-offer.entity';
import { ChallengeEntity } from '../database/entities/challenge.entity';
import { ChallengeConversationEntity } from '../database/entities/challenge_conversation.entity';
import { PaymentOrderEntity } from '../database/entities/payment-order.entity';
import { OfferBannerEntity } from '../database/entities/offer-banner.entity';
import { AdminSettingEntity } from '../database/entities/admin-setting.entity';
import { SubscriptionPackEntity } from '../database/entities/subscription-pack.entity';
import { RazorpayAccountEntity } from '../database/entities/razorpay-account.entity';
import { UserSubscriptionEntity } from '../database/entities/user-subscription.entity';
import { BookEntity } from '../database/entities/book.entity';
import { ChapterEntity } from '../database/entities/chapter.entity';
import { RedisModule } from '../redis/redis.module';
import { GeminiService } from './gemini.service';
import { BillingModule } from '../billing/billing.module';

@Module({
  imports: [
    BillingModule,
    TypeOrmModule.forFeature([
      StoryEntity,
      CharacterEntity,
      ConversationEntity,
      MessageEntity,
      UserEntity,
      TransactionEntity,
      PopularGenreEntity,
      CoinPackEntity,
      LimitedOfferEntity,
      ChallengeEntity,
      ChallengeConversationEntity,
      PaymentOrderEntity,
      OfferBannerEntity,
      AdminSettingEntity,
      SubscriptionPackEntity,
      RazorpayAccountEntity,
      UserSubscriptionEntity,
      BookEntity,
      ChapterEntity,
    ]),
    RedisModule,
  ],
  controllers: [AdminController],
  providers: [AdminService, GeminiService],
})
export class AdminModule {}
