import { Injectable, BadRequestException, NotFoundException } from '@nestjs/common';
import { InjectRepository } from '@nestjs/typeorm';
import { Repository } from 'typeorm';
import { CommentEntity } from '../database/entities/comment.entity';
import { UserEntity } from '../database/entities/user.entity';
import { StoryEntity } from '../database/entities/story.entity';

// Number of predefined generic avatars a commenter can be assigned. Kept
// here (not just on the mobile side) since the backend is the one deciding
// WHICH index a given user gets — the client only ever renders whatever
// index it's told, it never re-derives one, so the two can't drift apart.
export const COMMENT_AVATAR_COUNT = 8;

const MAX_COMMENT_LENGTH = 500;

@Injectable()
export class CommentsService {
  constructor(
    @InjectRepository(CommentEntity)
    private readonly commentRepo: Repository<CommentEntity>,
    @InjectRepository(UserEntity)
    private readonly userRepo: Repository<UserEntity>,
    @InjectRepository(StoryEntity)
    private readonly storyRepo: Repository<StoryEntity>,
  ) {}

  // Stable per-user avatar assignment — same user always lands on the same
  // one of the 8 generic avatars (until they post their very first comment,
  // at which point it's frozen on that comment row forever; see
  // CommentEntity's header comment for why it's frozen rather than
  // recomputed on every read).
  private avatarIndexForUser(userId: string): number {
    let hash = 0;
    for (let i = 0; i < userId.length; i++) {
      hash = (hash * 31 + userId.charCodeAt(i)) >>> 0;
    }
    return hash % COMMENT_AVATAR_COUNT;
  }

  // Cursor-based, not offset-based — offset pagination shifts under you if
  // a new comment lands while you're scrolling (everyone after it shifts
  // down one, and you either see a duplicate or skip one). `beforeId` pins
  // to "older than the last comment I've already seen," which is stable
  // regardless of what else gets posted in between page loads. Comment ids
  // are a bigint increment, so id order and created_at order are
  // equivalent — no separate composite cursor needed.
  async list(storyId: string, beforeId?: string, limit = 20) {
    const query = this.commentRepo
      .createQueryBuilder('c')
      .where('c.story_id = :storyId', { storyId })
      .orderBy('c.id', 'DESC')
      .take(limit + 1);

    if (beforeId) {
      query.andWhere('c.id < :beforeId', { beforeId });
    }

    const [rows, total] = await Promise.all([
      query.getMany(),
      beforeId ? Promise.resolve(undefined) : this.commentRepo.count({ where: { story_id: storyId } }),
    ]);

    const hasMore = rows.length > limit;
    const comments = (hasMore ? rows.slice(0, limit) : rows).map((c) => ({
      id: c.id,
      displayName: c.display_name,
      avatarIndex: c.avatar_index,
      text: c.comment_text,
      likeCount: c.like_count,
      isAdminCreated: c.is_admin_created,
      createdAt: c.created_at,
    }));

    return { comments, hasMore, total };
  }

  async create(storyId: string, userId: string, text: string) {
    const trimmed = (text || '').trim();
    if (!trimmed) throw new BadRequestException('Comment cannot be empty');
    if (trimmed.length > MAX_COMMENT_LENGTH) {
      throw new BadRequestException(`Comment cannot exceed ${MAX_COMMENT_LENGTH} characters`);
    }

    const [story, user] = await Promise.all([
      this.storyRepo.findOne({ where: { id: storyId } }),
      this.userRepo.findOne({ where: { id: userId } }),
    ]);
    if (!story) throw new NotFoundException('Story not found');
    if (!user) throw new NotFoundException('User not found');

    const comment = this.commentRepo.create({
      story_id: storyId,
      user_id: userId,
      display_name: user.display_name || user.username,
      avatar_index: this.avatarIndexForUser(userId),
      comment_text: trimmed,
      is_admin_created: false,
    });
    const saved = await this.commentRepo.save(comment);

    return {
      id: saved.id,
      displayName: saved.display_name,
      avatarIndex: saved.avatar_index,
      text: saved.comment_text,
      likeCount: saved.like_count,
      isAdminCreated: false,
      createdAt: saved.created_at,
    };
  }

  // Fire-and-forget style "like" — no per-user like-tracking table (that
  // would need its own (user_id, comment_id) uniqueness + an extra query on
  // every comment render to know whether THIS user already liked it). MVP
  // scope: a simple counter. The mobile client debounces to one tap by
  // disabling the button locally after a tap, same as most lightweight
  // "helpful" counters — not a hardened anti-abuse system, which wasn't
  // part of what was actually asked for here.
  async like(commentId: string) {
    const comment = await this.commentRepo.findOne({ where: { id: commentId } });
    if (!comment) throw new NotFoundException('Comment not found');
    await this.commentRepo.increment({ id: commentId }, 'like_count', 1);
    return { likeCount: comment.like_count + 1 };
  }

  // ─── Admin ────────────────────────────────────────────────────────────

  async adminList(storyId?: string, search?: string, limit = 50, offset = 0) {
    const query = this.commentRepo.createQueryBuilder('c').leftJoinAndSelect('c.story', 'story');
    if (storyId) query.andWhere('c.story_id = :storyId', { storyId });
    if (search) query.andWhere('LOWER(c.comment_text) LIKE :search', { search: `%${search.toLowerCase()}%` });
    query.orderBy('c.created_at', 'DESC').take(limit).skip(offset);

    const [rows, total] = await query.getManyAndCount();
    return {
      total,
      comments: rows.map((c) => ({
        id: c.id,
        storyId: c.story_id,
        storyTitle: c.story?.title || 'Unknown',
        displayName: c.display_name,
        avatarIndex: c.avatar_index,
        text: c.comment_text,
        likeCount: c.like_count,
        isAdminCreated: c.is_admin_created,
        createdAt: c.created_at,
      })),
    };
  }

  async adminCreate(storyId: string, displayName: string, text: string, avatarIndex: number) {
    const story = await this.storyRepo.findOne({ where: { id: storyId } });
    if (!story) throw new NotFoundException('Story not found');

    const trimmedName = (displayName || '').trim();
    const trimmedText = (text || '').trim();
    if (!trimmedName) throw new BadRequestException('Display name is required');
    if (!trimmedText) throw new BadRequestException('Comment text is required');

    const comment = this.commentRepo.create({
      story_id: storyId,
      user_id: null,
      display_name: trimmedName.slice(0, 60),
      avatar_index: ((avatarIndex % COMMENT_AVATAR_COUNT) + COMMENT_AVATAR_COUNT) % COMMENT_AVATAR_COUNT,
      comment_text: trimmedText.slice(0, MAX_COMMENT_LENGTH),
      is_admin_created: true,
    });
    return this.commentRepo.save(comment);
  }

  async adminDelete(id: string) {
    const comment = await this.commentRepo.findOne({ where: { id } });
    if (!comment) throw new NotFoundException('Comment not found');
    await this.commentRepo.delete({ id });
    return { success: true };
  }
}
