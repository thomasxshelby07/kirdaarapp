import { Injectable, NotFoundException } from '@nestjs/common';
import { InjectRepository } from '@nestjs/typeorm';
import { Repository, MoreThan } from 'typeorm';
import { StoryEntity } from '../database/entities/story.entity';
import { CharacterEntity } from '../database/entities/character.entity';
import { ConversationEntity } from '../database/entities/conversation.entity';
import { MessageEntity } from '../database/entities/message.entity';
import { UserEntity } from '../database/entities/user.entity';
import { TransactionEntity } from '../database/entities/transaction.entity';
import { PopularGenreEntity } from '../database/entities/popular-genre.entity';
import { CoinPackEntity } from '../database/entities/coin-pack.entity';
import { LimitedOfferEntity } from '../database/entities/limited-offer.entity';
import { ChallengeEntity } from '../database/entities/challenge.entity';
import { ChallengeConversationEntity } from '../database/entities/challenge_conversation.entity';
import { RedisCacheService } from '../redis/redis-cache.service';

@Injectable()
export class AdminService {
  constructor(
    @InjectRepository(StoryEntity)
    private readonly storyRepo: Repository<StoryEntity>,
    @InjectRepository(CharacterEntity)
    private readonly characterRepo: Repository<CharacterEntity>,
    @InjectRepository(ConversationEntity)
    private readonly conversationRepo: Repository<ConversationEntity>,
    @InjectRepository(MessageEntity)
    private readonly messageRepo: Repository<MessageEntity>,
    @InjectRepository(UserEntity)
    private readonly userRepo: Repository<UserEntity>,
    @InjectRepository(TransactionEntity)
    private readonly transactionRepo: Repository<TransactionEntity>,
    @InjectRepository(PopularGenreEntity)
    private readonly genreRepo: Repository<PopularGenreEntity>,
    @InjectRepository(CoinPackEntity)
    private readonly coinPackRepo: Repository<CoinPackEntity>,
    @InjectRepository(LimitedOfferEntity)
    private readonly limitedOfferRepo: Repository<LimitedOfferEntity>,
    @InjectRepository(ChallengeEntity)
    private readonly challengeRepo2: Repository<ChallengeEntity>,
    @InjectRepository(ChallengeConversationEntity)
    private readonly challengeConversationRepo: Repository<ChallengeConversationEntity>,
    private readonly cache: RedisCacheService,
  ) {}

  // Every write below that can affect what CatalogService's cached reads
  // (catalog:list:*, catalog:featured, catalog:story:*, catalog:genres —
  // see catalog.service.ts) return busts the whole `catalog:` prefix rather
  // than trying to compute exactly which of those keys are affected. A
  // broad invalidation here is cheap (the cache repopulates on the very
  // next read) and correct-by-construction; a precise one would need every
  // admin mutation to know which cache keys its specific change could
  // possibly touch, which is exactly the kind of coupling that quietly
  // rots the first time someone adds a new cached query and forgets to
  // wire up its invalidation.
  private invalidateCatalogCache() {
    this.cache.invalidatePrefix('catalog:').catch(() => {});
  }

  // ─── Popular Genres CRUD ────────────────────────────────────────────────

  async listGenres() {
    return this.genreRepo.find({ order: { sort_order: 'ASC', name: 'ASC' } as any });
  }

  async createGenre(body: Partial<PopularGenreEntity>) {
    const genre = await this.genreRepo.save(this.genreRepo.create(body));
    this.invalidateCatalogCache();
    return genre;
  }

  async updateGenre(id: string, body: Partial<PopularGenreEntity>) {
    const existing = await this.genreRepo.findOne({ where: { id } });
    if (!existing) throw new NotFoundException('Genre not found');
    await this.genreRepo.update(id, body);
    this.invalidateCatalogCache();
    return this.genreRepo.findOne({ where: { id } });
  }

  async deleteGenre(id: string) {
    const existing = await this.genreRepo.findOne({ where: { id } });
    if (!existing) throw new NotFoundException('Genre not found');
    await this.genreRepo.delete(id);
    this.invalidateCatalogCache();
    return { success: true };
  }

  // Bulk reorder — receives the full ordered list of ids from a drag-drop
  // reorder in the Admin Panel and rewrites sort_order to match, in one call
  // rather than one PUT per row.
  async reorderGenres(orderedIds: string[]) {
    await Promise.all(orderedIds.map((id, index) => this.genreRepo.update(id, { sort_order: index })));
    return this.listGenres();
  }

  // ─── Coin Packs CRUD (Wallet page) ─────────────────────────────────────

  async listCoinPacks() {
    return this.coinPackRepo.find({ order: { sort_order: 'ASC' } as any });
  }

  async createCoinPack(body: Partial<CoinPackEntity>) {
    return this.coinPackRepo.save(this.coinPackRepo.create(body));
  }

  async updateCoinPack(id: string, body: Partial<CoinPackEntity>) {
    const existing = await this.coinPackRepo.findOne({ where: { id } });
    if (!existing) throw new NotFoundException('Coin pack not found');
    await this.coinPackRepo.update(id, body);
    return this.coinPackRepo.findOne({ where: { id } });
  }

  async deleteCoinPack(id: string) {
    const existing = await this.coinPackRepo.findOne({ where: { id } });
    if (!existing) throw new NotFoundException('Coin pack not found');
    await this.coinPackRepo.delete(id);
    return { success: true };
  }

  async reorderCoinPacks(orderedIds: string[]) {
    await Promise.all(orderedIds.map((id, index) => this.coinPackRepo.update(id, { sort_order: index })));
    return this.listCoinPacks();
  }

  // ─── Limited Offers CRUD (Wallet page) ─────────────────────────────────

  async listLimitedOffers() {
    return this.limitedOfferRepo.find({ order: { sort_order: 'ASC' } as any });
  }

  async createLimitedOffer(body: Partial<LimitedOfferEntity>) {
    return this.limitedOfferRepo.save(this.limitedOfferRepo.create(body));
  }

  async updateLimitedOffer(id: string, body: Partial<LimitedOfferEntity>) {
    const existing = await this.limitedOfferRepo.findOne({ where: { id } });
    if (!existing) throw new NotFoundException('Limited offer not found');
    await this.limitedOfferRepo.update(id, body);
    return this.limitedOfferRepo.findOne({ where: { id } });
  }

  async deleteLimitedOffer(id: string) {
    const existing = await this.limitedOfferRepo.findOne({ where: { id } });
    if (!existing) throw new NotFoundException('Limited offer not found');
    await this.limitedOfferRepo.delete(id);
    return { success: true };
  }

  async reorderLimitedOffers(orderedIds: string[]) {
    await Promise.all(orderedIds.map((id, index) => this.limitedOfferRepo.update(id, { sort_order: index })));
    return this.listLimitedOffers();
  }

  // ─── Stats ────────────────────────────────────────────────────────────────

  async getStats() {
    const totalStories = await this.storyRepo.count();
    const totalUsers = await this.userRepo.count();
    const totalConversations = await this.conversationRepo.count();
    const totalMessages = await this.messageRepo.count();

    // Active users in last 7 days
    const sevenDaysAgo = new Date();
    sevenDaysAgo.setDate(sevenDaysAgo.getDate() - 7);
    const activeUsers = await this.userRepo.count({
      where: { last_active: MoreThan(sevenDaysAgo) },
    });

    // New users in last 30 days
    const thirtyDaysAgo = new Date();
    thirtyDaysAgo.setDate(thirtyDaysAgo.getDate() - 30);
    const newUsers = await this.userRepo.count({
      where: { created_at: MoreThan(thirtyDaysAgo) } as any,
    });

    // Average messages per conversation
    const avgMessages =
      totalConversations > 0 ? Math.round(totalMessages / totalConversations) : 0;

    // Total coins spent
    const coinsSpentResult = await this.transactionRepo
      .createQueryBuilder('t')
      .select('SUM(ABS(t.amount))', 'total')
      .where('t.type = :type', { type: 'spend' })
      .getRawOne();
    const totalCoinsSpent = parseInt(coinsSpentResult?.total || '0', 10);

    return {
      totalStories,
      totalUsers,
      totalConversations,
      totalMessages,
      activeUsers,
      newUsers,
      avgMessagesPerConversation: avgMessages,
      totalCoinsSpent,
    };
  }

  // ─── User Management ──────────────────────────────────────────────────────

  async listUsers(params: {
    search?: string;
    sort?: string;
    order?: 'ASC' | 'DESC';
    page?: number;
    limit?: number;
    status?: string;
  }) {
    const { search, sort = 'created_at', order = 'DESC', page = 1, limit = 20, status } = params;

    const qb = this.userRepo.createQueryBuilder('u');

    if (search) {
      qb.where('(u.username ILIKE :s OR u.display_name ILIKE :s OR u.email ILIKE :s)', {
        s: `%${search}%`,
      });
    }

    if (status) {
      qb.andWhere('u.status = :status', { status });
    }

    const allowedSorts = ['created_at', 'last_active', 'username', 'coin_balance'];
    const sortCol = allowedSorts.includes(sort) ? sort : 'created_at';
    qb.orderBy(`u.${sortCol}`, order === 'ASC' ? 'ASC' : 'DESC');

    const total = await qb.getCount();
    qb.skip((page - 1) * limit).take(limit);
    const users = await qb.getMany();

    // Attach conversation count per user
    const enriched = await Promise.all(
      users.map(async (user) => {
        const conversationCount = await this.conversationRepo.count({
          where: { user_id: user.id },
        });
        const { password_hash, ...safeUser } = user as any;
        return { ...safeUser, conversationCount };
      }),
    );

    return {
      data: enriched,
      total,
      page,
      limit,
      totalPages: Math.ceil(total / limit),
    };
  }

  async getUserDetail(id: string) {
    const user = await this.userRepo.findOne({ where: { id } });
    if (!user) throw new NotFoundException('User not found');

    const conversations = await this.conversationRepo.find({
      where: { user_id: id },
      order: { last_active: 'DESC' },
      take: 10,
    });

    // The join-based count below is the real implementation. There used to
    // be a leftover `messageRepo.count({ where: { conversation_id: undefined } })`
    // here from an earlier draft — TypeORM throws on an explicit `undefined`
    // in a where clause rather than treating it as "no filter," so this was
    // crashing every single "View user" request in the Admin Panel before
    // the correct query below ever ran.
    const msgCountResult = await this.messageRepo
      .createQueryBuilder('m')
      .innerJoin(ConversationEntity, 'c', 'c.id = m.conversation_id')
      .where('c.user_id = :uid', { uid: id })
      .getCount();

    const recentTransactions = await this.transactionRepo.find({
      where: { user_id: id },
      order: { created_at: 'DESC' },
      take: 10,
    });

    const { password_hash, ...safeUser } = user as any;
    return {
      ...safeUser,
      conversations,
      totalMessages: msgCountResult,
      recentTransactions,
    };
  }

  async updateUserStatus(id: string, status: 'active' | 'suspended') {
    const user = await this.userRepo.findOne({ where: { id } });
    if (!user) throw new NotFoundException('User not found');

    user.status = status;
    await this.userRepo.save(user);
    return { success: true, id, status };
  }

  // ─── Analytics ────────────────────────────────────────────────────────────

  async getAnalytics() {
    // Daily message volume for last 30 days
    const dailyMessages = await this.messageRepo
      .createQueryBuilder('m')
      .select("DATE_TRUNC('day', m.created_at)", 'day')
      .addSelect('COUNT(*)', 'count')
      .where("m.created_at > NOW() - INTERVAL '30 days'")
      .groupBy("DATE_TRUNC('day', m.created_at)")
      .orderBy('day', 'ASC')
      .getRawMany();

    // Per-story engagement — every story (not just a top-5 sample), with the
    // full metric set an admin actually asked for: how many times it's been
    // opened at all (sessions), how many of those were a real play (player
    // sent a message), how many distinct people that is, how many are still
    // active in the last week, total message volume, and how many finished
    // it. One grouped query across all conversations rather than looping a
    // per-story query — same numbers getContentStats() computes for a
    // single story's edit-modal stat bar, just batched for every story at
    // once here.
    const storyRows = await this.conversationRepo
      .createQueryBuilder('c')
      .select('c.story_id', 'story_id')
      .addSelect('COUNT(*)', 'total_chat_sessions')
      .addSelect("COUNT(*) FILTER (WHERE c.player_engaged = true)", 'total_plays')
      .addSelect('COUNT(DISTINCT c.user_id)', 'total_users')
      .addSelect(
        "COUNT(DISTINCT c.user_id) FILTER (WHERE c.last_active > NOW() - INTERVAL '7 days')",
        'active_users',
      )
      .addSelect('COALESCE(SUM(c.message_count), 0)', 'total_messages')
      .addSelect("COUNT(*) FILTER (WHERE c.is_completed = true)", 'completions')
      .groupBy('c.story_id')
      .getRawMany();

    const allStories = await this.storyRepo.find({ where: { is_challenge: false } });
    const storyStatsById = new Map(storyRows.map((r) => [r.story_id, r]));
    const storiesEngagement = allStories
      .map((story) => {
        const r = storyStatsById.get(story.id);
        return {
          storyId: story.id,
          title: story.title,
          totalChatSessions: parseInt(r?.total_chat_sessions || '0', 10),
          totalPlays: parseInt(r?.total_plays || '0', 10),
          totalUsers: parseInt(r?.total_users || '0', 10),
          activeUsers: parseInt(r?.active_users || '0', 10),
          totalMessages: parseInt(r?.total_messages || '0', 10),
          completions: parseInt(r?.completions || '0', 10),
        };
      })
      .sort((a, b) => b.totalPlays - a.totalPlays);

    // Per-challenge engagement — same idea, reading from
    // challenge_conversations (Challenge Mode's own table, independent from
    // the story-oriented `conversations` table above) so Average Score is
    // available alongside the same attempt/player/message/completion shape.
    const challengeRows = await this.challengeConversationRepo
      .createQueryBuilder('c')
      .select('c.challenge_id', 'challenge_id')
      .addSelect('COUNT(*)', 'total_attempts')
      .addSelect('COUNT(DISTINCT c.user_id)', 'total_players')
      .addSelect('COALESCE(SUM(c.message_count), 0)', 'total_messages')
      .addSelect("COUNT(*) FILTER (WHERE c.is_completed = true)", 'completions')
      .addSelect("COUNT(*) FILTER (WHERE c.result = 'win')", 'wins')
      .addSelect('COALESCE(AVG(c.score), 0)', 'avg_score')
      .groupBy('c.challenge_id')
      .getRawMany();

    const allChallenges = await this.challengeRepo2.find();
    const challengeStatsById = new Map(challengeRows.map((r) => [r.challenge_id, r]));
    const challengesEngagement = allChallenges
      .map((challenge) => {
        const r = challengeStatsById.get(challenge.id);
        return {
          challengeId: challenge.id,
          title: challenge.title,
          totalAttempts: parseInt(r?.total_attempts || '0', 10),
          totalPlayers: parseInt(r?.total_players || '0', 10),
          totalMessages: parseInt(r?.total_messages || '0', 10),
          completions: parseInt(r?.completions || '0', 10),
          wins: parseInt(r?.wins || '0', 10),
          averageScore: Math.round(parseFloat(r?.avg_score || '0') * 10) / 10,
        };
      })
      .sort((a, b) => b.totalAttempts - a.totalAttempts);

    // User growth: new signups per day last 30 days
    const userGrowth = await this.userRepo
      .createQueryBuilder('u')
      .select("DATE_TRUNC('day', u.created_at)", 'day')
      .addSelect('COUNT(*)', 'count')
      .where("u.created_at > NOW() - INTERVAL '30 days'")
      .groupBy("DATE_TRUNC('day', u.created_at)")
      .orderBy('day', 'ASC')
      .getRawMany();

    // Coin economy: total spent vs earned per day
    const coinActivity = await this.transactionRepo
      .createQueryBuilder('t')
      .select("DATE_TRUNC('day', t.created_at)", 'day')
      .addSelect('t.type', 'type')
      .addSelect('SUM(ABS(t.amount))', 'amount')
      .where("t.created_at > NOW() - INTERVAL '30 days'")
      .groupBy("DATE_TRUNC('day', t.created_at), t.type")
      .orderBy('day', 'ASC')
      .getRawMany();

    return {
      dailyMessages,
      storiesEngagement,
      challengesEngagement,
      userGrowth,
      coinActivity,
    };
  }

  // ─── Stories ─────────────────────────────────────────────────────────────

  async listStories() {
    const stories = await this.storyRepo.find({ order: { created_at: 'DESC' } });
    return Promise.all(
      stories.map(async (story) => {
        const characters = await this.characterRepo.find({ where: { story_id: story.id } });
        return { ...story, characters };
      }),
    );
  }

  async getStory(id: string) {
    const story = await this.storyRepo.findOne({ where: { id } });
    if (!story) throw new NotFoundException('Story not found');

    const characters = await this.characterRepo.find({ where: { story_id: id } });
    return { ...story, characters };
  }

  async createStory(data: Partial<StoryEntity>) {
    const story = this.storyRepo.create({
      ...data,
      gallery_image_urls: data.gallery_image_urls || [],
      story_rules: data.story_rules || [],
      genres: data.genres || [],
    });
    const saved = await this.storyRepo.save(story);
    this.invalidateCatalogCache();
    return saved;
  }

  async updateStory(id: string, data: Partial<StoryEntity>) {
    const story = await this.storyRepo.findOne({ where: { id } });
    if (!story) throw new NotFoundException('Story not found');

    Object.assign(story, data);
    const saved = await this.storyRepo.save(story);
    this.invalidateCatalogCache();
    return saved;
  }

  async deleteStory(id: string) {
    const story = await this.storyRepo.findOne({ where: { id } });
    if (!story) throw new NotFoundException('Story not found');
    this.invalidateCatalogCache();

    await this.storyRepo.remove(story);
    return { success: true, message: `Story "${story.title}" deleted` };
  }

  // Per-item engagement stats — shared by both Stories and Challenges since
  // Challenge Mode content is just a StoryEntity row with is_challenge=true,
  // and every conversation (story or challenge) lives in the same
  // `conversations` table keyed by story_id. The Admin Panel labels these
  // "Total Plays/Total Users" for Stories and "Total Attempts/Total
  // Players" for Challenges — same numbers, different words for the
  // audience reading them.
  async getContentStats(id: string) {
    const story = await this.storyRepo.findOne({ where: { id } });
    if (!story) throw new NotFoundException('Story not found');

    const raw = await this.conversationRepo
      .createQueryBuilder('c')
      .select('COUNT(*)', 'total_plays')
      .addSelect('COUNT(DISTINCT c.user_id)', 'total_users')
      .addSelect('COALESCE(SUM(c.message_count), 0)', 'total_messages')
      .addSelect("COUNT(*) FILTER (WHERE c.player_engaged = true)", 'engaged_plays')
      .addSelect("COUNT(*) FILTER (WHERE c.is_completed = true)", 'completions')
      .addSelect("COUNT(*) FILTER (WHERE c.result = 'win')", 'wins')
      .addSelect("COUNT(*) FILTER (WHERE c.result = 'lose')", 'losses')
      // Active Users — distinct players who sent a message on this story in
      // the last 7 days, not just "ever played it once." "Total Users"
      // above answers "how many people have ever tried this," this answers
      // "is anyone still actually playing it right now."
      .addSelect(
        "COUNT(DISTINCT c.user_id) FILTER (WHERE c.last_active > NOW() - INTERVAL '7 days')",
        'active_users',
      )
      .where('c.story_id = :id', { id })
      .getRawOne();

    return {
      // Total Chat Sessions — every conversation row, including ones a
      // player opened but never actually sent a message in. Kept distinct
      // from Total Plays (below) so a story that gets opened a lot but
      // abandoned immediately doesn't read as more "played" than it is.
      totalChatSessions: parseInt(raw?.total_plays || '0', 10),
      totalPlays: parseInt(raw?.engaged_plays || '0', 10),
      totalUsers: parseInt(raw?.total_users || '0', 10),
      activeUsers: parseInt(raw?.active_users || '0', 10),
      totalMessages: parseInt(raw?.total_messages || '0', 10),
      engagedPlays: parseInt(raw?.engaged_plays || '0', 10),
      completions: parseInt(raw?.completions || '0', 10),
      wins: parseInt(raw?.wins || '0', 10),
      losses: parseInt(raw?.losses || '0', 10),
    };
  }

  // ─── Challenges CRUD ──────────────────────────────────────────────────────

  async listChallenges() {
    const challenges = await this.storyRepo.find({
      where: { is_challenge: true },
      order: { created_at: 'DESC' },
    });
    return Promise.all(
      challenges.map(async (story) => {
        const characters = await this.characterRepo.find({ where: { story_id: story.id } });
        return { ...story, characters };
      }),
    );
  }

  async getChallenge(id: string) {
    const story = await this.storyRepo.findOne({ where: { id, is_challenge: true } });
    if (!story) throw new NotFoundException('Challenge not found');
    const characters = await this.characterRepo.find({ where: { story_id: id } });
    return { ...story, characters };
  }

  async createChallenge(data: Partial<StoryEntity>) {
    const challenge = this.storyRepo.create({
      ...data,
      content_type: 'challenge',
      is_challenge: true,
      gallery_image_urls: data.gallery_image_urls || [],
      story_rules: data.story_rules || [],
      genres: data.genres || [],
      max_messages: data.max_messages ?? 10,
      win_threshold: data.win_threshold ?? 5,
      lose_threshold: data.lose_threshold ?? -3,
      progress_metric_label: data.progress_metric_label || 'Points',
    });
    return this.storyRepo.save(challenge);
  }

  async updateChallenge(id: string, data: Partial<StoryEntity>) {
    const challenge = await this.storyRepo.findOne({ where: { id, is_challenge: true } });
    if (!challenge) throw new NotFoundException('Challenge not found');
    // Ensure is_challenge always stays true
    Object.assign(challenge, { ...data, is_challenge: true, content_type: 'challenge' });
    return this.storyRepo.save(challenge);
  }

  async deleteChallenge(id: string) {
    const challenge = await this.storyRepo.findOne({ where: { id, is_challenge: true } });
    if (!challenge) throw new NotFoundException('Challenge not found');
    await this.storyRepo.remove(challenge);
    return { success: true, message: `Challenge "${challenge.title}" deleted` };
  }

  // ─── Characters ───────────────────────────────────────────────────────────

  async listCharacters(storyId: string) {
    return this.characterRepo.find({ where: { story_id: storyId } });
  }

  async createCharacter(storyId: string, data: Partial<CharacterEntity>) {
    const story = await this.storyRepo.findOne({ where: { id: storyId } });
    if (!story) throw new NotFoundException('Story not found');

    const character = this.characterRepo.create({
      ...data,
      story_id: storyId,
      personality_traits: data.personality_traits || [],
      hard_rules: data.hard_rules || [],
      character_goals: data.character_goals || [],
      character_memories: data.character_memories || [],
    });
    return this.characterRepo.save(character);
  }

  async updateCharacter(id: string, data: Partial<CharacterEntity>) {
    const character = await this.characterRepo.findOne({ where: { id } });
    if (!character) throw new NotFoundException('Character not found');

    Object.assign(character, data);
    return this.characterRepo.save(character);
  }

  async deleteCharacter(id: string) {
    const character = await this.characterRepo.findOne({ where: { id } });
    if (!character) throw new NotFoundException('Character not found');

    await this.characterRepo.remove(character);
    return { success: true, message: `Character "${character.name}" deleted` };
  }
}
