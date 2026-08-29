import {
  Injectable,
  NotFoundException,
  BadRequestException,
} from '@nestjs/common';
import { InjectRepository } from '@nestjs/typeorm';
import { Repository, MoreThan, In } from 'typeorm';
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
import { PaymentOrderEntity } from '../database/entities/payment-order.entity';
import { OfferBannerEntity } from '../database/entities/offer-banner.entity';
import { AdminSettingEntity } from '../database/entities/admin-setting.entity';
import { SubscriptionPackEntity } from '../database/entities/subscription-pack.entity';
import { RazorpayAccountEntity } from '../database/entities/razorpay-account.entity';
import { UserSubscriptionEntity } from '../database/entities/user-subscription.entity';
import { BookEntity } from '../database/entities/book.entity';
import { ChapterEntity } from '../database/entities/chapter.entity';
import { normalizeChapterParagraphs } from './gemini.service';
import { RedisCacheService } from '../redis/redis-cache.service';
import { RazorpayService } from '../billing/razorpay.service';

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
    @InjectRepository(PaymentOrderEntity)
    private readonly paymentOrderRepo: Repository<PaymentOrderEntity>,
    @InjectRepository(OfferBannerEntity)
    private readonly offerBannerRepo: Repository<OfferBannerEntity>,
    @InjectRepository(AdminSettingEntity)
    private readonly settingsRepo: Repository<AdminSettingEntity>,
    @InjectRepository(SubscriptionPackEntity)
    private readonly subscriptionPackRepo: Repository<SubscriptionPackEntity>,
    @InjectRepository(RazorpayAccountEntity)
    private readonly razorpayAccountRepo: Repository<RazorpayAccountEntity>,
    @InjectRepository(UserSubscriptionEntity)
    private readonly userSubscriptionRepo: Repository<UserSubscriptionEntity>,
    @InjectRepository(BookEntity)
    private readonly bookRepo: Repository<BookEntity>,
    @InjectRepository(ChapterEntity)
    private readonly chapterRepo: Repository<ChapterEntity>,
    private readonly cache: RedisCacheService,
    private readonly razorpay: RazorpayService,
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
    return this.genreRepo.find({
      order: { sort_order: 'ASC', name: 'ASC' } as any,
    });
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
    await Promise.all(
      orderedIds.map((id, index) =>
        this.genreRepo.update(id, { sort_order: index }),
      ),
    );
    return this.listGenres();
  }

  // ─── Home Offer Banner (single-row config) ─────────────────────────────
  // Always exactly one row — the Admin Panel edits "the banner" as a form,
  // not a list. getOfferBannerAdmin() lazily creates the (disabled-by-
  // default) row the first time it's requested, so there's no separate
  // migration/seed step needed after this feature ships.

  async getOfferBannerAdmin() {
    let banner = await this.offerBannerRepo.findOne({
      where: {},
      order: { id: 'ASC' } as any,
    });
    if (!banner) {
      banner = await this.offerBannerRepo.save(
        this.offerBannerRepo.create({
          enabled: false,
          title: '',
          cta_label: '',
          cta_type: 'none',
        }),
      );
    }
    return banner;
  }

  async updateOfferBanner(body: Partial<OfferBannerEntity>) {
    const existing = await this.getOfferBannerAdmin();
    await this.offerBannerRepo.update(existing.id, body);
    this.invalidateCatalogCache();
    return this.offerBannerRepo.findOne({ where: { id: existing.id } });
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
    await Promise.all(
      orderedIds.map((id, index) =>
        this.coinPackRepo.update(id, { sort_order: index }),
      ),
    );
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
    await Promise.all(
      orderedIds.map((id, index) =>
        this.limitedOfferRepo.update(id, { sort_order: index }),
      ),
    );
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
      where: { created_at: MoreThan(thirtyDaysAgo) },
    });

    // Average messages per conversation
    const avgMessages =
      totalConversations > 0
        ? Math.round(totalMessages / totalConversations)
        : 0;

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
    const {
      search,
      sort = 'created_at',
      order = 'DESC',
      page = 1,
      limit = 20,
      status,
    } = params;

    const qb = this.userRepo.createQueryBuilder('u');

    if (search) {
      qb.where(
        '(u.username ILIKE :s OR u.display_name ILIKE :s OR u.email ILIKE :s)',
        {
          s: `%${search}%`,
        },
      );
    }

    if (status) {
      qb.andWhere('u.status = :status', { status });
    }

    const allowedSorts = [
      'created_at',
      'last_active',
      'username',
      'coin_balance',
    ];
    const sortCol = allowedSorts.includes(sort) ? sort : 'created_at';
    qb.orderBy(`u.${sortCol}`, order === 'ASC' ? 'ASC' : 'DESC');

    const total = await qb.getCount();
    qb.skip((page - 1) * limit).take(limit);
    const users = await qb.getMany();

    // Conversation counts for the whole page in ONE grouped query instead of
    // one COUNT per user — the previous version ran up to `limit` (default
    // 20) separate queries per page load, which is exactly the kind of N+1
    // the admin panel's "slow to load" reports were pointing at. Same result,
    // one round trip regardless of page size.
    const ids = users.map((u) => u.id);
    const countRows = ids.length
      ? await this.conversationRepo
          .createQueryBuilder('c')
          .select('c.user_id', 'user_id')
          .addSelect('COUNT(*)', 'count')
          .where('c.user_id IN (:...ids)', { ids })
          .groupBy('c.user_id')
          .getRawMany()
      : [];
    const countByUser = new Map(
      countRows.map((r) => [String(r.user_id), parseInt(r.count, 10)]),
    );

    const enriched = users.map((user) => {
      const { password_hash, ...safeUser } = user as any;
      return {
        ...safeUser,
        conversationCount: countByUser.get(String(user.id)) || 0,
      };
    });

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

    // Every Razorpay subscription mandate this user has ever gone through
    // (created/authenticated/active/cancelled/expired) — gives the admin
    // real history, not just the single "current" snapshot on the user row.
    const subscriptionHistory = await this.userSubscriptionRepo.find({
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
      subscriptionSummary: this.computeSubscriptionSummary(user),
      subscriptionHistory,
    };
  }

  // Same "used" figure BillingService.checkAndResetDailyLimit would produce
  // for this user right now — daily_messages_sent only actually resets to 0
  // the next time the user sends a message, so a straight read of the
  // column can show yesterday's count to an admin checking first thing in
  // the morning. This mirrors that reset logic for display purposes only
  // (it never writes to the DB) so what the admin sees always matches what
  // the user would see on their own Wallet screen.
  private computeSubscriptionSummary(user: UserEntity) {
    const getISTDateString = (date: Date) =>
      date.toLocaleDateString('en-US', { timeZone: 'Asia/Kolkata' });
    const now = new Date();
    const sameIstDay =
      !!user.last_message_reset_at &&
      getISTDateString(user.last_message_reset_at) === getISTDateString(now);
    const messagesUsedToday = sameIstDay ? user.daily_messages_sent : 0;
    const limit = user.subscription_limit || 0;
    const remaining = limit > 0 ? Math.max(0, limit - messagesUsedToday) : 0;

    return {
      plan: user.subscription_plan,
      status: user.subscription_status,
      daily_limit: limit,
      messages_used_today: messagesUsedToday,
      messages_remaining_today: remaining,
      expires_at: user.subscription_ends_at ?? null,
      has_active_subscription:
        (user.subscription_status === 'active' || user.subscription_status === 'trial') &&
        user.subscription_plan !== 'none',
    };
  }

  // Admin/Super Admin action: turns off a user's subscription immediately —
  // clears their plan/limit/expiry in our own DB (so access is revoked the
  // moment this returns, without waiting on Razorpay) and, best-effort,
  // cancels the underlying Razorpay mandate(s) so the user isn't billed
  // again next cycle. A Razorpay-side failure (already cancelled, expired,
  // transient API error) is logged but never blocks the local deactivation
  // — the admin's intent ("this user should lose access now") always wins.
  async deactivateUserSubscription(id: string) {
    const user = await this.userRepo.findOne({ where: { id } });
    if (!user) throw new NotFoundException('User not found');

    const liveSubs = await this.userSubscriptionRepo.find({
      where: [
        { user_id: id, status: 'active' },
        { user_id: id, status: 'authenticated' },
        { user_id: id, status: 'created' },
      ],
    });

    const razorpayResults: Array<{ subscription_id: string; cancelled: boolean; error?: string }> = [];
    for (const sub of liveSubs) {
      try {
        await this.razorpay.cancelSubscription(sub.razorpay_subscription_id);
        razorpayResults.push({ subscription_id: sub.razorpay_subscription_id, cancelled: true });
      } catch (e: any) {
        razorpayResults.push({
          subscription_id: sub.razorpay_subscription_id,
          cancelled: false,
          error: e?.message || String(e),
        });
      }
      sub.status = 'cancelled';
      await this.userSubscriptionRepo.save(sub);
    }

    user.subscription_plan = 'none';
    user.subscription_status = 'inactive';
    user.subscription_limit = 0;
    user.subscription_ends_at = undefined;
    await this.userRepo.save(user);

    return {
      success: true,
      message: 'Subscription deactivated',
      subscriptions_cancelled_on_razorpay: razorpayResults,
    };
  }

  async updateUserStatus(id: string, status: 'active' | 'suspended') {
    const user = await this.userRepo.findOne({ where: { id } });
    if (!user) throw new NotFoundException('User not found');

    user.status = status;
    await this.userRepo.save(user);
    return { success: true, id, status };
  }

  // General profile edit from the Admin Panel's User Detail view — every
  // field is optional/independent (only touches what's actually present in
  // the body) so a single PUT can be used for both "edit everything" and
  // "just fix this one typo'd email" without the caller needing to resend
  // fields it isn't changing. Deliberately does NOT touch username
  // (immutable everywhere else in the app, see edit_profile_screen.dart) or
  // coin_balance (that's adjustUserCoins()'s job, with its own audit trail).
  async updateUser(
    id: string,
    data: {
      display_name?: string;
      email?: string;
      age?: number | null;
      gender?: string | null;
      status?: 'active' | 'suspended';
    },
  ) {
    const user = await this.userRepo.findOne({ where: { id } });
    if (!user) throw new NotFoundException('User not found');

    if (data.display_name !== undefined) {
      const trimmed = (data.display_name || '').trim();
      if (!trimmed)
        throw new BadRequestException('Display name cannot be empty');
      user.display_name = trimmed.slice(0, 64);
    }

    if (data.email !== undefined) {
      const trimmed = (data.email || '').trim();
      if (trimmed) {
        if (!/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(trimmed)) {
          throw new BadRequestException('Invalid email address');
        }
        const existing = await this.userRepo.findOne({
          where: { email: trimmed },
        });
        if (existing && existing.id !== id) {
          throw new BadRequestException(
            'That email is already in use by another account',
          );
        }
      }
      user.email = trimmed || undefined;
    }

    if (data.age !== undefined) {
      if (
        data.age !== null &&
        (!Number.isFinite(data.age) || data.age < 13 || data.age > 120)
      ) {
        throw new BadRequestException('Age must be between 13 and 120');
      }
      user.age = data.age === null ? undefined : data.age;
    }

    if (data.gender !== undefined) {
      if (data.gender && !['male', 'female', 'other'].includes(data.gender)) {
        throw new BadRequestException('Gender must be male, female, or other');
      }
      user.gender = data.gender || undefined;
    }

    if (data.status !== undefined) {
      if (!['active', 'suspended'].includes(data.status)) {
        throw new BadRequestException('Status must be active or suspended');
      }
      user.status = data.status;
    }

    await this.userRepo.save(user);
    const { password_hash, ...safeUser } = user as any;
    return safeUser;
  }

  // Admin-initiated coin credit/debit. Every adjustment is validated (whole
  // positive amount, capped, a "remove" can never take a user negative) and
  // always writes a TransactionEntity row — same audit trail every other
  // coin movement in the app already gets (purchases, story/challenge
  // spends) — using its own 'admin_credit'/'admin_debit' types rather than
  // reusing 'purchase'/'spend' so these show up as clearly distinct from
  // real payments and real content-usage in any report that groups by type,
  // without needing to touch existing 'purchase'/'spend' filtering logic
  // anywhere else in the app (see billing.service.ts getTransactions).
  async adjustUserCoins(
    id: string,
    action: 'add' | 'remove',
    amount: number,
    reason?: string,
  ) {
    if (action !== 'add' && action !== 'remove') {
      throw new BadRequestException('action must be "add" or "remove"');
    }
    if (!Number.isFinite(amount) || !Number.isInteger(amount) || amount <= 0) {
      throw new BadRequestException('amount must be a positive whole number');
    }
    if (amount > 1_000_000) {
      throw new BadRequestException(
        'amount is too large (max 1,000,000 per adjustment)',
      );
    }

    const user = await this.userRepo.findOne({ where: { id } });
    if (!user) throw new NotFoundException('User not found');

    if (action === 'remove' && user.coin_balance < amount) {
      throw new BadRequestException(
        `Cannot remove ${amount} coins — user only has ${user.coin_balance}`,
      );
    }

    const signedAmount = action === 'add' ? amount : -amount;
    user.coin_balance += signedAmount;
    await this.userRepo.save(user);

    const trimmedReason = (reason || '').trim();
    const defaultReason = action === 'add' ? 'Admin credit' : 'Admin deduction';
    await this.transactionRepo.save(
      this.transactionRepo.create({
        user_id: id,
        type: action === 'add' ? 'admin_credit' : 'admin_debit',
        amount: signedAmount,
        reason: (trimmedReason
          ? `${defaultReason}: ${trimmedReason}`
          : defaultReason
        ).slice(0, 64),
      }),
    );

    return { success: true, id, coin_balance: user.coin_balance };
  }

  // ─── Payments (Razorpay) ────────────────────────────────────────────────
  // Read-only — view only, per the requirement that the Admin Panel never
  // handles or exposes the Razorpay Secret Key. Every row here is a
  // PaymentOrderEntity snapshot (see that entity's header comment for why
  // it's the tamper-proof source of truth), so this is genuinely what
  // happened, not something reconstructable from client input.
  async listPayments(params: {
    status?: string;
    page?: number;
    limit?: number;
  }) {
    const { status, page = 1, limit = 30 } = params;
    const qb = this.paymentOrderRepo
      .createQueryBuilder('p')
      .orderBy('p.created_at', 'DESC');
    if (status) qb.andWhere('p.status = :status', { status });

    const total = await qb.getCount();
    qb.skip((page - 1) * limit).take(limit);
    const orders = await qb.getMany();

    const userIds = [...new Set(orders.map((o) => o.user_id))];
    const users = userIds.length
      ? await this.userRepo.find({ where: { id: In(userIds) } })
      : [];
    const userById = new Map(users.map((u) => [String(u.id), u]));

    return {
      data: orders.map((o) => {
        const u = userById.get(String(o.user_id));
        return {
          id: o.id,
          user_id: o.user_id,
          username: u?.username || null,
          display_name: u?.display_name || null,
          razorpay_order_id: o.razorpay_order_id,
          razorpay_payment_id: o.razorpay_payment_id || null,
          coins: o.coins,
          amount_paise: o.amount_paise,
          currency: o.currency,
          status: o.status,
          label: o.label || null,
          created_at: o.created_at,
        };
      }),
      total,
      page,
      limit,
      totalPages: Math.ceil(total / limit),
    };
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
      .addSelect(
        'COUNT(*) FILTER (WHERE c.player_engaged = true)',
        'total_plays',
      )
      .addSelect('COUNT(DISTINCT c.user_id)', 'total_users')
      .addSelect(
        "COUNT(DISTINCT c.user_id) FILTER (WHERE c.last_active > NOW() - INTERVAL '7 days')",
        'active_users',
      )
      .addSelect('COALESCE(SUM(c.message_count), 0)', 'total_messages')
      .addSelect('COUNT(*) FILTER (WHERE c.is_completed = true)', 'completions')
      .groupBy('c.story_id')
      .getRawMany();

    const allStories = await this.storyRepo.find({
      where: { is_challenge: false },
    });
    const storyStatsById = new Map(storyRows.map((r) => [r.story_id, r]));
    const storiesEngagement = allStories
      .map((story) => {
        const r = storyStatsById.get(story.id);
        const realPlays = parseInt(r?.total_plays || '0', 10);
        const displayPlays =
          (story as any).display_play_count_override !== null &&
          (story as any).display_play_count_override !== undefined
            ? (story as any).display_play_count_override
            : realPlays;
        return {
          storyId: story.id,
          title: story.title,
          totalChatSessions: parseInt(r?.total_chat_sessions || '0', 10),
          totalPlays: displayPlays,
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
      .addSelect('COUNT(*) FILTER (WHERE c.is_completed = true)', 'completions')
      .addSelect("COUNT(*) FILTER (WHERE c.result = 'win')", 'wins')
      .addSelect('COALESCE(AVG(c.score), 0)', 'avg_score')
      .groupBy('c.challenge_id')
      .getRawMany();

    const allChallenges = await this.challengeRepo2.find();
    const challengeStatsById = new Map(
      challengeRows.map((r) => [r.challenge_id, r]),
    );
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
    const stories = await this.storyRepo.find({
      order: { created_at: 'DESC' },
    });

    // One query for every story's characters instead of one query PER
    // story — the Stories tab loads every story on every visit, so this
    // used to fire as many queries as there are stories in the catalog.
    const storyIds = stories.map((s) => s.id);
    const allCharacters = storyIds.length
      ? await this.characterRepo
          .createQueryBuilder('c')
          .where('c.story_id IN (:...storyIds)', { storyIds })
          .getMany()
      : [];
    const charactersByStory = new Map<string, typeof allCharacters>();
    for (const c of allCharacters) {
      const list = charactersByStory.get(c.story_id) || [];
      list.push(c);
      charactersByStory.set(c.story_id, list);
    }

    return stories.map((story) => ({
      ...story,
      characters: charactersByStory.get(story.id) || [],
    }));
  }

  async getStory(id: string) {
    const story = await this.storyRepo.findOne({ where: { id } });
    if (!story) throw new NotFoundException('Story not found');

    const characters = await this.characterRepo.find({
      where: { story_id: id },
    });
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
      .addSelect(
        'COUNT(*) FILTER (WHERE c.player_engaged = true)',
        'engaged_plays',
      )
      .addSelect('COUNT(*) FILTER (WHERE c.is_completed = true)', 'completions')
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

    // Same batched-query fix as listStories() above — one query for every
    // challenge's characters instead of one per challenge.
    const storyIds = challenges.map((s) => s.id);
    const allCharacters = storyIds.length
      ? await this.characterRepo
          .createQueryBuilder('c')
          .where('c.story_id IN (:...storyIds)', { storyIds })
          .getMany()
      : [];
    const charactersByStory = new Map<string, typeof allCharacters>();
    for (const c of allCharacters) {
      const list = charactersByStory.get(c.story_id) || [];
      list.push(c);
      charactersByStory.set(c.story_id, list);
    }

    return challenges.map((story) => ({
      ...story,
      characters: charactersByStory.get(story.id) || [],
    }));
  }

  async getChallenge(id: string) {
    const story = await this.storyRepo.findOne({
      where: { id, is_challenge: true },
    });
    if (!story) throw new NotFoundException('Challenge not found');
    const characters = await this.characterRepo.find({
      where: { story_id: id },
    });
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
    const challenge = await this.storyRepo.findOne({
      where: { id, is_challenge: true },
    });
    if (!challenge) throw new NotFoundException('Challenge not found');
    // Ensure is_challenge always stays true
    Object.assign(challenge, {
      ...data,
      is_challenge: true,
      content_type: 'challenge',
    });
    return this.storyRepo.save(challenge);
  }

  async deleteChallenge(id: string) {
    const challenge = await this.storyRepo.findOne({
      where: { id, is_challenge: true },
    });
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
    const saved = await this.characterRepo.save(character);
    // A story's own detail/list responses embed its characters (see
    // CatalogService.getStoryDetail/attachPrimaryCharacters), so adding a
    // character has to bust the same cache a story edit does — otherwise
    // the story's cached response (up to 90s old) just doesn't have this
    // character in it yet.
    this.invalidateCatalogCache();
    return saved;
  }

  async updateCharacter(id: string, data: Partial<CharacterEntity>) {
    const character = await this.characterRepo.findOne({ where: { id } });
    if (!character) throw new NotFoundException('Character not found');

    Object.assign(character, data);
    const saved = await this.characterRepo.save(character);
    // This was the actual root cause of "updated character image doesn't
    // appear immediately": editing a character (avatar_url in particular)
    // never invalidated CatalogService's cached story detail/list reads,
    // so the API itself kept serving the OLD avatar_url for up to 90s
    // after the edit — before the client's own image cache is even in the
    // picture. Missing here even though every other content-mutating
    // write in this file (stories, genres, coin packs) already does this.
    this.invalidateCatalogCache();
    return saved;
  }

  async deleteCharacter(id: string) {
    const character = await this.characterRepo.findOne({ where: { id } });
    if (!character) throw new NotFoundException('Character not found');

    await this.characterRepo.remove(character);
    this.invalidateCatalogCache();
    return { success: true, message: `Character "${character.name}" deleted` };
  }

  // ─── Settings Configuration CRUD ──────────────────────────────────────────

  async listSettings() {
    return this.settingsRepo.find({ order: { key: 'ASC' } });
  }

  async updateSetting(key: string, value: string) {
    let setting = await this.settingsRepo.findOne({ where: { key } });
    if (!setting) {
      setting = this.settingsRepo.create({ key, value });
    } else {
      setting.value = value;
    }
    return this.settingsRepo.save(setting);
  }

  // ─── Subscription Packs CRUD ──────────────────────────────────────────────

  async listSubscriptionPacks() {
    return this.subscriptionPackRepo.find({ order: { sort_order: 'ASC', name: 'ASC' } as any });
  }

  async createSubscriptionPack(data: Partial<SubscriptionPackEntity>) {
    if (!data.name || !data.price || !data.limit) {
      throw new BadRequestException('Missing required plan fields (name, price, limit)');
    }

    const pack = this.subscriptionPackRepo.create(data);
    
    if (data.razorpay_plan_id) {
      pack.razorpay_plan_id = data.razorpay_plan_id;
    } else {
      const amountPaise = Math.round(Number(data.price) * 100);
      // Call Razorpay to create the plan dynamically
      const razorpayPlan = await this.razorpay.createPlan({
        name: data.name,
        amountPaise,
        description: `${data.limit} daily messages limit`,
      });
      pack.razorpay_plan_id = razorpayPlan.id;
    }
    return this.subscriptionPackRepo.save(pack);
  }

  async updateSubscriptionPack(id: string, data: Partial<SubscriptionPackEntity>) {
    const pack = await this.subscriptionPackRepo.findOne({ where: { id } });
    if (!pack) throw new NotFoundException('Subscription pack not found');

    const priceChanged = data.price !== undefined && Number(data.price) !== Number(pack.price);
    const nameChanged = data.name !== undefined && data.name !== pack.name;

    Object.assign(pack, data);

    if (data.razorpay_plan_id !== undefined) {
      pack.razorpay_plan_id = data.razorpay_plan_id;
    } else if (priceChanged || nameChanged) {
      const amountPaise = Math.round(Number(pack.price) * 100);
      // Re-create the plan on Razorpay (since plans are immutable on Razorpay)
      const razorpayPlan = await this.razorpay.createPlan({
        name: pack.name,
        amountPaise,
        description: `${pack.limit} daily messages limit`,
      });
      pack.razorpay_plan_id = razorpayPlan.id;
    }

    return this.subscriptionPackRepo.save(pack);
  }

  async deleteSubscriptionPack(id: string) {
    const pack = await this.subscriptionPackRepo.findOne({ where: { id } });
    if (!pack) throw new NotFoundException('Subscription pack not found');

    await this.subscriptionPackRepo.remove(pack);
    return { success: true, message: `Subscription pack "${pack.name}" deleted` };
  }

  // ─── Razorpay Accounts CRUD ───────────────────────────────────────────────

  async listRazorpayAccounts() {
    return this.razorpayAccountRepo.find({ order: { created_at: 'DESC' } });
  }

  async createRazorpayAccount(data: Partial<RazorpayAccountEntity>) {
    if (!data.label || !data.key_id || !data.key_secret) {
      throw new BadRequestException('Missing required account fields (label, key_id, key_secret)');
    }
    const account = this.razorpayAccountRepo.create(data);
    
    // If it's active, set all other accounts to inactive first
    if (account.is_active) {
      await this.razorpayAccountRepo.update({}, { is_active: false });
    }

    return this.razorpayAccountRepo.save(account);
  }

  async updateRazorpayAccount(id: string, data: Partial<RazorpayAccountEntity>) {
    const account = await this.razorpayAccountRepo.findOne({ where: { id } });
    if (!account) throw new NotFoundException('Razorpay account not found');

    Object.assign(account, data);

    if (data.is_active) {
      await this.razorpayAccountRepo.update({}, { is_active: false });
      account.is_active = true;
    }

    return this.razorpayAccountRepo.save(account);
  }

  async deleteRazorpayAccount(id: string) {
    const account = await this.razorpayAccountRepo.findOne({ where: { id } });
    if (!account) throw new NotFoundException('Razorpay account not found');

    await this.razorpayAccountRepo.remove(account);
    return { success: true, message: `Razorpay account "${account.label}" deleted` };
  }

  async activateRazorpayAccount(id: string) {
    const account = await this.razorpayAccountRepo.findOne({ where: { id } });
    if (!account) throw new NotFoundException('Razorpay account not found');

    await this.razorpayAccountRepo.update({}, { is_active: false });
    account.is_active = true;
    await this.razorpayAccountRepo.save(account);

    return { success: true, message: `Razorpay account "${account.label}" activated` };
  }

  // ─── Books & Chapters CRUD ──────────────────────────────────────────────

  async listBooks() {
    return this.bookRepo.find({ order: { created_at: 'DESC' } });
  }

  async getBook(id: string) {
    const book = await this.bookRepo.findOne({ where: { id } });
    if (!book) throw new NotFoundException('Book not found');
    const chapters = await this.chapterRepo.find({
      where: { book_id: id },
      order: { chapter_number: 'ASC' },
    });
    return { ...book, chapters };
  }

  async createBook(body: any) {
    const book = await this.bookRepo.save(this.bookRepo.create(body));
    this.invalidateCatalogCache();
    return book;
  }

  async updateBook(id: string, body: any) {
    const existing = await this.bookRepo.findOne({ where: { id } });
    if (!existing) throw new NotFoundException('Book not found');
    await this.bookRepo.update(id, body);
    this.invalidateCatalogCache();
    return this.bookRepo.findOne({ where: { id } });
  }

  async deleteBook(id: string) {
    const existing = await this.bookRepo.findOne({ where: { id } });
    if (!existing) throw new NotFoundException('Book not found');
    await this.bookRepo.remove(existing);
    this.invalidateCatalogCache();
    return { success: true };
  }

  async addChapter(bookId: string, body: any) {
    const book = await this.bookRepo.findOne({ where: { id: bookId } });
    if (!book) throw new NotFoundException('Book not found');
    const normalized = { ...body };
    if (typeof normalized.content === 'string') {
      normalized.content = normalizeChapterParagraphs(normalized.content);
    }
    const chapter = this.chapterRepo.create({ ...normalized, book_id: bookId });
    const saved = await this.chapterRepo.save(chapter);
    this.invalidateCatalogCache();
    return saved;
  }

  async updateChapter(id: string, body: any) {
    const existing = await this.chapterRepo.findOne({ where: { id } });
    if (!existing) throw new NotFoundException('Chapter not found');
    const normalized = { ...body };
    if (typeof normalized.content === 'string') {
      normalized.content = normalizeChapterParagraphs(normalized.content);
    }
    await this.chapterRepo.update(id, normalized);
    this.invalidateCatalogCache();
    return this.chapterRepo.findOne({ where: { id } });
  }

  // Every chapter of `bookId` numbered before `beforeChapterNumber`,
  // ordered ascending, content included — used to feed real chapter
  // continuity into GeminiService.generateChapterContent (see
  // AdminController.generateBookChapter) instead of generating each
  // chapter with no idea what earlier chapters actually said.
  async getChaptersForContinuity(bookId: string, beforeChapterNumber: number) {
    return this.chapterRepo
      .createQueryBuilder('c')
      .where('c.book_id = :bookId', { bookId })
      .andWhere('c.chapter_number < :n', { n: beforeChapterNumber })
      .orderBy('c.chapter_number', 'ASC')
      .getMany();
  }

  async deleteChapter(id: string) {
    const existing = await this.chapterRepo.findOne({ where: { id } });
    if (!existing) throw new NotFoundException('Chapter not found');
    await this.chapterRepo.remove(existing);
    this.invalidateCatalogCache();
    return { success: true };
  }
}
