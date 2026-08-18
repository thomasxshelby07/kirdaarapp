import { Injectable, Logger, OnModuleInit } from '@nestjs/common';
import { InjectRepository } from '@nestjs/typeorm';
import { Repository } from 'typeorm';
import { ChallengeEntity } from '../database/entities/challenge.entity';
import { ChallengeConversationEntity } from '../database/entities/challenge_conversation.entity';
import { ChallengeMessageEntity } from '../database/entities/challenge_message.entity';
import { UserEntity } from '../database/entities/user.entity';
import { TransactionEntity } from '../database/entities/transaction.entity';
import { LlmClientService } from '../llm/llm-client.service';
import { BillingService } from '../billing/billing.service';

export interface ChallengeTurnResult {
  fullText: string;
  scoreDelta: number;
  score: number;
  winScore: number;
  loseScore: number;
  messagesRemaining: number;
  updatedCoins: number;
  isCompleted: boolean;
  result: string; // 'active' | 'win' | 'lose'
  nextOptions?: { text: string; score_delta: number }[];
  structuredContent?: Record<string, any>;
}

// Independent from OrchestratorService on purpose. Challenge Mode is a
// deliberately smaller engine — one NPC, one running score, no scene
// graph, no triggers, no variable map. It shares only the raw LLM
// transport (LlmClientService) with the Story Engine; everything about
// what happens in a turn is decided here, separately.
@Injectable()
export class ChallengeEngineService implements OnModuleInit {
  private readonly logger = new Logger(ChallengeEngineService.name);
  private readonly STATE_MARKER = '<<<SCORE>>>';
  private readonly END_MARKER = '<<<END>>>';

  constructor(
    @InjectRepository(ChallengeEntity)
    private readonly challengeRepo: Repository<ChallengeEntity>,
    @InjectRepository(ChallengeConversationEntity)
    private readonly conversationRepo: Repository<ChallengeConversationEntity>,
    @InjectRepository(ChallengeMessageEntity)
    private readonly messageRepo: Repository<ChallengeMessageEntity>,
    @InjectRepository(UserEntity)
    private readonly userRepo: Repository<UserEntity>,
    @InjectRepository(TransactionEntity)
    private readonly transactionRepo: Repository<TransactionEntity>,
    private readonly llmClient: LlmClientService,
    private readonly billingService: BillingService,
  ) {}

  async onModuleInit() {
    try {
      await this.challengeRepo.update(
        { turn_timer_seconds: 30 },
        { turn_timer_seconds: 60 }
      );
      this.logger.log('Successfully updated legacy 30s challenge timers to 60s.');
    } catch (err) {
      this.logger.error('Failed to update legacy challenge timers:', err);
    }
  }

  async processTurn(params: {
    challengeConversationId: string;
    userId: string;
    userText: string;
    useCoinsBypass?: boolean;
    onChunk: (chunk: string) => void;
    onEnd: (data: ChallengeTurnResult) => void;
    onError: (errMessage: string) => void;
    onStart?: (messageId: string) => void;
    signal?: AbortSignal;
  }) {
    const {
      challengeConversationId,
      userId,
      userText,
      useCoinsBypass,
      onChunk,
      onEnd,
      onError,
      onStart,
      signal,
    } = params;

    try {
      const conversation = await this.conversationRepo.findOne({
        where: { id: challengeConversationId, user_id: userId },
      });
      if (!conversation) return onError('Challenge session not found');

      if (conversation.is_completed || conversation.messages_remaining <= 0) {
        return onError(
          'This challenge has concluded. Start a new one from the catalog!',
        );
      }

      const challenge = await this.challengeRepo.findOne({
        where: { id: conversation.challenge_id },
      });
      if (!challenge) return onError('Challenge not found');

      let user = await this.userRepo.findOne({ where: { id: userId } });
      if (!user) return onError('User not found');

      // Dynamic daily limit reset & check
      user = await this.billingService.checkAndResetDailyLimit(user);

      let isSubscribed = user.subscription_status === 'trial' || user.subscription_status === 'active';
      let limit = user.subscription_limit || 0;
      let hasLimitRemaining = isSubscribed && (user.daily_messages_sent < limit);

      if (!hasLimitRemaining) {
        // If daily limit has been exhausted (or they are not subscribed), they must use coins.
        // We verify if they authorized coin deduction via useCoinsBypass flag.
        if (isSubscribed && !useCoinsBypass) {
          return onError(
            `LIMIT_EXHAUSTED: Daily limit of ${limit} messages reached. Requires ${challenge.cost_per_message} coins per turn.`,
          );
        }

        // Coin check
        if (user.coin_balance < challenge.cost_per_message) {
          return onError(
            `Insufficient coins. Requires ${challenge.cost_per_message} coins per turn.`,
          );
        }
      }

      // Save the player's message
      await this.messageRepo.save(
        this.messageRepo.create({
          challenge_conversation_id: conversation.id,
          role: 'user',
          content: userText,
        }),
      );

      // Determine delta beforehand if userText matches one of current_options
      let determinedDelta: number | null = null;
      if (
        conversation.current_options &&
        Array.isArray(conversation.current_options)
      ) {
        const matched = conversation.current_options.find(
          (opt) =>
            opt.text.trim().toLowerCase() === userText.trim().toLowerCase(),
        );
        if (matched) {
          determinedDelta = matched.score_delta;
        }
      }

      const recentMessages = await this.messageRepo.find({
        where: { challenge_conversation_id: conversation.id },
        order: { created_at: 'ASC' },
        take: 40,
      });

      const prompt = this.buildPrompt(challenge, conversation, recentMessages);

      const assistantMessageId = 'msg_' + Date.now();
      if (onStart) {
        onStart(assistantMessageId);
      }

      const MAX_LLM_ATTEMPTS = 3;
      const LLM_RETRY_BACKOFF_MS = 500;
      let succeeded = false;
      let lastLlmError: unknown;
      let rawResponse = '';

      for (let attempt = 1; attempt <= MAX_LLM_ATTEMPTS; attempt++) {
        let streamBuffer = '';
        let lastForwardedLength = 0;
        let stateMarkerSeen = false;
        let chunkStreamedThisAttempt = false;

        const filteredOnChunk = (chunk: string) => {
          if (signal?.aborted) return;
          chunkStreamedThisAttempt = true;
          streamBuffer += chunk;
          if (stateMarkerSeen) return;
          const markerIdx = streamBuffer.indexOf(this.STATE_MARKER);
          let safeText: string;
          if (markerIdx === -1) {
            safeText = streamBuffer.slice(
              0,
              Math.max(0, streamBuffer.length - this.STATE_MARKER.length),
            );
          } else {
            stateMarkerSeen = true;
            safeText = streamBuffer.slice(0, markerIdx);
          }

          const cleanText = this.sanitizeChallengeText(
            safeText,
            challenge.character_name,
          );
          if (cleanText.length > lastForwardedLength) {
            onChunk(cleanText.slice(lastForwardedLength));
            lastForwardedLength = cleanText.length;
          }
        };

        let promptForAttempt = prompt;
        let optionsForAttempt: { temperature?: number; frequency_penalty?: number } | undefined;

        if (attempt > 1) {
          if (lastLlmError instanceof Error && lastLlmError.message === 'REPETITION_DETECTED') {
            promptForAttempt = `${prompt}\n\nCRITICAL RETRY INSTRUCTION: Your previous reply was rejected because it was a direct repetition of an earlier message. You MUST say something completely new, distinct, and appropriate to the user's message, while still ending with the mandatory <<<SCORE>>> state block.`;
          } else {
            promptForAttempt = `${prompt}\n\nCRITICAL RETRY INSTRUCTION: The previous generation was rejected because it did not end with the mandatory <<<SCORE>>> state block. You MUST format your reply correctly and end it with the exact JSON block containing score_delta, objective_achieved, and next_options.`;
          }
          optionsForAttempt = { temperature: 0.75 + (attempt * 0.05), frequency_penalty: 0.8 };
        }

        try {
          this.logger.log(`Challenge prompt for user ${userId} (attempt ${attempt}): ${promptForAttempt}`);
          rawResponse = await this.llmClient.streamCompletion(
            promptForAttempt,
            filteredOnChunk,
            signal,
            optionsForAttempt,
          );
          this.logger.log(
            `Challenge raw response for user ${userId} (attempt ${attempt}): ${rawResponse}`,
          );

          const markerIdx = rawResponse.indexOf(this.STATE_MARKER);
          if (markerIdx === -1) {
            throw new Error('SCORE_MARKER_MISSING');
          }

          // Parse to check repetition
          const parsed = this.parseResponse(rawResponse, challenge);
          const sanitizedText = this.sanitizeChallengeText(
            parsed.displayText,
            challenge.character_name,
          );

          // Get the last 3 assistant messages in history to verify similarity
          const pastAssistantMsgs = [...recentMessages]
            .reverse()
            .filter((m) => m.role === 'assistant')
            .slice(0, 3);

          for (const pastMsg of pastAssistantMsgs) {
            const prevText = pastMsg.content;
            const overallSim = this.getWordSimilarity(sanitizedText, prevText);
            if (overallSim > 0.70) {
              this.logger.warn(
                `Repetition detected in challenge generation (attempt ${attempt}) against past message (ID: ${pastMsg.id}): overall sim: ${overallSim.toFixed(2)}.`,
              );
              throw new Error('REPETITION_DETECTED');
            }
          }

          succeeded = true;
          break;
        } catch (e: any) {
          lastLlmError = e;
          const isMarkerMissing = e instanceof Error && e.message === 'SCORE_MARKER_MISSING';
          const isRepetition = e instanceof Error && e.message === 'REPETITION_DETECTED';
          const canRetry =
            (!chunkStreamedThisAttempt || isMarkerMissing || isRepetition) &&
            attempt < MAX_LLM_ATTEMPTS &&
            !signal?.aborted;
          
          if (!canRetry) {
            break;
          }

          this.logger.warn(
            `Challenge LLM attempt ${attempt} failed ${isMarkerMissing ? 'due to missing score marker' : isRepetition ? 'due to repetition check' : 'before any content streamed'} for user ${userId} — retrying: ${e}`,
          );

          if ((isMarkerMissing || isRepetition) && onStart) {
            onStart('ai_retry_' + Date.now());
          }

          await new Promise((resolve) =>
            setTimeout(resolve, LLM_RETRY_BACKOFF_MS),
          );
        }
      }

      if (!succeeded) {
        if (lastLlmError instanceof Error && lastLlmError.message !== 'SCORE_MARKER_MISSING' && lastLlmError.message !== 'REPETITION_DETECTED') {
          this.logger.warn(
            'Challenge LLM call failed, using offline fallback: ' + lastLlmError,
          );
          rawResponse = this.simulateResponse(userText, onChunk);
        } else {
          this.logger.warn(
            `Challenge LLM generation failed for user ${userId} after retry: ${lastLlmError}`,
          );
          return onError(
            'The challenge engine had trouble generating a reply. Please try again.',
          );
        }
      }

      const {
        displayText: rawDisplayText,
        scoreDelta,
        nextOptions,
        objectiveAchieved,
      } = this.parseResponse(rawResponse, challenge);
      // Deterministic backstop — the prompt asks the model not to use
      // asterisks or wrap replies in quotes, but instructions alone aren't
      // reliable, so this strips them regardless of what the model actually
      // produced. Same "prompt rule + deterministic backstop" pattern the
      // Story Engine uses for its word-budget truncation.
      const displayText = this.sanitizeChallengeText(
        rawDisplayText,
        challenge.character_name,
      );

      // Clamp logic: Support both legacy points [-1, 1] and percentage [-30, 40] dynamically.
      const isPercentageScale = challenge.win_score > 10;
      let rawDelta = determinedDelta !== null ? determinedDelta : Math.round(scoreDelta);
      let finalDelta = 0;

      if (isPercentageScale) {
        if (rawDelta === 1) {
          // Auto-scale positive delta to 35% for a 3-turn win
          finalDelta = 35;
        } else if (rawDelta === -1) {
          // Auto-scale negative delta to -15%
          finalDelta = -15;
        } else {
          // Keep LLM delta and clamp to [-30, 40] range
          finalDelta = Math.max(-30, Math.min(40, rawDelta));
        }
      } else {
        // Point-based scale: clamp to [-1, 1]
        finalDelta = Math.max(-1, Math.min(1, rawDelta));
      }

      conversation.score = Math.max(
        challenge.lose_score,
        Math.min(challenge.win_score, conversation.score + finalDelta),
      );
      conversation.messages_remaining = Math.max(
        0,
        conversation.messages_remaining - 1,
      );
      conversation.message_count += 1;
      conversation.last_active = new Date();
      conversation.current_options = nextOptions || [];

      // A win is achieved when the score reaches the win score.
      // The score is the single authoritative source of truth for the game completion state.
      if (conversation.score >= challenge.win_score) {
        conversation.is_completed = true;
        conversation.result = 'win';
      } else if (
        conversation.score <= challenge.lose_score ||
        conversation.messages_remaining <= 0
      ) {
        conversation.is_completed = true;
        conversation.result = 'lose';
      }

      await this.conversationRepo.save(conversation);

      const structuredContent = this.parseChallengeStructuredContent(
        displayText,
        challenge.character_name,
      );

      await this.messageRepo.save(
        this.messageRepo.create({
          challenge_conversation_id: conversation.id,
          role: 'assistant',
          content: displayText,
          score_delta: finalDelta,
          structured_content: structuredContent,
        }),
      );

      // Deduct coins or increment daily limit
      isSubscribed = user.subscription_status === 'trial' || user.subscription_status === 'active';
      limit = user.subscription_limit || 0;
      hasLimitRemaining = isSubscribed && (user.daily_messages_sent < limit);

      if (hasLimitRemaining) {
        user.daily_messages_sent += 1;
        await this.userRepo.save(user);
      } else {
        user.coin_balance -= challenge.cost_per_message;
        await this.userRepo.save(user);
        await this.transactionRepo.save(
          this.transactionRepo.create({
            user_id: user.id,
            type: 'spend',
            amount: -challenge.cost_per_message,
            reason: `Turn in challenge "${challenge.title}"`.slice(0, 64),
          }),
        );
      }

      onEnd({
        fullText: displayText,
        scoreDelta: finalDelta,
        score: conversation.score,
        winScore: challenge.win_score,
        loseScore: challenge.lose_score,
        messagesRemaining: conversation.messages_remaining,
        updatedCoins: user.coin_balance,
        isCompleted: conversation.is_completed,
        result: conversation.result,
        nextOptions: conversation.current_options,
        structuredContent,
      });
    } catch (error) {
      this.logger.error('Error in Challenge processTurn:', error);
      onError('Internal challenge engine error. Please try again.');
    }
  }

  private buildPrompt(
    challenge: ChallengeEntity,
    conversation: ChallengeConversationEntity,
    recentMessages: ChallengeMessageEntity[],
  ): string {
    const isPercentageScale = challenge.win_score > 10;
    const maxDelta = isPercentageScale ? 25 : 1;
    const minDelta = isPercentageScale ? -25 : -1;

    const history = recentMessages
      .map((m) => {
        if (m.role === 'user') {
          return `Player: ${m.content}`;
        } else {
          const scoreDeltaText = m.score_delta !== undefined && m.score_delta !== null
            ? ` (Progress: ${m.score_delta > 0 ? '+' : ''}${m.score_delta}${isPercentageScale ? '%' : ' points'})`
            : '';
          return `${challenge.character_name}: ${m.content}${scoreDeltaText}`;
        }
      })
      .join('\n');

    const assistantReplies = recentMessages
      .filter((m) => m.role === 'assistant')
      .map((m) => m.content.trim());
    const forbiddenRepliesText =
      assistantReplies.length > 0
        ? `\nPREVIOUS REPLIES BY ${challenge.character_name} (DO NOT USE OR PARAPHRASE ANY OF THESE):` +
          assistantReplies.map((r) => `\n- "${r}"`).join('')
        : '';

    // How close the player is to either edge — used below to make the NPC's
    // own tone/receptiveness track the running score instead of staying
    // flat regardless of how the conversation is actually going. This is
    // the main lever for "gameplay feel": a challenge where the NPC's
    // demeanor never shifts reads as static no matter how good the writing
    // is turn-to-turn.
    const scoreRange = challenge.win_score - challenge.lose_score || 1;
    const scoreProgress =
      (conversation.score - challenge.lose_score) / scoreRange; // 0 = at lose edge, 1 = at win edge
    let momentumNote: string;
    if (isPercentageScale) {
      if (scoreProgress >= 0.75) {
        momentumNote = `The player's progress is very high (currently ${conversation.score}%). ${challenge.character_name} should feel genuinely close to being fully convinced, cooperative, or yielding, but still requires one final convincing argument before hitting 100%.`;
      } else if (scoreProgress <= 0.25) {
        momentumNote = `The player's progress is dangerously low (currently ${conversation.score}%). ${challenge.character_name} should feel extremely guarded, defensive, impatient, or angry, and is on the verge of shutting down the chat entirely.`;
      } else {
        momentumNote = `The player's progress is moderate (currently ${conversation.score}%). ${challenge.character_name} is cautious but actively listening, weighing the facts.`;
      }
    } else {
      if (scoreProgress >= 0.75) {
        momentumNote = `The player is close to winning you over — let ${challenge.character_name} feel genuinely closer to convinced/won-over than a few turns ago, without caving completely before the score actually crosses the win line.`;
      } else if (scoreProgress <= 0.25) {
        momentumNote = `The player is close to losing this — let ${challenge.character_name} feel more guarded, skeptical, or impatient than a few turns ago, without shutting the conversation down before the score actually crosses the lose line.`;
      } else {
        momentumNote = `The outcome is still genuinely undecided — ${challenge.character_name} should feel neither convinced nor closed off, actively weighing what the player says.`;
      }
    }

    const messagesLeft = conversation.messages_remaining;
    const pressureNote =
      messagesLeft <= 2
        ? `Very few messages remain — ${challenge.character_name} should feel the conversation is nearly over (impatient for an answer, about to make a final call), which should come through in tone, not by announcing "time is running out" outright.`
        : messagesLeft <= 4
          ? `The conversation is entering its final stretch — let a little more urgency creep into ${challenge.character_name}'s tone.`
          : '';

    // Split rubric (score_increase_rules / score_decrease_rules) is the
    // preferred, unambiguous format — each direction gets its own explicit
    // instruction instead of both being crammed into one paragraph the
    // model has to mentally split itself every turn. Falls back to the
    // legacy single scoring_instruction field for challenges created before
    // this split existed and never re-edited since.
    const scoringRubricBlock = isPercentageScale
      ? `WHEN TO AWARD POSITIVE PROGRESS (score_delta > 0): ${challenge.score_increase_rules || 'The player makes clear, good-faith progress toward the objective, offering solid arguments or proof.'}
WHEN TO AWARD NEGATIVE PROGRESS (score_delta < 0): ${challenge.score_decrease_rules || 'The player acts defensive, hostile, lies, goes off-topic, or fails to address the question.'}
WHEN TO AWARD NO PROGRESS (score_delta = 0): neutral, standard questions or exploratory turns.`
      : (challenge.score_increase_rules || challenge.score_decrease_rules
        ? `WHEN TO AWARD +1 (score_delta = 1): ${challenge.score_increase_rules || 'The player makes clear, good-faith progress toward the objective.'}
WHEN TO AWARD -1 (score_delta = -1): ${challenge.score_decrease_rules || 'The player is hostile, dishonest, panicked, or actively works against the objective.'}
WHEN TO AWARD 0 (score_delta = 0): neither of the above — a neutral, filler, or exploratory message that doesn't clearly move the needle either way.`
        : `SCORING RUBRIC (how to judge the player's LAST message): ${challenge.scoring_instruction || 'Award +1 for good-faith progress toward the objective, -1 for hostile/dishonest/counterproductive messages, 0 for neutral ones.'}`);

    const scoringDisciplineBlock = isPercentageScale
      ? `SCORING DISCIPLINE (STRICT PACING):
- You must evaluate the player's LAST message objectively based on the SCORING RUBRIC above.
- Progress is earned SLOWLY. Award 0 delta for normal, safe, or exploratory statements.
- Award positive delta (+20 to +40) ONLY when the player choice successfully extracts a key fact or forces the character to disclose details.
- Award negative delta (-10 to -30) ONLY when the player choice makes a clear error, acts hostile, or takes a major risk.
- The player will win immediately once the score reaches 100%. The suspect must keep the secret guarded, revealing only minor clues at 30-70 progress, and the FULL revelation of the truth ONLY when progress reaches 100%.`
      : `SCORING DISCIPLINE:
- Evaluate the player's LAST message objectively based on the SCORING RUBRIC above.
- Award 0 for standard turns. Do not award points on every turn.
- Award +1 ONLY if the player's last message makes a genuinely strong, convincing, or strategic move.
- Award -1 ONLY if the player makes a clear mistake, shows hostility, or takes a major risk.
- The challenge is won when the score reaches ${challenge.win_score}. The character must keep the secret guarded, and ONLY reveal the full truth when the score actually reaches ${challenge.win_score}.`;

    const optionDeltasExample = isPercentageScale
      ? `{"text": "Option 1 (Best)", "score_delta": 35}, {"text": "Option 2 (Neutral)", "score_delta": 0}, {"text": "Option 3 (Risk)", "score_delta": -15}, {"text": "Option 4 (Secondary)", "score_delta": -10}`
      : `{"text": "Option 1 (Best)", "score_delta": 1}, {"text": "Option 2 (Neutral)", "score_delta": 0}, {"text": "Option 3 (Risk)", "score_delta": -1}, {"text": "Option 4 (Secondary)", "score_delta": 0}`;

    const isMultiple = challenge.character_name.includes('&') || 
                       challenge.character_name.toLowerCase().includes(' and ') || 
                       challenge.character_name.includes(',');
    const playInstruction = isMultiple
      ? `You play the characters represented by "${challenge.character_name}"`
      : `You play ONE character, ${challenge.character_name}`;

    const formatInstruction = isMultiple
      ? `reply with the spoken words of the characters (no stage directions, no narration). Since this represents multiple characters, they can speak individually in a script-like format (e.g., "Rohan: [dialogue]\nKabir: [dialogue]"), or speak collectively.`
      : `reply with ONLY ${challenge.character_name}'s spoken words as plain text (no name prefix, no narration, no stage directions) — this is a direct chat/call conversation, not a scripted scene.`;

    return `You are running a single-scenario scored challenge in a Hinglish roleplay app. ${playInstruction}, and you judge the player's message each turn.

CHARACTER PERSONA: ${challenge.character_persona}
SPEAKING STYLE: ${challenge.character_speaking_style || 'Natural conversational Hinglish'}
HARD RULES: ${(challenge.character_hard_rules || []).map((r) => `\n  - ${r}`).join('') || ' None'}

SCENARIO: ${challenge.world_context || challenge.about || ''}
OBJECTIVE (what the player is trying to achieve): ${challenge.objective}
${scoringRubricBlock}

LANGUAGE: reply in natural conversational Hinglish (Hindi in Roman script), never Devanagari, never a full English sentence.
FORMAT: ${formatInstruction} 1-2 short sentences is the norm, 3 only when a genuinely sharp moment calls for it — never a paragraph, never a monologue. Say the single most important thing, not everything you could say. Never use asterisks for *actions* or **emphasis**, and never wrap your reply in quotation marks — just the plain spoken words, nothing around them.
NEVER repeat a point, phrase, or question you (${challenge.character_name}) already made earlier in this conversation — always react to what's actually new in the player's last message. A conversation that loops the same ground twice feels broken.${forbiddenRepliesText}
NEVER start your reply with the same word or phrase (e.g. "Matlab") that you used to start any of your previous replies. Keep the opening of each message fresh and varied.
Always respond to the SPECIFIC content of the player's last message — never a generic in-character line that could have followed any player message. If they gave a detail, engage with that exact detail.

PERSPECTIVE RULES (CRITICAL):
- Your main reply is spoken by ${challenge.character_name} (the NPC) addressing the player.
- The "next_options" are spoken by the PLAYER addressing ${challenge.character_name}. Do NOT reverse these roles. The options must represent logical next steps, arguments, or questions that the PLAYER would say to achieve the objective, not what ${challenge.character_name} would say.

ECHO AND REPETITION PREVENTION:
- NEVER repeat or echo the player's last message at the start of your reply (e.g., if the player says "Mujhe file chahiye", do NOT reply "Mujhe file chahiye? ..."). React naturally as a real person would, without parroting their words.
- All "next_options" must be grammatically correct conversational Hinglish (Hindi in Roman script). Avoid spelling errors or unnatural syntax.

CURRENT SCORE: ${conversation.score} (win at ${challenge.win_score}, lose at ${challenge.lose_score})
MESSAGES REMAINING: ${messagesLeft}
MOMENTUM: ${momentumNote}${pressureNote ? `\nPACING: ${pressureNote}` : ''}

CONVERSATION SO FAR:
${history}

${scoringDisciplineBlock}

MANDATORY — every single reply, with no exceptions, must end with this exact block on its own new line, after your in-character reply and nothing else after it:
${this.STATE_MARKER}{"score_delta": <integer, score delta based on the player's last message>, "objective_achieved": <boolean, true if progress reaches ${challenge.win_score}, false otherwise>, "next_options": [{"text": "first-person Hinglish option under 15 words", "score_delta": <integer>}]}${this.END_MARKER}

Example of a valid assistant response:
"Bhai, tum sach keh rahe ho toh yahan khade hokar behas kyun kar rahe ho? Mujhe poora yakeen hai ki tum mujhe phasane ki koshish kar rahe ho.
${this.STATE_MARKER}{\"score_delta\": 0, \"objective_achieved\": false, \"next_options\": [${optionDeltasExample}]}${this.END_MARKER}"

The "next_options" array MUST contain exactly 4 options. Make sure the options are realistic, highly confusing, and subtle (the "correct" choice isn't immediately obvious, making it a true mind game). Each option must represent one of these archetypes in Hinglish:
1. Best Option: Empathetic, logical, or highly strategic. Directly advances the objective.
2. Neutral Option: Safe, passive, or exploratory. Keeps the status quo.
3. Risk / Hostile Option: Confrontational, impatient, or overly defensive. Regresses progress.
4. Creative / Pivot Option: An unconventional angle (e.g., humor, distraction, or a bold claim).
CRITICAL WARNING (PREVENT EASY/OBVIOUS CHOICES): Do NOT make the options 'odd-even' (meaning do not make incorrect options obviously silly, repetitive, off-topic, or cartoonishly hostile while the correct option is the only sensible one). ALL 4 options must look highly relevant, natural, and deceptively reasonable, so that a player cannot tell which is the correct one just by reading them out of context. The correct choice must depend entirely on the specific nuances of ${challenge.character_name}'s current mood, tone, and situation. Avoid making options look like generic templates, and never repeat options. Do not explain the choices.
CRITICAL HISTORY ANALYSIS RULE: Before generating the options, analyze the full chat history. The options must represent a natural next step of the argument. They must reference details mentioned in the conversation so far (e.g. specific names, places, lies, or facts) so that they feel incredibly integrated and custom-tailored to this exact conversation.
CRITICAL RULE FOR OPTIONS RELEVANCE: Every option in "next_options" must be a direct first-person reply that directly references or responds to the SPECIFIC content of the character's last reply (the one you just wrote in this turn). Do NOT generate generic fallback options like 'Mera yakeen karo' or 'Chalo deal karte hain'. The options must be highly context-specific, continuation paths that feel like a real, natural response to the character's last statement in this exact situation.
CRITICAL VALUE RULE: Ensure the "score_delta" values for the options are realistic. If using a percentage scale (win score > 10), assign non-zero deltas like 35, -15, -10, or 0. If you output 1 or -1 on a percentage scale, they will be auto-scaled, but you should strive to use appropriate values directly.`;
  }

  // Deterministic strip of markdown-style asterisks and wrapping quotation
  // marks from a chunk (or the final assembled text) of Challenge dialogue.
  // Applied both live (per streamed chunk) and to the final saved message,
  // per the "no star and no quotes in Challenge chat formatting" requirement.
  // Only touches straight/curly double quotes, not apostrophes — stripping
  // single quotes globally would mangle normal contractions like "don't".
  private sanitizeChallengeText(text: string, characterName: string): string {
    let cleaned = text
      .replace(/[*]/g, '')
      .replace(/["“”„‟]/g, '')
      .trim();
    const regex = new RegExp(`^${characterName}\\s*:\\s*`, 'i');
    cleaned = cleaned.replace(regex, '');
    return cleaned.trim();
  }

  // Last-resort recovery when the strict marker/JSON parse below fails —
  // scans the raw text for anything that looks like `score_delta: N` (or
  // `"score_delta": N`, `score_delta=N`, with or without a leading `+`)
  // regardless of surrounding formatting. This is what actually fixes "my
  // points never move": without any structured-output enforcement on this
  // model call, a turn where the model drops the code fence, forgets the
  // closing marker, or adds a stray word inside the JSON used to silently
  // score 0 with zero trace. Now that class of near-miss is still counted,
  // and every miss (recovered or not) is logged so a real pattern is
  // diagnosable in Railway logs instead of invisible.
  private recoverScoreDelta(text: string): number | null {
    const match = text.match(/score_delta["']?\s*[:=]\s*(-?\+?\d+)/i);
    if (!match) return null;
    const n = parseInt(match[1].replace('+', ''), 10);
    if (!Number.isFinite(n)) return null;
    return Math.max(-1, Math.min(1, n));
  }

  private getFallbackOptions(challenge?: ChallengeEntity): { text: string; score_delta: number }[] {
    const category = challenge?.objective_category?.toLowerCase() || '';
    
    if (category === 'negotiation') {
      return [
        { text: `Chalo ek deal karte hain jo hum dono ke liye sahi ho.`, score_delta: 1 },
        { text: `Mujhe aapki terms thodi samajh nahi aayin, wapas samjhayenge?`, score_delta: 0 },
        { text: `Agar aap meri baat nahi manenge toh main kahin aur chala jaunga.`, score_delta: -1 },
        { text: `Kya hum iske beech ka koi rasta nikal sakte hain?`, score_delta: 0 },
      ];
    } else if (category === 'persuasion' || category === 'trust') {
      return [
        { text: `Mera yakeen karo, main kabhi tumhara nuksan nahi chahunga.`, score_delta: 1 },
        { text: `Main bas chahta hoon ki tum poori baat ek baar shanti se suno.`, score_delta: 0 },
        { text: `Tumhe hamesha mujh par shak hi kyun hota hai?`, score_delta: -1 },
        { text: `Accha chalo, ek baar ke liye maan lete hain jo tum keh rahe ho...`, score_delta: 0 },
      ];
    } else if (category === 'mystery' || category === 'escape') {
      return [
        { text: `Humein jaldi se koi raah nikalni hogi, waqt kam hai.`, score_delta: 1 },
        { text: `Kya aas-paas koi aisi cheez hai jo humare kaam aa sake?`, score_delta: 0 },
        { text: `Mujhe lagta hai hum yahan se kabhi bahar nahi nikal payenge.`, score_delta: -1 },
        { text: `Ek minute, kya tumne woh aawaz suni? Wahan kya hai?`, score_delta: 0 },
      ];
    } else if (category === 'argument') {
      return [
        { text: `Main samajhta hoon ki tum gussa ho, par sach suno.`, score_delta: 1 },
        { text: `Mera maksad tumse ladna nahi hai, bas apni baat kehna hai.`, score_delta: 0 },
        { text: `Tumse toh baat karna hi bekaar hai, tum sunte hi nahi.`, score_delta: -1 },
        { text: `Chalo is ladai ko yahin khatam karte hain aur aage badhte hain.`, score_delta: 0 },
      ];
    }
    
    // Default fallback
    return [
      { text: `Dekho, main bilkul sach keh raha hoon. Meri baat par bharosa karo.`, score_delta: 1 },
      { text: `Kya hum shanti se baithkar is baare mein baat kar sakte hain?`, score_delta: 0 },
      { text: `Tumhe jo samajhna hai samjho, main yahan behas karne nahi aaya.`, score_delta: -1 },
      { text: `Ek baat batao, agar main galat hota toh kya main yahan tumse baat karta?`, score_delta: 0 },
    ];
  }

  private parseResponse(
    fullText: string,
    challenge?: ChallengeEntity,
  ): {
    displayText: string;
    scoreDelta: number;
    nextOptions: { text: string; score_delta: number }[];
    objectiveAchieved?: boolean;
  } {
    const markerIdx = fullText.indexOf(this.STATE_MARKER);
    if (markerIdx === -1) {
      const recovered = this.recoverScoreDelta(fullText);
      this.logger.warn(
        `Challenge STATE marker (${this.STATE_MARKER}) missing from model response — ` +
          `${recovered !== null ? `recovered score_delta=${recovered} via fallback scan` : 'no score_delta recoverable, scoring this turn 0'}. ` +
          `Raw response (first 300 chars): "${fullText.slice(0, 300)}"`,
      );
      return {
        displayText: fullText.trim(),
        scoreDelta: recovered ?? 0,
        nextOptions: this.getFallbackOptions(challenge),
        objectiveAchieved: false,
      };
    }

    const displayText = fullText.slice(0, markerIdx).trim();
    const stateBlock = fullText.slice(markerIdx + this.STATE_MARKER.length);
    const endIdx = stateBlock.indexOf(this.END_MARKER);
    const jsonStr = endIdx === -1 ? stateBlock : stateBlock.slice(0, endIdx);

    let nextOptions: { text: string; score_delta: number }[] = [];
    try {
      let cleanedJson = jsonStr.trim();
      cleanedJson = cleanedJson
        .replace(/```(?:json)?/g, '')
        .replace(/```/g, '')
        .trim();
      cleanedJson = cleanedJson.replace(/:\s*\+([0-9]+)/g, ': $1');

      // Robust JSON extraction fallback: isolate the JSON object from code fence leaks or stray text
      const startBrace = cleanedJson.indexOf('{');
      const endBrace = cleanedJson.lastIndexOf('}');
      if (startBrace !== -1 && endBrace !== -1 && endBrace > startBrace) {
        cleanedJson = cleanedJson.slice(startBrace, endBrace + 1);
      }

      const parsed = JSON.parse(cleanedJson);

      if (parsed.next_options && Array.isArray(parsed.next_options)) {
        nextOptions = parsed.next_options
          .map((opt: any) => ({
            text: opt.text?.toString() ?? '',
            score_delta:
              typeof opt.score_delta === 'number'
                ? Math.max(-1, Math.min(1, Math.round(opt.score_delta)))
                : 0,
          }))
          .slice(0, 4);
      }

      if (nextOptions.length < 4) {
        const fallbacks = this.getFallbackOptions(challenge);
        while (nextOptions.length < 4) {
          nextOptions.push(fallbacks[nextOptions.length]);
        }
      }

      if (typeof parsed.score_delta !== 'number') {
        const recovered = this.recoverScoreDelta(jsonStr);
        this.logger.warn(
          `Challenge STATE JSON parsed but score_delta was missing/non-numeric: ${cleanedJson} — ` +
            `${recovered !== null ? `recovered score_delta=${recovered} via fallback scan` : 'scoring this turn 0'}`,
        );
        return {
          displayText: displayText || fullText.trim(),
          scoreDelta: recovered ?? 0,
          nextOptions,
          objectiveAchieved: parsed.objective_achieved === true,
        };
      }
      return {
        displayText: displayText || fullText.trim(),
        scoreDelta: parsed.score_delta,
        nextOptions,
        objectiveAchieved: parsed.objective_achieved === true,
      };
    } catch (e) {
      const recovered = this.recoverScoreDelta(jsonStr);
      this.logger.error(
        `Failed to parse challenge score JSON: "${jsonStr}" - Error: ${e} — ` +
          `${recovered !== null ? `recovered score_delta=${recovered} via fallback scan` : 'scoring this turn 0'}`,
      );
      return {
        displayText: displayText || fullText.trim(),
        scoreDelta: recovered ?? 0,
        nextOptions: this.getFallbackOptions(challenge),
        objectiveAchieved: false,
      };
    }
  }

  private simulateResponse(
    userText: string,
    onChunk: (chunk: string) => void,
  ): string {
    const mock = `Theek hai, samajh gaya... par mujhe abhi bhi poora yakeen nahi hai. Kuch aur batao.\n${this.STATE_MARKER}${JSON.stringify(
      {
        score_delta: 0,
        next_options: [
          {
            text: 'Try talking politely to clear up the confusion',
            score_delta: 1,
          },
          { text: 'Keep explaining your point logically', score_delta: 0 },
          { text: 'Complain about their attitude', score_delta: -1 },
          { text: 'Aap achanak gusse me kyu aa gaye?', score_delta: 0 },
        ],
      },
    )}${this.END_MARKER}`;
    let fullText = '';
    const tokens = mock.split(' ');
    for (const t of tokens) {
      const piece = (fullText ? ' ' : '') + t;
      fullText += piece;
      onChunk(piece);
    }
    return fullText;
  }

  async generateInitialOptions(
    challenge: ChallengeEntity,
  ): Promise<{ text: string; score_delta: number }[]> {
    const initialPrompt = `You are a choice generator for a text-based roleplay game.
We are starting a challenge with character "${challenge.character_name}".
Objective: ${challenge.objective}
Scenario: ${challenge.world_context || challenge.about || ''}
NPC Opening Message: "${challenge.opening_prompt}"

CRITICAL INSTRUCTION: Generate exactly 4 distinct player options/replies (first-person messages) that the player can choose from to respond to the opening message.
Each option must map to one of the following archetypes:
1. BEST OPTION: Empathetic, logical, or highly strategic. Directly advances the objective. (Will score +1)
2. NEUTRAL OPTION: Safe, passive, or exploratory. Keeps the status quo. (Will score 0)
3. RISK/HOSTILE OPTION: Confrontational, impatient, or overly defensive. Regresses progress. (Will score -1)
4. CREATIVE/PIVOT OPTION: An unconventional angle (e.g. humor, distraction, or a bold claim). (Will score either +1 or -1 depending on effectiveness)
CRITICAL WARNING (PREVENT EASY/OBVIOUS CHOICES): Do NOT make the options 'odd-even' (meaning do not make incorrect options obviously silly, repetitive, off-topic, or cartoonishly hostile while the correct option is the only sensible one). ALL 4 options must look highly relevant, natural, and deceptively reasonable, so that a player cannot tell which is the correct one just by reading them out of context. The correct choice must depend entirely on the specific nuances of the opening message and the character's mood/situation. Avoid making options look like generic templates, and never repeat options.

Format requirement: You must return exactly a JSON array of 4 objects, each having "text" (first-person conversational Hinglish string under 15 words) and "score_delta" (integer: -1, 0, or 1).
Example:
[
  {"text": "Aap mujh par gussa kyun ho rahe ho? Maine kuch nahi kiya.", "score_delta": 0},
  {"text": "Tara, please meri baat suno. Main blackmail nahi kar raha.", "score_delta": 1},
  {"text": "Tumhara dimaag kharab hai kya? Jo aisi baatein kar rahi ho.", "score_delta": -1},
  {"text": "Accha? Agar main blackmailer hota, toh abhi tak paise le chuka hota.", "score_delta": 1}
]

Return ONLY the raw JSON array. No code fences, no extra text.`;

    try {
      const raw = await this.llmClient.streamCompletion(
        initialPrompt,
        () => {},
      );
      let cleanedJson = raw.trim();
      cleanedJson = cleanedJson
        .replace(/```(?:json)?/g, '')
        .replace(/```/g, '')
        .trim();

      // Robust JSON extraction fallback: isolate the JSON array from code fences or stray text
      const startBrack = cleanedJson.indexOf('[');
      const endBrack = cleanedJson.lastIndexOf(']');
      if (startBrack !== -1 && endBrack !== -1 && endBrack > startBrack) {
        cleanedJson = cleanedJson.slice(startBrack, endBrack + 1);
      }

      const parsed = JSON.parse(cleanedJson);
      if (Array.isArray(parsed)) {
        return parsed
          .map((opt: any) => ({
            text: opt.text?.toString() ?? '',
            score_delta:
              typeof opt.score_delta === 'number'
                ? Math.max(-1, Math.min(1, Math.round(opt.score_delta)))
                : 0,
          }))
          .slice(0, 4);
      }
    } catch (e) {
      this.logger.error('Failed to generate initial options: ' + e);
    }

    // fallback options
    return this.getFallbackOptions(challenge);
  }

  private parseChallengeStructuredContent(
    displayText: string,
    primaryCharacterName: string,
  ): { narration: string; dialogue: { character: string; text: string }[] } {
    const narrationMatches = [...displayText.matchAll(/\*([^*]+)\*/g)].map(
      (m) => m[1].trim(),
    );
    const narration = narrationMatches.join(' ');
    const withoutNarration = displayText.replace(/\*([^*]+)\*/g, '').trim();
    const dialogue: { character: string; text: string }[] = [];

    // Parse dialogue lines (Name: "text" or Name: text)
    const lineRegex = /^\s*([\p{L}][\p{L}0-9' .-]{0,40}):\s*["“]?([^"”\r\n]+)["”]?\s*$/gmu;
    let match: RegExpExecArray | null;
    while ((match = lineRegex.exec(withoutNarration)) !== null) {
      dialogue.push({
        character: match[1].trim(),
        text: match[2].trim(),
      });
    }

    if (dialogue.length === 0 && withoutNarration) {
      dialogue.push({
        character: primaryCharacterName,
        text: withoutNarration.replace(/["“”]/g, '').trim(),
      });
    }

    return { narration, dialogue };
  }

  async generateHint(conversationId: string, userId: string): Promise<string> {
    const conversation = await this.conversationRepo.findOne({
      where: { id: conversationId, user_id: userId },
    });
    if (!conversation) throw new Error('Conversation not found');

    const challenge = await this.challengeRepo.findOne({
      where: { id: conversation.challenge_id },
    });
    if (!challenge) throw new Error('Challenge not found');

    const recentMessages = await this.messageRepo.find({
      where: { challenge_conversation_id: conversationId },
      order: { created_at: 'DESC' },
      take: 12,
    });
    recentMessages.reverse();

    const history = recentMessages
      .map(
        (m) =>
          `${m.role === 'user' ? 'Player' : challenge.character_name}: ${m.content}`,
      )
      .join('\n');

    const prompt = `You are a helpful game assistant for a Hinglish chat-based roleplay app.
The player is in a challenge against "${challenge.character_name}".
OBJECTIVE OF THIS CHALLENGE: ${challenge.objective}
WORLD SCENARIO CONTEXT: ${challenge.world_context || 'None'}
CHARACTER PERSONA: ${challenge.character_persona}

CONVERSATION HISTORY SO FAR:
${history}

CURRENT RUNNING SCORE: ${conversation.score} (Target to win: ${challenge.win_score}, Lose if score drops to: ${challenge.lose_score})

Based on the conversation history and the character's persona, write a brief, tactical, one-sentence hint/clue (in Hinglish) to help the player make progress.
Do NOT give away the exact dialogue the player should say. Keep it under 20 words, actionable, and encouraging. Use a warm helper tone. Do NOT include any JSON formatting or metadata, return ONLY the raw hint text.`;

    try {
      const response = await this.llmClient.streamCompletion(
        prompt,
        () => {}, // dummy chunk handler
      );
      return response.trim().replace(/^["']|["']$/g, ''); // strip any quotes
    } catch (e) {
      this.logger.error('Error generating challenge hint:', e);
      return 'Ek baat thoda normal tarike se soch ke character ko convince karne ki koshish karo!';
    }
  }

  async handleTimeout(
    challengeConversationId: string,
    userId: string,
  ): Promise<{
    messagesRemaining: number;
    isCompleted: boolean;
    result: string;
    nextOptions: { text: string; score_delta: number }[];
  }> {
    const conversation = await this.conversationRepo.findOne({
      where: { id: challengeConversationId, user_id: userId },
    });
    if (!conversation) throw new Error('Challenge session not found');

    if (conversation.is_completed || conversation.messages_remaining <= 0) {
      throw new Error('This challenge has concluded');
    }

    const challenge = await this.challengeRepo.findOne({
      where: { id: conversation.challenge_id },
    });
    if (!challenge) throw new Error('Challenge not found');

    // Consume one message turn
    conversation.messages_remaining = Math.max(0, conversation.messages_remaining - 1);
    conversation.message_count += 1;
    conversation.last_active = new Date();

    if (conversation.messages_remaining <= 0) {
      conversation.is_completed = true;
      conversation.result = 'lose';
    }

    let nextOptions: { text: string; score_delta: number }[] = [];
    if (!conversation.is_completed) {
      nextOptions = await this.generateNextOptionsOnly(challenge, conversation);
      conversation.current_options = nextOptions;
    }

    await this.conversationRepo.save(conversation);

    return {
      messagesRemaining: conversation.messages_remaining,
      isCompleted: conversation.is_completed,
      result: conversation.result,
      nextOptions,
    };
  }

  async generateNextOptionsOnly(
    challenge: ChallengeEntity,
    conversation: ChallengeConversationEntity,
  ): Promise<{ text: string; score_delta: number }[]> {
    const recentMessages = await this.messageRepo.find({
      where: { challenge_conversation_id: conversation.id },
      order: { created_at: 'ASC' },
      take: 40,
    });

    const history = recentMessages
      .map(
        (m) =>
          `${m.role === 'user' ? 'Player' : challenge.character_name}: ${m.content}`,
      )
      .join('\n');

    const prompt = `You are a choice generator for a text-based scored roleplay game.
The player is in a challenge with character "${challenge.character_name}".
Objective: ${challenge.objective}
Scenario: ${challenge.world_context || challenge.about || ''}

CONVERSATION HISTORY SO FAR:
${history}

The player timed out / missed their turn, so we need to present them with a new set of 4 choices.
Generate exactly 4 distinct player options/replies (first-person messages in Hinglish) that the player can choose from to respond to the character's last message.
Each option must map to one of the following archetypes:
1. BEST OPTION: Empathetic, logical, or highly strategic. Directly advances the objective. (Will score +1)
2. NEUTRAL OPTION: Safe, passive, or exploratory. Keeps the status quo. (Will score 0)
3. RISK/HOSTILE OPTION: Confrontational, impatient, or overly defensive. Regresses progress. (Will score -1)
4. CREATIVE/PIVOT OPTION: An unconventional angle (e.g. humor, distraction, or a bold claim). (Will score either +1 or -1 depending on effectiveness)

CRITICAL RULE FOR OPTIONS RELEVANCE: Every option must be a direct first-person reply that directly references or responds to the SPECIFIC content of the character's last reply. Do NOT generate generic fallback options. The options must feel like a real, natural response to the character's last statement in this exact situation.
Do NOT make incorrect options obviously silly, repetitive, off-topic, or cartoonishly hostile. ALL 4 options must look highly relevant, natural, and deceptively reasonable, so that a player cannot tell which is the correct one just by reading them out of context.

Format requirement: You must return exactly a JSON array of 4 objects, each having "text" (first-person conversational Hinglish string under 15 words) and "score_delta" (integer: -1, 0, or 1).
Return ONLY the raw JSON array. No code fences, no extra text.`;

    try {
      const raw = await this.llmClient.streamCompletion(
        prompt,
        () => {},
      );
      let cleanedJson = raw.trim();
      cleanedJson = cleanedJson
        .replace(/```(?:json)?/g, '')
        .replace(/```/g, '')
        .trim();

      // Robust JSON extraction fallback: isolate the JSON array from code fences or stray text
      const startBrack = cleanedJson.indexOf('[');
      const endBrack = cleanedJson.lastIndexOf(']');
      if (startBrack !== -1 && endBrack !== -1 && endBrack > startBrack) {
        cleanedJson = cleanedJson.slice(startBrack, endBrack + 1);
      }

      const parsed = JSON.parse(cleanedJson);
      if (Array.isArray(parsed)) {
        return parsed
          .map((opt: any) => ({
            text: opt.text?.toString() ?? '',
            score_delta:
              typeof opt.score_delta === 'number'
                ? Math.max(-1, Math.min(1, Math.round(opt.score_delta)))
                : 0,
          }))
          .slice(0, 4);
      }
    } catch (e) {
      this.logger.error('Failed to generate timeout options: ' + e);
    }

    return this.getFallbackOptions(challenge);
  }

  private getWordSimilarity(str1: string, str2: string): number {
    const toWordsSet = (s: string) => {
      return new Set(
        s
          .toLowerCase()
          .replace(/[^\w\s\u0900-\u097F]/g, '')
          .split(/\s+/)
          .filter(Boolean),
      );
    };
    const set1 = toWordsSet(str1);
    const set2 = toWordsSet(str2);
    if (set1.size === 0 || set2.size === 0) return 0;
    const intersection = new Set([...set1].filter((x) => set2.has(x)));
    const union = new Set([...set1, ...set2]);
    return intersection.size / union.size;
  }
}
