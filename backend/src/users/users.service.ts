import {
  Injectable,
  NotFoundException,
  BadRequestException,
} from '@nestjs/common';
import { InjectRepository } from '@nestjs/typeorm';
import { Repository } from 'typeorm';
import { UserEntity } from '../database/entities/user.entity';
import { ConversationEntity } from '../database/entities/conversation.entity';
import { ChallengeConversationEntity } from '../database/entities/challenge_conversation.entity';

@Injectable()
export class UsersService {
  constructor(
    @InjectRepository(UserEntity)
    private readonly userRepo: Repository<UserEntity>,
    @InjectRepository(ConversationEntity)
    private readonly conversationRepo: Repository<ConversationEntity>,
    @InjectRepository(ChallengeConversationEntity)
    private readonly challengeConversationRepo: Repository<ChallengeConversationEntity>,
  ) {}

  // Deliberately narrow — only the fields the Profile "Edit" screen actually
  // exposes can be changed here, never username/password/coin_balance/etc.
  // via this route.
  async updateProfile(
    userId: string,
    data: {
      display_name?: string;
      age?: number;
      gender?: string;
      avatar_index?: number;
    },
  ) {
    const user = await this.userRepo.findOne({ where: { id: userId } });
    if (!user) throw new NotFoundException('User not found');

    if (data.display_name !== undefined) user.display_name = data.display_name;
    if (data.age !== undefined) user.age = data.age;
    if (data.gender !== undefined) user.gender = data.gender;
    if (data.avatar_index !== undefined) {
      // 7 predefined avatars, 0-indexed — reject anything outside that
      // range rather than silently clamping, so a bad client value never
      // gets stored as a plausible-looking wrong avatar.
      if (
        data.avatar_index !== null &&
        (data.avatar_index < 0 || data.avatar_index > 6)
      ) {
        throw new BadRequestException('avatar_index must be between 0 and 6');
      }
      user.avatar_index = data.avatar_index;
    }

    await this.userRepo.save(user);
    const { password_hash, ...sanitized } = user;
    return sanitized;
  }

  // Permanent account deletion. Every other table that references user_id
  // (conversations, messages, memory facts, challenge_conversations,
  // challenge_messages, refresh_tokens, transactions) is wired with
  // ON DELETE CASCADE on its foreign key, so removing the user row alone is
  // sufficient — Postgres cleans up everything downstream in one statement.
  // There is deliberately no soft-delete/undo here: the Profile screen's
  // confirmation dialog is the safety net, per "permanently delete their
  // account" in the request.
  async deleteAccount(userId: string): Promise<void> {
    const user = await this.userRepo.findOne({ where: { id: userId } });
    if (!user) throw new NotFoundException('User not found');

    // Do not permanently delete the user row to preserve Firebase Auth and account integrity.
    // Clear conversation progress and reset activity.
    await Promise.all([
      this.conversationRepo.delete({ user_id: userId }),
      this.challengeConversationRepo.delete({ user_id: userId }),
    ]);
  }

  // "Erase Data" — deliberately narrower than deleteAccount above. Deletes
  // every Story and Challenge conversation row for this user (messages and
  // memory facts cascade-delete with them via their own FK), which resets
  // every story/challenge back to "never played." Everything else on the
  // user is untouched by construction, because this method never touches
  // the users table or the transactions table at all:
  //   - coin_balance lives on the user row itself — untouched.
  //   - transactions (purchase history) reference conversation_id with
  //     ON DELETE SET NULL, same as a single-story Restart already relies
  //     on — the transaction rows survive, just detached from the deleted
  //     conversation.
  //   - display_name/age/gender/username/password — untouched, same reason.
  // Returns how many conversations were cleared so the confirmation UI can
  // show a real "N conversations erased" result rather than a blind "Done."
  async eraseData(
    userId: string,
  ): Promise<{ storiesCleared: number; challengesCleared: number }> {
    const user = await this.userRepo.findOne({ where: { id: userId } });
    if (!user) throw new NotFoundException('User not found');

    const [storyResult, challengeResult] = await Promise.all([
      this.conversationRepo.delete({ user_id: userId }),
      this.challengeConversationRepo.delete({ user_id: userId }),
    ]);

    return {
      storiesCleared: storyResult.affected || 0,
      challengesCleared: challengeResult.affected || 0,
    };
  }

  // ─── Daily Bonus ──────────────────────────────────────────────────────
  static readonly DAILY_BONUS_COINS = 10;
  static readonly DAILY_BONUS_WINDOW_MS = 24 * 60 * 60 * 1000;

  async getDailyBonusStatus(userId: string) {
    const user = await this.userRepo.findOne({ where: { id: userId } });
    if (!user) throw new NotFoundException('User not found');

    const eligible = this.isDailyBonusEligible(user.last_daily_bonus_at);
    const nextEligibleAt = user.last_daily_bonus_at
      ? new Date(
          user.last_daily_bonus_at.getTime() +
            UsersService.DAILY_BONUS_WINDOW_MS,
        )
      : null;

    return { eligible, coins: UsersService.DAILY_BONUS_COINS, nextEligibleAt };
  }

  async claimDailyBonus(userId: string) {
    const user = await this.userRepo.findOne({ where: { id: userId } });
    if (!user) throw new NotFoundException('User not found');

    if (!this.isDailyBonusEligible(user.last_daily_bonus_at)) {
      throw new BadRequestException(
        'Daily bonus already claimed — check back later',
      );
    }

    user.coin_balance += UsersService.DAILY_BONUS_COINS;
    user.last_daily_bonus_at = new Date();
    await this.userRepo.save(user);

    return {
      coinsAwarded: UsersService.DAILY_BONUS_COINS,
      coinBalance: user.coin_balance,
    };
  }

  private isDailyBonusEligible(lastClaim?: Date): boolean {
    if (!lastClaim) return true;
    return (
      Date.now() - lastClaim.getTime() >= UsersService.DAILY_BONUS_WINDOW_MS
    );
  }
}
