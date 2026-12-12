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
import { ConversationEntity } from '../database/entities/conversation.entity';
import { StoryEntity } from '../database/entities/story.entity';
import { CharacterEntity } from '../database/entities/character.entity';
import { MessageEntity } from '../database/entities/message.entity';
import { UserEntity } from '../database/entities/user.entity';
import { OrchestratorService } from '../orchestrator/orchestrator.service';
import { Logger } from '@nestjs/common';

@WebSocketGateway({
  cors: {
    origin: '*',
  },
})
export class ChatGateway implements OnGatewayConnection, OnGatewayDisconnect {
  @WebSocketServer()
  server: Server;

  private readonly logger = new Logger(ChatGateway.name);

  // Guards against overlapping turns for the same conversation — e.g. a
  // double-tap on Send/Fast-Forward, or a stray reconnect firing the
  // auto-first-turn again while one is already streaming. Without this,
  // two processTurn() calls can interleave their chunk/end events, which is
  // exactly what looked like "two messages appearing at the same time."
  //
  // Stores the timestamp each lock was acquired, not just a boolean presence
  // — a plain Set had no way to recover if release() was ever skipped (an
  // LLM call hanging with no timeout, an unhandled rejection somewhere in
  // the turn pipeline, the process getting into a bad state). When that
  // happened the conversation was stuck rejecting every future turn with
  // "Please wait for the current reply to finish" FOREVER, since nothing
  // ever cleared the lock — the only fix was restarting the whole backend.
  // Now a lock older than STALE_LOCK_MS is treated as abandoned and
  // silently cleared so the next attempt can proceed normally.
  private readonly inFlightTurns = new Map<string, number>();
  // Backstop only — in normal operation the per-turn watchdog in
  // triggerAITurn() below (TURN_WATCHDOG_MS) always releases the lock
  // within ~40s, well before this ever matters. This just covers the
  // pathological case where the watchdog itself somehow didn't fire.
  private readonly STALE_LOCK_MS = 45_000;

  // ─── Spam / Rate-Limit Guard ────────────────────────────────────────────
  // Per-USER (not per-conversation) action-rate tracking for user_message /
  // regenerate / fast_forward — a user hammering Send or Forward could
  // otherwise fire off several generation requests in the couple of
  // seconds before inFlightTurns above even has a chance to reject them,
  // each one a real (paid, LLM-calling) turn attempt.
  //
  // Deliberately isolated from the generation pipeline itself: this only
  // ever decides whether a BRAND NEW request is allowed to start, checked
  // once at the very top of each handler before triggerAITurn is called —
  // it never touches an already-running turn, never wraps/delays the LLM
  // call, and has zero interaction with streamLLMResponse or processTurn.
  // A previous rate-limiting attempt was removed from this file (see the
  // old comment on handleFastForward) because it was suspected of
  // contributing to generation failures; keeping this one this narrow and
  // request-gating-only is what avoids repeating that.
  private readonly recentActionTimestamps = new Map<string, number[]>();
  private readonly spamLockedUntil = new Map<string, number>();
  private readonly SPAM_WINDOW_MS = 5_000;
  private readonly SPAM_THRESHOLD = 3;
  private readonly SPAM_LOCK_MS = 60_000;

  /** Returns true if the action is allowed to proceed. Emits a clean 'spam_lock' event (never a raw error) and returns false otherwise. */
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
      // Lock expired — clear it and start tracking fresh.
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
    @InjectRepository(ConversationEntity)
    private readonly conversationRepo: Repository<ConversationEntity>,
    @InjectRepository(StoryEntity)
    private readonly storyRepo: Repository<StoryEntity>,
    @InjectRepository(CharacterEntity)
    private readonly characterRepo: Repository<CharacterEntity>,
    @InjectRepository(MessageEntity)
    private readonly messageRepo: Repository<MessageEntity>,
    @InjectRepository(UserEntity)
    private readonly userRepo: Repository<UserEntity>,
    private readonly orchestratorService: OrchestratorService,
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

      // This used to fall back to jwtService.decode() (no signature or
      // expiry check at all) whenever verify() failed — meaning an expired
      // or tampered access token was silently accepted for chat while the
      // exact same token correctly got a 401 from every HTTP endpoint. That
      // split was the real reason chat kept working while Continue Story
      // quietly broke after the access token's 30-minute expiry: the
      // client now proactively refreshes before every connect attempt
      // (AuthProvider.getValidAccessToken), so a genuinely expired token
      // reaching here means something is actually wrong, not just stale.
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
        this.logger.warn(
          `Connection rejected: Invalid token payload (${client.id})`,
        );
        client.disconnect();
        return;
      }

      client.data.userId = payload.sub || payload.userId || payload.id;
      client.data.username = payload.username || 'User';
      this.logger.log(
        `Client connected: ${client.data.username} (${client.id})`,
      );
    } catch (err) {
      this.logger.warn(`Connection rejected: Invalid token (${client.id})`);
      client.disconnect();
    }
  }

  handleDisconnect(client: Socket) {
    this.logger.log(`Client disconnected: ${client.id}`);
  }

  // ─── Join / Initialize Conversation ──────────────────────────────────────

  // How many recent messages ship immediately on join — long-running
  // conversations (a story played over many sessions) used to send the
  // ENTIRE message history in one payload every time the player reopened
  // it, which is real, avoidable latency/bandwidth on every reconnect.
  // Older messages are fetched on demand via load_earlier_messages. Raised
  // from 30 to 50 raw message rows — since each AI turn is one row but
  // renders as a grouped narration+dialogue card, 30 raw rows could read as
  // only ~10-15 visible turns once a few user messages are mixed in, which
  // felt like "barely any history" on reopen even though pagination itself
  // was working correctly.
  private readonly HISTORY_PAGE_SIZE = 50;

  @SubscribeMessage('join_conversation')
  async handleJoinConversation(
    @ConnectedSocket() client: Socket,
    @MessageBody() data: { story_id: string },
  ) {
    const userId = client.data.userId;
    if (!userId) return;

    // Everything below was previously unguarded — any thrown error (a
    // transient DB hiccup, a bad story record, etc.) became a silent
    // unhandled rejection with no client-facing event at all, leaving the
    // player staring at the loading state until the 20s client-side
    // timeout fired and showed "Could not connect to the story engine."
    // That's a misleading message for what was actually a server-side
    // failure — now it's caught and reported immediately and accurately.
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

      const story = await this.storyRepo.findOne({
        where: { id: data.story_id },
      });
      if (!story) {
        client.emit('error', { message: 'Story not found' });
        return;
      }

      // Load all characters for this story
      const allCharacters = await this.characterRepo.find({
        where: { story_id: story.id },
      });

      let conversation = await this.conversationRepo.findOne({
        where: { user_id: userId, story_id: data.story_id },
      });

      if (!conversation) {
        conversation = await this.conversationRepo.save(
          this.conversationRepo.create({
            user_id: userId,
            story_id: data.story_id,
            scene_state: story.about || '',
            current_scene:
              story.scenes?.[0]?.name ||
              story.about?.split('.')[0] ||
              'Opening',
            current_scene_id: story.scenes?.[0]?.id || null,
            scene_objective:
              story.scenes?.[0]?.objective || story.mission_goal || story.about,
            progress_value: 0,
            messages_remaining: story.max_messages || 10,
            message_count: 0,
          }),
        );

        // Initialize story variables for new conversations
        if (story.variables && story.variables.length > 0) {
          await this.orchestratorService.initializeSessionVariables(
            conversation.id,
          );
          // Reload to get initialized vars; fall back to existing if null
          const reloaded = await this.conversationRepo.findOne({
            where: { id: conversation.id },
          });
          if (reloaded) conversation = reloaded;
        }
      }

      if (!conversation) {
        client.emit('error', { message: 'Failed to initialize conversation' });
        return;
      }

      client.join(`conv_${conversation.id}`);

      const totalCount = await this.messageRepo.count({
        where: { conversation_id: conversation.id },
      });
      const recentDesc = await this.messageRepo.find({
        where: { conversation_id: conversation.id },
        order: { created_at: 'DESC' },
        take: this.HISTORY_PAGE_SIZE,
      });
      const history = recentDesc.reverse();
      const hasMoreHistory = totalCount > history.length;

      // Send story intro with all metadata
      client.emit('story_intro', {
        type: 'story_intro',
        conversation_id: conversation.id,
        chat_background_image_url: story.chat_background_image_url,
        text: this.orchestratorService.cleanDashes(
          story.opening_narrator_prompt || story.about || '',
        ),
        cost_display: `${story.cost_per_message}/message`,
        progress_value: conversation.progress_value,
        messages_remaining: conversation.messages_remaining,
        win_threshold: story.win_threshold,
        metric_label: story.progress_metric_label || 'Points',
        current_scene: conversation.current_scene,
        scene_objective: conversation.scene_objective,
        player_role_name: story.player_role_name,
        player_role_description: story.player_role_description,
        mission_goal: story.mission_goal,
        current_variables: conversation.current_variables || {},
        story_variables_config: story.variables || [],
        // A player can reopen a story whose conversation already concluded
        // (win/lose/completed) long before this turn — without these two
        // fields the client had no way to know that until it tried to send
        // a message and got bounced. Sending them up front lets the UI show
        // a clear "this story has ended" state immediately on open.
        is_completed: conversation.is_completed || false,
        result: conversation.result || 'active',
        all_characters: allCharacters.map((c) => ({
          id: c.id,
          name: c.name,
          role: c.role_of_character,
          avatar_url: c.avatar_url,
          is_primary: c.is_primary,
        })),
        history,
        has_more_history: hasMoreHistory,
      });

      // Trigger AI first turn for new conversations. Guarded against
      // inFlightTurns too, not just totalCount === 0 — a duplicate
      // join_conversation for the same brand-new conversation (the client
      // can legitimately send one if its own connect-timeout retry fires
      // while the first join is still being processed, or from a fast
      // double-navigation) would otherwise call triggerAITurn a second time
      // while the first one is still running; triggerAITurn's own lock
      // check already rejects that safely, but skipping the call entirely
      // here avoids even emitting the (client-confusing) "please wait"
      // error for what is, from the server's point of view, a completely
      // expected and harmless redundant request.
      if (totalCount === 0 && !this.inFlightTurns.has(conversation.id)) {
        this.triggerAITurn(client, conversation.id, userId, {
          isFirstTurn: true,
        });
      }
    } catch (e) {
      this.logger.error('join_conversation failed: ' + e);
      client.emit('error', {
        message: 'Could not load this story right now. Please retry.',
      });
    }
  }

  // ─── Restart Conversation ────────────────────────────────────────────────
  // The (user_id, story_id) pair is unique at the DB level — there can only
  // ever be one conversation row per player per story — so "restart" means
  // deleting the old one (messages and memory facts cascade-delete via their
  // FK; the coin-spend transaction history is preserved, just detached via
  // ON DELETE SET NULL) and then letting the normal join flow create a
  // brand new conversation exactly as if the player were starting this
  // story for the very first time: scene 1, initial variable values, full
  // message budget. This is the only way for a player to get out of an
  // already-completed (or, previously, an incorrectly-early-completed)
  // conversation and play again.
  @SubscribeMessage('restart_conversation')
  async handleRestartConversation(
    @ConnectedSocket() client: Socket,
    @MessageBody() data: { story_id: string },
  ) {
    const userId = client.data.userId;
    if (!userId) return;

    try {
      const existing = await this.conversationRepo.findOne({
        where: { user_id: userId, story_id: data.story_id },
      });
      if (existing) {
        await this.conversationRepo.delete({ id: existing.id });
      }
      await this.handleJoinConversation(client, data);
    } catch (e) {
      this.logger.error('restart_conversation failed: ' + e);
      client.emit('error', {
        message: 'Could not restart this story right now. Please retry.',
      });
    }
  }

  // ─── Load Earlier Messages (pagination) ──────────────────────────────────

  @SubscribeMessage('load_earlier_messages')
  async handleLoadEarlierMessages(
    @ConnectedSocket() client: Socket,
    @MessageBody() data: { conversation_id: string; before_created_at: string },
  ) {
    const userId = client.data.userId;
    if (!userId) return;

    try {
      const conversation = await this.conversationRepo.findOne({
        where: { id: data.conversation_id, user_id: userId },
      });
      if (!conversation) return;

      const cursor = new Date(data.before_created_at);
      const olderDesc = await this.messageRepo
        .createQueryBuilder('m')
        .where('m.conversation_id = :cid', { cid: conversation.id })
        .andWhere('m.created_at < :cursor', { cursor })
        .orderBy('m.created_at', 'DESC')
        .take(this.HISTORY_PAGE_SIZE)
        .getMany();

      const earlierCount = await this.messageRepo
        .createQueryBuilder('m')
        .where('m.conversation_id = :cid', { cid: conversation.id })
        .andWhere('m.created_at < :cursor', { cursor })
        .getCount();

      client.emit('earlier_messages', {
        conversation_id: conversation.id,
        messages: olderDesc.reverse(),
        has_more_history: earlierCount > olderDesc.length,
      });
    } catch (e) {
      this.logger.warn('load_earlier_messages failed: ' + e);
      client.emit('error', {
        message: 'Could not load earlier messages. Please retry.',
      });
    }
  }

  // ─── User Message ────────────────────────────────────────────────────────

  @SubscribeMessage('user_message')
  async handleUserMessage(
    @ConnectedSocket() client: Socket,
    @MessageBody() data: { conversation_id: string; text: string; use_coins_bypass?: boolean },
  ) {
    const userId = client.data.userId;
    if (!userId) return;
    if (!this.checkSpamGuard(client, userId)) return;
    this.triggerAITurn(client, data.conversation_id, userId, {
      userText: data.text,
      useCoinsBypass: data.use_coins_bypass,
    });
  }

  // ─── Regenerate ──────────────────────────────────────────────────────────

  @SubscribeMessage('regenerate')
  async handleRegenerate(
    @ConnectedSocket() client: Socket,
    @MessageBody() data: { conversation_id: string },
  ) {
    const userId = client.data.userId;
    if (!userId) return;
    if (!this.checkSpamGuard(client, userId)) return;
    this.triggerAITurn(client, data.conversation_id, userId, {
      isRegenerate: true,
    });
  }

  // ─── Fast Forward ────────────────────────────────────────────────────────

  // A per-conversation pacing/backoff scheme was tried here before and
  // removed (it was suspected of contributing to generation failures). The
  // spam guard above is a different, narrower thing: it's per-USER, only
  // ever gates whether a brand-new request is allowed to start (checked
  // before triggerAITurn, never during/after), and has no interaction with
  // the generation pipeline itself — so it can't reproduce that failure
  // mode. Fast Forward still goes through the same inFlightTurns lock as
  // every other turn type (so two overlapping Fast Forwards on the same
  // conversation still can't race each other), and orchestrator.service.ts
  // deducts story.cost_per_message for a Fast Forward turn exactly the same
  // as a regular message — see the "Deduct coins" step in processTurn,
  // which runs unconditionally regardless of isFastForward/isRegenerate —
  // so repeated Fast Forward taps still cost the same coins per use as
  // typing a message.
  @SubscribeMessage('fast_forward')
  async handleFastForward(
    @ConnectedSocket() client: Socket,
    @MessageBody() data: { conversation_id: string; use_coins_bypass?: boolean },
  ) {
    const userId = client.data.userId;
    if (!userId) return;
    if (!this.checkSpamGuard(client, userId)) return;
    this.triggerAITurn(client, data.conversation_id, userId, {
      isFastForward: true,
      useCoinsBypass: data.use_coins_bypass,
    });
  }

  // ─── Hint Request ────────────────────────────────────────────────────────

  @SubscribeMessage('request_hint')
  async handleRequestHint(
    @ConnectedSocket() client: Socket,
    @MessageBody() data: { conversation_id: string },
  ) {
    const userId = client.data.userId;
    if (!userId) return;

    try {
      const hints = await this.orchestratorService.generateHint(
        data.conversation_id,
        userId,
      );
      client.emit('hint_response', {
        conversation_id: data.conversation_id,
        hints,
        // Kept for older clients expecting a single string.
        hint_text: hints[0],
      });
    } catch (e) {
      this.logger.warn('generateHint failed: ' + e);
      client.emit('error', {
        message: 'Could not generate a hint right now. Please try again.',
      });
    }
  }

  // ─── Core Turn Dispatcher ─────────────────────────────────────────────────

  private triggerAITurn(
    client: Socket,
    conversationId: string,
    userId: string,
    options: {
      userText?: string;
      isRegenerate?: boolean;
      isFastForward?: boolean;
      isFirstTurn?: boolean;
      useCoinsBypass?: boolean;
    },
  ) {
    const existingLockAt = this.inFlightTurns.get(conversationId);
    if (existingLockAt !== undefined) {
      const lockAgeMs = Date.now() - existingLockAt;
      if (lockAgeMs < this.STALE_LOCK_MS) {
        this.logger.warn(
          `Ignored overlapping turn request for conversation ${conversationId}`,
        );
        client.emit('error', {
          message: 'Please wait for the current reply to finish.',
        });
        return;
      }
      // Stale — the previous turn never released its lock (hung LLM call,
      // crash, disconnect mid-turn). Log it so a recurring pattern is
      // visible, then let this attempt through instead of staying stuck.
      this.logger.warn(
        `Clearing stale turn lock for conversation ${conversationId} (held ${Math.round(lockAgeMs / 1000)}s, over the ${this.STALE_LOCK_MS / 1000}s ceiling)`,
      );
    }
    this.inFlightTurns.set(conversationId, Date.now());

    // Per-turn watchdog — the actual root-cause fix for the "gets stuck in
    // a reply-in-progress state forever" bug. Previously the lock was only
    // ever released from inside processTurn's own onEnd/onError callbacks;
    // if the LLM stream hung in a way that never resolved AND never
    // rejected (a dead-but-not-closed connection, an abort() that didn't
    // actually propagate to the pending stream read — exactly the kind of
    // thing that can happen with Fast Forward's longer, unprompted
    // generations), neither callback ever fired, so release() never ran,
    // and every future message on that conversation hit "Please wait for
    // the current reply to finish" until the old 90s stale-lock fallback
    // eventually cleared it. This watchdog is a hard ceiling independent of
    // WHERE inside the turn pipeline something hangs: if neither onEnd nor
    // onError has fired within TURN_WATCHDOG_MS, it force-releases the lock
    // and tells the client to retry, instead of leaving them stuck.
    const TURN_WATCHDOG_MS = 45_000;
    let settled = false;

    // Real cancellation, not just "stop waiting" — plumbed all the way
    // down to the actual fetch() in llm-client.service.ts. Before this
    // existed, the watchdog below released the lock and told the client to
    // retry, but the ORIGINAL processTurn call kept running in the
    // background regardless — if the underlying LLM call eventually did
    // complete (even minutes later), orchestrator.service.ts still saved
    // its assistant message to the database unconditionally, since nothing
    // had ever told it to stop. That orphaned message would then silently
    // surface the next time the conversation reloaded, alongside whatever
    // the player's retry had already produced — reported as "duplicate
    // responses suddenly appear after a delay." Aborting here means an
    // abandoned turn actually stops making progress instead of finishing
    // invisibly and leaving a stray extra message behind.
    const abortController = new AbortController();

    const release = () => this.inFlightTurns.delete(conversationId);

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
        `Turn watchdog fired for conversation ${conversationId} — no ai_message_end/error after ${TURN_WATCHDOG_MS / 1000}s, forcing release and cancelling the underlying generation`,
      );
      release();
      abortController.abort();
      client.emit('error', {
        message: 'The reply is taking too long. Please try again.',
      });
    }, TURN_WATCHDOG_MS);

    this.orchestratorService.processTurn({
      conversationId,
      userId,
      userText: options.userText,
      isRegenerate: options.isRegenerate,
      isFastForward: options.isFastForward,
      useCoinsBypass: options.useCoinsBypass,
      signal: abortController.signal,
      onStart: (messageId) => {
        client.emit('ai_message_start', {
          conversation_id: conversationId,
          message_id: messageId,
        });
      },
      onChunk: (chunk) => {
        client.emit('ai_message_chunk', {
          conversation_id: conversationId,
          chunk,
        });
      },
      onEnd: (result) => {
        // The watchdog already fired and told the client to retry — don't
        // also deliver a late success for the same turn on top of that.
        if (settled) return;

        // Base message end event
        client.emit('ai_message_end', {
          conversation_id: conversationId,
          full_text: result.fullText,
          structured_response: result.structuredResponse,
          updated_coins: result.updatedCoins,
          score_delta: result.scoreDelta,
          progress_value: result.progressValue,
          messages_remaining: result.messagesRemaining,
          updated_variables: result.updatedVariables,
          scene_objective: result.sceneObjective,
          available_choices: result.availableChoices || [],
          is_completed: result.isCompleted || false,
          result: result.result || 'active',
        });

        // Emit scene change event if scene transitioned
        if (result.sceneChanged && result.newSceneName) {
          client.emit('scene_changed', {
            conversation_id: conversationId,
            new_scene_name: result.newSceneName,
          });
        }

        // Emit variable updates separately for UI to animate
        if (
          result.updatedVariables &&
          Object.keys(result.updatedVariables).length > 0
        ) {
          client.emit('variables_updated', {
            conversation_id: conversationId,
            variables: result.updatedVariables,
          });
        }

        finish();
      },
      onError: (errMessage) => {
        if (settled) return;
        client.emit('error', { message: errMessage });
        finish();
      },
    });
  }
}
