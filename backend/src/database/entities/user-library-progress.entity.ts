import {
  Entity,
  Column,
  CreateDateColumn,
  UpdateDateColumn,
  ManyToOne,
  JoinColumn,
  PrimaryColumn,
} from 'typeorm';
import { UserEntity } from './user.entity';
import { BookEntity } from './book.entity';

@Entity('user_library_progress')
export class UserLibraryProgressEntity {
  @PrimaryColumn({ type: 'uuid' })
  user_id: string;

  @ManyToOne(() => UserEntity, { onDelete: 'CASCADE' })
  @JoinColumn({ name: 'user_id' })
  user: UserEntity;

  @PrimaryColumn({ type: 'uuid' })
  book_id: string;

  @ManyToOne(() => BookEntity, { onDelete: 'CASCADE' })
  @JoinColumn({ name: 'book_id' })
  book: BookEntity;

  @Column({ type: 'boolean', default: false })
  is_saved: boolean;

  @Column({ type: 'int', default: 1 })
  current_chapter: number;

  @Column({ type: 'decimal', precision: 5, scale: 2, default: 0.0 })
  scroll_position: number;

  @CreateDateColumn({ type: 'timestamptz' })
  created_at: Date;

  @UpdateDateColumn({ type: 'timestamptz' })
  last_read_at: Date;
}
