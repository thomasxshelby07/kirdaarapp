import { Injectable, BadRequestException } from '@nestjs/common';
import { InjectRepository } from '@nestjs/typeorm';
import { LessThan, IsNull, MoreThan, Repository } from 'typeorm';
import { UserEntity } from '../database/entities/user.entity';
import { TransactionEntity } from '../database/entities/transaction.entity';
import { CoinPackEntity } from '../database/entities/coin-pack.entity';
import { LimitedOfferEntity } from '../database/entities/limited-offer.entity';

@Injectable()
export class BillingService {
  constructor(
    @InjectRepository(UserEntity)
    private readonly userRepo: Repository<UserEntity>,
    @InjectRepository(TransactionEntity)
    private readonly transactionRepo: Repository<TransactionEntity>,
    @InjectRepository(CoinPackEntity)
    private readonly coinPackRepo: Repository<CoinPackEntity>,
    @InjectRepository(LimitedOfferEntity)
    private readonly limitedOfferRepo: Repository<LimitedOfferEntity>,
  ) {}

  // ─── Wallet page content — fully Admin Panel-managed ───────────────────

  async getCoinPacks() {
    return this.coinPackRepo.find({ where: { is_active: true }, order: { sort_order: 'ASC' } as any });
  }

  async getLimitedOffers() {
    const now = new Date();
    const [withExpiry, noExpiry] = await Promise.all([
      this.limitedOfferRepo.find({
        where: { is_active: true, expires_at: MoreThan(now) },
        order: { sort_order: 'ASC' } as any,
      }),
      this.limitedOfferRepo.find({
        where: { is_active: true, expires_at: IsNull() },
        order: { sort_order: 'ASC' } as any,
      }),
    ]);
    return [...withExpiry, ...noExpiry].sort((a, b) => a.sort_order - b.sort_order);
  }

  // Kept for admin-side cleanup/visibility, not currently exposed publicly.
  async getExpiredOffersCount() {
    return this.limitedOfferRepo.count({ where: { expires_at: LessThan(new Date()) } });
  }

  // ─── Purchases ───────────────────────────────────────────────────────────
  // Purchases a coin pack OR a limited offer — same crediting logic either
  // way, they just come from two different admin-managed tables. No live
  // payment gateway is wired in yet (same as before this change), so this
  // credits coins immediately, same as the old hardcoded-switch version did.

  async purchaseCoins(userId: string, packId?: string, offerId?: string) {
    if (!packId && !offerId) {
      throw new BadRequestException('pack_id or offer_id is required');
    }

    let coinsToAdd: number;
    let price: number;
    let label: string;

    if (packId) {
      const pack = await this.coinPackRepo.findOne({ where: { id: packId, is_active: true } });
      if (!pack) throw new BadRequestException('Invalid coin package');
      coinsToAdd = pack.coins;
      price = Number(pack.price);
      label = `Coin pack (${pack.coins} coins)`;
    } else {
      const offer = await this.limitedOfferRepo.findOne({ where: { id: offerId, is_active: true } });
      if (!offer) throw new BadRequestException('Invalid or expired offer');
      if (offer.expires_at && offer.expires_at < new Date()) {
        throw new BadRequestException('This offer has expired');
      }
      coinsToAdd = offer.coins;
      price = Number(offer.price);
      label = `Limited offer: ${offer.title}`;
    }

    const user = await this.userRepo.findOne({ where: { id: userId } });
    if (!user) {
      throw new BadRequestException('User not found');
    }

    user.coin_balance += coinsToAdd;
    await this.userRepo.save(user);

    await this.transactionRepo.save(
      this.transactionRepo.create({
        user_id: user.id,
        type: 'purchase',
        amount: coinsToAdd,
        reason: `${label} ($${price})`.slice(0, 64),
      }),
    );

    return {
      message: 'Coins credited successfully',
      coin_balance: user.coin_balance,
      purchased_amount: coinsToAdd,
    };
  }

  // `type` filters to just 'purchase' (Purchase History) or 'spend'/'refund'
  // (Message History — every coin-spending action: story turns, challenge
  // turns, any other coin-metered activity). Omit it for the combined feed.
  async getTransactions(userId: string, type?: string) {
    return this.transactionRepo.find({
      where: type ? { user_id: userId, type } : { user_id: userId },
      order: { created_at: 'DESC' },
      take: 100,
    });
  }
}
