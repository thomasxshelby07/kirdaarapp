import { Module } from '@nestjs/common';
import { TypeOrmModule } from '@nestjs/typeorm';
import { StoryEntity } from '../database/entities/story.entity';
import { CharacterEntity } from '../database/entities/character.entity';
import { ConversationEntity } from '../database/entities/conversation.entity';
import { PopularGenreEntity } from '../database/entities/popular-genre.entity';
import { ChallengeEntity } from '../database/entities/challenge.entity';
import { OfferBannerEntity } from '../database/entities/offer-banner.entity';
import { CatalogService } from './catalog.service';
import { CatalogController } from './catalog.controller';
import { RedisModule } from '../redis/redis.module';

@Module({
  imports: [
    TypeOrmModule.forFeature([
      StoryEntity,
      CharacterEntity,
      ConversationEntity,
      PopularGenreEntity,
      ChallengeEntity,
      OfferBannerEntity,
    ]),
    RedisModule,
  ],
  controllers: [CatalogController],
  providers: [CatalogService],
  exports: [CatalogService],
})
export class CatalogModule {}
