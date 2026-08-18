import {
  WebSocketGateway,
  WebSocketServer,
  SubscribeMessage,
  OnGatewayConnection,
  OnGatewayDisconnect,
  ConnectedSocket,
  MessageBody,
} from '@nestjs/websockets';
import { Server, Socket } from 'socket.io';
import { JwtService } from '@nestjs/jwt';
import { InjectRepository } from '@nestjs/typeorm';
import { Repository } from 'typeorm';
import { Logger } from '@nestjs/common';
import { ChallengeEntity } from '../database/entities/challenge.entity';
import { ChallengeConversationEntity } from '../database/entities/challenge_conversation.entity';
import { ChallengeMessageEntity } from '../database/entities/challenge_message.entity';
import { ChallengeEngineService } from './challenge-engine.service';
import { UserEntity } from '../database/entities/user.entity';

// Its own socket.io namespace ('/challenge-socket') — not just a separate
// set of event names on the same connection as the Story gateway. A client
// connecting here never touches join_conversation/user_message/etc., and a
// bug in one gateway's connection handling can't cross into the other.
@WebSocketGateway({
  cors: { origin: '*' },
  namespace: '/challenge-socket',
})
export class ChallengeGateway
  implements OnGatewayConnection, OnGatewayDisconnect
{
  @WebSocketServer()
  server: Server;

  private readonly logger = new Logger(ChallengeGateway.name);
  private readonly inFlightTurns = new Set<string>();
  private readonly HISTORY_PAGE_SIZE = 30;

  // ─── Spam / Rate-Limit Guard ────────────────────────────────────────────
  // Same narrow, request-gating-only design as ChatGateway's spam guard —
  // per-user, checked once before a challenge_message is allowed to start a
  // turn, never touching the generation pipeline itself. See
  // chat.gateway.ts's checkSpamGuard for the full reasoning.
  private readonly recentActionTimestamps = new Map<string, number[]>();
  private readonly spamLockedUntil = new Map<string, number>();
  private readonly SPAM_WINDOW_MS = 5_000;
  private readonly SPAM_THRESHOLD = 3;
  private readonly SPAM_LOCK_MS = 60_000;

  private checkSpamGuard(client: Socket, userId: string): boolean {
    const now = Date.now();
    const lockedUntil = this.spamLockedUntil.get(userId);
    if (lockedUntil !== undefined) {
      if (now < lockedUntil) {
        client.emit('spam_lock', {
          locked: true,
          remaining_ms: lockedUntil - now,
        });
        return false;
      }
      this.spamLockedUntil.delete(userId);
      this.recentActionTimestamps.delete(userId);
    }

    const timestamps = (this.recentActionTimestamps.get(userId) || []).filter(
      (t) => now - t < this.SPAM_WINDOW_MS,
    );
    timestamps.push(now);

    if (timestamps.length >= this.SPAM_THRESHOLD) {
      const lockUntil = now + this.SPAM_LOCK_MS;
      this.spamLockedUntil.set(userId, lockUntil);
      this.recentActionTimestamps.delete(userId);
      this.logger.warn(
        `Spam guard triggered for user ${userId} — ${timestamps.length} actions within ${this.SPAM_WINDOW_MS / 1000}s, locking for ${this.SPAM_LOCK_MS / 1000}s`,
      );
      client.emit('spam_lock', {
        locked: true,
        remaining_ms: this.SPAM_LOCK_MS,
      });
      return false;
    }

    this.recentActionTimestamps.set(userId, timestamps);
    return true;
  }

  constructor(
    private readonly jwtService: JwtService,
    @InjectRepository(ChallengeEntity)
    private readonly challengeRepo: Repository<ChallengeEntity>,
    @InjectRepository(ChallengeConversationEntity)
    private readonly conversationRepo: Repository<ChallengeConversationEntity>,
    @InjectRepository(ChallengeMessageEntity)
    private readonly messageRepo: Repository<ChallengeMessageEntity>,
    @InjectRepository(UserEntity)
    private readonly userRepo: Repository<UserEntity>,
    private readonly challengeEngine: ChallengeEngineService,
  ) {}

  async handleConnection(client: Socket) {
    try {
      const token =
        client.handshake.auth?.token ||
        client.handshake.headers?.authorization?.replace('Bearer ', '');

      if (!token) {
        this.logger.warn(
          `Connection rejected: No token provided (${client.id})`,
        );
        client.disconnect();
        return;
      }

      let payload: any;
      try {
        payload = this.jwtService.verify(token, {
          secret: process.env.JWT_ACCESS_SECRET || 'kchat_secret_key_123',
        });
      } catch (verifyErr) {
        this.logger.warn(
          `Connection rejected: Invalid/expired token (${client.id}): ${verifyErr}`,
        );
        client.disconnect();
        return;
      }

      if (!payload || (!payload.sub && !payload.userId && !payload.id)) {
        client.disconnect();
        return;
      }

      client.data.userId = payload.sub || payload.userId || payload.id;
      this.logger.log(`Challenge client connected: ${client.id}`);
    } catch (err) {
      this.logger.warn(`Connection rejected: Invalid token (${client.id})`);
      client.disconnect();
    }
  }

  handleDisconnect(client: Socket) {
    this.logger.log(`Challenge client disconnected: ${client.id}`);
  }

  @SubscribeMessage('join_challenge')
  async handleJoinChallenge(
    @ConnectedSocket() client: Socket,
    @MessageBody() data: { challenge_id: string },
  ) {
    const userId = client.data.userId;
    if (!userId) return;

    try {
      const userExists = await this.userRepo.findOne({ where: { id: userId } });
      if (!userExists) {
        this.logger.warn(
          `User ${userId} not found in database, disconnecting socket.`,
        );
        client.emit('error', {
          message: 'Session expired. Please log in again.',
        });
        client.disconnect();
        return;
      }

      const challenge = await this.challengeRepo.findOne({
        where: { id: data.challenge_id },
      });
      if (!challenge) {
        client.emit('error', { message: 'Challenge not found' });
        return;
      }

      let conversation = await this.conversationRepo.findOne({
        where: { user_id: userId, challenge_id: data.challenge_id },
      });

      if (!conversation) {
        conversation = await this.conversationRepo.save(
          this.conversationRepo.create({
            user_id: userId,
            challenge_id: data.challenge_id,
            score: 0,
            messages_remaining: challenge.max_messages || 10,
            message_count: 0,
          }),
        );
      }

      client.join(`challenge_conv_${conversation.id}`);

      const totalCount = await this.messageRepo.count({
        where: { challenge_conversation_id: conversation.id },
      });
      const recentDesc = await this.messageRepo.find({
        where: { challenge_conversation_id: conversation.id },
        order: { created_at: 'DESC' },
        take: this.HISTORY_PAGE_SIZE,
      });
      const history = recentDesc.reverse();

      let currentOptions = conversation.current_options || [];

      // First-ever join: post the opening line as the first assistant
      // message so the transcript reads naturally, same as Story mode's
      // opening_narrator_prompt turn, and generate initial options.
      if (totalCount === 0 && challenge.opening_prompt) {
        await this.messageRepo.save(
          this.messageRepo.create({
            challenge_conversation_id: conversation.id,
            role: 'assistant',
            content: challenge.opening_prompt,
          }),
        );
        currentOptions =
          await this.challengeEngine.generateInitialOptions(challenge);
        conversation.current_options = currentOptions;
        await this.conversationRepo.save(conversation);
      } else if (
        (!currentOptions || currentOptions.length === 0) &&
        !conversation.is_completed
      ) {
        this.logger.warn(
          `Active challenge conversation ${conversation.id} had no saved options — generating fallback options on join.`,
        );
        currentOptions =
          await this.challengeEngine.generateInitialOptions(challenge);
        conversation.current_options = currentOptions;
        await this.conversationRepo.save(conversation);
      }

      client.emit('challenge_intro', {
        type: 'challenge_intro',
        challenge_conversation_id: conversation.id,
        chat_background_image_url: challenge.chat_background_image_url,
        title: challenge.title,
        objective: challenge.objective,
        about: challenge.about,
        opening_text: challenge.opening_prompt,
        cost_display: `${challenge.cost_per_message}/message`,
        score: conversation.score,
        win_score: challenge.win_score,
        lose_score: challenge.lose_score,
        turn_timer_seconds: challenge.turn_timer_seconds || 60,
        metric_label: challenge.progress_metric_label || 'Points',
        messages_remaining: conversation.messages_remaining,
        character_name: challenge.character_name,
        character_avatar_url: challenge.character_avatar_url,
        is_completed: conversation.is_completed,
        result: conversation.result,
        current_options: currentOptions,
        history,
      });
    } catch (e) {
      this.logger.error('join_challenge failed: ' + e);
      client.emit('error', {
        message: 'Could not load this challenge right now. Please retry.',
      });
    }
  }

  @SubscribeMessage('restart_challenge')
  async handleRestartChallenge(
    @ConnectedSocket() client: Socket,
    @MessageBody() data: { challenge_id: string },
  ) {
    const userId = client.data.userId;
    if (!userId) return;

    try {
      const existing = await this.conversationRepo.findOne({
        where: { user_id: userId, challenge_id: data.challenge_id },
      });
      if (existing) {
        await this.conversationRepo.delete({ id: existing.id });
      }
      await this.handleJoinChallenge(client, data);
    } catch (e) {
      this.logger.error('restart_challenge failed: ' + e);
      client.emit('error', {
        message: 'Could not restart this challenge right now. Please retry.',
      });
    }
  }

  @SubscribeMessage('challenge_message')
  async handleChallengeMessage(
    @ConnectedSocket() client: Socket,
    @MessageBody() data: { challenge_conversation_id: string; text: string; use_coins_bypass?: boolean },
  ) {
    const userId = client.data.userId;
    if (!userId || !data.text?.trim()) return;
    if (!this.checkSpamGuard(client, userId)) return;

    const key = data.challenge_conversation_id;
    if (this.inFlightTurns.has(key)) {
      client.emit('error', {
        message: 'Please wait for the current reply to finish.',
      });
      return;
    }
    this.inFlightTurns.add(key);
    const release = () => this.inFlightTurns.delete(key);

    const TURN_WATCHDOG_MS = 45_000;
    let settled = false;
    const abortController = new AbortController();

    const finish = () => {
      if (settled) return;
      settled = true;
      clearTimeout(watchdog);
      release();
    };

    const watchdog = setTimeout(() => {
      if (settled) return;
      settled = true;
      this.logger.warn(
        `Challenge turn watchdog fired for conversation ${key} — forcing release and cancelling the underlying generation`,
      );
      abortController.abort();
      release();
      client.emit('error', {
        message: 'That reply is taking longer than expected. Please try again.',
      });
    }, TURN_WATCHDOG_MS);

    this.challengeEngine.processTurn({
      challengeConversationId: data.challenge_conversation_id,
      userId,
      userText: data.text,
      useCoinsBypass: data.use_coins_bypass,
      signal: abortController.signal,
      onStart: (messageId) => {
        client.emit('challenge_message_start', {
          challenge_conversation_id: key,
          message_id: messageId,
        });
      },
      onChunk: (chunk) => {
        client.emit('challenge_message_chunk', {
          challenge_conversation_id: key,
          chunk,
        });
      },
      onEnd: (result) => {
        finish();
        client.emit('challenge_message_end', {
          challenge_conversation_id: key,
          full_text: result.fullText,
          score_delta: result.scoreDelta,
          score: result.score,
          win_score: result.winScore,
          lose_score: result.loseScore,
          messages_remaining: result.messagesRemaining,
          updated_coins: result.updatedCoins,
          is_completed: result.isCompleted,
          result: result.result,
          next_options: result.nextOptions || [],
          structured_content: result.structuredContent,
        });
      },
      onError: (errMessage) => {
        finish();
        client.emit('error', { message: errMessage });
      },
    });
  }

  @SubscribeMessage('request_hint')
  async handleRequestHint(
    @ConnectedSocket() client: Socket,
    @MessageBody() data: { challenge_conversation_id: string },
  ) {
    const userId = client.data.userId;
    if (!userId) return;

    try {
      const hint = await this.challengeEngine.generateHint(
        data.challenge_conversation_id,
        userId,
      );
      client.emit('challenge_hint_response', {
        challenge_conversation_id: data.challenge_conversation_id,
        hint,
      });
    } catch (e) {
      this.logger.error('request_hint failed: ' + e);
      client.emit('error', {
        message: 'Could not get hint right now. Please retry.',
      });
    }
  }

  @SubscribeMessage('challenge_timeout')
  async handleChallengeTimeout(
    @ConnectedSocket() client: Socket,
    @MessageBody() data: { challenge_conversation_id: string },
  ) {
    const userId = client.data.userId;
    if (!userId) return;

    try {
      const result = await this.challengeEngine.handleTimeout(
        data.challenge_conversation_id,
        userId,
      );
      client.emit('challenge_timeout_response', {
        challenge_conversation_id: data.challenge_conversation_id,
        messages_remaining: result.messagesRemaining,
        is_completed: result.isCompleted,
        result: result.result,
        next_options: result.nextOptions || [],
      });
    } catch (e) {
      this.logger.error('challenge_timeout failed: ' + e);
      client.emit('error', {
        message: 'Could not handle timeout right now. Please retry.',
      });
    }
  }
}
