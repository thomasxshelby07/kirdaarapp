import { Entity, PrimaryGeneratedColumn, Column, ManyToOne, JoinColumn, CreateDateColumn, Index } from 'typeorm';
import { StoryEntity } from './story.entity';
import { UserEntity } from './user.entity';

// Deliberately denormalized (display_name + avatar_index stored directly on
// the comment, not re-derived from the user row on every read) for two
// reasons: (1) it's what makes the "no profile exposed" rule actually true
// at the data layer, not just the UI layer — a comment row alone can never
// be joined back into anything more revealing than a name and a stock
// avatar index; (2) it lets an admin-created comment exist with no user_id
// at all (an editorial/curated comment isn't posted "as" any real account),
// and lets a real user's comment history stay stable in wording/avatar even
// if they later change their display name.
//
// avatar_index is frozen at creation time (see CommentsService.create) —
// computed once from a hash of the user's id so the same user always gets
// the same one of the ~8 generic avatars across all their comments, then
// stored so it never silently changes underneath an already-posted comment.
@Entity('comments')
@Index('idx_comments_story_created', ['story_id', 'created_at'])
export class CommentEntity {
  @PrimaryGeneratedColumn('increment', { type: 'bigint' })
  id: string;

  @Column({ type: 'bigint' })
  story_id: string;

  @ManyToOne(() => StoryEntity, { onDelete: 'CASCADE' })
  @JoinColumn({ name: 'story_id' })
  story: StoryEntity;

  // Nullable — null for admin-authored editorial comments, which aren't
  // posted "as" any real account. ON DELETE SET NULL (not CASCADE): if the
  // commenting user later deletes their account, the comment itself stays
  // (same reasoning as coin-spend transactions surviving a story restart —
  // the comment's display_name/avatar were already frozen at post time, so
  // it doesn't actually reference anything sensitive about the now-deleted
  // account).
  @Column({ type: 'bigint', nullable: true })
  user_id: string | null;

  @ManyToOne(() => UserEntity, { onDelete: 'SET NULL', nullable: true })
  @JoinColumn({ name: 'user_id' })
  user: UserEntity | null;

  @Column({ type: 'varchar', length: 60 })
  display_name: string;

  @Column({ type: 'int', default: 0 })
  avatar_index: number;

  @Column({ type: 'text' })
  comment_text: string;

  @Column({ type: 'int', default: 0 })
  like_count: number;

  @Column({ type: 'boolean', default: false })
  is_admin_created: boolean;

  @CreateDateColumn({ type: 'timestamptz' })
  created_at: Date;
}
