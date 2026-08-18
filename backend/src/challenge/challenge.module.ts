import { Module } from '@nestjs/common';
import { TypeOrmModule } from '@nestjs/typeorm';
import { JwtModule } from '@nestjs/jwt';
import { ChallengeEntity } from '../database/entities/challenge.entity';
import { ChallengeConversationEntity } from '../database/entities/challenge_conversation.entity';
import { ChallengeMessageEntity } from '../database/entities/challenge_message.entity';
import { UserEntity } from '../database/entities/user.entity';
import { TransactionEntity } from '../database/entities/transaction.entity';
import { LlmModule } from '../llm/llm.module';
import { ChallengeEngineService } from './challenge-engine.service';
import { ChallengeGateway } from './challenge.gateway';
import { ChallengeController } from './challenge.controller';
import { ChallengeAdminService } from './challenge-admin.service';
import { ChallengeAdminController } from './challenge-admin.controller';
import { BillingModule } from '../billing/billing.module';

// Fully self-contained module — its own entities, its own engine, its own
// gateway namespace, its own controllers. Nothing here imports from
// OrchestratorModule, ChatModule, or CatalogModule, and nothing in those
// modules imports from this one.
@Module({
  imports: [
    TypeOrmModule.forFeature([
      ChallengeEntity,
      ChallengeConversationEntity,
      ChallengeMessageEntity,
      UserEntity,
      TransactionEntity,
    ]),
    JwtModule.register({}),
    LlmModule,
    BillingModule,
  ],
  controllers: [ChallengeController, ChallengeAdminController],
  providers: [ChallengeEngineService, ChallengeGateway, ChallengeAdminService],
  exports: [ChallengeEngineService],
})
export class ChallengeModule {}
