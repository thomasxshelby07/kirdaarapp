import { Module } from '@nestjs/common';
import { TypeOrmModule } from '@nestjs/typeorm';
import { ConversationEntity } from '../database/entities/conversation.entity';
import { StoryEntity } from '../database/entities/story.entity';
import { CharacterEntity } from '../database/entities/character.entity';
import { MemoryFactEntity } from '../database/entities/memory-fact.entity';
import { MessageEntity } from '../database/entities/message.entity';
import { UserEntity } from '../database/entities/user.entity';
import { TransactionEntity } from '../database/entities/transaction.entity';
import { OrchestratorService } from './orchestrator.service';
import { LlmModule } from '../llm/llm.module';
import { BillingModule } from '../billing/billing.module';

@Module({
  imports: [
    TypeOrmModule.forFeature([
      ConversationEntity,
      StoryEntity,
      CharacterEntity,
      MemoryFactEntity,
      MessageEntity,
      UserEntity,
      TransactionEntity,
    ]),
    LlmModule,
    BillingModule,
  ],
  providers: [OrchestratorService],
  exports: [OrchestratorService],
})
export class OrchestratorModule {}
