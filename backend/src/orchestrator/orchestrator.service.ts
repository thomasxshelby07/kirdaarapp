import { Injectable, Logger } from '@nestjs/common';
import { InjectRepository } from '@nestjs/typeorm';
import { Repository } from 'typeorm';
import { ConversationEntity } from '../database/entities/conversation.entity';
import { StoryEntity } from '../database/entities/story.entity';
import { CharacterEntity } from '../database/entities/character.entity';
import { MemoryFactEntity } from '../database/entities/memory-fact.entity';
import { MessageEntity } from '../database/entities/message.entity';
import { UserEntity } from '../database/entities/user.entity';
import { TransactionEntity } from '../database/entities/transaction.entity';
import { LlmClientService } from '../llm/llm-client.service';
import { BillingService } from '../billing/billing.service';

// ─── Live Chat Language Profiles ────────────────────────────────────────────
// Every story now carries a `language` column (StoryEntity) — set by the
// admin, or carried over automatically from AI generation (see
// gemini.service.ts, which uses the same set of language keys). This is the
// LIVE per-turn chat engine's counterpart: previously every one of these
// rules hardcoded Hinglish, meaning a story generated/authored in English
// (or any other language) would still get live replies pushed back toward
// Hinglish by the engine itself — generation and live play disagreeing with
// each other. Each profile supplies the three genuinely language-specific
// pieces used below: the core "write every line in X" rule (with a
// wrong/right example pair), how gender-correct third-person grammar works
// in that language, and a language-appropriate vulgarity guardrail. 'hinglish'
// is the default (and exactly the wording used before this existed) so every
// story created before this field existed keeps behaving identically.
interface ChatLanguageProfile {
  label: string;
  languageRule: string;
  genderGrammarNote: (playerName: string, playerGender: string) => string;
  vulgarityNote: string;
  /** Used in the narration-line format instruction ("...in Hinglish.") */
  narrationLangPhrase: string;
}

const CHAT_LANGUAGE_PROFILES: Record<string, ChatLanguageProfile> = {
  hinglish: {
    label: 'Hinglish',
    narrationLangPhrase: 'in Hinglish',
    languageRule: `LANGUAGE — THE SINGLE MOST IMPORTANT RULE, NO EXCEPTIONS: every line of narration AND every line of dialogue, for EVERY character, EVERY turn, must be natural conversational Hinglish (Hindi written in the Roman/English alphabet, mixed with the common English words people actually text with — "trust", "case", "please", "okay" etc. are fine, staying inside Hinglish). Never use Devanagari script. Never write a full sentence purely in English. Bad (do NOT do this): "Real father. Now." / "Bloody hell." / "Last warning." Good: "Asli baap ka naam bolo. Abhi." / "Yeh kya bakwaas hai." / "Aakhri chetavani." A character's described personality, speaking style, or "clipped/cold/minimal" tone controls sentence LENGTH and TONE only — it is never a reason to switch to English. If you catch yourself about to write an English sentence, rewrite it in Hinglish before outputting it. IMPORTANT: the WORLD & SETTING block, CHARACTER personas/goals, and STORY SO FAR summary below are internal reference notes and may themselves be written in English — that is normal and fine. But they are notes FOR YOU, never text to output. Never copy their English phrasing directly into your narration or dialogue; always re-express what they describe in your own Hinglish words.`,
    genderGrammarNote: (playerName, playerGender) =>
      `PLAYER GENDER GRAMMAR: The player's name is ${playerName} and gender is ${playerGender}.
1. DIRECT ADDRESS HINDI/HINGLISH VERB ENDING RULE (CRITICAL): When an NPC speaks directly to the player (the listener/addressee), the Hinglish verb endings (like "ge" or "gi") MUST match the player's gender, NOT the NPC's own gender!
   - If the player is male, NPCs addressing the player must use male verb endings: "chaloge", "aaoge", "karoge", "jaoge", "khayoge", "samjhe". NEVER say "chalogi", "aaogi", "karogi" to a male player!
   - If the player is female, NPCs addressing the player must use female verb endings: "chalogi", "aaogi", "karogi", "jaogi", "khayogi", "samjhi".
   Get this listener-based verb suffix right in every single line of dialogue where an NPC addresses the player!
2. THIRD-PERSON REFERENCES: If an NPC line or narration grammatically refers to ${playerName} in third person, use grammatically correct ${playerGender} Hindi/Hinglish forms (e.g. "${playerName} gaya tha" / "aaya" / "bola" for male, "${playerName} gayi thi" / "aayi" / "boli" for female).`,
    vulgarityNote: `NO VULGARITY OR OFFENSIVE LANGUAGE: Keep the Hinglish natural, funny, and casual (using words like "yaar", "bhai", "impress", etc.), but NEVER generate vulgar, crass, or highly offensive Hindi/Hinglish abuses or sexually colored terms (e.g. do NOT use words like "jhaat", "jhaat ke", "chutiya", "bhenchod", "gand", etc.). This is a PG-13 romance/comedy story, so keep character dialogues clean and respectful.`,
  },
  hindi: {
    label: 'Hindi',
    narrationLangPhrase: 'in Hindi (Devanagari script)',
    languageRule: `LANGUAGE — THE SINGLE MOST IMPORTANT RULE, NO EXCEPTIONS: every line of narration AND every line of dialogue, for EVERY character, EVERY turn, must be natural, fluent Hindi written in proper Devanagari script (हिंदी लिपि) — no Hinglish, no English words mixed in, no Roman transliteration. Write the way a Hindi novel or TV drama's dialogue reads: fluent and emotionally expressive, not a stiff textbook translation. A character's described personality, speaking style, or "clipped/cold/minimal" tone controls sentence LENGTH and TONE only — it is never a reason to switch to English or Hinglish. IMPORTANT: the WORLD & SETTING block, CHARACTER personas/goals, and STORY SO FAR summary below are internal reference notes and may themselves be written in English — that is normal and fine. But they are notes FOR YOU, never text to output. Never copy their English phrasing directly into your narration or dialogue; always re-express what they describe in your own Hindi words, in Devanagari script.`,
    genderGrammarNote: (playerName, playerGender) =>
      `PLAYER GENDER GRAMMAR: The player's name is ${playerName} and gender is ${playerGender}.
1. DIRECT ADDRESS HINDI VERB ENDING RULE (CRITICAL): When an NPC speaks directly to the player (the listener/addressee), the Hindi verb endings (like गे or गी) MUST match the player's gender, NOT the NPC's own gender!
   - If the player is male, NPCs addressing the player must use male verb endings: "चलोगे", "आओगे", "करोगे", "जाओगे", "खाओगे", "समझो". NEVER say "चलोगी", "आओगी", "करोगी" to a male player!
   - If the player is female, NPCs addressing the player must use female verb endings: "चलोगी", "आओगी", "करोगी", "जाओगी", "खाओगी", "समझो/समझी".
   Get this listener-based verb suffix right in every single line of dialogue where an NPC addresses the player!
2. THIRD-PERSON REFERENCES: If an NPC line or narration grammatically refers to ${playerName} in third person, use grammatically correct ${playerGender} Hindi forms (verb endings like गया/गई, आया/आई, बोला/बोली must match the given gender).`,
    vulgarityNote: `NO VULGARITY OR OFFENSIVE LANGUAGE: keep dialogue natural and casual, but NEVER generate vulgar, crass, or highly offensive Hindi abuses or sexually colored terms. This is a PG-13 romance/comedy story, so keep character dialogues clean and respectful.`,
  },
  english: {
    label: 'English',
    narrationLangPhrase: 'in English',
    languageRule: `LANGUAGE — THE SINGLE MOST IMPORTANT RULE, NO EXCEPTIONS: every line of narration AND every line of dialogue, for EVERY character, EVERY turn, must be natural, fluent, contemporary English — no Hindi, no Hinglish, no other language mixed in anywhere. Write dialogue the way native English speakers actually talk: natural rhythm, contractions, varied sentence length — not stiff or overly formal. A character's described personality, speaking style, or "clipped/cold/minimal" tone controls sentence LENGTH and TONE only — it is never a reason to switch languages.`,
    genderGrammarNote: (playerName, playerGender) =>
      `PLAYER GENDER: this is given as ${playerGender} — never infer or guess it from the name "${playerName}" (names are not a reliable gender signal). Because you never write ${playerName}'s own first-person dialogue (see the rule above), this mostly matters for the rare cases where an NPC's line or your narration refers to ${playerName} in third person — use the correct pronoun (he/him for male, she/her for female, they/them if unspecified). Get this right every single time it comes up.`,
    vulgarityNote: `NO VULGARITY OR OFFENSIVE LANGUAGE: keep dialogue natural and casual, but NEVER generate vulgar, crass, or highly offensive language or sexually explicit terms. This is a PG-13 romance/comedy story, so keep character dialogues clean and respectful.`,
  },
  tamil: {
    label: 'Tamil',
    narrationLangPhrase: 'in Tamil (Tamil script)',
    languageRule: `LANGUAGE — THE SINGLE MOST IMPORTANT RULE, NO EXCEPTIONS: every line of narration AND every line of dialogue, for EVERY character, EVERY turn, must be natural, everyday spoken Tamil written in proper Tamil script (தமிழ் எழுத்து) — no Tanglish, no English mixed in, no Romanized Tamil. A character's described personality, speaking style, or "clipped/cold/minimal" tone controls sentence LENGTH and TONE only — it is never a reason to switch to English. IMPORTANT: the WORLD & SETTING block, CHARACTER personas/goals, and STORY SO FAR summary below are internal reference notes and may themselves be written in English — that is normal and fine. But they are notes FOR YOU, never text to output. Never copy their English phrasing directly into your narration or dialogue; always re-express what they describe in your own Tamil words, in Tamil script.`,
    genderGrammarNote: (playerName, playerGender) =>
      `PLAYER GENDER GRAMMAR: this is given as ${playerGender} — never infer or guess it from the name "${playerName}" (names are not a reliable gender signal). Because you never write ${playerName}'s own first-person dialogue (see the rule above), this mostly matters for the rare cases where an NPC's line or your narration grammatically refers to ${playerName} in third person — use grammatically correct ${playerGender} Tamil verb/pronoun forms. Get this right every single time it comes up, however rarely that is.`,
    vulgarityNote: `NO VULGARITY OR OFFENSIVE LANGUAGE: keep dialogue natural and casual, but NEVER generate vulgar, crass, or highly offensive Tamil abuses or sexually colored terms. This is a PG-13 romance/comedy story, so keep character dialogues clean and respectful.`,
  },
  telugu: {
    label: 'Telugu',
    narrationLangPhrase: 'in Telugu (Telugu script)',
    languageRule: `LANGUAGE — THE SINGLE MOST IMPORTANT RULE, NO EXCEPTIONS: every line of narration AND every line of dialogue, for EVERY character, EVERY turn, must be natural, everyday spoken Telugu written in proper Telugu script (తెలుగు లిపి) — no English mixed in, no Romanized Telugu. A character's described personality, speaking style, or "clipped/cold/minimal" tone controls sentence LENGTH and TONE only — it is never a reason to switch to English. IMPORTANT: the WORLD & SETTING block, CHARACTER personas/goals, and STORY SO FAR summary below are internal reference notes and may themselves be written in English — that is normal and fine. But they are notes FOR YOU, never text to output. Never copy their English phrasing directly into your narration or dialogue; always re-express what they describe in your own Telugu words, in Telugu script.`,
    genderGrammarNote: (playerName, playerGender) =>
      `PLAYER GENDER GRAMMAR: this is given as ${playerGender} — never infer or guess it from the name "${playerName}" (names are not a reliable gender signal). Because you never write ${playerName}'s own first-person dialogue (see the rule above), this mostly matters for the rare cases where an NPC's line or your narration grammatically refers to ${playerName} in third person — use grammatically correct ${playerGender} Telugu verb/pronoun forms. Get this right every single time it comes up, however rarely that is.`,
    vulgarityNote: `NO VULGARITY OR OFFENSIVE LANGUAGE: keep dialogue natural and casual, but NEVER generate vulgar, crass, or highly offensive Telugu abuses or sexually colored terms. This is a PG-13 romance/comedy story, so keep character dialogues clean and respectful.`,
  },
  kannada: {
    label: 'Kannada',
    narrationLangPhrase: 'in Kannada (Kannada script)',
    languageRule: `LANGUAGE — THE SINGLE MOST IMPORTANT RULE, NO EXCEPTIONS: every line of narration AND every line of dialogue, for EVERY character, EVERY turn, must be natural, everyday spoken Kannada written in proper Kannada script (ಕನ್ನಡ ಲಿಪಿ) — no English mixed in, no Romanized Kannada. A character's described personality, speaking style, or "clipped/cold/minimal" tone controls sentence LENGTH and TONE only — it is never a reason to switch to English. IMPORTANT: the WORLD & SETTING block, CHARACTER personas/goals, and STORY SO FAR summary below are internal reference notes and may themselves be written in English — that is normal and fine. But they are notes FOR YOU, never text to output. Never copy their English phrasing directly into your narration or dialogue; always re-express what they describe in your own Kannada words, in Kannada script.`,
    genderGrammarNote: (playerName, playerGender) =>
      `PLAYER GENDER GRAMMAR: this is given as ${playerGender} — never infer or guess it from the name "${playerName}" (names are not a reliable gender signal). Because you never write ${playerName}'s own first-person dialogue (see the rule above), this mostly matters for the rare cases where an NPC's line or your narration grammatically refers to ${playerName} in third person — use grammatically correct ${playerGender} Kannada verb/pronoun forms. Get this right every single time it comes up, however rarely that is.`,
    vulgarityNote: `NO VULGARITY OR OFFENSIVE LANGUAGE: keep dialogue natural and casual, but NEVER generate vulgar, crass, or highly offensive Kannada abuses or sexually colored terms. This is a PG-13 romance/comedy story, so keep character dialogues clean and respectful.`,
  },
  bengali: {
    label: 'Bengali',
    narrationLangPhrase: 'in Bengali (Bengali script)',
    languageRule: `LANGUAGE — THE SINGLE MOST IMPORTANT RULE, NO EXCEPTIONS: every line of narration AND every line of dialogue, for EVERY character, EVERY turn, must be natural, everyday spoken Bengali written in proper Bengali script (বাংলা লিপি) — no English mixed in, no Romanized Bengali. A character's described personality, speaking style, or "clipped/cold/minimal" tone controls sentence LENGTH and TONE only — it is never a reason to switch to English. IMPORTANT: the WORLD & SETTING block, CHARACTER personas/goals, and STORY SO FAR summary below are internal reference notes and may themselves be written in English — that is normal and fine. But they are notes FOR YOU, never text to output. Never copy their English phrasing directly into your narration or dialogue; always re-express what they describe in your own Bengali words, in Bengali script.`,
    genderGrammarNote: (playerName, playerGender) =>
      `PLAYER GENDER: this is given as ${playerGender} — never infer or guess it from the name "${playerName}" (names are not a reliable gender signal). Because you never write ${playerName}'s own first-person dialogue (see the rule above), this mostly matters for the rare cases where an NPC's line or your narration refers to ${playerName} in third person — use grammatically correct ${playerGender} pronoun/verb forms. Get this right every single time it comes up.`,
    vulgarityNote: `NO VULGARITY OR OFFENSIVE LANGUAGE: keep dialogue natural and casual, but NEVER generate vulgar, crass, or highly offensive Bengali abuses or sexually colored terms. This is a PG-13 romance/comedy story, so keep character dialogues clean and respectful.`,
  },
  marathi: {
    label: 'Marathi',
    narrationLangPhrase: 'in Marathi (Devanagari script)',
    languageRule: `LANGUAGE — THE SINGLE MOST IMPORTANT RULE, NO EXCEPTIONS: every line of narration AND every line of dialogue, for EVERY character, EVERY turn, must be natural, everyday spoken Marathi written in proper Devanagari script (मराठी लिपी) — no English mixed in, no Hinglish-style mixing. A character's described personality, speaking style, or "clipped/cold/minimal" tone controls sentence LENGTH and TONE only — it is never a reason to switch to English. IMPORTANT: the WORLD & SETTING block, CHARACTER personas/goals, and STORY SO FAR summary below are internal reference notes and may themselves be written in English — that is normal and fine. But they are notes FOR YOU, never text to output. Never copy their English phrasing directly into your narration or dialogue; always re-express what they describe in your own Marathi words, in Devanagari script.`,
    genderGrammarNote: (playerName, playerGender) =>
      `PLAYER GENDER GRAMMAR: this is given as ${playerGender} — never infer or guess it from the name "${playerName}" (names are not a reliable gender signal). Because you never write ${playerName}'s own first-person dialogue (see the rule above), this mostly matters for the rare cases where an NPC's line or your narration grammatically refers to ${playerName} in third person — use grammatically correct ${playerGender} Marathi verb endings. Get this right every single time it comes up, however rarely that is.`,
    vulgarityNote: `NO VULGARITY OR OFFENSIVE LANGUAGE: keep dialogue natural and casual, but NEVER generate vulgar, crass, or highly offensive Marathi abuses or sexually colored terms. This is a PG-13 romance/comedy story, so keep character dialogues clean and respectful.`,
  },
  malayalam: {
    label: 'Malayalam',
    narrationLangPhrase: 'in Malayalam (Malayalam script)',
    languageRule: `LANGUAGE — THE SINGLE MOST IMPORTANT RULE, NO EXCEPTIONS: every line of narration AND every line of dialogue, for EVERY character, EVERY turn, must be natural, everyday spoken Malayalam written in proper Malayalam script (മലയാളം ലിപി) — no English mixed in, no Romanized Malayalam. A character's described personality, speaking style, or "clipped/cold/minimal" tone controls sentence LENGTH and TONE only — it is never a reason to switch to English. IMPORTANT: the WORLD & SETTING block, CHARACTER personas/goals, and STORY SO FAR summary below are internal reference notes and may themselves be written in English — that is normal and fine. But they are notes FOR YOU, never text to output. Never copy their English phrasing directly into your narration or dialogue; always re-express what they describe in your own Malayalam words, in Malayalam script.`,
    genderGrammarNote: (playerName, playerGender) =>
      `PLAYER GENDER: this is given as ${playerGender} — never infer or guess it from the name "${playerName}" (names are not a reliable gender signal). Because you never write ${playerName}'s own first-person dialogue (see the rule above), this mostly matters for the rare cases where an NPC's line or your narration refers to ${playerName} in third person — use grammatically correct ${playerGender} pronoun/verb forms. Get this right every single time it comes up.`,
    vulgarityNote: `NO VULGARITY OR OFFENSIVE LANGUAGE: keep dialogue natural and casual, but NEVER generate vulgar, crass, or highly offensive Malayalam abuses or sexually colored terms. This is a PG-13 romance/comedy story, so keep character dialogues clean and respectful.`,
  },
};

function getChatLanguageProfile(
  language: string | undefined | null,
): ChatLanguageProfile {
  return (
    CHAT_LANGUAGE_PROFILES[(language || '').toLowerCase()] ||
    CHAT_LANGUAGE_PROFILES.hinglish
  );
}

// ─── Structured Response Types ──────────────────────────────────────────────
export interface DialogueLine {
  character: string;
  text: string;
  isUnclosed?: boolean;
}

export interface CharacterStateUpdate {
  mood?: string;
  trust_delta?: number;
  fear_delta?: number;
  energy_delta?: number;
  goal?: string;
  secrets?: string[];
}

export interface StorySuggestions {
  memories?: string[];
  events?: string[];
  outcomes?: string[];
  variable_updates?: Record<string, number>;
  world_state_updates?: Record<string, any>;
  character_state_updates?: Record<string, CharacterStateUpdate>;
  scene_transition?: string;
  /** Challenge-mode score delta for this turn — replaces the old trailing [SCORE_DELTA:] tag. */
  score_delta?: number;
  new_consequence?: {
    trigger_type: 'turn_number' | 'scene_entered' | 'stat_threshold';
    trigger_value: Record<string, any>;
    consequence_text: string;
  };
}

export interface StructuredStoryResponse {
  narration: string;
  dialogue: DialogueLine[];
  storySuggestions?: StorySuggestions;
  isNarrationUnclosed?: boolean;
}

export interface TurnResult {
  fullText: string;
  structuredResponse: StructuredStoryResponse | null;
  updatedCoins: number;
  scoreDelta: number;
  progressValue: number;
  messagesRemaining: number;
  updatedVariables?: Record<string, number>;
  sceneChanged?: boolean;
  newSceneName?: string;
  sceneObjective?: string;
  firedConsequences?: string[];
  characterState?: Record<string, any>;
  worldState?: Record<string, any>;
  availableChoices?: Record<string, any>[];
  isCompleted?: boolean;
  result?: string;
}

// ─── Intent Classification ───────────────────────────────────────────────────
export interface IntentResult {
  resolvedChoice?: Record<string, any>; // matched authored choice
  intentType:
    | 'choice'
    | 'hostile'
    | 'flirty'
    | 'smalltalk'
    | 'question'
    | 'action'
    | 'free_text';
  confidence: number; // 0.0 – 1.0
  requiresLLMClassifier: boolean;
}

// ─── Orchestrator Service ─────────────────────────────────────────────────────

@Injectable()
export class OrchestratorService {
  private readonly logger = new Logger(OrchestratorService.name);

  // Delimiters separating the human-readable turn text from the trailing
  // machine-readable state JSON. Plain ASCII, extremely unlikely to occur
  // naturally in narrative text, and cheap to scan for in a growing buffer.
  private readonly STATE_MARKER = '<<<STATE>>>';
  private readonly END_MARKER = '<<<END>>>';

  // Memoizes the "static" prompt blocks (world description, full character
  // roster text, story rules, output-schema instructions) built in
  // getStaticPromptBlocks() below. This text is identical for every turn
  // that shares the same story version + current scene + player name +
  // mode, which in practice means most consecutive turns within one
  // conversation hit the cache instead of re-rendering several KB of
  // template string on every single message. Bounded to a fixed size with
  // FIFO eviction so it can never grow unbounded across many stories/users.
  private readonly staticPromptCache = new Map<
    string,
    {
      worldBlock: string;
      fullCharsBlock: string;
      rulesBlock: string;
      outputSchema: string;
    }
  >();
  private static readonly STATIC_PROMPT_CACHE_MAX = 500;

  // Universal safety floor applied to ANY story that doesn't explicitly set
  // its own `min_messages_before_ending` — no scene flagged is_ending can
  // close out the conversation before this many messages, no matter how
  // fast a trigger's variable conditions were satisfied or what the LLM
  // suggests. This is the engine-level guarantee (independent of any
  // per-story authoring) that a story can never end in just a few turns.
  private readonly DEFAULT_MIN_MESSAGES_BEFORE_ENDING = 15;

  constructor(
    @InjectRepository(ConversationEntity)
    private readonly conversationRepo: Repository<ConversationEntity>,
    @InjectRepository(StoryEntity)
    private readonly storyRepo: Repository<StoryEntity>,
    @InjectRepository(CharacterEntity)
    private readonly characterRepo: Repository<CharacterEntity>,
    @InjectRepository(MemoryFactEntity)
    private readonly memoryFactRepo: Repository<MemoryFactEntity>,
    @InjectRepository(MessageEntity)
    private readonly messageRepo: Repository<MessageEntity>,
    @InjectRepository(UserEntity)
    private readonly userRepo: Repository<UserEntity>,
    @InjectRepository(TransactionEntity)
    private readonly transactionRepo: Repository<TransactionEntity>,
    private readonly llmClient: LlmClientService,
    private readonly billingService: BillingService,
  ) {}

  // ═══════════════════════════════════════════════════════════════════════════
  // MAIN ENTRY: processTurn — v2 15-step story engine pipeline
  // ═══════════════════════════════════════════════════════════════════════════

  async processTurn(params: {
    conversationId: string;
    userId: string;
    userText?: string;
    isRegenerate?: boolean;
    isFastForward?: boolean;
    useCoinsBypass?: boolean;
    onChunk: (chunk: string) => void;
    onStart: (messageId: string) => void;
    onEnd: (data: TurnResult) => void;
    onError: (errMessage: string) => void;
    // Lets chat.gateway.ts's per-turn watchdog actually cancel an
    // abandoned generation instead of merely giving up on waiting for it —
    // see the Step 9 try/catch below for what this fixes.
    signal?: AbortSignal;
  }) {
    try {
      const {
        conversationId,
        userId,
        userText,
        isRegenerate,
        isFastForward,
        onChunk,
        onStart,
        onEnd,
        onError,
        signal,
      } = params;

      // ─── Step 1: Session Load ────────────────────────────────────────────
      // Latency: every await here sits directly in front of the first
      // visible token, so independent lookups run concurrently rather than
      // as sequential round-trips. conversation/user depend only on the
      // incoming params, not on each other's result.
      const [conversation, initialUser] = await Promise.all([
        this.conversationRepo.findOne({
          where: { id: conversationId, user_id: userId },
        }),
        this.userRepo.findOne({ where: { id: userId } }),
      ]);
      if (!conversation) return onError('Conversation not found');
      if (!initialUser) return onError('User not found');
      let user = initialUser;

      // story→characters is a genuine dependency chain (characters are
      // filtered by story.id), but the recent-messages fetch only needs
      // conversation.id — it never needed to wait on story. Run it
      // concurrently with the story lookup instead of after it. The fetch
      // uses a fixed generous buffer rather than story.recent_messages_k
      // (which isn't known until story loads) — every story currently uses
      // the k=8 default, and precise `.slice(-k)` trimming happens later
      // once the real k is available (buildContext / rolling summarization),
      // so over-fetching a bit here is harmless.
      const RECENT_MESSAGES_FETCH_BUFFER = 40;
      const [story, initialRecentMessages] = await Promise.all([
        this.storyRepo.findOne({ where: { id: conversation.story_id } }),
        this.messageRepo.find({
          where: { conversation_id: conversation.id },
          order: { created_at: 'DESC' },
          take: RECENT_MESSAGES_FETCH_BUFFER,
        }),
      ]);
      if (!story) return onError('Story not found');
      const recentMessages = initialRecentMessages.reverse();

      // Load all characters for multi-character support
      const allCharacters = await this.characterRepo.find({
        where: { story_id: story.id },
      });
      const primaryCharacter =
        allCharacters.find((c) => c.is_primary) || allCharacters[0];

      if (!primaryCharacter)
        return onError('No characters found for this story');

      // Resolved once, here, and threaded through both prompt assembly AND
      // response parsing — previously buildPromptV2 derived this internally
      // and parseStructuredResponse/formatPartialForDisplay had no idea what
      // the player's name even was, which is exactly why nothing could
      // enforce "the AI must never voice the player" beyond a prompt
      // instruction the model doesn't always follow (see the dialogue-line
      // filter below, Step 10).
      const playerName =
        user.display_name ||
        user.username ||
        primaryCharacter.role_of_user ||
        story.player_role_name ||
        'Player';

      // Check completion
      if (conversation.is_completed || conversation.messages_remaining <= 0) {
        return onError(
          'This story has concluded. Start a new one from the catalog!',
        );
      }

      const isChallenge =
        story.content_type === 'challenge' || story.is_challenge;

      // ─── Step 2: Pre-generation Guards ──────────────────────────────────
      // Dynamic daily limit reset & check
      user = await this.billingService.checkAndResetDailyLimit(user);

      let isSubscribed = user.subscription_status === 'trial' || user.subscription_status === 'active';
      let limit = user.subscription_limit || 0;
      let hasLimitRemaining = isSubscribed && (user.daily_messages_sent < limit);

      if (!hasLimitRemaining) {
        // If daily limit has been exhausted (or they are not subscribed), they must use coins.
        // We verify if they authorized coin deduction via useCoinsBypass flag.
        if (isSubscribed && !params.useCoinsBypass) {
          return onError(
            `LIMIT_EXHAUSTED: Daily limit of ${limit} messages reached. Requires ${story.cost_per_message} coins per turn.`,
          );
        }

        // Coin check
        if (user.coin_balance < story.cost_per_message) {
          return onError(
            `Insufficient coins. Requires ${story.cost_per_message} coins per turn.`,
          );
        }
      }

      // ─── Step 3: Recent Messages (L1 Memory) ─────────────────────────────
      // Already fetched above, in parallel with story — k is only knowable
      // now that story has loaded, everything downstream is unchanged.
      const k = story.recent_messages_k || 8;

      let triggeringUserMsg: MessageEntity | null = null;

      if (isRegenerate) {
        if (
          recentMessages.length > 0 &&
          recentMessages[recentMessages.length - 1].role === 'assistant'
        ) {
          const lastMsg = recentMessages.pop();
          if (lastMsg) await this.messageRepo.delete(lastMsg.id);
        }
      } else if (!isFastForward && userText) {
        triggeringUserMsg = await this.messageRepo.save(
          this.messageRepo.create({
            conversation_id: conversation.id,
            role: 'user',
            content: userText,
          }),
        );
        recentMessages.push(triggeringUserMsg);
        if (conversation.messages_remaining > 0) {
          conversation.messages_remaining -= 1;
        }
        // First real player message in this conversation — this is the
        // actual "I'm engaged in this story" signal, not just having
        // opened it and seen the auto-generated intro. Saved along with
        // the rest of conversation's state a few lines down.
        conversation.player_engaged = true;
      }

      // ─── Step 4: Intent Engine (v2) ──────────────────────────────────────
      // Deterministic rule/pattern matching first; LLM classifier only on genuine ambiguity
      const currentSceneData = this.getCurrentSceneData(story, conversation);
      const intentResult = this.runIntentEngine(
        userText,
        currentSceneData,
        isFastForward,
      );

      // ─── Step 5: Pre-turn Rule Engine — Trigger check ────────────────────
      const triggerResult = this.checkTriggers(story, conversation);
      let sceneChanged = false;
      let newSceneName: string | undefined;

      if (triggerResult.sceneTransition) {
        this.markSceneCompleted(conversation, conversation.current_scene_id);
        conversation.current_scene = triggerResult.sceneTransition.name;
        conversation.current_scene_id = triggerResult.sceneTransition.id;
        conversation.scene_objective = triggerResult.sceneTransition.objective;
        sceneChanged = true;
        newSceneName = triggerResult.sceneTransition.name;
      }

      const pendingEndingId = (conversation.hidden_flags || {})
        .pending_ending_scene as string | undefined;
      if (!sceneChanged && pendingEndingId) {
        const endingScene = (story.scenes || []).find(
          (s) => s.id === pendingEndingId && s.is_ending,
        );
        const floor =
          story.min_messages_before_ending ??
          this.DEFAULT_MIN_MESSAGES_BEFORE_ENDING;
        if (
          endingScene &&
          (conversation.message_count >= floor ||
            this.isStoryCompletionGoalMet(story, conversation))
        ) {
          this.markSceneCompleted(conversation, conversation.current_scene_id);
          conversation.current_scene = endingScene.name;
          conversation.current_scene_id = endingScene.id;
          conversation.scene_objective = endingScene.objective;
          sceneChanged = true;
          newSceneName = endingScene.name;
        }
      }
      if (sceneChanged && (conversation.hidden_flags || {}).pending_ending_scene) {
        const { pending_ending_scene: _done, ...restFlags } =
          conversation.hidden_flags || {};
        conversation.hidden_flags = restFlags;
      }

      if (triggerResult.variableUpdates) {
        const vars = conversation.current_variables || {};
        for (const [key, delta] of Object.entries(
          triggerResult.variableUpdates,
        )) {
          vars[key] = (vars[key] || 0) + delta;
        }
        conversation.current_variables = vars;
      }

      if (triggerResult.firedTriggerIds.length > 0) {
        conversation.fired_trigger_ids = [
          ...(conversation.fired_trigger_ids || []),
          ...triggerResult.firedTriggerIds,
        ];
      }

      // ─── Step 6: Check Consequence Queue ────────────────────────────────
      const firedConsequences = this.checkConsequenceQueue(conversation, story);

      // ─── Step 7: Context Builder ─────────────────────────────────────────
      // Determines which characters, facts, world state keys are relevant to current scene
      const contextData = this.buildContext({
        story,
        conversation,
        allCharacters,
        recentMessages,
        k,
        firedConsequences,
      });

      // ─── Step 8: Prompt Assembly v2 ──────────────────────────────────────
      // Static prefix (cacheable) + Dynamic tail (rebuilt each turn)
      const isFirstTurn = conversation.message_count === 0;
      const prompt = this.buildPromptV2({
        story,
        user,
        contextData,
        primaryCharacter,
        conversation,
        isFastForward,
        isFirstTurn,
        userText,
        intentResult,
        isChallenge,
        playerName,
      });

      const assistantMessageId = 'msg_' + Date.now();
      onStart(assistantMessageId);

      // ─── Step 9: Writer LLM Call ─────────────────────────────────────────
      // The reply is plain, human-readable text (narration + "Name: dialogue"
      // lines) followed by a delimited machine-readable state block.
      //
      // What's forwarded live is NOT the raw model output — it's the raw
      // output run, on every chunk, through the exact same
      // parse-then-consolidate-then-budget pipeline (parsePartialStructured
      // + consolidateAndBudget) that produces the FINAL saved/displayed
      // text below. That's what makes this a root-cause fix rather than a
      // tuned-margin workaround: the live preview is mathematically a
      // strict prefix of the final text — it can only ever grow toward the
      // final shape, never overshoot it and have to visibly shrink once
      // streaming ends. A fragment that isn't unambiguously complete yet
      // (narration missing its closing asterisk, a dialogue line missing
      // its closing quote) is simply left out of the formatted-so-far
      // output until it completes, rather than guessed at.
      let rawResponse = '';

      // Bounded retry — but ONLY when the failed attempt never forwarded a
      // single chunk to the player. Once real content has streamed,
      // retrying would call onChunk again from a fresh, unrelated attempt
      // through the same channel — exactly the "content silently swapped
      // mid-stream" bug fixed previously. This retry exists purely to
      // absorb transient failures (a dropped connection on the very first
      // byte, a momentary 429) that happen before the player has seen
      // anything yet, so a one-off blip doesn't have to surface as a
      // visible error at all. Each attempt gets its own fresh
      // streamBuffer/stateMarkerSeen/lastForwardedFormatted — those are
      // per-generation-attempt state, not per-turn.
      const MAX_LLM_ATTEMPTS = 3;
      const LLM_RETRY_BACKOFF_MS = 500;
      let succeeded = false;
      let lastLlmError: unknown;

      for (let attempt = 1; attempt <= MAX_LLM_ATTEMPTS; attempt++) {
        let streamBuffer = '';
        let stateMarkerSeen = false;
        let lastForwardedFormatted = '';
        let chunkStreamedThisAttempt = false;

        let promptForAttempt = prompt;
        let optionsForAttempt: { temperature?: number; frequency_penalty?: number; useFallbackModel?: boolean } | undefined;

        if (attempt > 1) {
          promptForAttempt = `${prompt}\n\nCRITICAL RETRY INSTRUCTION: The previous generation was rejected because it repeated the exact same or very similar narration/dialogue as the last turn. You MUST move the scene forward chronologically, change the physical action/narration, and change the characters' dialogue to advance the story. Do NOT repeat or copy sentences, movements, or dialogue from the RECENT HISTORY.`;
          optionsForAttempt = {
            temperature: 0.85,
            frequency_penalty: 0.7,
            // Last attempt switches to the backup model: if the primary
            // returned empty/repeated text twice, a different model is far
            // more likely to succeed than a third roll of the same one.
            useFallbackModel: attempt === MAX_LLM_ATTEMPTS,
          };
        }

        try {
          rawResponse = await this.streamLLMResponse(
            promptForAttempt,
            (chunk) => {
              if (signal?.aborted) return; // don't bother formatting/forwarding chunks nobody will see
              chunkStreamedThisAttempt = true;
              streamBuffer += chunk;
              if (stateMarkerSeen) return; // rest of the stream is withheld/dropped

              const markerIdx = streamBuffer.indexOf(this.STATE_MARKER);
              let displayPartSoFar: string;
              if (markerIdx === -1) {
                // Hold back a tail as long as the marker itself, so we never leak
                // a partially-arrived marker (e.g. "...<<<STA") into parsing.
                displayPartSoFar = streamBuffer.slice(
                  0,
                  Math.max(0, streamBuffer.length - this.STATE_MARKER.length),
                );
              } else {
                stateMarkerSeen = true;
                displayPartSoFar = streamBuffer.slice(0, markerIdx);
              }

              // Run the raw partial text through the SAME consolidate-and-budget
              // pipeline the final saved/displayed text uses (formatPartialForDisplay
              // — this was already built for exactly this purpose but was never
              // actually wired in here; the live preview was forwarding completely
              // raw, unformatted, unbudgeted text instead). That mismatch is the
              // real cause of the "message suddenly shrinks right as it finishes"
              // report: the raw streamed text has no word/block cap, so it can be
              // longer or differently shaped than the final text, and the
              // visible swap from the streaming bubble to the final message
              // bubble then looks like a sudden shrink. Formatting live means
              // both are the same shape by construction — the live preview is a
              // strict prefix of the final text, never a superset of it.
              const cleanText = this.formatPartialForDisplay(
                displayPartSoFar,
                playerName,
                allCharacters.map((c) => c.name),
              );
              if (
                cleanText.length > lastForwardedFormatted.length &&
                cleanText.startsWith(lastForwardedFormatted)
              ) {
                onChunk(cleanText.slice(lastForwardedFormatted.length));
                lastForwardedFormatted = cleanText;
              }
              // If the freshly-formatted text ISN'T a clean append of what's
              // already been shown (a rare re-grouping as more context arrives,
              // e.g. a dialogue block getting merged into an earlier one once a
              // repeat speaker is recognized), simply hold off forwarding this
              // tick rather than sending a correction the client can't apply
              // cleanly — nothing wrong gets shown, and the next tick that IS a
              // clean extension catches the preview back up. The authoritative
              // ai_message_end/full_text event still finalizes correctly either way.
            },
            signal,
            optionsForAttempt,
          );

          // Validate and parse the generation to run repetition checks
          let parsedResponse: StructuredStoryResponse | null = null;
          let newDisplayText = '';
          try {
            parsedResponse = this.parseStructuredResponse(
              rawResponse,
              primaryCharacter.name,
              playerName,
              allCharacters.map((c) => c.name),
            );
            newDisplayText = this.formatStructuredResponseForDisplay(parsedResponse);
          } catch {
            newDisplayText = this.validateAndSanitizeResponse(
              rawResponse,
              userText,
              primaryCharacter.role_of_user,
            );
          }

          newDisplayText = this.validateAndSanitizeResponse(
            newDisplayText,
            userText,
            primaryCharacter.role_of_user,
          );

          // Get the last 3 assistant messages in history to verify similarity
          const pastAssistantMsgs = [...recentMessages]
            .reverse()
            .filter((m) => m.role === 'assistant')
            .slice(0, 3);

          for (const pastMsg of pastAssistantMsgs) {
            const prevText = pastMsg.content;
            const overallSim = this.getWordSimilarity(newDisplayText, prevText);

            const newNarration = this.getNarrationText(newDisplayText);
            const prevNarration = this.getNarrationText(prevText);
            const narrationSim = newNarration && prevNarration 
              ? this.getWordSimilarity(newNarration, prevNarration) 
              : 0;

            if (overallSim > 0.70 || narrationSim > 0.75) {
              this.logger.warn(
                `Repetition detected in generation (attempt ${attempt}) against past message (ID: ${pastMsg.id}): overall sim: ${overallSim.toFixed(2)}, narration sim: ${narrationSim.toFixed(2)}.`,
              );
              throw new Error('REPETITION_DETECTED');
            }
          }

          succeeded = true;
          break;
        } catch (llmError) {
          lastLlmError = llmError;
          if (llmError instanceof Error && llmError.message === 'EMPTY_GENERATION') {
            this.logger.warn(
              `Empty display text on attempt ${attempt} (raw ${rawResponse?.length ?? 0} chars): ${JSON.stringify((rawResponse || '').slice(0, 300))}`,
            );
          }
          const isRepetition =
            llmError instanceof Error &&
            (llmError.message === 'REPETITION_DETECTED' ||
              llmError.message === 'EMPTY_GENERATION');
          const canRetry =
            (!chunkStreamedThisAttempt || isRepetition) &&
            attempt < MAX_LLM_ATTEMPTS &&
            !signal?.aborted;
          if (!canRetry) break;

          this.logger.warn(
            `LLM attempt ${attempt} failed ${isRepetition ? 'due to repetition check' : 'before any content streamed'} for conversation ${conversationId} — retrying: ${llmError}`,
          );

          if (isRepetition) {
            // Signal the client to reset typing indicator and clear the streaming text buffer
            onStart(assistantMessageId);
          }

          await new Promise((resolve) =>
            setTimeout(resolve, LLM_RETRY_BACKOFF_MS),
          );
        }
      }

      if (!succeeded) {
        // ROOT CAUSE of "response grows huge then turns into unrelated
        // text/characters" and the "Jannat in a cafeteria" scene-bleed
        // report: streamLLMResponse used to silently swallow ANY failure
        // here (a mid-stream stall, a provider rate-limit, a dropped
        // connection) and fall back to a hardcoded OFFLINE MOCK reply —
        // using the SAME onChunk the real call had already been streaming
        // real tokens through. The player would see genuine story content
        // streaming in, then watch it silently get replaced by unrelated
        // canned text, which then got saved to message history and
        // corrupted every future turn's context. A failed generation must
        // surface as an honest error the player can retry, never a
        // fabricated "successful" reply. (The one exception — genuinely no
        // LLM provider configured at all — is handled inside
        // streamLLMResponse itself via the offline simulator, and never
        // reaches this point.)
        this.logger.warn(
          `LLM generation failed for conversation ${conversationId} after retry: ${lastLlmError}`,
        );
        return onError(
          'The story engine had trouble generating a reply. Please try again.',
        );
      }

      // ─── Step 10: Output Validation & Parsing ────────────────────────────
      const isChallengeTurn = isChallenge;

      let structuredResponse: StructuredStoryResponse | null = null;
      let displayText: string;

      try {
        structuredResponse = this.parseStructuredResponse(
          rawResponse,
          primaryCharacter.name,
          playerName,
          allCharacters.map((c) => c.name),
        );
        displayText =
          this.formatStructuredResponseForDisplay(structuredResponse);
      } catch {
        displayText = this.validateAndSanitizeResponse(
          rawResponse,
          userText,
          primaryCharacter.role_of_user,
        );
        structuredResponse = null;
      }

      displayText = this.validateAndSanitizeResponse(
        displayText,
        userText,
        primaryCharacter.role_of_user,
      );

      // Collapse any sentence/phrase repetition loops in the final text (fallback path guard)
      displayText = this.collapseRepeatedPhrases(displayText);

      // Deterministic length backstop for the unstructured fallback path —
      // when parseStructuredResponse throws, none of the narration/dialogue
      // word caps inside it ran, so the raw model output (which is exactly
      // the "wall of text" failure mode reported) reaches the player
      // unclamped otherwise. The structured path already caps itself below.
      if (!structuredResponse) {
        displayText = this.truncateToWordBudget(
          displayText,
          this.TOTAL_TURN_WORD_BUDGET,
        );
      }

      // Score delta now travels inside the STATE block (`score_delta`) instead
      // of the old standalone `[SCORE_DELTA: ...]` tag — one parse path, and
      // it never has to wait outside the streamed text to be extracted.
      const rawScoreDelta = structuredResponse?.storySuggestions?.score_delta;
      const scoreDelta =
        isChallengeTurn && typeof rawScoreDelta === 'number'
          ? Math.max(-3, Math.min(3, Math.round(rawScoreDelta)))
          : 0;

      // ─── Step 11: State Commit ────────────────────────────────────────────
      const vars = conversation.current_variables || {};
      const worldState = { ...(conversation.world_state || {}) };
      const charRuntimeState = {
        ...(conversation.character_runtime_state || {}),
      };

      if (structuredResponse?.storySuggestions) {
        const sugg = structuredResponse.storySuggestions;

        // Apply variable updates (clamped to story-defined min/max)
        if (sugg.variable_updates) {
          for (const [key, delta] of Object.entries(sugg.variable_updates)) {
            // Exact key match is the normal path now that the prompt shows
            // the model its exact key. This fallback (case-insensitive
            // match against name OR label) is defensive resilience for
            // whenever the model still doesn't comply exactly — a fuzzy
            // match beats silently discarding a real, intended update.
            const varDef =
              (story.variables || []).find((v) => v.name === key) ||
              (story.variables || []).find(
                (v) =>
                  v.name?.toLowerCase() === key.toLowerCase() ||
                  v.label?.toLowerCase() === key.toLowerCase(),
              );
            if (varDef) {
              const current = vars[varDef.name] ?? varDef.initial_value ?? 0;
              const configuredMaxDelta =
                story.genre_config?.max_delta_per_turn ?? 10;
              // Defense-in-depth: genre_config.max_delta_per_turn is a single
              // per-story number, but a story can define variables on very
              // different scales (e.g. a 0-100 "trust" alongside a 0-10
              // "evidence counter"). Without this, a configured delta that's
              // fine for a wide-range variable can let a narrow-range one
              // (like a 0-10 counter gating a story's ending scene) jump
              // from its floor to its ceiling in a single turn, defeating
              // any intended gradual-escalation pacing and the completion
              // triggers built on top of it. Cap the effective delta to at
              // most ~20% of the variable's OWN (max-min) range, regardless
              // of what the story's genre_config allows.
              const varRange = (varDef.max ?? 100) - (varDef.min ?? -100);
              const rangeCap = Math.max(1, Math.round(varRange * 0.2));
              const maxDelta = Math.min(configuredMaxDelta, rangeCap);
              const clampedDelta = Math.max(
                -maxDelta,
                Math.min(maxDelta, delta),
              );
              let newVal = Math.min(
                varDef.max ?? 100,
                Math.max(varDef.min ?? -100, current + clampedDelta),
              );
              // Pacing ceiling for "progress" variables. Playtests showed the
              // model awarding the maximum delta on nearly every engaged
              // turn, so a 0-100 progress bar hit 100 by message ~15 in a
              // story built for ~75 — every gate opened at once and the rest
              // of the story had nothing left to earn. A progress variable
              // may now only climb as far as the story has actually
              // unfolded: from its starting value to its max, spread evenly
              // across the messages before the ending floor. Downward moves
              // and risk/resource variables are unaffected.
              if (varDef.role === 'progress' && clampedDelta > 0) {
                const start = varDef.initial_value ?? 0;
                const top = varDef.max ?? 100;
                const arc =
                  story.min_messages_before_ending ||
                  story.target_message_count ||
                  60;
                const progressShare = Math.min(
                  1,
                  (conversation.message_count + 4) / Math.max(1, arc),
                );
                const ceiling = Math.round(
                  start + (top - start) * progressShare,
                );
                if (newVal > ceiling) newVal = Math.max(current, ceiling);
              }
              vars[varDef.name] = newVal;
            }
          }
        }

        // Apply world state updates
        if (sugg.world_state_updates) {
          Object.assign(worldState, sugg.world_state_updates);
        }

        // Apply character runtime state updates
        if (sugg.character_state_updates) {
          for (const [charName, update] of Object.entries(
            sugg.character_state_updates,
          )) {
            const existing = charRuntimeState[charName] || {
              trust: 50,
              fear: 0,
              energy: 100,
            };
            charRuntimeState[charName] = {
              ...existing,
              ...(update.mood ? { mood: update.mood } : {}),
              ...(update.goal ? { goal: update.goal } : {}),
              ...(update.secrets
                ? { secrets: [...(existing.secrets || []), ...update.secrets] }
                : {}),
              trust: Math.min(
                100,
                Math.max(0, (existing.trust ?? 50) + (update.trust_delta ?? 0)),
              ),
              fear: Math.min(
                100,
                Math.max(0, (existing.fear ?? 0) + (update.fear_delta ?? 0)),
              ),
              energy: Math.min(
                100,
                Math.max(
                  0,
                  (existing.energy ?? 100) + (update.energy_delta ?? 0),
                ),
              ),
            };
          }
        }

        // Save memories with scene tags (L3 + L4)
        if (sugg.memories && sugg.memories.length > 0) {
          for (const fact of sugg.memories.slice(0, 2)) {
            await this.memoryFactRepo.save(
              this.memoryFactRepo.create({
                conversation_id: conversation.id,
                fact,
                scene_tags: [
                  conversation.current_scene_id || '',
                  conversation.current_scene || '',
                ].filter(Boolean),
                character_key: undefined, // general memory
                added_at_turn: conversation.message_count,
              }),
            );
            // Also add to tagged facts on conversation for faster context building
            const taggedFacts = conversation.discovered_facts_tagged || [];
            taggedFacts.push({
              fact,
              scene_tags: [
                conversation.current_scene_id || '',
                conversation.current_scene || '',
              ].filter(Boolean),
              added_at_turn: conversation.message_count,
            });
            conversation.discovered_facts_tagged = taggedFacts.slice(-50); // keep last 50
          }
        }

        // Enqueue new consequence if LLM proposed one
        if (sugg.new_consequence) {
          const consequences = conversation.scheduled_consequences || [];
          consequences.push({
            id: `cons_${Date.now()}`,
            created_at_turn: conversation.message_count,
            trigger_type: sugg.new_consequence.trigger_type,
            trigger_value: sugg.new_consequence.trigger_value,
            consequence_text: sugg.new_consequence.consequence_text,
            fired: false,
          });
          conversation.scheduled_consequences = consequences;
        }

        // Handle scene transition suggestion (advisory — validated against exit_conditions)
        if (sugg.scene_transition && !sceneChanged) {
          const targetScene = (story.scenes || []).find(
            (s) =>
              s.id === sugg.scene_transition ||
              s.name === sugg.scene_transition,
          );
          // Never honor the model suggesting a scene the player has already
          // completed and left — this is what actually stops a hallucinated
          // or context-lost turn from silently repeating an earlier scene.
          // Only applies to this LLM-suggested path; a deterministic,
          // admin-authored trigger sending the player back on purpose is
          // left alone below (that's a deliberate design choice, not a bug).
          const alreadyCompleted =
            !!targetScene &&
            (conversation.completed_scene_ids || []).includes(targetScene.id);
          if (alreadyCompleted) {
            this.logger.warn(
              `Ignored scene_transition to already-completed scene "${sugg.scene_transition}" for conversation ${conversation.id} — staying on current scene.`,
            );
          }
          const exitOk =
            !!targetScene &&
            !alreadyCompleted &&
            this.areExitConditionsMet(currentSceneData, conversation);
          // An ending suggested by the model is queued, not applied: the
          // next turn opens in the ending scene and its reply is the finale.
          if (exitOk && targetScene.is_ending) {
            conversation.hidden_flags = {
              ...(conversation.hidden_flags || {}),
              pending_ending_scene: targetScene.id,
            };
          } else if (exitOk) {
            this.markSceneCompleted(
              conversation,
              conversation.current_scene_id,
            );
            conversation.current_scene = targetScene.name;
            conversation.current_scene_id = targetScene.id;
            conversation.scene_objective = targetScene.objective;
            sceneChanged = true;
            newSceneName = targetScene.name;
          }
        }

        // Track unlocked events
        if (sugg.events && sugg.events.length > 0) {
          conversation.unlocked_events = [
            ...(conversation.unlocked_events || []),
            ...sugg.events,
          ];
        }
      }

      // Commit state
      conversation.current_variables = vars;
      conversation.world_state = worldState;
      conversation.character_runtime_state = charRuntimeState;

      // Challenge scoring
      if (isChallengeTurn) {
        conversation.progress_value += scoreDelta;
        if (triggeringUserMsg) {
          triggeringUserMsg.score_delta = scoreDelta;
          await this.messageRepo.save(triggeringUserMsg);
        }
        if (conversation.progress_value >= story.win_threshold) {
          conversation.is_completed = true;
          conversation.result = 'win';
        } else if (
          conversation.progress_value <= story.lose_threshold ||
          conversation.messages_remaining <= 0
        ) {
          conversation.is_completed = true;
          conversation.result = 'lose';
        }
      } else {
        if (userText && userText.length > 8) {
          conversation.trust_score = Math.min(
            100,
            (conversation.trust_score || 50) + 2,
          );
        }
      }

      // Story-mode completion: if the scene the player just landed in (via
      // the LLM-suggested transition above) is authored as an ending scene,
      // close the conversation out. Challenge win/lose (above) always takes
      // priority — this only fires if that block didn't already resolve it.
      this.applySceneEndingIfNeeded(story, conversation);

      // Timeline milestone
      if (sceneChanged) {
        const timeline = conversation.timeline || [];
        timeline.push({
          turn: conversation.message_count,
          event: `Scene: ${newSceneName}`,
          timestamp: new Date().toISOString(),
        });
        conversation.timeline = timeline;
      }

      // Deduct coins or increment daily messages limit count
      isSubscribed = user.subscription_status === 'trial' || user.subscription_status === 'active';
      limit = user.subscription_limit || 0;
      hasLimitRemaining = isSubscribed && (user.daily_messages_sent < limit);

      if (hasLimitRemaining) {
        user.daily_messages_sent += 1;
        await this.userRepo.save(user);
      } else {
        user.coin_balance -= story.cost_per_message;
        await this.userRepo.save(user);
        await this.transactionRepo.save(
          this.transactionRepo.create({
            user_id: user.id,
            type: 'spend',
            amount: -story.cost_per_message,
            reason: `Turn in "${story.title}"`,
            conversation_id: conversation.id,
          }),
        );
      }

      // Save assistant message — structured_content lets the client render
      // this turn as one grouped card on reload without regex-parsing
      // `content` back into narration/dialogue.
      await this.messageRepo.save(
        this.messageRepo.create({
          conversation_id: conversation.id,
          role: 'assistant',
          content: displayText,
          structured_content: structuredResponse
            ? {
                narration: structuredResponse.narration,
                dialogue: structuredResponse.dialogue,
              }
            : undefined,
        }),
      );

      conversation.message_count += 1;
      conversation.turns_since_last_summary += 1;
      conversation.last_active = new Date();
      await this.conversationRepo.save(conversation);

      // ─── Step 12: Post-turn Rule Engine check (exit conditions) ─────────
      // Check if scene should advance based on updated state
      const postTurnTrigger = this.checkTriggers(story, conversation, {
        deferEndings: true,
      });
      if (postTurnTrigger.sceneTransition && !sceneChanged) {
        this.markSceneCompleted(conversation, conversation.current_scene_id);
        conversation.current_scene = postTurnTrigger.sceneTransition.name;
        conversation.current_scene_id = postTurnTrigger.sceneTransition.id;
        conversation.scene_objective =
          postTurnTrigger.sceneTransition.objective;
        sceneChanged = true;
        newSceneName = postTurnTrigger.sceneTransition.name;
        conversation.fired_trigger_ids = [
          ...(conversation.fired_trigger_ids || []),
          ...postTurnTrigger.firedTriggerIds,
        ];
        // A deterministic trigger can land the player on an ending scene
        // just as easily as the LLM-suggested path above — check here too
        // before persisting, so both routes into a finale are covered.
        this.applySceneEndingIfNeeded(story, conversation);
        await this.conversationRepo.save(conversation);
      }

      // ─── Step 13: Adaptive Summarization Trigger ──────────────────────────
      // Async-ish: check if we should summarize after this turn
      // (runs before returning so the summary is ready for the NEXT turn)
      const shouldSummarize = this.shouldTriggerSummarization(
        conversation,
        story,
        recentMessages,
      );
      if (shouldSummarize) {
        try {
          await this.performRollingSummarization(
            conversation,
            story,
            recentMessages,
          );
        } catch (e) {
          this.logger.warn('Summarization failed (non-fatal):', e);
        }
      }

      // Choices for whatever scene the player is in NOW (post any transition
      // this turn) — lets the client render tappable reply chips.
      const postTurnSceneData = this.getCurrentSceneData(story, conversation);

      // Filter choices to exclude those already selected by the user in this conversation
      const userMessages = await this.messageRepo.find({
        where: { conversation_id: conversation.id, role: 'user' },
        select: { content: true },
      });
      const sentTexts = new Set(
        userMessages.map((m) => m.content.trim().toLowerCase()),
      );
      const availableChoices = (postTurnSceneData?.choices || []).filter(
        (c: any) => c.text && !sentTexts.has(c.text.trim().toLowerCase()),
      );

      onEnd({
        fullText: displayText,
        structuredResponse,
        updatedCoins: user.coin_balance,
        scoreDelta: isChallengeTurn ? scoreDelta : 0,
        progressValue: conversation.progress_value,
        messagesRemaining: conversation.messages_remaining,
        updatedVariables: conversation.current_variables,
        sceneChanged,
        newSceneName,
        sceneObjective: conversation.scene_objective,
        firedConsequences: firedConsequences.map((c) => c.consequence_text),
        characterState: conversation.character_runtime_state,
        worldState: conversation.world_state,
        availableChoices,
        isCompleted: conversation.is_completed,
        result: conversation.result,
      });
    } catch (error) {
      this.logger.error('Error in processTurn:', error);
      params.onError('Internal story engine error. Please try again.');
    }
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // STEP 2: Intent Engine — Deterministic rule/pattern classification
  // LLM classifier only called when code-layer genuinely can't decide
  // ═══════════════════════════════════════════════════════════════════════════

  private runIntentEngine(
    userText: string | undefined,
    currentSceneData: Record<string, any> | null,
    isFastForward?: boolean,
  ): IntentResult {
    if (isFastForward) {
      return {
        intentType: 'action',
        confidence: 1.0,
        requiresLLMClassifier: false,
      };
    }

    if (!userText || userText.trim().length === 0) {
      return {
        intentType: 'free_text',
        confidence: 0.5,
        requiresLLMClassifier: false,
      };
    }

    const text = userText.trim().toLowerCase();

    // 1. Check if it matches an authored scene choice
    const choices = currentSceneData?.choices || [];
    for (const choice of choices) {
      const choiceText = (choice.text || '').toLowerCase();
      const similarity = this.computeStringSimilarity(text, choiceText);
      if (
        similarity > 0.75 ||
        text.includes(choiceText.substring(0, Math.min(20, choiceText.length)))
      ) {
        return {
          resolvedChoice: choice,
          intentType: 'choice',
          confidence: similarity,
          requiresLLMClassifier: false,
        };
      }
    }

    // 2. Rule-based intent patterns
    const hostilePatterns = [
      /\b(shut up|get out|hate you|go away|idiot|stupid|dumb|useless|loser|kys|maro|behen|gaali)\b/i,
      /anger|gusse|nahi chahiye|chhod do|mat karo|mat bolo/i,
    ];
    const flirtyPatterns = [
      /\b(cute|beautiful|gorgeous|lovely|handsome|pretty|attractive|hot|charming|pyaari|sundar|dilchasp)\b/i,
      /like you|pasand|mohabbat|pyaar|dil mein|tumse mil|date|coffee|time spend/i,
    ];
    const smalltalkPatterns = [
      /^(haan|nahi|ok|okay|theek hai|hmm|kya|sach mein|really|wow|oh|aha|no|yes|sure|right|got it|i see)[\s.!?]*$/i,
      /\b(how are you|kaise ho|kya haal|kaisa chal|sab theek|fine|good|bad|tired|bored)\b/i,
    ];
    const questionPatterns = [
      /^(kya|kyun|kaise|kaun|kahan|kab|kitna|kitni|which|what|why|how|who|where|when|is it|do you|can you)\b/i,
      /\?$/,
    ];

    for (const p of hostilePatterns) {
      if (p.test(text))
        return {
          intentType: 'hostile',
          confidence: 0.85,
          requiresLLMClassifier: false,
        };
    }
    for (const p of flirtyPatterns) {
      if (p.test(text))
        return {
          intentType: 'flirty',
          confidence: 0.8,
          requiresLLMClassifier: false,
        };
    }
    for (const p of smalltalkPatterns) {
      if (p.test(text))
        return {
          intentType: 'smalltalk',
          confidence: 0.85,
          requiresLLMClassifier: false,
        };
    }
    for (const p of questionPatterns) {
      if (p.test(text))
        return {
          intentType: 'question',
          confidence: 0.8,
          requiresLLMClassifier: false,
        };
    }

    // 3. Check if message is very short (single word / exclamation) — almost always rule-resolvable
    const words = text.split(/\s+/).filter(Boolean);
    if (words.length <= 2) {
      return {
        intentType: 'action',
        confidence: 0.7,
        requiresLLMClassifier: false,
      };
    }

    // 4. Long/complex message or no clear match — escalate
    // (In production: call cheap LLM classifier with short output)
    return {
      intentType: 'free_text',
      confidence: 0.5,
      requiresLLMClassifier: words.length > 15,
    };
  }

  private computeStringSimilarity(a: string, b: string): number {
    if (a === b) return 1.0;
    if (a.length === 0 || b.length === 0) return 0.0;
    const longer = a.length > b.length ? a : b;
    const shorter = a.length > b.length ? b : a;
    if (longer.includes(shorter)) return shorter.length / longer.length;
    const commonChars = shorter
      .split('')
      .filter((c) => longer.includes(c)).length;
    return commonChars / longer.length;
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // STEP 4: Trigger Engine — 100% deterministic, no LLM
  // ═══════════════════════════════════════════════════════════════════════════

  // A single condition from either the legacy single-field trigger form or
  // one entry of the newer multi-condition `conditions` array — same shape,
  // evaluated the same way either way.
  private evaluateTriggerCondition(
    cond: {
      condition_type?: string;
      variable?: string;
      threshold?: number;
      event_id?: string;
    },
    vars: Record<string, number>,
    conversation: ConversationEntity,
  ): boolean {
    // Every branch below fails CLOSED (returns false / "not met") on
    // malformed authoring rather than silently defaulting missing fields
    // to 0/empty — a trigger with no `variable` used to fall back to
    // `vars[undefined] || 0`, meaning `0 >= threshold` could evaluate true
    // and fire an unintended scene_transition or variable_update on totally
    // invalid data. Skipping (never firing) is the only safe fallback here:
    // it can never itself produce a broken transition, it can only miss one
    // that a correctly-authored trigger would have caught elsewhere anyway.
    switch (cond.condition_type) {
      case 'variable_gte':
      case 'variable_lte': {
        if (
          !cond.variable ||
          typeof cond.threshold !== 'number' ||
          Number.isNaN(cond.threshold)
        ) {
          this.logger.warn(
            `Trigger condition '${cond.condition_type}' has an invalid/missing variable or threshold — skipping (treated as not met).`,
          );
          return false;
        }
        const value = vars[cond.variable] ?? 0;
        return cond.condition_type === 'variable_gte'
          ? value >= cond.threshold
          : value <= cond.threshold;
      }
      case 'message_count_gte':
        if (
          typeof cond.threshold !== 'number' ||
          Number.isNaN(cond.threshold)
        ) {
          this.logger.warn(
            `Trigger condition 'message_count_gte' has an invalid/missing threshold — skipping.`,
          );
          return false;
        }
        return conversation.message_count >= cond.threshold;
      case 'event_unlocked':
        if (!cond.event_id) {
          this.logger.warn(
            `Trigger condition 'event_unlocked' is missing event_id — skipping.`,
          );
          return false;
        }
        return (conversation.unlocked_events || []).includes(cond.event_id);
      default:
        return false;
    }
  }

  private checkTriggers(
    story: StoryEntity,
    conversation: ConversationEntity,
    opts: { deferEndings?: boolean } = {},
  ): {
    sceneTransition?: {
      id: string;
      name: string;
      objective: string;
      location: string;
    };
    variableUpdates?: Record<string, number>;
    firedTriggerIds: string[];
  } {
    const triggers = story.triggers || [];
    const vars = conversation.current_variables || {};
    const fired = conversation.fired_trigger_ids || [];
    const firedNow: string[] = [];
    const minMessagesFloor =
      story.min_messages_before_ending ??
      this.DEFAULT_MIN_MESSAGES_BEFORE_ENDING;

    // Multiple triggers could theoretically match the same turn (e.g. a
    // "win" ending and a "lose" ending both conditionally true at once) —
    // track every candidate scene_transition and let `priority` (default 0,
    // authored on the trigger) decide which one actually wins, instead of
    // silently taking whichever happened to be last in the array.
    let bestSceneTransition: { scene: any; priority: number } | undefined;
    const variableUpdates: Record<string, number> = {};

    for (const trigger of triggers) {
      if (trigger.once && fired.includes(trigger.id)) continue;

      // Optional scene scoping. Triggers are otherwise global, so a
      // "go to scene 3" trigger could fire while the player was still in
      // scene 1 and skip scene 2 entirely. `from_scene` (a scene id) limits
      // a trigger to one scene; untouched triggers behave exactly as before.
      if (
        trigger.from_scene &&
        trigger.from_scene !== conversation.current_scene_id
      )
        continue;
      if (
        trigger.action_type === 'scene_transition' &&
        (trigger.action_value === conversation.current_scene_id ||
          (conversation.completed_scene_ids || []).includes(
            trigger.action_value,
          ))
      )
        continue;

      // The multi-condition (AND) form takes precedence when authored;
      // otherwise fall back to the trigger's own single condition_type/
      // variable/threshold/event_id fields (fully backward compatible with
      // every trigger authored before this existed).
      const conditions: Array<{
        condition_type?: string;
        variable?: string;
        threshold?: number;
        event_id?: string;
      }> =
        Array.isArray(trigger.conditions) && trigger.conditions.length > 0
          ? trigger.conditions
          : [
              {
                condition_type: trigger.condition_type,
                variable: trigger.variable,
                threshold: trigger.threshold,
                event_id: trigger.event_id,
              },
            ];

      const conditionMet = conditions.every((c) =>
        this.evaluateTriggerCondition(c, vars, conversation),
      );
      if (!conditionMet) continue;

      if (trigger.action_type === 'scene_transition') {
        if (!trigger.action_value) {
          this.logger.warn(
            `Trigger ${trigger.id} has action_type 'scene_transition' but no action_value (target scene id) — skipping rather than producing a broken transition.`,
          );
          continue;
        }
        const targetScene = (story.scenes || []).find(
          (s) => s.id === trigger.action_value,
        );
        if (!targetScene) {
          this.logger.warn(
            `Trigger ${trigger.id} points scene_transition at '${trigger.action_value}', which doesn't match any scene id in this story — skipping.`,
          );
          continue;
        }

        // Universal pacing floor: a scene flagged is_ending can't be reached
        // via a trigger until the conversation has run at least this many
        // messages. The trigger simply doesn't fire yet (and isn't marked
        // "fired", so a `once` trigger stays available) rather than ending
        // the story early — no matter how fast its variable conditions were
        // satisfied.
        const isGoalMet = this.isStoryCompletionGoalMet(story, conversation);
        if (
          targetScene.is_ending &&
          conversation.message_count < minMessagesFloor &&
          !isGoalMet
        )
          continue;
        // After a reply has already been written, landing on an ending scene
        // would close the story with no finale at all — the player just saw
        // an ordinary mid-scene reply and then "story completed". Leave it
        // unfired; the same conditions are re-checked before the NEXT turn,
        // whose reply is then written as the actual ending.
        if (targetScene.is_ending && opts.deferEndings) continue;

        firedNow.push(trigger.id);
        const priority =
          typeof trigger.priority === 'number' ? trigger.priority : 0;
        if (!bestSceneTransition || priority > bestSceneTransition.priority) {
          bestSceneTransition = { scene: targetScene, priority };
        }
      } else if (trigger.action_type === 'variable_update') {
        // A missing action_variable used to write to variableUpdates[undefined]
        // (the literal string key "undefined"), and a non-numeric action_delta
        // would inject NaN into a story variable permanently (every later
        // >=/<= comparison against that variable then silently breaks, since
        // NaN compares false to everything). Skip the trigger's effect
        // instead — safer to have one trigger quietly do nothing than to
        // corrupt conversation state for the rest of the story.
        if (
          !trigger.action_variable ||
          typeof trigger.action_delta !== 'number' ||
          Number.isNaN(trigger.action_delta)
        ) {
          this.logger.warn(
            `Trigger ${trigger.id} has action_type 'variable_update' but an invalid/missing action_variable or action_delta — skipping.`,
          );
          continue;
        }
        firedNow.push(trigger.id);
        variableUpdates[trigger.action_variable] = trigger.action_delta;
      }
    }

    return {
      sceneTransition: bestSceneTransition?.scene,
      variableUpdates:
        Object.keys(variableUpdates).length > 0 ? variableUpdates : undefined,
      firedTriggerIds: firedNow,
    };
  }

  // Story-mode had no real "the story is over" signal until now — a
  // Challenge closes out via win/lose thresholds, but a regular story just
  // kept accepting messages forever, even after the player reached what was
  // authored as the finale scene. Any scene flagged `is_ending: true` now
  // closes the conversation the moment the player lands in it, regardless
  // of which of the two scene-transition paths (LLM-suggested or
  // deterministic trigger) got them there. Never overwrites an
  // already-resolved conversation (e.g. a Challenge that just won/lost this
  // same turn) — win/lose always takes priority over a generic ending.
  private isStoryCompletionGoalMet(
    story: StoryEntity,
    conversation: ConversationEntity,
  ): boolean {
    const displayVars = (story.variables || []).filter((v: any) => v && v.display === true);
    const isMultiScene = story.scenes && story.scenes.length > 1;

    if (!isMultiScene) {
      // Single-scene stories finish when their PROGRESS variables are full.
      // Requiring every displayed bar at max meant a story with a "risk" or
      // "trust" bar could never end unless danger also maxed out. Stories
      // whose variables carry no role keep the old all-bars rule.
      const progressVars = (story.variables || []).filter(
        (v: any) => v && v.role === 'progress',
      );
      const goalVars = progressVars.length > 0 ? progressVars : displayVars;
      if (goalVars.length > 0) {
        const vars = conversation.current_variables || {};
        return goalVars.every((v: any) => {
          const val = typeof vars[v.name] === 'number' ? vars[v.name] : 0;
          const maxLimit = typeof v.max === 'number' ? v.max : 100;
          return val >= maxLimit;
        });
      }
      return false;
    }

    const nonEndingScenes = (story.scenes || []).filter((s) => !s.is_ending);
    if (nonEndingScenes.length > 0) {
      const done = conversation.completed_scene_ids || [];
      return nonEndingScenes.every((s) => done.includes(s.id));
    }

    return true;
  }

  private applySceneEndingIfNeeded(
    story: StoryEntity,
    conversation: ConversationEntity,
  ): void {
    if (conversation.is_completed) return;

    const isMultiScene = story.scenes && story.scenes.length > 1;

    if (!isMultiScene) {
      if (this.isStoryCompletionGoalMet(story, conversation)) {
        conversation.is_completed = true;
        conversation.result = 'completed';
        return;
      }
    }

    const scene = this.getCurrentSceneData(story, conversation);
    if (scene?.is_ending) {
      const minMessagesFloor =
        story.min_messages_before_ending ??
        this.DEFAULT_MIN_MESSAGES_BEFORE_ENDING;
      
      const isGoalMet = this.isStoryCompletionGoalMet(story, conversation);
      if (conversation.message_count < minMessagesFloor && !isGoalMet) return;

      conversation.is_completed = true;
      conversation.result = 'completed';
      return;
    }
  }

  // Records a scene as "done" the moment the player leaves it, regardless
  // of which of the three transition paths (LLM-suggested, pre-turn
  // trigger, post-turn trigger) moved them. This is the actual tracking
  // the "never repeat a completed scene" requirement needs — current_scene_id
  // alone only ever remembers WHERE the player is now, not everywhere
  // they've already been, so nothing could previously tell a fresh
  // scene_transition suggestion apart from one that would walk the player
  // backward into a scene the story already resolved.
  private markSceneCompleted(
    conversation: ConversationEntity,
    sceneId: string | undefined | null,
  ): void {
    if (!sceneId) return;
    const done = conversation.completed_scene_ids || [];
    if (!done.includes(sceneId)) {
      conversation.completed_scene_ids = [...done, sceneId];
    }
  }

  private areExitConditionsMet(
    sceneData: Record<string, any> | null,
    conversation: ConversationEntity,
  ): boolean {
    if (
      !sceneData ||
      !sceneData.exit_conditions ||
      sceneData.exit_conditions.length === 0
    ) {
      return true; // No conditions = always allowed
    }
    const vars = conversation.current_variables || {};
    for (const condition of sceneData.exit_conditions) {
      switch (condition.type) {
        case 'variable_gte':
          if ((vars[condition.variable] || 0) < condition.threshold)
            return false;
          break;
        case 'variable_lte':
          if ((vars[condition.variable] || 0) > condition.threshold)
            return false;
          break;
        case 'flag_set':
          if (!(conversation.hidden_flags || {})[condition.flag]) return false;
          break;
        case 'message_count_gte':
          if (conversation.message_count < condition.threshold) return false;
          break;
      }
    }
    return true;
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // STEP 6: Consequence Queue — deterministic deferred effect system
  // ═══════════════════════════════════════════════════════════════════════════

  private checkConsequenceQueue(
    conversation: ConversationEntity,
    story: StoryEntity,
  ): Record<string, any>[] {
    const consequences = conversation.scheduled_consequences || [];
    const vars = conversation.current_variables || {};
    const fired: Record<string, any>[] = [];

    for (const consequence of consequences) {
      if (consequence.fired) continue;

      let shouldFire = false;

      switch (consequence.trigger_type) {
        case 'turn_number':
          shouldFire =
            conversation.message_count >=
            (consequence.trigger_value?.turn ?? Infinity);
          break;
        case 'scene_entered':
          shouldFire =
            conversation.current_scene_id ===
              consequence.trigger_value?.scene_key ||
            conversation.current_scene === consequence.trigger_value?.scene_key;
          break;
        case 'stat_threshold':
          if (consequence.trigger_value?.lte !== undefined) {
            shouldFire =
              (vars[consequence.trigger_value.stat] ?? 0) <=
              consequence.trigger_value.lte;
          } else if (consequence.trigger_value?.gte !== undefined) {
            shouldFire =
              (vars[consequence.trigger_value.stat] ?? 0) >=
              consequence.trigger_value.gte;
          }
          break;
      }

      if (shouldFire) {
        consequence.fired = true;
        consequence.fired_at_turn = conversation.message_count;
        fired.push(consequence);

        // Add as a tagged discovered fact
        const taggedFacts = conversation.discovered_facts_tagged || [];
        taggedFacts.push({
          fact: consequence.consequence_text,
          scene_tags: [conversation.current_scene_id || ''],
          added_at_turn: conversation.message_count,
          is_consequence: true,
        });
        conversation.discovered_facts_tagged = taggedFacts;
      }
    }

    conversation.scheduled_consequences = consequences;
    return fired;
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // STEP 7: Context Builder — only what's relevant for this scene/turn
  // ═══════════════════════════════════════════════════════════════════════════

  private getCurrentSceneData(
    story: StoryEntity,
    conversation: ConversationEntity,
  ): Record<string, any> | null {
    if (!story.scenes || !conversation.current_scene_id) return null;
    return (
      story.scenes.find((s) => s.id === conversation.current_scene_id) || null
    );
  }

  private buildContext(params: {
    story: StoryEntity;
    conversation: ConversationEntity;
    allCharacters: CharacterEntity[];
    recentMessages: MessageEntity[];
    k: number;
    firedConsequences: Record<string, any>[];
  }): {
    sceneCharacters: CharacterEntity[];
    sceneWorldState: Record<string, any>;
    sceneTaggedFacts: Record<string, any>[];
    l4CharacterMemories: Record<string, string[]>;
    recentK: MessageEntity[];
    firedConsequences: Record<string, any>[];
    currentSceneData: Record<string, any> | null;
  } {
    const {
      story,
      conversation,
      allCharacters,
      recentMessages,
      k,
      firedConsequences,
    } = params;
    const currentSceneData = this.getCurrentSceneData(story, conversation);

    // Filter characters to those active in the current scene
    let sceneCharacters = allCharacters;
    const activeIdsRaw = currentSceneData?.active_character_ids;
    // AI-generated stories can't know character ids (characters are created
    // after the story), so they name the scene's cast instead.
    const activeNamesRaw: string[] = currentSceneData?.active_character_names || [];
    if (activeIdsRaw && activeIdsRaw.length > 0) {
      const activeIds = new Set(activeIdsRaw.map(String));
      sceneCharacters = allCharacters.filter((c) =>
        activeIds.has(String(c.id)),
      );
    } else if (activeNamesRaw.length > 0) {
      const activeNames = new Set(
        activeNamesRaw.map((n) => String(n).trim().toLowerCase()),
      );
      sceneCharacters = allCharacters.filter((c) =>
        activeNames.has(c.name.trim().toLowerCase()),
      );
    } else {
      // Smart optimization: if no active characters configured, include the primary character
      // plus any character who has actually spoken in the recent history.
      const recentSpeakerNames = new Set<string>();
      recentMessages.forEach((m) => {
        if (m.role === 'assistant') {
          if (m.structured_content?.dialogue) {
            (m.structured_content.dialogue as any[]).forEach((d) => {
              if (d.character) recentSpeakerNames.add(d.character.toLowerCase());
            });
          }
          if (m.content) {
            const matches = [...m.content.matchAll(/^\s*([\p{L}][\p{L}0-9' .-]{0,40})\s*:/gmu)];
            matches.forEach((match) => {
              recentSpeakerNames.add(match[1].trim().toLowerCase());
            });
          }
        }
      });
      sceneCharacters = allCharacters.filter((c) => {
        return c.is_primary || recentSpeakerNames.has(c.name.toLowerCase());
      });
    }

    // Always ensure primary character is present
    const primary = allCharacters.find((c) => c.is_primary);
    if (primary && !sceneCharacters.find((c) => c.id === primary.id)) {
      sceneCharacters = [primary, ...sceneCharacters];
    }

    // World state: only keys relevant to current scene
    const relevantWorldKeys: string[] =
      currentSceneData?.relevant_world_keys || [];
    let sceneWorldState: Record<string, any> = {};
    const worldState = conversation.world_state || {};
    if (relevantWorldKeys.length > 0) {
      for (const key of relevantWorldKeys) {
        if (key in worldState) sceneWorldState[key] = worldState[key];
      }
    } else {
      // If scene doesn't specify keys, inject all world state (small JSONB anyway)
      sceneWorldState = { ...worldState };
    }

    // L3 facts: filter by scene tags matching current scene
    const allTaggedFacts = conversation.discovered_facts_tagged || [];
    const currentSceneTags = new Set(
      [
        conversation.current_scene_id || '',
        conversation.current_scene || '',
      ].filter(Boolean),
    );

    const sceneTaggedFacts = allTaggedFacts
      .filter((fact) => {
        if (!fact.scene_tags || fact.scene_tags.length === 0) return true; // no tag = always inject
        return (fact.scene_tags as string[]).some((tag) =>
          currentSceneTags.has(tag),
        );
      })
      .slice(-15); // Keep at most 15 relevant facts

    // L4 character memories: per-character facts for characters present in this scene
    const sceneCharNames = new Set(
      sceneCharacters.map((c) => c.name.toLowerCase()),
    );
    const l4CharacterMemories: Record<string, string[]> = {};
    for (const fact of allTaggedFacts) {
      if (
        fact.character_key &&
        sceneCharNames.has(fact.character_key.toLowerCase())
      ) {
        if (!l4CharacterMemories[fact.character_key])
          l4CharacterMemories[fact.character_key] = [];
        l4CharacterMemories[fact.character_key].push(fact.fact);
      }
    }

    // L1: last k messages
    const recentK = recentMessages.slice(-k);

    return {
      sceneCharacters,
      sceneWorldState,
      sceneTaggedFacts,
      l4CharacterMemories,
      recentK,
      firedConsequences,
      currentSceneData,
    };
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // STEP 8: Prompt Assembly v2 — Static prefix + Dynamic tail
  // ═══════════════════════════════════════════════════════════════════════════

  /**
   * Builds (or returns the cached copy of) the four "static" prompt blocks
   * that don't change turn-to-turn as long as the story hasn't been edited,
   * the player's current scene hasn't changed, and it's still the same
   * player/mode. This is the single most expensive piece of per-turn CPU
   * work in buildPromptV2 (a full character-roster + rulebook template
   * string, several KB), and it was being rebuilt from scratch on every
   * turn even though the comment above it already called it out as
   * "identical across all turns for this story" — this makes that actually
   * true instead of just aspirational. Cache key includes story.updated_at
   * so an Admin Panel edit invalidates automatically on the next turn.
   */
  private getStaticPromptBlocks(
    story: StoryEntity,
    sceneCharacters: CharacterEntity[],
    playerName: string,
    isChallenge: boolean,
    currentSceneId: string | undefined,
    activeCharNames: string,
    playerGender: string,
  ): {
    worldBlock: string;
    fullCharsBlock: string;
    rulesBlock: string;
    outputSchema: string;
  } {
    const chatLang = getChatLanguageProfile(story.language);
    const storyVersion = story.updated_at
      ? new Date(story.updated_at).getTime()
      : 0;
    const charIdsKey = sceneCharacters.map((c) => c.id).join(',');
    // story.language is included explicitly (not just relying on
    // storyVersion/updated_at) so this stays correct even in the unlikely
    // case a caller passes a stale-but-not-yet-invalidated story row.
    const cacheKey = `${story.id}::${storyVersion}::${currentSceneId || ''}::${charIdsKey}::${playerName}::${playerGender}::${isChallenge}::${chatLang.label}`;

    const cached = this.staticPromptCache.get(cacheKey);
    if (cached) return cached;

    // World & Setting
    const worldBlock = story.world_description
      ? `WORLD & SETTING:\n${story.world_description}\n`
      : '';

    // Full character roster for the current scene's participants
    const fullCharsBlock = sceneCharacters
      .map(
        (c) =>
          `CHARACTER: ${c.name}
  Role: ${c.role_of_character || 'NPC'}
  Persona: ${c.persona_prompt}
  Style: ${c.speaking_style || 'Natural'}
  Relationship to ${playerName}: ${c.relationship_to_player || 'Neutral'}
  Goals: ${(c.character_goals || []).join(', ') || 'None defined'}
  Backstory Facts (things this character already knows/remembers from before the story starts): ${(c.character_memories || []).join('; ') || 'None'}
  Hard Rules: ${(c.hard_rules || []).map((r) => `\n    - ${r}`).join('') || ' None'}`,
      )
      .join('\n\n');

    // Story rules
    const storyRules = [
      `GROUNDING: Base this turn ONLY on the CURRENT SCENE, SCENE ROADMAP, KNOWN FACTS, recent history, and NPC Persona/Hard Rules. Never invent out-of-bounds characters, locations, or past events.`,
      chatLang.languageRule,
      `NO PLAYER VOICE: NEVER speak, act, write dialogue, or decide on behalf of ${playerName}. End the turn prompting their reaction.`,
      `NEVER repeat or paraphrase the player's exact message.`,
      `IDENTITY: The player's name is ${playerName}, gender: ${playerGender}. NPCs who know them should address them by name naturally in dialogue.`,
      chatLang.genderGrammarNote(playerName, playerGender),
      `You may ONLY output: narration, dialogue, and storySuggestions. Do NOT output decisions or reasoning.`,
      `PACING: Dialogue is capped at 3 lines maximum per turn (typically 1-2). If an NPC has a lot to say, save it for the next turn.`,
      `HARD LENGTH CEILING: Visible response (narration + dialogue) should be 55-75 words and must NEVER exceed 85 words. Short turns (35-45 words) are great. Anything longer is cut off by the app mid-thought, so finish your point inside the limit.`,
      `NO DASHES: never use the dash characters "—" or "–" (or " - " between words). Use a comma, "..." or a full stop instead.`,
      `CAST LOCK: ONLY these characters may speak with a name label ("Name: ..."): ${activeCharNames}. Anyone else — crowds, guards, servants, family, passers-by — never gets their own dialogue line; if they must say something, mention it briefly inside the *narration* in your own words.`,
      `STORY PROGRESSION: Pace the story naturally over ${story.target_message_count || story.min_messages_before_ending || 60} messages. Never rush to the ending.`,
      `NARRATION: Open almost every turn with one *italicized narration* line (15-25 words) showing expressions, body language, details, or environment. Do not stack bare dialogue.`,
      `MID-TURN NARRATION: Write short *narration* fragments (4-12 words) between dialogue lines if multiple characters speak or state changes.`,
      `NARRATION-TO-DIALOGUE BALANCE: Narration is just as important as dialogue; favor descriptive narration over lengthy speeches.`,
      `CLEAN FORMATTING: No '---' separators, bullet points, or bold text. Plain sentences with normal punctuation.`,
      `NPC PARTICIPATION: NPCs speak at most ONCE per turn. Do not rotate speaker lines automatically; keep silent characters active through physical narration.`,
      `SCENE PROGRESSION: Suggest scene_transition ONLY when the scene objective is fully achieved.`,
      `INVOLVE ${playerName}: End every turn with a direct question, action, or choice pointing back at ${playerName}.`,
      chatLang.vulgarityNote,
      `NEVER REPEAT: Do NOT duplicate narration, dialogue lines, physical actions, or topics already present in recent history. Always advance the story.`,
      `CONSISTENCY: Character behavior must stay consistent with their Persona/Style/Hard Rules.`,
      `CAUSE & EFFECT: NPC reactions must directly follow from the last 1-2 turns. Reference or build on KNOWN FACTS/memories naturally.`,
      ...(story.story_rules || []),
    ];
    if (isChallenge) {
      storyRules.push(
        `CHALLENGE EVALUATION: you must evaluate the player's last response against the SCORING instructions. If they made progress or handled the situation well according to the SCORING instructions, set "score_delta" in your STATE JSON to +1 (or +2/+3 for exceptionally good moves). If they made a mistake, panicked, or violated the rules, set "score_delta" to -1 (or -2/-3). For neutral replies that don't change the status of the challenge, set "score_delta" to 0. You MUST output this evaluation on every single turn.`,
      );
    }
    const rulesBlock = storyRules.map((r, i) => `${i + 1}. ${r}`).join('\n');

    // Output schema — plain readable text FIRST (this is what streams live
    // to the player), then a delimited state block LAST. Never wrap the
    // visible reply in JSON: that is what silently kills streaming.
    const commonFormatRules = `RESPONSE FORMAT (plain text — NOT JSON):
1. Start with one *italicized narration* line (roughly 15-25 words, one to two sentences) — scene progression, a character's expression, body language, a small action, an emotional reaction, or environmental detail — ${chatLang.narrationLangPhrase}. This is the default for every turn (see SCENE NARRATION rule) and should feel like real descriptive writing, not a one-line tag; only skip it for a rapid back-and-forth turn where nothing changed.
2. Then each speaking character on its own line, exactly as: CharacterName: "their exact spoken words" — optionally with a short *narration* fragment woven in before/between lines when more than one character speaks (see NARRATION BETWEEN DIALOGUE LINES rule).
   - Most turns have exactly ONE speaking character — do not default to multiple. Only add a second (occasionally third) speaker when the moment genuinely calls for it (see NATURAL CHARACTER PARTICIPATION rule) — and even then, no single character gets more than one line total (see ONE LINE PER CHARACTER rule).
   - Keep each dialogue line tighter than the narration — roughly one short conversational sentence (about 6-12 words), how someone actually types in a chat, not a monologue.
   - Use the character's real name, never a label like "AI" or "Character".
   - THE NAME IS FOLLOWED BY A COLON, NOTHING ELSE: never add a reporting verb after the name. Wrong: "Mishra says: ..." / "Deepak asks: ..." / "Aman whispers: ...". Right: "Mishra: ..." / "Deepak: ..." / "Aman: ...". The engine already knows who's speaking from the name alone — a verb after it is never needed and must never be written, for any character.
   - Do not use markdown bold, do not add extra punctuation around the name.
   - End the turn pointed at ${playerName} — a question, an offered choice, or a clear beat awaiting their reaction (see INVOLVE rule).
3. Then, on its own line, the literal marker ${this.STATE_MARKER}
4. Then a single-line valid JSON object (no markdown code fences, no comments) with the state fields below.
5. Then, on its own line, the literal marker ${this.END_MARKER}
6. Write NOTHING after ${this.END_MARKER}.

Target 55-75 words total for narration + dialogue combined — narration should typically make up close to half of that, not just a short lead-in — 35-45 is completely fine for a quieter beat, but NEVER exceed 85 words — see HARD LENGTH CEILING above. Never pad with description the player didn't ask for; every narration word should show something specific (an expression, a movement, a detail), not generic filler. This exact structure matters — the player sees text 1-2 stream live as you write it, so nothing before ${this.STATE_MARKER} may be JSON or contain the marker text itself.

CRITICAL — the block below (after ${this.STATE_MARKER}) is machine JSON, not story content. Its field names, brackets, colons, and example placeholder text must NEVER appear inside your narration or dialogue lines above the marker. If you see something in the schema that looks like it could describe an event ("a log entry," "a milestone," "an access record") — describe that event in your OWN plain Hinglish words in the narration/dialogue, never by echoing the schema's field names or example text.`;

    const outputSchema = isChallenge
      ? `${commonFormatRules}

STATE JSON fields (challenge mode):
{"memories": ["Key fact to remember (max 1)"], "outcomes": ["brief_outcome_tag"], "score_delta": <integer -3 to +3, required>}`
      : `${commonFormatRules}

STATE JSON fields (story mode — omit any field with nothing to report):
{"memories": ["one short fact worth remembering, max 2"], "variable_updates": {"variableName": deltaNumber}, "world_state_updates": {"key": "newValue"}, "scene_transition": "scene_id_if_exit_conditions_met"}

variable_updates must only be populated when the player makes a meaningful, progressive action or choice that directly matches a variable's update rule. Do NOT update variables on normal, casual, or repeated conversation turns. Scale the size honestly: +2 to +4 for a small but real step, +5 to +7 for a solid step, +8 or more ONLY for a genuine turning point (a major clue, a confession, a betrayal). Most turns move a variable by 0-4, and the story is meant to last ${story.target_message_count || story.min_messages_before_ending || 60} messages — a bar that climbs fast leaves nothing for the player to earn later. If no meaningful change occurred, do not include the variable in variable_updates (or set its delta to 0).
CRITICAL — judge direction honestly, not habitually: a poor, careless, or counterproductive choice by the player should move a variable DOWN just as readily and just as often as a good choice moves it UP. Do not default to only ever increasing variables — that produces a status bar that only ever climbs regardless of how the player is actually doing, which defeats the entire point of tracking it. If the player's last message would plausibly hurt trust, raise danger, or set the investigation back, the delta must be negative for the relevant variable(s), even if earlier turns had been trending positive.
Leave out memories, world_state_updates, and scene_transition entirely when there's nothing to report — do not fill them with placeholder text.`;

    const built = { worldBlock, fullCharsBlock, rulesBlock, outputSchema };

    if (
      this.staticPromptCache.size >= OrchestratorService.STATIC_PROMPT_CACHE_MAX
    ) {
      const oldestKey = this.staticPromptCache.keys().next().value;
      if (oldestKey !== undefined) this.staticPromptCache.delete(oldestKey);
    }
    this.staticPromptCache.set(cacheKey, built);

    return built;
  }

  private buildPromptV2(params: {
    story: StoryEntity;
    user: UserEntity;
    contextData: ReturnType<OrchestratorService['buildContext']>;
    primaryCharacter: CharacterEntity;
    conversation: ConversationEntity;
    isFastForward?: boolean;
    isFirstTurn?: boolean;
    userText?: string;
    intentResult: IntentResult;
    isChallenge: boolean;
    playerName: string;
  }): string {
    const {
      story,
      user,
      contextData,
      primaryCharacter,
      conversation,
      isFastForward,
      isFirstTurn,
      userText,
      intentResult,
      isChallenge,
      playerName,
    } = params;
    const {
      sceneCharacters,
      sceneWorldState,
      sceneTaggedFacts,
      l4CharacterMemories,
      recentK,
      firedConsequences,
      currentSceneData,
    } = contextData;

    const vars = conversation.current_variables || {};

    // ═══════════ STATIC PREFIX (identical across all turns for this story,
    // this scene, and this player — memoized below instead of rebuilt every
    // turn; see getStaticPromptBlocks) ═══════════
    const activeCharNames = sceneCharacters.map((c) => c.name).join(', ');
    // Sourced from the account's own profile field — never guessed from the
    // name — so the PLAYER GENDER GRAMMAR rule inside getStaticPromptBlocks
    // has real ground truth. Falls back to a neutral label (rather than
    // defaulting to male/female) for the small number of accounts that
    // haven't set this, so the model isn't told a wrong gender with false
    // confidence — see the PLAYER GENDER GRAMMAR rule's wording, which
    // already handles "unspecified" by not forcing gendered forms.
    const playerGender =
      user.gender === 'male' || user.gender === 'female'
        ? user.gender
        : 'unspecified — use gender-neutral phrasing where Hindi grammar allows, and lean on context rather than guessing';
    const { worldBlock, fullCharsBlock, rulesBlock, outputSchema } =
      this.getStaticPromptBlocks(
        story,
        sceneCharacters,
        playerName,
        isChallenge,
        currentSceneData?.id,
        activeCharNames,
        playerGender,
      );

    // ═══════════ DYNAMIC TAIL (rebuilt every turn) ═══════════

    // Current scene context
    const sceneBlock = currentSceneData
      ? `CURRENT SCENE: ${currentSceneData.name || conversation.current_scene || 'Opening'}
SCENE OBJECTIVE: ${currentSceneData.objective || conversation.scene_objective || story.about}
SCENE LOCATION: ${currentSceneData.location || conversation.current_location || 'Unknown'}
AVAILABLE CHOICES (player may use or ignore):${
          (currentSceneData.choices || []).length > 0
            ? '\n' +
              (currentSceneData.choices as any[])
                .map((ch: any, i: number) => `  ${i + 1}. ${ch.text}`)
                .join('\n')
            : ' None authored — respond to free text naturally'
        }`
      : `CURRENT SCENE: ${conversation.current_scene || 'Opening'}
SCENE OBJECTIVE: ${conversation.scene_objective || story.about}`;

    // Without this, the model was being asked to judge "has this scene's
    // objective been achieved, and if so transition to the next scene" with
    // NO visibility into what scenes even exist beyond the current one — it
    // had no way to know a valid next scene id, so scene_transition
    // suggestions were effectively guesswork. This lists every scene in
    // order so the model can name a real, valid id.
    const allScenesForRoadmap = story.scenes || [];
    const roadmapCurrentIdx = allScenesForRoadmap.findIndex(
      (s) => s.id === conversation.current_scene_id,
    );
    const completedSceneIds = new Set(conversation.completed_scene_ids || []);
    // scene_type is an optional admin-authored field ('main' | 'side',
    // defaulting to 'main' when absent so existing stories with no concept
    // of side scenes behave exactly as before). A side scene is a detour —
    // completing one should return the story to return_to_scene_id (or, if
    // unset, back to whichever main scene was current right before the
    // detour started) rather than continuing forward through the main
    // sequence as if it were just the next required beat.
    const hasSideScenes = allScenesForRoadmap.some(
      (s) => s.scene_type === 'side',
    );
    const sceneRoadmapBlock =
      allScenesForRoadmap.length > 1
        ? `SCENE ROADMAP (the full sequence of scenes in this story, in order — scene_transition must use one of these exact ids, never an invented one):\n${allScenesForRoadmap
            .map((s, i) => {
              if (completedSceneIds.has(s.id)) {
                return `  ${i + 1}. [${s.id}] (ALREADY COMPLETED)`;
              }
              const isSide = s.scene_type === 'side';
              const typeTag = isSide ? ' (SIDE SCENE — optional detour)' : '';
              const returnTag =
                isSide && s.return_to_scene_id
                  ? ` — once finished, scene_transition back to [${s.return_to_scene_id}], NOT forward to the next scene in this list`
                  : '';
              return `  ${i + 1}. [${s.id}] ${s.name}${i === roadmapCurrentIdx ? ' ← YOU ARE HERE NOW' : ''}${s.is_ending ? ' (ENDING SCENE)' : ''}${typeTag} — objective: ${s.objective || 'n/a'}${returnTag}`;
            })
            .join(
              '\n',
            )}\nNEVER suggest scene_transition to a scene marked ALREADY COMPLETED above — the engine will reject it, and the player experiences it as the story repeating itself. For MAIN scenes, always move forward to the next uncompleted main scene in the roadmap.${hasSideScenes ? ' For SIDE scenes: they are optional and do not block main-story progress — a side scene is not required before the story can continue, and finishing one returns the story to the main scene it branched from (see the "once finished" note above), never straight on to whatever is next in this numbered list.' : ''}\n`
        : '';

    // Per-turn pacing signal — moved here (dynamic tail) rather than the
    // static rules block above, since message_count changes every turn and
    // the static block is now memoized per story/scene/player and would
    // otherwise serve a stale message count from whichever turn first
    // populated the cache entry.
    const pacingTargetArc =
      story.target_message_count || story.min_messages_before_ending || 60;
    let pacingBlock = `STORY PACING: you are currently at message ${conversation.message_count} of a story designed to unfold over roughly ${pacingTargetArc} messages before reaching a natural ending — pace scenes, relationships, and revelations accordingly, never rushing toward a conclusion just because a number is climbing.`;
    // A single-scene story ends the moment its progress bar fills, with no
    // separate ending scene — warn the model a few points early so the last
    // replies actually build to a resolution instead of stopping mid-beat.
    if ((story.scenes || []).length <= 1) {
      const nearEnd = (story.variables || []).some(
        (v: any) =>
          v?.role === 'progress' &&
          (vars[v.name] ?? v.initial_value ?? 0) >= (v.max ?? 100) - 12,
      );
      if (nearEnd) {
        pacingBlock += `\nTHE STORY IS ABOUT TO CONCLUDE: start resolving the main conflict now — pay off the key secret or relationship, and let the next one or two replies feel like an ending, not a new beginning.`;
      }
    }

    // Variable display
    //
    // This block used to show the model only each variable's human label
    // ("Kavya Ka Bharosa: 30/100") and never its actual internal key
    // (trust_kavya) — but variable_updates requires the model to emit that
    // exact key as the JSON property name. With no way to know it, the
    // model had to guess, and applyVariableUpdates (below, in processTurn)
    // silently drops any update whose key doesn't match a defined
    // variable's name. That's the real reason the on-screen indicators
    // could sit frozen for an entire conversation even with the model
    // dutifully trying to report changes every turn: it was very likely
    // emitting the label, or a paraphrase of it, as the key. Now the exact
    // key is shown right next to the label, and called out explicitly.
    // All story variables (not just display:true ones) are eligible for
    // AI-judged updates — a hidden tracker still needs to move. display:false
    // ones are included here too so the model can update them; they just
    // don't render as an on-screen bar (see displayVars in _applyStoryIntroPayload
    // on the client, which filters separately from this prompt block).
    const allStoryVars = story.variables || [];
    const varsBlock =
      allStoryVars.length > 0
        ? `STORY VARIABLES (current values — use the exact key in parentheses, NOT the label, as the JSON property name in variable_updates. Each can move UP or DOWN depending on what actually happened this turn — read its rule and judge both directions equally, never just increment by default):\n${allStoryVars.map((v) => `- ${v.label || v.name} (key: "${v.name}"): ${vars[v.name] ?? v.initial_value ?? 0}/${v.max ?? 100}${v.update_hint ? `\n    Rule: ${v.update_hint}` : ''}`).join('\n')}\n`
        : '';

    // World state (scene-relevant only)
    const worldStateBlock =
      Object.keys(sceneWorldState).length > 0
        ? `WORLD STATE:\n${Object.entries(sceneWorldState)
            .map(([k, v]) => `- ${k}: ${JSON.stringify(v)}`)
            .join('\n')}\n`
        : '';

    // Character runtime state (only characters in this scene)
    const charStateBlock = sceneCharacters
      .map((c) => {
        const state = (conversation.character_runtime_state || {})[c.name];
        if (!state) return null;
        const parts = [`${c.name} current state:`];
        if (state.mood) parts.push(`  Mood: ${state.mood}`);
        if (state.trust !== undefined)
          parts.push(`  Trust in player: ${state.trust}/100`);
        if (state.fear !== undefined && state.fear > 0)
          parts.push(`  Fear: ${state.fear}/100`);
        if (state.goal) parts.push(`  Current goal: ${state.goal}`);
        if (state.secrets && state.secrets.length > 0)
          parts.push(`  Secrets known: ${state.secrets.join(', ')}`);
        return parts.join('\n');
      })
      .filter(Boolean)
      .join('\n');

    // L2 Rolling summary
    const summaryBlock = conversation.rolling_summary
      ? `STORY SO FAR (summary):\n${conversation.rolling_summary}\n`
      : '';

    // L3 Scene-tagged facts
    const factsBlock =
      sceneTaggedFacts.length > 0
        ? `KNOWN FACTS FOR THIS SCENE:\n${sceneTaggedFacts.map((f) => `- ${f.fact}`).join('\n')}\n`
        : '';

    // L4 Character-specific memories (for characters in scene)
    const l4Block = Object.entries(l4CharacterMemories)
      .map(
        ([charName, memories]) =>
          `${charName}'s notable memories with player:\n${memories.map((m) => `  - ${m}`).join('\n')}`,
      )
      .join('\n');

    // Fired consequences (inject as "just revealed" facts)
    const consequenceBlock =
      firedConsequences.length > 0
        ? `JUST REVEALED (consequence triggered this turn — work naturally into your response):\n${firedConsequences.map((c) => `- ${c.consequence_text}`).join('\n')}\n`
        : '';

    // Mode block
    let modeBlock = '';
    if (isChallenge) {
      modeBlock = `MODE: CHALLENGE
MISSION: ${story.mission_goal || story.about}
MESSAGES REMAINING: ${conversation.messages_remaining}/${story.max_messages}
CURRENT SCORE: ${conversation.progress_value}/${story.win_threshold}
SCORING: ${story.scoring_instruction || 'Evaluate user dialogue confidence.'}`;
    } else {
      modeBlock = `MODE: STORY (IMMERSIVE ROLEPLAY)\n${varsBlock}`;
    }

    // Recent chat history (L1)
    // IMPORTANT: assistant turns are re-inserted EXACTLY as produced — no
    // artificial "[STORY]:" wrapper label. An earlier version prefixed every
    // past AI turn with "[STORY]: ", and the model would start echoing that
    // literal meta-label back (and losing track of real character names,
    // falling back to the generic "Character:" placeholder) because its own
    // history no longer matched the format it was asked to produce. Keeping
    // history byte-for-byte identical to the requested output format is what
    // keeps the model's multi-turn pattern-matching clean.
    let historyStr = '';
    for (const msg of recentK) {
      if (msg.role === 'user') {
        historyStr += `${playerName}: ${msg.content}\n\n`;
      } else {
        historyStr += `${msg.content}\n\n`;
      }
    }
    historyStr = historyStr.trim();

    // Current turn instruction
    let turnInstruction = '';
    if (isFirstTurn && recentK.filter((m) => m.role !== 'user').length === 0) {
      const openingNote = story.opening_narrator_prompt
        ? `Opening scene context: ${story.opening_narrator_prompt}`
        : '';
      const initialCtx = story.initial_context
        ? `\nInitial context: ${story.initial_context}`
        : '';
      turnInstruction = `EVENT: Story begins. ${openingNote}${initialCtx}
Start the opening scene in character. React to the environment and speak naturally to open the story.`;
    } else if (isFastForward) {
      const ffRules = story.fast_forward_rules || '';
      turnInstruction = `EVENT: FAST FORWARD (CRITICAL INSTRUCTION) — The player has requested to fast-forward the story. There is no player input this turn.
1. You MUST advance the scene, time, and plot forward chronologically. Do NOT stay in the same place repeating the exact same exchange, dialogue, or loop.
2. Introduce a completely new event, character action, dialogue shift, or logical progression in the story.
3. NEVER repeat or duplicate sentences, narration, topics, or dialogue that already occurred in the RECENT HISTORY.
4. Ensure the characters transition their focus or activities to the next natural step in the scene objective.${ffRules ? '\nCustom fast-forward rules to follow: ' + ffRules : ''}`;
    } else {
      // Enrich instruction with intent if detected
      let intentHint = '';
      if (intentResult.intentType === 'hostile')
        intentHint = ' [Detected tone: confrontational]';
      if (intentResult.intentType === 'flirty')
        intentHint = ' [Detected tone: flirtatious]';
      if (intentResult.intentType === 'question')
        intentHint =
          ' [Player is asking a question — answer naturally in character]';
      if (intentResult.resolvedChoice) {
        const choice = intentResult.resolvedChoice;
        const effects = choice.stat_effects
          ? Object.entries(choice.stat_effects)
              .map(([k, v]) => `${k} ${Number(v) >= 0 ? '+' : ''}${String(v)}`)
              .join(', ')
          : '';
        intentHint = ` [Authored choice selected — effects: ${effects || 'none'}]`;
      }
      turnInstruction = `${playerName} says: "${userText || '(continues the scene)'}"${intentHint}
Respond in character. React naturally and advance the story.`;
    }
    if (currentSceneData?.is_ending) {
      turnInstruction += `
FINALE — THIS IS THE LAST REPLY OF THE STORY. The story has reached the ending "${currentSceneData.name}": ${currentSceneData.objective || ''}${currentSceneData.description ? ' — ' + currentSceneData.description : ''}
Write the closing moment in character: show the consequence of what ${playerName} did across the story, give the main NPC one final line to ${playerName}, and close with one *narration* line that settles the scene. Up to 90 words. Do NOT end with a question or a new choice, and do not open a new plot thread.`;
    }

    // ═══════════ ASSEMBLE ═══════════

    return `You are the AI Story Engine controlling all NPCs and the world for this story.
${playerName} is the PLAYER — you NEVER control them.

STORY: ${story.title}
${worldBlock}
${modeBlock}

CHARACTERS YOU CONTROL (in this scene):
${fullCharsBlock}

${charStateBlock ? 'CHARACTER RUNTIME STATE:\n' + charStateBlock + '\n' : ''}
CRITICAL RULES:
${rulesBlock}

${sceneBlock}
${sceneRoadmapBlock}
${pacingBlock}
${worldStateBlock}
${summaryBlock}
${factsBlock}
${l4Block ? 'CHARACTER-SPECIFIC MEMORIES:\n' + l4Block + '\n' : ''}
${consequenceBlock}
${outputSchema}

RECENT HISTORY:
${historyStr || '(story begins)'}

CURRENT TURN:
${turnInstruction}`;
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // Adaptive Summarization — L2 memory layer
  // ═══════════════════════════════════════════════════════════════════════════

  private shouldTriggerSummarization(
    conversation: ConversationEntity,
    story: StoryEntity,
    recentMessages: MessageEntity[],
  ): boolean {
    const turnCeiling = story.summarization_turn_ceiling || 25;
    const maxContextTokens = story.max_context_tokens || 4000;

    // Rough token estimate: ~1.3 tokens per character for English/Hinglish
    const estimatedTokens = recentMessages.reduce(
      (sum, m) => sum + Math.ceil(((m.content?.length || 0) * 1.3) / 4),
      0,
    );

    return (
      conversation.turns_since_last_summary >= turnCeiling ||
      estimatedTokens >= Math.floor(maxContextTokens * 0.7)
    );
  }

  private async performRollingSummarization(
    conversation: ConversationEntity,
    story: StoryEntity,
    recentMessages: MessageEntity[],
  ): Promise<void> {
    if (recentMessages.length < 4) return; // Nothing meaningful to summarize

    const k = story.recent_messages_k || 12;
    // Summarize all but the last k messages (those stay as L1)
    const toSummarize = recentMessages.slice(0, -k);
    if (toSummarize.length === 0) return;

    const historyText = toSummarize
      .map((m) => `${m.role === 'user' ? 'Player' : 'Story'}: ${m.content}`)
      .join('\n');

    const existingSummary = conversation.rolling_summary || '';
    const chatLang = getChatLanguageProfile(story.language);
    // This summary gets re-injected into every future turn's prompt as
    // "STORY SO FAR". If it's written in a different language than the
    // story's actual chosen language, it's the one piece of context sitting
    // right next to the LANGUAGE rule that isn't itself in that language —
    // a likely source of occasional wrong-language narration, since the
    // model can pick up phrasing straight from it. Writing the summary in
    // the same language closes that gap.
    const summaryPrompt = `You are a story summarizer. Compress the following story history into a single concise paragraph (max 150 words) that captures: key events, emotional beats, decisions made, facts revealed, and relationship changes.

LANGUAGE: write the summary itself ${chatLang.narrationLangPhrase} — the same language as the story exchanges below.${existingSummary ? `\n\nExisting summary to extend:\n${existingSummary}` : ''}

Story exchanges to incorporate:
${historyText}

Output ONLY the compressed summary paragraph, written in Hinglish. No JSON, no formatting.`;

    try {
      const summary = await this.streamLLMResponse(summaryPrompt, () => {});
      conversation.rolling_summary = summary.trim().substring(0, 800); // Hard cap
      conversation.turns_since_last_summary = 0;
      await this.conversationRepo.save(conversation);
    } catch (e) {
      this.logger.warn('Summarization LLM call failed:', e);
    }
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // Memory Manager
  // ═══════════════════════════════════════════════════════════════════════════

  private selectRelevantMemories(facts: string[], _userText?: string): string[] {
    if (facts.length === 0) return [];
    return facts.slice(0, 5);
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // Structured Response Parser
  // ═══════════════════════════════════════════════════════════════════════════

  /**
   * Parses the new plain-text-first turn format:
   *   *optional narration*
   *   Name: "line"
   *   Name2: "line"
   *   <<<STATE>>>{...json...}<<<END>>>
   * The display portion (everything before STATE_MARKER) is what was already
   * streamed live to the client — this just re-derives structure from it for
   * storage/UI grouping. Falls back gracefully if the model drifts format.
   */
  // ─── Response length backstop ────────────────────────────────────────────
  // The prompt ASKS the model to self-limit (storyRules "HARD LENGTH
  // CEILING": 60-70 words target, never exceed 80), but that's advisory —
  // a 70B model at temperature 0.85 doesn't always comply. These caps are
  // deterministic and applied via consolidateAndBudget() below to BOTH the
  // live streaming preview (formatPartialForDisplay) and the final saved
  // text (parseStructuredResponse) — the same function, the same rules,
  // every time — which is what guarantees the two can never disagree.
  private readonly NARRATION_WORD_BUDGET = 45;
  // Applies to one CONSOLIDATED block per character (see consolidateAndBudget).
  private readonly DIALOGUE_LINE_WORD_BUDGET = 40;
  private readonly TOTAL_TURN_WORD_BUDGET = 105;
  private readonly MAX_DIALOGUE_BLOCKS = 3;

  /**
   * Clamps `text` to at most `maxWords` words. Prefers cutting at the last
   * sentence-ending punctuation within budget so the truncation reads as a
   * natural stop rather than a chop mid-sentence; falls back to a trailing
   * "…" when no clean sentence boundary exists in range.
   */
  private truncateToWordBudget(text: string, maxWords: number): string {
    const trimmed = text.trim();
    if (!trimmed) return trimmed;
    const words = trimmed.split(/\s+/);
    if (words.length <= maxWords) return trimmed;

    const sliced = words.slice(0, maxWords).join(' ');
    // Find the last REAL sentence end. A period that closes a title or an
    // initial ("Dr.", "Mr.", "D. K. Verma") is not one — cutting there left
    // turns ending in a dangling "...mortuary ke bahar. Dr." in playtests.
    let lastSentenceEnd = -1;
    const enders = /[.!?…।]/g;
    let m: RegExpExecArray | null;
    while ((m = enders.exec(sliced)) !== null) {
      if (m[0] === '.') {
        const before = sliced.slice(0, m.index).match(/(\S+)$/)?.[1] || '';
        if (
          /^(dr|mr|mrs|ms|sr|jr|st|sh|smt|prof|lt|col|capt|insp|no|vs)$/i.test(
            before,
          ) ||
          /^[A-Z]$/.test(before)
        ) {
          continue;
        }
      }
      lastSentenceEnd = m.index;
    }
    // Keep a closing quote or asterisk that belongs to that sentence.
    while (
      lastSentenceEnd >= 0 &&
      /["'”*]/.test(sliced.charAt(lastSentenceEnd + 1))
    ) {
      lastSentenceEnd++;
    }
    // Only trust the sentence boundary if it's cutting real overflow rather
    // than landing right at the start of the slice.
    if (lastSentenceEnd > sliced.length * 0.4) {
      return sliced.slice(0, lastSentenceEnd + 1);
    }
    return sliced.replace(/[,;:]+$/, '').trim() + '…';
  }

  private matchAndNormalizeSpeaker(
    parsedName: string,
    validNames: string[],
  ): string {
    const normalizedParsed = parsedName.trim().toLowerCase();
    // First pass: exact match
    for (const validName of validNames) {
      if (validName.trim().toLowerCase() === normalizedParsed) {
        return validName;
      }
    }
    // Second pass: suffix match (e.g. "Rathore" matches "SI Rajesh Rathore" or "Inspector Rathore")
    for (const validName of validNames) {
      const normalizedValid = validName.trim().toLowerCase();
      if (normalizedValid.endsWith(' ' + normalizedParsed)) {
        return validName;
      }
    }
    // Third pass: contains match
    for (const validName of validNames) {
      const normalizedValid = validName.trim().toLowerCase();
      if (normalizedValid.includes(normalizedParsed)) {
        return validName;
      }
    }
    return parsedName;
  }

  private parseStructuredResponse(
    raw: string,
    fallbackCharacterName: string,
    playerName?: string,
    validCharacterNames: string[] = [],
  ): StructuredStoryResponse {
    const stateIdx = raw.indexOf(this.STATE_MARKER);
    const displayPart = (
      stateIdx === -1 ? raw : raw.substring(0, stateIdx)
    ).trim();

    let storySuggestions: StorySuggestions | undefined;
    if (stateIdx !== -1) {
      let statePart = raw.substring(stateIdx + this.STATE_MARKER.length);
      const endIdx = statePart.indexOf(this.END_MARKER);
      if (endIdx !== -1) statePart = statePart.substring(0, endIdx);
      statePart = statePart.trim();
      if (statePart) {
        storySuggestions = this.parseStateJsonLenient(statePart);
        if (!storySuggestions) {
          // Full JSON parse failed even after repair — usually a single
          // unescaped quote inside a free-text field (e.g. a memory string
          // quoting dialogue) breaking the object's structure. That one
          // broken field used to take the ENTIRE turn's suggestions down
          // with it — variable_updates, scene_transition, everything —
          // even when those other fields were individually well-formed.
          // This salvages whichever fields can be recovered independently
          // via targeted regexes rather than discarding the whole turn,
          // which is what was silently dropping variable/memory updates
          // and contributing to the story appearing to "forget" things.
          storySuggestions = this.recoverPartialState(statePart);
          if (storySuggestions) {
            this.logger.warn(
              `STATE JSON failed to parse but partially recovered via regex fallback: ${statePart.slice(0, 200)}`,
            );
          } else {
            this.logger.warn(
              `STATE JSON failed to parse even after repair attempts: ${statePart.slice(0, 200)}`,
            );
          }
        }
      }
    }

    if (!displayPart) throw new Error('Empty display text in response');

    // Narration: any *italicized* segment(s), usually just one at the top.
    // Truncation happens inside consolidateAndBudget below, together with
    // dialogue, not here — same function the live-streaming preview uses.
    const narrationMatches = [...displayPart.matchAll(/\*([^*]+)\*/g)].map(
      (m) => m[1].trim(),
    );
    const rawNarration = narrationMatches.join(' ');
    const withoutNarration = displayPart.replace(/\*([^*]+)\*/g, '').trim();

    // Dialogue: lines shaped like `Name: "text"` (also tolerates smart quotes).
    const dialogue: DialogueLine[] = [];
    const lineRegex =
      /^\s*([\p{L}][\p{L}0-9' .-]{0,40}):\s*["“]([^"”]+)["”]\s*$/gmu;
    let match: RegExpExecArray | null;
    while ((match = lineRegex.exec(withoutNarration)) !== null) {
      const rawName = this.normalizeSpeakerName(match[1]);
      const normalizedName = this.matchAndNormalizeSpeaker(
        rawName,
        validCharacterNames,
      );
      dialogue.push({ character: normalizedName, text: match[2].trim() });
    }

    // Tier-2 lenient fallback: the strict per-line regex above requires each
    // "Name: "text"" to be alone on its own line with clean matching quotes.
    // When the model occasionally produces malformed/nested quoting (rare,
    // but it happens), that strict match finds nothing and everything used
    // to collapse into one giant blob mis-attributed to a single character —
    // e.g. `Meher: "Meher: "line one." Rohan: "line two.""`. Instead of
    // requiring a clean line, just find every `Name: "` occurrence anywhere
    // in the text and slice the content between consecutive occurrences —
    // this recovers the correct per-character split even from malformed
    // quoting, as long as the name labels themselves are intact.
    if (dialogue.length === 0 && withoutNarration) {
      const markerRegex = /([\p{L}][\p{L}0-9' .-]{0,40}):\s*["“]/gu;
      const markers: {
        name: string;
        contentStart: number;
        labelStart: number;
      }[] = [];
      let m: RegExpExecArray | null;
      while ((m = markerRegex.exec(withoutNarration)) !== null) {
        markers.push({
          name: this.normalizeSpeakerName(m[1]),
          contentStart: m.index + m[0].length,
          labelStart: m.index,
        });
      }
      if (markers.length >= 2) {
        for (let i = 0; i < markers.length; i++) {
          const start = markers[i].contentStart;
          const end =
            i + 1 < markers.length
              ? markers[i + 1].labelStart
              : withoutNarration.length;
          const text = withoutNarration
            .slice(start, end)
            .trim()
            .replace(/["“”]+$/g, '') // trailing stray quote(s) left from the malformed structure
            .trim();
          if (text) {
            const normalizedName = this.matchAndNormalizeSpeaker(
              markers[i].name,
              validCharacterNames,
            );
            dialogue.push({ character: normalizedName, text });
          }
        }
      }
    }

    if (dialogue.length === 0 && withoutNarration) {
      // Try line-by-line fallback first to prevent multiple speakers from getting collapsed together if quotes are missing
      const lines = withoutNarration.split('\n');
      let parsedLinesCount = 0;
      for (const line of lines) {
        if (!line.trim()) continue;
        const lineMatch = line.match(
          /^\s*([\p{L}][\p{L}0-9' .-]{0,40})\s*:\s*(.*)$/u,
        );
        if (lineMatch) {
          const rawName = this.normalizeSpeakerName(lineMatch[1]);
          const normalizedName = this.matchAndNormalizeSpeaker(
            rawName,
            validCharacterNames,
          );
          const text = lineMatch[2]
            .trim()
            .replace(/^["“'’]|["”'’]$/g, '')
            .trim();
          dialogue.push({ character: normalizedName, text });
          parsedLinesCount++;
        }
      }

      if (parsedLinesCount === 0) {
        // Fall back to matching the whole block as one single speaker dialogue if no distinct lines matched name:prefix
        const prefixMatch = withoutNarration.match(
          /^\s*([\p{L}][\p{L}0-9' .-]{0,40})\s*:\s*(.*)$/su,
        );
        if (prefixMatch) {
          const rawName = this.normalizeSpeakerName(prefixMatch[1]);
          const normalizedName = this.matchAndNormalizeSpeaker(
            rawName,
            validCharacterNames,
          );
          const text = prefixMatch[2]
            .trim()
            .replace(/^["“'’]|["”'’]$/g, '')
            .trim();
          dialogue.push({ character: normalizedName, text });
        } else {
          dialogue.push({
            character: fallbackCharacterName,
            text: withoutNarration.replace(/^["“'’]|["”'’]$/g, '').trim(),
          });
        }
      }
    }

    // Defense-in-depth against the AI voicing the player — the prompt
    // already instructs "NEVER speak, act, feel, or decide on behalf of
    // ${playerName}", but that's advisory, and the reported bug (the
    // player's own character, e.g. "Aman", suddenly getting AI-authored
    // dialogue lines) is exactly a case of the model not complying. Rather
    // than trust the instruction alone, any dialogue line attributed to the
    // player's own name is dropped here unconditionally — the player's
    // words come only from what they actually typed, never from the model.
    const filteredDialogue = this.stripPlayerVoicedLines(dialogue, playerName);

    if (!rawNarration && filteredDialogue.length === 0) {
      throw new Error('No narration or dialogue found in response');
    }

    // Consolidation (merge same-speaker consecutive lines, cap to
    // MAX_DIALOGUE_BLOCKS) + word-budget trimming, via the shared helper
    // that formatPartialForDisplay (live streaming preview) also uses —
    // one function, one set of rules, so the two can never disagree.
    const { narration, dialogue: budgetedDialogue } = this.consolidateAndBudget(
      rawNarration,
      filteredDialogue,
    );

    return { narration, dialogue: budgetedDialogue, storySuggestions };
  }

  // A small set of reporting verbs the model occasionally tacks onto a
  // speaker's name (e.g. "Aman says:" instead of the required "Aman:")
  // despite the format rule spelling out the exact syntax. Left
  // unnormalized this breaks two things at once: (1) the player sees a
  // name label with a stray verb baked into it ("Aman says:" rendered bold
  // as if "says" were part of the character's name), and (2) more
  // seriously, stripPlayerVoicedLines below does an exact-string match
  // against the player's name to drop any line the AI puts in the
  // player's mouth — "Aman says" no longer equals "Aman", so that guard
  // silently fails to catch exactly the case it exists for. Normalizing
  // the captured name here, before either the player-voicing check or
  // rendering ever sees it, fixes both at the source.
  private static readonly REPORTING_VERBS = new Set([
    'says',
    'say',
    'said',
    'asks',
    'ask',
    'asked',
    'replies',
    'reply',
    'replied',
    'shouts',
    'shout',
    'shouted',
    'whispers',
    'whisper',
    'whispered',
    'exclaims',
    'exclaim',
    'exclaimed',
    'adds',
    'add',
    'added',
    'continues',
    'continue',
    'continued',
    'mutters',
    'mutter',
    'muttered',
    'responds',
    'respond',
    'responded',
    'yells',
    'yell',
    'yelled',
    'snaps',
    'snap',
    'snapped',
    'interrupts',
    'interrupt',
    'interrupted',
    'sighs',
    'sigh',
    'sighed',
    'laughs',
    'laugh',
    'laughed',
  ]);

  /**
   * Strips a trailing reporting verb from a captured speaker name — "Aman
   * says" -> "Aman", "Mishra asks" -> "Mishra" — while leaving genuine
   * multi-word names (e.g. "Inspector Rathore") untouched, since only the
   * LAST word is checked and only against this specific closed verb list.
   */
  private normalizeSpeakerName(rawName: string): string {
    const trimmed = rawName.trim();
    const words = trimmed.split(/\s+/);
    if (words.length < 2) return trimmed;
    const lastWord = words[words.length - 1]
      .toLowerCase()
      .replace(/[.,!?]+$/, '');
    if (OrchestratorService.REPORTING_VERBS.has(lastWord)) {
      const withoutVerb = words.slice(0, -1).join(' ').trim();
      // Never return an empty name — if stripping the verb leaves nothing
      // (a malformed "says:" line with no actual name), keep the original
      // text rather than producing a blank speaker label.
      return withoutVerb || trimmed;
    }
    return trimmed;
  }

  /**
   * Drops any dialogue line whose speaker name matches the player's own
   * display name (case-insensitive) — the AI must never put words in the
   * player's mouth. Shared by both the final parser and the live-streaming
   * partial preview so a player-voiced line can never sneak through via one
   * path and not the other.
   */
  private stripPlayerVoicedLines(
    dialogue: DialogueLine[],
    playerName?: string,
  ): DialogueLine[] {
    const normalizedPlayer = playerName?.trim().toLowerCase();
    if (!normalizedPlayer) return dialogue;
    const filtered = dialogue.filter(
      (line) => line.character.trim().toLowerCase() !== normalizedPlayer,
    );
    const escapedPlayer = normalizedPlayer.replace(
      /[.*+?^${}()|[\]\\]/g,
      '\\$&',
    );
    const playerPattern = new RegExp(`\\b${escapedPlayer}\\s*:\\s*.*$`, 'i');
    for (const line of filtered) {
      line.text = line.text.replace(playerPattern, '').trim();
    }
    return filtered.filter((line) => line.text.length > 0);
  }

  /**
   * Hard pacing + length enforcement, shared by the final parser above and
   * the live-streaming partial-preview below. The prompt ASKS the model to
   * give each character exactly one line and stay within the word budget,
   * but a 70B model at temperature 0.85 doesn't always comply — the
   * reported failure mode is the same character (e.g. "Kabir", "Aadya")
   * appearing in 2-3 separate dialogue blocks within one turn, sometimes
   * consecutively, sometimes with another character's line in between
   * ("Aadya: ... Rohan: ... Aadya: ..."). Rather than DROPPING the extra
   * blocks (which throws content away and, when only applied to the final
   * text, is exactly what made the displayed text shrink dramatically
   * compared to what had just streamed live), every line from the same
   * speaker ANYWHERE in the turn — not just adjacent ones — is MERGED into
   * that speaker's first block, in speaking order. This is what makes "a
   * character never speaks twice in one message" a guarantee enforced by
   * code, not just a prompt instruction the model might not follow. Then
   * cap the whole turn to MAX_DIALOGUE_BLOCKS distinct speakers, truncate
   * each block and the narration to their own word budgets, and if still
   * over the total budget, drop trailing blocks (never chop one
   * mid-sentence).
   */
  /**
   * Removes the long dashes (— –) and spaced hyphens the model loves to use
   * as sentence glue. Players read them as broken/odd text in Hinglish, so
   * they're turned into a comma (or dropped next to other punctuation).
   * Word-internal hyphens such as "shapath-bandh" are kept.
   */
  cleanDashes(text: string): string {
    if (!text) return text;
    return text
      .replace(/(^|\n)([*\s]*)[—–]+\s*/g, '$1$2')
      .replace(/\s*[—–]+\s*(?=[.!?…,*"]|$)/gm, '')
      .replace(/\s*[—–]+\s*/g, ', ')
      .replace(/\s+-{1,2}\s+/g, ', ')
      .replace(/,\s*,/g, ',')
      .replace(/,\s*([.!?…])/g, '$1')
      .replace(/([?!.…])\s*,\s*/g, '$1 ');
  }

  private consolidateAndBudget(
    rawNarration: string,
    rawDialogue: DialogueLine[],
    enforceTotalBudget: boolean = true,
  ): { narration: string; dialogue: DialogueLine[] } {
    // Collapse degenerate repetition loops FIRST, before word-budget
    // truncation or speaker-merging — a raw narration/dialogue string like
    // "Pandit ji? Pandit ji? Kya aap yahan ho? Pandit ji? Pandit ji? Kya
    // aap yahan ho?..." repeated many times within ONE line is the model
    // itself looping mid-generation (a known open-model failure mode,
    // worse under long prompts), not multiple genuine lines to merge. See
    // collapseRepeatedPhrases below — this is what actually fixed the
    // "same sentence repeated 5-7 times in one message" bug seen in
    // production screenshots/logs.
    const cleanedRawNarration = this.cleanDashes(
      this.collapseRepeatedPhrases(rawNarration),
    );
    const cleanedRawDialogue = rawDialogue.map((line) => ({
      ...line,
      text: this.cleanDashes(this.collapseRepeatedPhrases(line.text)),
    }));

    const narration = this.truncateToWordBudget(
      cleanedRawNarration,
      this.NARRATION_WORD_BUDGET,
    );

    // Group by speaker (case-insensitive), keyed on each character's FIRST
    // appearance so speaking order in the final output matches when they
    // first spoke — a later repeat appearance's text gets appended onto
    // that same block instead of starting a new one.
    const consolidated: DialogueLine[] = [];
    const blockIndexByCharacter = new Map<string, number>();
    for (const line of cleanedRawDialogue) {
      const key = line.character.trim().toLowerCase();
      const existingIndex = blockIndexByCharacter.get(key);
      if (existingIndex !== undefined) {
        const existing = consolidated[existingIndex];
        const newText = line.text.trim();
        // Guards the same failure mode across separately-tagged blocks
        // from the same speaker: if this block's text is already present
        // verbatim at the end of what's been merged so far, don't append
        // a duplicate copy of it.
        const alreadyPresent =
          newText.length > 0 &&
          (existing.text.trim().toLowerCase() === newText.toLowerCase() ||
            existing.text.toLowerCase().endsWith(newText.toLowerCase()));
        if (!alreadyPresent) {
          existing.text = `${existing.text} ${newText}`.trim();
        }
        existing.isUnclosed = line.isUnclosed;
      } else {
        blockIndexByCharacter.set(key, consolidated.length);
        consolidated.push({ ...line });
      }
    }
    const trimmedDialogue = consolidated.slice(0, this.MAX_DIALOGUE_BLOCKS);

    const budgetedDialogue = trimmedDialogue.map((line) => ({
      ...line,
      text: this.truncateToWordBudget(
        line.text,
        this.DIALOGUE_LINE_WORD_BUDGET,
      ),
    }));
    // Dropping trailing blocks to fit the total budget is a real content
    // decision that belongs in the FINAL saved/displayed text (enforced
    // by default, unchanged from before). But when this same function is
    // used for the LIVE STREAMING PREVIEW (formatPartialForDisplay passes
    // enforceTotalBudget: false), applying it tick-by-tick to a still-
    // growing buffer is what caused the reported "streaming freezes, then
    // a huge message suddenly appears" bug: as more raw text streams in
    // and the running total crosses 120 words, a block that had already
    // been shown in full on an earlier tick would suddenly get dropped —
    // a real shrink. The onChunk handler in processTurn already refuses
    // to forward any tick whose formatted text doesn't cleanly extend
    // what's already on screen (to avoid showing a visible correction),
    // so that shrink didn't corrupt anything — it just silently froze the
    // preview until enough NEW content had streamed in to produce a clean
    // extension again, which could take a while and then land as one big
    // jump. Skipping the trim for the live preview removes the shrink
    // at its source, so the preview can keep growing smoothly the whole
    // time; the actual saved/final message still gets the real budget
    // enforced via this same function's default (enforceTotalBudget: true)
    // once the turn is complete, so final message length/quality is
    // completely unaffected.
    const countWords = (s: string) =>
      s.trim() ? s.trim().split(/\s+/).length : 0;
    let totalWords =
      countWords(narration) +
      budgetedDialogue.reduce((sum, l) => sum + countWords(l.text), 0);
    if (enforceTotalBudget) {
      while (
        totalWords > this.TOTAL_TURN_WORD_BUDGET &&
        budgetedDialogue.length > 1
      ) {
        const dropped = budgetedDialogue.pop()!;
        totalWords -= countWords(dropped.text);
      }
    }

    return { narration, dialogue: budgetedDialogue };
  }

  /**
   * Collapses a degenerate LLM repetition loop within a single piece of
   * text — e.g. "Pandit ji? Pandit ji? Kya aap yahan ho? Pandit ji? Pandit
   * ji? Kya aap yahan ho?..." repeated many times in one raw string. Splits
   * on sentence boundaries and detects a repeating cycle of 1-4 sentences,
   * keeping the first occurrence and dropping every subsequent full repeat
   * of that same cycle. A single back-to-back repeat (e.g. calling a name
   * twice for emphasis — "Pandit ji? Pandit ji?") is left alone; this only
   * kicks in once a cycle has clearly repeated more than once, so it never
   * touches normal, intentional dialogue.
   */
  private collapseRepeatedPhrases(text: string): string {
    if (!text) return text;
    const parts = (text.match(/[^.!?]+[.!?]*/g) || [text])
      .map((s) => s.trim())
      .filter(Boolean);
    if (parts.length <= 2) return text.trim();
    const normalized = parts.map((p) => p.toLowerCase().replace(/\s+/g, ' '));
    const keep: boolean[] = new Array<boolean>(parts.length).fill(true);

    for (let period = 1; period <= 4; period++) {
      let i = 0;
      while (i + period * 2 <= normalized.length) {
        let cycleMatches = true;
        for (let k = 0; k < period; k++) {
          if (normalized[i + k] !== normalized[i + period + k]) {
            cycleMatches = false;
            break;
          }
        }
        if (!cycleMatches) {
          i++;
          continue;
        }
        // Found at least 2 back-to-back repetitions of this `period`-
        // sentence cycle starting at i. Keep the first occurrence, drop
        // every subsequent full repetition of the same cycle.
        let repeatStart = i + period;
        while (repeatStart + period <= normalized.length) {
          let stillMatches = true;
          for (let k = 0; k < period; k++) {
            if (normalized[i + k] !== normalized[repeatStart + k]) {
              stillMatches = false;
              break;
            }
          }
          if (!stillMatches) break;
          for (let k = 0; k < period; k++) keep[repeatStart + k] = false;
          repeatStart += period;
        }
        i = repeatStart;
      }
    }

    const collapsed = parts
      .filter((_, idx) => keep[idx])
      .join(' ')
      .trim();
    return collapsed || text.trim();
  }

  /**
   * Best-effort parse of a PARTIAL (still-streaming) raw buffer into
   * display text, used ONLY to compute what to forward live during
   * streaming (see the onChunk handler in processTurn above) — never for
   * the final saved message. Only includes content that is unambiguously
   * complete: a narration segment needs both its opening and closing
   * asterisk already arrived, a dialogue line needs both its opening and
   * closing quote — a still-in-progress trailing fragment is left out
   * entirely rather than guessed at, so nothing forwarded here ever needs
   * to be retracted. Runs the result through the exact same
   * consolidateAndBudget() the final parser uses, so the live preview is
   * mathematically a strict prefix of the eventual final text.
   */
  private formatPartialForDisplay(
    buffer: string,
    playerName?: string,
    validCharacterNames: string[] = [],
  ): string {
    // Find all closed narration segments
    const narrationMatches = [...buffer.matchAll(/\*([^*]+)\*/g)].map((m) =>
      m[1].trim(),
    );

    // Check if there is an unclosed narration at the end of the buffer
    let unclosedNarration = '';
    let isNarrationUnclosed = false;
    const lastAsterisk = buffer.lastIndexOf('*');
    let withoutNarration = buffer;
    if (lastAsterisk !== -1) {
      const asteriskCount = (buffer.match(/\*/g) || []).length;
      if (asteriskCount % 2 !== 0) {
        unclosedNarration = buffer.substring(lastAsterisk + 1).trim();
        withoutNarration = buffer.substring(0, lastAsterisk);
        isNarrationUnclosed = true;
      }
    }

    const rawNarration = [...narrationMatches, unclosedNarration]
      .filter(Boolean)
      .join(' ');
    withoutNarration = withoutNarration.replace(/\*([^*]+)\*/g, '');

    const dialogue: DialogueLine[] = [];
    // Allow matching trailing unclosed dialogue lines at the end of the string
    // Capture closed vs unclosed trailing quotes
    const lineRegex =
      /([\p{L}][\p{L}0-9' .-]{0,40}):\s*["“]([^"”]*?)(["”]|(?=$))/gu;
    let match: RegExpExecArray | null;
    while ((match = lineRegex.exec(withoutNarration)) !== null) {
      const rawName = this.normalizeSpeakerName(match[1]);
      const normalizedName = this.matchAndNormalizeSpeaker(
        rawName,
        validCharacterNames,
      );
      const isUnclosed = !match[3];
      dialogue.push({
        character: normalizedName,
        text: match[2].trim(),
        isUnclosed,
      });
    }

    const filteredDialogue = this.stripPlayerVoicedLines(dialogue, playerName);

    if (!rawNarration && filteredDialogue.length === 0) return '';

    // enforceTotalBudget: false — see consolidateAndBudget's comment on
    // that parameter. The live preview must never shrink a block it's
    // already shown in full as more of the turn streams in; only the
    // FINAL saved text (parseStructuredResponse's call, a few hundred
    // lines up, left at the default true) needs the total-length cap
    // actually enforced.
    const { narration, dialogue: budgetedDialogue } = this.consolidateAndBudget(
      rawNarration,
      filteredDialogue,
      false,
    );
    return this.formatStructuredResponseForDisplay({
      narration,
      dialogue: budgetedDialogue,
      isNarrationUnclosed,
    });
  }

  /**
   * Best-effort JSON.parse with light repair for common LLM trailing-JSON
   * mistakes (trailing commas, an unclosed final brace, stray text after the
   * object). A single hard JSON.parse() failure used to silently discard
   * ALL structured suggestions for the turn — including variable_updates —
   * which is why HUD indicators could sit frozen for an entire conversation
   * even though the story was clearly progressing. This trades strictness
   * for resilience: partial/slightly-malformed state is far better than none.
   */
  private parseStateJsonLenient(raw: string): StorySuggestions | undefined {
    const attempt = (s: string): StorySuggestions | undefined => {
      try {
        return JSON.parse(s);
      } catch {
        return undefined;
      }
    };

    const cleanRaw = raw.replace(/:\s*\+([0-9]+)/g, ': $1');

    // 1. As-is.
    let result = attempt(cleanRaw);
    if (result) return result;

    // 2. Strip trailing commas before } or ].
    const noTrailingCommas = cleanRaw.replace(/,(\s*[}\]])/g, '$1');
    result = attempt(noTrailingCommas);
    if (result) return result;

    // 3. Extract the outermost balanced {...} in case of stray leading/
    // trailing text, then retry both raw and trailing-comma-stripped.
    const firstBrace = cleanRaw.indexOf('{');
    const lastBrace = cleanRaw.lastIndexOf('}');
    if (firstBrace !== -1 && lastBrace > firstBrace) {
      const sliced = cleanRaw.slice(firstBrace, lastBrace + 1);
      result = attempt(sliced) ?? attempt(sliced.replace(/,(\s*[}\]])/g, '$1'));
      if (result) return result;
    }

    // 4. Last resort: the object never got its closing brace (model ran out
    // of budget mid-JSON). Auto-close as many braces/brackets as are open,
    // dropping a dangling trailing comma/partial key first.
    if (firstBrace !== -1) {
      let partial = cleanRaw.slice(firstBrace).replace(/,\s*"[^"]*$/g, ''); // drop trailing incomplete key
      partial = partial.replace(/,\s*$/g, '');
      const opens = (partial.match(/[{[]/g) || []).length;
      const closes = (partial.match(/[}\]]/g) || []).length;
      const closer = [...partial]
        .filter((c) => c === '{' || c === '[')
        .reverse();
      let patched = partial;
      for (let i = 0; i < opens - closes; i++) {
        patched += closer[i] === '{' ? '}' : ']';
      }
      result = attempt(patched);
      if (result) return result;
    }

    return undefined;
  }

  /**
   * When parseStateJsonLenient's repair strategies still can't produce
   * valid JSON — most often because the model embedded an unescaped quote
   * inside a free-text field, e.g. a memory string like
   * `"...ne mujhe pukaara tha?" kehkar pahchana"`, which breaks the JSON
   * string boundary in a way no generic bracket-balancing fix can safely
   * repair — this recovers whichever individual fields can be extracted
   * independently via targeted regexes, instead of discarding the whole
   * turn's suggestions (variable_updates, scene_transition, memories, all
   * of it) just because ONE field happened to be malformed. Best-effort:
   * any field this can't confidently extract is simply left out, same as
   * if the model hadn't mentioned it at all.
   */
  private recoverPartialState(raw: string): StorySuggestions | undefined {
    const result: StorySuggestions = {};
    let recoveredAnything = false;

    const varMatch = raw.match(/"variable_updates"\s*:\s*\{([^}]*)\}/);
    if (varMatch) {
      const updates: Record<string, number> = {};
      for (const m of varMatch[1].matchAll(
        /"([^"]+)"\s*:\s*(-?\d+(?:\.\d+)?)/g,
      )) {
        updates[m[1]] = Number(m[2]);
      }
      if (Object.keys(updates).length > 0) {
        result.variable_updates = updates;
        recoveredAnything = true;
      }
    }

    const worldMatch = raw.match(/"world_state_updates"\s*:\s*\{([^}]*)\}/);
    if (worldMatch) {
      const updates: Record<string, string> = {};
      for (const m of worldMatch[1].matchAll(/"([^"]+)"\s*:\s*"([^"]*)"/g)) {
        updates[m[1]] = m[2];
      }
      if (Object.keys(updates).length > 0) {
        result.world_state_updates = updates;
        recoveredAnything = true;
      }
    }

    const sceneMatch = raw.match(/"scene_transition"\s*:\s*"([^"]+)"/);
    if (sceneMatch) {
      result.scene_transition = sceneMatch[1];
      recoveredAnything = true;
    }

    const scoreMatch = raw.match(/"score_delta"\s*:\s*(-?\d+)/);
    if (scoreMatch) {
      result.score_delta = Number(scoreMatch[1]);
      recoveredAnything = true;
    }

    // memories/outcomes are the fields most likely to CONTAIN the actual
    // broken string, since they're free-form text (that's where an
    // unescaped quote comes from) — only pull out cleanly-quoted segments,
    // never attempt to guess-repair a broken one.
    const memoriesMatch = raw.match(/"memories"\s*:\s*\[([\s\S]*?)\]/);
    if (memoriesMatch) {
      const items = [...memoriesMatch[1].matchAll(/"([^"]*)"/g)]
        .map((m) => m[1])
        .filter(Boolean);
      if (items.length > 0) {
        result.memories = items.slice(0, 2);
        recoveredAnything = true;
      }
    }

    return recoveredAnything ? result : undefined;
  }

  private formatStructuredResponseForDisplay(
    structured: StructuredStoryResponse,
  ): string {
    const parts: string[] = [];

    if (structured.narration && structured.narration.trim()) {
      const narr = structured.narration.trim();
      if (structured.isNarrationUnclosed) {
        parts.push(narr.startsWith('*') ? narr : `*${narr}`);
      } else {
        parts.push(narr.startsWith('*') ? narr : `*${narr}*`);
      }
    }

    for (const line of structured.dialogue) {
      if (line.isUnclosed) {
        parts.push(`${line.character}: "${line.text}`);
      } else {
        parts.push(`${line.character}: "${line.text}"`);
      }
    }

    return parts.join('\n\n');
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // Hint Generator
  // ═══════════════════════════════════════════════════════════════════════════

  /**
   * Returns 2-3 short, tap-to-send hint options rather than one paragraph —
   * the player picks one and it goes straight into the conversation as
   * their next message. Prefers authored scene choices (already tuned,
   * guaranteed short) and tops up with LLM-generated options when there
   * aren't enough authored choices to fill 2-3 slots.
   */
  async generateHint(
    conversationId: string,
    userId: string,
  ): Promise<string[]> {
    const conversation = await this.conversationRepo.findOne({
      where: { id: conversationId, user_id: userId },
    });
    if (!conversation)
      return [
        'Dekho aage kya hota hai, apne character ke hisaab se react karo.',
      ];

    const story = await this.storyRepo.findOne({
      where: { id: conversation.story_id },
    });
    if (!story) return ['Story ko naturally follow karo.'];

    const currentSceneData = this.getCurrentSceneData(story, conversation);

    // Filter choices to exclude those already selected by the user in this conversation
    const userMessages = await this.messageRepo.find({
      where: { conversation_id: conversation.id, role: 'user' },
      select: { content: true },
    });
    const sentTexts = new Set(
      userMessages.map((m) => m.content.trim().toLowerCase()),
    );

    const availableChoices: string[] = ((currentSceneData?.choices || []) as any[])
      .map((c) => (c && typeof c.text === 'string' ? c.text : ''))
      .filter(Boolean)
      .filter((text: string) => !sentTexts.has(text.trim().toLowerCase()));

    // Authored choices are already short and story-tuned — use up to 2,
    // then top up to 3 total with a fresh LLM-generated option so the
    // player isn't just seeing the same authored list every time they ask.
    const hints: string[] = availableChoices.slice(0, 2);

    if (hints.length < 3 && story.hint_rules) {
      const recentMessages = await this.messageRepo.find({
        where: { conversation_id: conversation.id },
        order: { created_at: 'DESC' },
        take: 10,
      });
      const historyStr = recentMessages
        .reverse()
        .map((m) => `${m.role === 'user' ? `PLAYER (${hintPlayerName})` : 'STORY'}: ${m.content}`)
        .join('\n');

      const hintCharacters = await this.characterRepo.find({
        where: { story_id: story.id },
      });
      const hintUser = await this.userRepo
        .findOne({ where: { id: userId } })
        .catch(() => null);
      const hintPlayerName =
        hintUser?.display_name ||
        hintUser?.username ||
        hintCharacters.find((c) => c.is_primary)?.role_of_user ||
        story.player_role_name ||
        'Player';
      const npcNames = hintCharacters.map((c) => c.name).join(', ');
      const hintPrompt = `HINT REQUEST for story "${story.title}".
THE PLAYER (the person reading these hints) is "${hintPlayerName}". Characters may call the player by that name in the history. Write every hint TO the player as "tum" (e.g. "Rani se poocho..."). NEVER mention "${hintPlayerName}" in a hint and never suggest asking or talking to "${hintPlayerName}" — that is the player himself.
Characters the player can talk to: ${npcNames}. Only suggest talking to these characters.
Current scene: ${conversation.current_scene || 'Opening'}
Current objective: ${conversation.scene_objective || story.about}
Variables: ${JSON.stringify(conversation.current_variables || {})}

RECENT CONVERSATION HISTORY:
${historyStr}

Hint Rules: ${story.hint_rules}
${hints.length > 0 ? `Already offering these options, do not repeat them: ${hints.join(' | ')}` : ''}

CRITICAL INSTRUCTION: Generate ${3 - hints.length} short, distinct guidance tips, ideas, or dialogue suggestions (e.g., "Ask Bunty what he saw on the fire escape" or "Try to press Meera about her timeline") that guide the player on what they could say or ask in their next turn.
Each suggestion must:
1. Be a guiding prompt or suggestion for what to say/do next, NOT a direct first-person message.
2. Be written in natural conversational ${getChatLanguageProfile(story.language).narrationLangPhrase}.
3. Be extremely short and concise (under 12 words).
4. Be a subtle, helpful nudge that guides the player's thinking without giving away the full mystery, secret, or exact answer. Keep the story's suspense intact.

Output ONLY the raw suggestion(s), one per line, no bullet points, no numbering, no quotes, no extra commentary.`;

      try {
        const raw = await this.streamLLMResponse(hintPrompt, () => {});
        const generated = raw
          .split('\n')
          .map((l) => this.cleanDashes(l.replace(/^[-*\d.)\s]+/, '').trim()))
          .filter((l) => l.length > 0 && l.length < 140)
          // Belt and braces: drop any hint that still names the player.
          .filter(
            (l) =>
              hintPlayerName === 'Player' ||
              !l.toLowerCase().includes(hintPlayerName.toLowerCase()),
          );
        hints.push(...generated.slice(0, 3 - hints.length));
      } catch {
        // fall through to fallback below if this leaves hints empty
      }
    }

    if (hints.length === 0) {
      hints.push(
        `Socho, ${story.about?.split('.')[0] || 'ab aage kya hoga'}? Tum kaise react karoge?`,
      );
    }

    return hints.slice(0, 3);
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // Initialize session variables
  // ═══════════════════════════════════════════════════════════════════════════

  async initializeSessionVariables(conversationId: string): Promise<void> {
    const conversation = await this.conversationRepo.findOne({
      where: { id: conversationId },
    });
    if (!conversation) return;

    const story = await this.storyRepo.findOne({
      where: { id: conversation.story_id },
    });
    if (!story) return;

    const vars: Record<string, number> = {};
    if (story.variables) {
      for (const varDef of (story.variables as Array<{ name: string; initial_value?: number }>)) {
        if (varDef && typeof varDef.name === 'string') {
          vars[varDef.name] = typeof varDef.initial_value === 'number' ? varDef.initial_value : 0;
        }
      }
    }

    let initialScene: { id?: string; name?: string; objective?: string; location?: string } | null = null;
    if (story.scenes && story.scenes.length > 0) {
      initialScene = story.scenes[0] as { id?: string; name?: string; objective?: string; location?: string };
    }

    // Initialize world state from story's initial_world_state
    const worldState = { ...(story.initial_world_state || {}) };

    await this.conversationRepo.update(conversationId, {
      current_variables: vars,
      world_state: worldState,
      character_runtime_state: {},
      scheduled_consequences: [],
      discovered_facts_tagged: [],
      turns_since_last_summary: 0,
      current_scene:
        initialScene?.name || story.about?.split('.')[0] || 'Opening',
      current_scene_id: initialScene?.id,
      scene_objective: initialScene?.objective || story.mission_goal,
      current_location: initialScene?.location,
    });
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // Utility Methods
  // ═══════════════════════════════════════════════════════════════════════════

  private extractScoreDelta(rawText: string, _userText?: string): number {
    const match = rawText.match(/\[SCORE_DELTA:\s*([+-]?\d+)\]/i);
    if (match && match[1]) return parseInt(match[1], 10);
    return 0;
  }

  private stripScoreDeltaTag(rawText: string): string {
    return rawText.replace(/\[SCORE_DELTA:\s*[+-]?\d+\]/gi, '').trim();
  }

  private validateAndSanitizeResponse(
    rawText: string,
    userText?: string,
    userRole?: string,
  ): string {
    let clean = this.stripScoreDeltaTag(rawText);

    if (userRole) {
      // Escaped and limited to ONE line: the old pattern ([^*]*) could run
      // across newlines and wipe the whole reply when it began with the
      // player's role name, leaving an empty turn.
      const escapedRole = userRole.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
      const userRolePattern = new RegExp(
        `^(\\*?${escapedRole}[^*\\n]*\\*?\\n?)+`,
        'i',
      );
      clean = clean.replace(userRolePattern, '').trim();
    }

    if (userText && userText.length > 5) {
      const lines = clean.split('\n');
      if (
        lines.length > 0 &&
        lines[0].toLowerCase().includes(userText.toLowerCase())
      ) {
        clean = lines.slice(1).join('\n').trim();
      }
    }

    if (!clean) {
      // Never invent a canned line here: it used a fixed character
      // ("Aarohi") that doesn't exist in most stories, and two empty
      // generations in a row produced the SAME canned text, which the
      // repetition guard then rejected — the "same reply every time" /
      // "something went wrong" bug. An empty generation is retried instead.
      throw new Error('EMPTY_GENERATION');
    }

    return clean;
  }

  // ═══════════════════════════════════════════════════════════════════════════
  // LLM Streaming Layer — actual HTTP calls now live in the shared
  // LlmClientService (backend/src/llm/), since that's pure transport, not
  // Story Engine logic. This method just adds the Story-Engine-specific
  // offline fallback on top.
  // ═══════════════════════════════════════════════════════════════════════════

  private async streamLLMResponse(
    prompt: string,
    onChunk: (chunk: string) => void,
    signal?: AbortSignal,
    options?: { temperature?: number; frequency_penalty?: number; useFallbackModel?: boolean },
  ): Promise<string> {
    // The offline simulator is a genuine local-dev convenience for running
    // this backend with zero API keys configured — it must NEVER be used to
    // silently paper over a real provider failure once a key IS configured.
    // This used to catch-and-fallback on ANY error from llmClient
    // (mid-stream stall, rate limit, dropped connection — all real,
    // recoverable-by-retry failures), which meant a player's actual story
    // reply could get silently swapped mid-stream for hardcoded, unrelated
    // canned text (a "Jannat in a cafeteria" scene, a literal "Character:"
    // speaker label) that then got saved as if it were a real turn,
    // corrupting every later prompt's history. A configured-but-failing
    // provider must now propagate its error to the caller (processTurn),
    // which surfaces an honest, retryable error to the player instead.
    const hasConfiguredProvider = await this.llmClient.hasConfiguredProvider();
    if (!hasConfiguredProvider) {
      this.logger.warn(
        'No LLM provider configured (OPENROUTER_API_KEY/OPENAI_API_KEY unset) — using offline simulation.',
      );
      return await this.simulateRoleplayStream(prompt, onChunk);
    }
    // Diagnostic only — prompt size is the single biggest lever on
    // generation time/reliability (a bloated rolling summary, an unbounded
    // character-memory list, or a huge recent-history window all inflate
    // this). Logging it next to every stall/timeout in Railway is what
    // makes a "this conversation keeps timing out" report investigable
    // instead of a guess — if the same conversation ID keeps showing a
    // much larger prompt than normal turns, that's the actual lead.
    if (prompt.length > 16000) {
      this.logger.warn(
        `Unusually large prompt (${prompt.length} chars, ~${Math.round(prompt.length / 4)} tokens) being sent to the LLM — this raises stall/timeout risk.`,
      );
    }
    return await this.llmClient.streamCompletion(prompt, onChunk, signal, options);
  }

  /**
   * Offline fallback when no LLM_API key is configured — still emits the
   * real plain-text-first + <<<STATE>>> format, token-paced, so local dev
   * without an API key still demonstrates genuine live streaming instead of
   * masking the old all-at-once behavior.
   */
  private async simulateRoleplayStream(
    prompt: string,
    onChunk: (chunk: string) => void,
  ): Promise<string> {
    let mockOutput = '';

    if (prompt.includes('Fast Forward') || prompt.includes('FAST FORWARD')) {
      mockOutput = [
        '*Waqt guzar jaata hai... cafeteria dhire dhire khali hone lagta hai. Jannat apni book band karke window se bahar dekhti hai.*',
        '',
        'Jannat: "Acha, tum abhi bhi yahan ho? Class nahi hai tumhari?"',
        this.STATE_MARKER +
          JSON.stringify({
            memories: ['Player spent time with Jannat after lunch.'],
            variable_updates: { love: 2, trust: 1 },
            character_state_updates: {
              Jannat: { mood: 'curious', trust_delta: 2 },
            },
          }) +
          this.END_MARKER,
      ].join('\n');
    } else if (prompt.includes('story begins')) {
      mockOutput = [
        '*Cafeteria ke shor ke beech ek naya chehra nazar aata hai — ek ladki akele baith ke kitab padh rahi hai.*',
        '',
        'Character: "Hey... haan, baith sakte ho. Main waise bhi nayi hoon yahan."',
        this.STATE_MARKER +
          JSON.stringify({
            memories: ['First meeting at the cafeteria.'],
            character_state_updates: {
              Character: { mood: 'nervous', trust_delta: 0 },
            },
          }) +
          this.END_MARKER,
      ].join('\n');
    } else {
      mockOutput = [
        '*Woh tumhari taraf dekhti hai, ek warm muskaan ke saath.*',
        '',
        'Character: "Haan? Kuch kehna tha?"',
        this.STATE_MARKER +
          JSON.stringify({ variable_updates: { trust: 1 } }) +
          this.END_MARKER,
      ].join('\n');
    }

    const tokens = mockOutput.split(' ');
    let fullText = '';
    for (let i = 0; i < tokens.length; i++) {
      const token = (i === 0 ? '' : ' ') + tokens[i];
      fullText += token;
      onChunk(token);
      await new Promise((resolve) => setTimeout(resolve, 30));
    }

    return fullText;
  }

  private getWordSimilarity(str1: string, str2: string): number {
    const toWordsSet = (s: string) => {
      return new Set(
        s
          .toLowerCase()
          .replace(/[^\w\s\u0900-\u097F]/g, '') // Keep English/Hindi alphabets, numbers, whitespace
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

  private getNarrationText(text: string): string {
    const matches = [...text.matchAll(/\*([^*]+)\*/g)].map((m) => m[1].trim());
    return matches.join(' ').trim();
  }
}