import {
  Entity,
  PrimaryGeneratedColumn,
  Column,
  ManyToOne,
  JoinColumn,
  CreateDateColumn,
  Index,
} from 'typeorm';
import { StoryEntity } from './story.entity';
import { UserEntity } from './user.entity';

// display_name + avatar_index are stored directly on the comment (not
// purely re-derived from the user row on every read) so that: (1) an
// admin-created comment can exist with no user_id at all (an
// editorial/curated comment isn't posted "as" any real account) and still
// render correctly; (2) a comment from a since-deleted account (user_id set
// to null via ON DELETE SET NULL) still has something sensible to display.
//
// avatar_index is written once at creation time (see
// CommentsService.create) as a fallback value only. For reads,
// CommentsService.resolveAvatarIndex() prefers the LIVE avatar_index off the
// joined user row whenever the commenting user still exists and has picked
// a real Profile avatar — that's what keeps a comment's avatar in sync with
// Profile/Edit Profile after the user changes it, instead of freezing
// whatever was true the moment they first commented. The stored column here
// is only the fallback for admin-authored comments and orphaned rows.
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

  // Fallback only — see the class-level comment above. Real reads prefer
  // the live user.avatar_index via CommentsService.resolveAvatarIndex().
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
