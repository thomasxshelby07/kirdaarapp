import { Controller, Get, Param, Query, Req, UseGuards } from '@nestjs/common';
import { AuthGuard } from '@nestjs/passport';
import { InjectRepository } from '@nestjs/typeorm';
import { Repository } from 'typeorm';
import { ChallengeEntity } from '../database/entities/challenge.entity';
import { ChallengeConversationEntity } from '../database/entities/challenge_conversation.entity';

// Public/player-facing Challenge routes — deliberately separate from
// CatalogController (which only ever serves Story-mode `stories` rows).
@Controller('challenges')
export class ChallengeController {
  constructor(
    @InjectRepository(ChallengeEntity)
    private readonly challengeRepo: Repository<ChallengeEntity>,
    @InjectRepository(ChallengeConversationEntity)
    private readonly conversationRepo: Repository<ChallengeConversationEntity>,
  ) {}

  private mapCard(c: ChallengeEntity) {
    return {
      id: c.id,
      title: c.title,
      genres: c.genres,
      cover_url: c.cover_url,
      // Card Image (Vertical) is what every challenge card should render —
      // falls back to the legacy cover_url for challenges an admin hasn't
      // re-uploaded yet.
      card_image_vertical_url: c.card_image_vertical_url || c.cover_url,
      square_image_url: c.square_image_url,
      about: c.about,
      objective: c.objective,
      objective_category: c.objective_category,
      cost_per_message: c.cost_per_message,
      max_messages: c.max_messages,
      win_score: c.win_score,
      lose_score: c.lose_score,
      progress_metric_label: c.progress_metric_label,
      character_name: c.character_name,
      character_avatar_url: c.character_avatar_url,
      play_count: c.play_count,
      chat_background_image_url: c.chat_background_image_url,
      turn_timer_seconds: c.turn_timer_seconds,
      is_featured: c.is_featured,
      updated_at: c.updated_at,
    };
  }

  @Get()
  async listChallenges() {
    const challenges = await this.challengeRepo.find({
      where: { is_active: true },
      order: { created_at: 'DESC' },
    });
    return challenges.map((c) => this.mapCard(c));
  }

  // Powers the Home page's "Challenges" row (For You tab, 4 cards) — boosts
  // admin-flagged challenges to the front, same is_featured/featured_order
  // pattern as StoryEntity, but never returns an empty list before any
  // curation has happened: falls back to most-played.
  @Get('featured')
  async getFeaturedChallenges(@Query('limit') limit?: string) {
    const take = limit
      ? Math.max(1, Math.min(20, parseInt(limit, 10) || 4))
      : 4;
    const challenges = await this.challengeRepo
      .createQueryBuilder('c')
      .where('c.is_active = true')
      .orderBy('c.is_featured', 'DESC')
      .addOrderBy('c.featured_order', 'ASC', 'NULLS LAST')
      .addOrderBy('c.play_count', 'DESC')
      .take(take)
      .getMany();
    return challenges.map((c) => this.mapCard(c));
  }

  // In-progress state for the current user, so the catalog card can show
  // ACCEPT vs CONTINUE + the running score/messages-left line, same as
  // your reference screenshots.
  @Get('active')
  @UseGuards(AuthGuard('jwt'))
  async getActiveChallenges(@Req() req: any) {
    const rows = await this.conversationRepo.find({
      where: { user_id: req.user.id },
      relations: { challenge: true },
      order: { last_active: 'DESC' },
    });
    return rows.map((r) => ({
      challenge_id: r.challenge_id,
      challenge_conversation_id: r.id,
      title: r.challenge?.title,
      cover_url: r.challenge?.cover_url,
      score: r.score,
      messages_remaining: r.messages_remaining,
      is_completed: r.is_completed,
      result: r.result,
    }));
  }

  @Get(':id')
  async getChallengeDetail(@Param('id') id: string) {
    return this.challengeRepo.findOne({ where: { id } });
  }
}
