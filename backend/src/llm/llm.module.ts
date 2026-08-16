import { Module } from '@nestjs/common';
import { TypeOrmModule } from '@nestjs/typeorm';
import { LlmClientService } from './llm-client.service';
import { AdminSettingEntity } from '../database/entities/admin-setting.entity';

@Module({
  imports: [TypeOrmModule.forFeature([AdminSettingEntity])],
  providers: [LlmClientService],
  exports: [LlmClientService],
})
export class LlmModule {}

