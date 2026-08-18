import {
  Entity,
  PrimaryGeneratedColumn,
  Column,
  CreateDateColumn,
  ManyToOne,
  JoinColumn,
  Index,
} from 'typeorm';
import { BookEntity } from './book.entity';

@Entity('chapters')
@Index('idx_chapters_book_number', ['book_id', 'chapter_number'], { unique: true })
export class ChapterEntity {
  @PrimaryGeneratedColumn('uuid')
  id: string;

  @Column({ type: 'uuid' })
  book_id: string;

  @ManyToOne(() => BookEntity, { onDelete: 'CASCADE' })
  @JoinColumn({ name: 'book_id' })
  book: BookEntity;

  @Column({ type: 'int' })
  chapter_number: number;

  @Column({ type: 'varchar', length: 255 })
  title: string;

  @Column({ type: 'text' })
  content: string;

  @Column({ type: 'text', nullable: true })
  illustration_url?: string;

  @CreateDateColumn({ type: 'timestamptz' })
  created_at: Date;
}
