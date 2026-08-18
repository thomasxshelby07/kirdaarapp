import { Module } from '@nestjs/common';
import { TypeOrmModule } from '@nestjs/typeorm';
import { LibraryController } from './library.controller';
import { LibraryService } from './library.service';
import { BookEntity } from '../database/entities/book.entity';
import { ChapterEntity } from '../database/entities/chapter.entity';
import { UserLibraryProgressEntity } from '../database/entities/user-library-progress.entity';

@Module({
  imports: [
    TypeOrmModule.forFeature([
      BookEntity,
      ChapterEntity,
      UserLibraryProgressEntity,
    ]),
  ],
  controllers: [LibraryController],
  providers: [LibraryService],
  exports: [LibraryService],
})
export class LibraryModule {}
