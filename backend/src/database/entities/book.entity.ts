import {
  Entity,
  PrimaryGeneratedColumn,
  Column,
  CreateDateColumn,
  UpdateDateColumn,
} from 'typeorm';

@Entity('books')
export class BookEntity {
  @PrimaryGeneratedColumn('uuid')
  id: string;

  @Column({ type: 'varchar', length: 255 })
  title: string;

  @Column({ type: 'varchar', length: 100, default: 'AI Generated' })
  author: string;

  @Column({ type: 'text' })
  synopsis: string;

  @Column({ type: 'text', array: true, default: '{}' })
  genres: string[];

  @Column({ type: 'text', nullable: true })
  cover_url?: string;

  @Column({ type: 'text', nullable: true })
  background_url?: string;

  @Column({ type: 'text', nullable: true })
  square_url?: string;

  @Column({ type: 'int', default: 0 })
  views: number;

  @Column({ type: 'decimal', precision: 3, scale: 2, default: 5.0 })
  rating: number;

  @Column({ type: 'boolean', default: false })
  is_featured: boolean;

  @CreateDateColumn({ type: 'timestamptz' })
  created_at: Date;

  @UpdateDateColumn({ type: 'timestamptz' })
  updated_at: Date;
}
