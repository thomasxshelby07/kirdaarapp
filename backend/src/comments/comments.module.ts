import { Module } from '@nestjs/common';
import { TypeOrmModule } from '@nestjs/typeorm';
import { CommentEntity } from '../database/entities/comment.entity';
import { UserEntity } from '../database/entities/user.entity';
import { StoryEntity } from '../database/entities/story.entity';
import { CommentsController } from './comments.controller';
import { CommentsAdminController } from './comments-admin.controller';
import { CommentsService } from './comments.service';

@Module({
  imports: [TypeOrmModule.forFeature([CommentEntity, UserEntity, StoryEntity])],
  controllers: [CommentsController, CommentsAdminController],
  providers: [CommentsService],
})
export class CommentsModule {}
