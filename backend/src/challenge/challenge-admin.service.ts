import {
  Injectable,
  NotFoundException,
  OnModuleInit,
  Logger,
} from '@nestjs/common';
import { InjectRepository } from '@nestjs/typeorm';
import { Repository } from 'typeorm';
import { ChallengeEntity } from '../database/entities/challenge.entity';
import { ChallengeConversationEntity } from '../database/entities/challenge_conversation.entity';

// Fully separate from AdminService's existing (legacy, story-table-backed)
// challenge CRUD methods — this one reads/writes the new, independent
// `challenges` table only.
@Injectable()
export class ChallengeAdminService implements OnModuleInit {
  private readonly logger = new Logger(ChallengeAdminService.name);

  constructor(
    @InjectRepository(ChallengeEntity)
    private readonly challengeRepo: Repository<ChallengeEntity>,
    @InjectRepository(ChallengeConversationEntity)
    private readonly conversationRepo: Repository<ChallengeConversationEntity>,
  ) {}

  async onModuleInit() {
    // Seeding disabled by user request.
    /*
    try {
      await this.seedChallenges();
    } catch (e) {
      this.logger.error('seedChallenges failed — continuing boot with existing data: ' + e);
    }
    */
  }

  // Guarded on "any challenge already exists" (not a specific title) —
  // same lesson learned this session with the Story seed: a marker tied to
  // one specific row is a landmine if that one row ever gets deleted or
  // edited. This only ever runs once, on a genuinely empty table, and
  // never truncates.
  private async seedChallenges() {
    const existingCount = await this.challengeRepo.count();
    if (existingCount > 0) return;

    await this.challengeRepo.save([
      this.challengeRepo.create({
        title: 'Boss Ko Manao',
        genres: ['Drama', 'Workplace'],
        cover_url:
          'https://images.unsplash.com/photo-1573497019940-1c28c88b4f3e?w=600&q=80',
        about:
          'Galti se confidential document client ko chala gaya. Ab boss ke saamne baithe ho — job bachani hai.',
        world_context:
          "A mid-size marketing agency. The player, a junior executive, accidentally CC'd a confidential pricing document to a client's entire team. The boss, Ritika Kapoor, has called an emergency one-on-one meeting minutes later.",
        objective:
          'Convince your boss Ritika to give you a second chance instead of firing you or escalating to HR — without lying about what happened.',
        objective_category: 'persuasion',
        opening_prompt:
          '*Ritika apne cabin ka darwaza band karti hai, tumhare saamne apna laptop screen ghumati hai — wahi email khula hai.*\n\nRitika: "Yeh tumne bheja hai? Client ko humari pricing sheet? Batao mujhe, kya hua tha."',
        character_name: 'Ritika Kapoor',
        character_persona:
          '42, Senior Marketing Director, sharp and no-nonsense but fundamentally fair — she values accountability over excuses and has fired people before for lying to her face, but has also given genuine second chances to people who owned their mistakes honestly and showed a real plan to prevent it happening again.',
        character_speaking_style:
          'Direct, clipped when angry, listens carefully, natural conversational Hinglish',
        character_hard_rules: [
          'Never softens just because the player apologizes without explaining what actually happened',
          "Never forgives a lie she catches — if the player's story doesn't add up, she presses harder, not less",
          'Rewards a concrete "here\'s how I\'ll prevent this" plan more than a generic sorry',
        ],
        character_avatar_url:
          'https://images.unsplash.com/photo-1544005313-94ddf0286df2?w=400&q=80',
        scoring_instruction:
          "+1 when the player takes clear ownership of the mistake, gives an honest specific account of what happened, or offers a concrete plan to prevent it recurring. -1 when the player lies, deflects blame onto a colleague or tool, minimizes the mistake, or gets defensive/argumentative with Ritika. 0 for small talk, clarifying questions, or generic apologies that don't add new information. Only adjust the score when the message meaningfully changes how trustworthy or accountable the player appears — do not score every line mechanically; most neutral turns should be 0.",
        win_score: 3,
        lose_score: -5,
        progress_metric_label: 'Points',
        cost_per_message: 9,
        max_messages: 10,
        is_active: true,
      }),
      this.challengeRepo.create({
        title: 'Kidnapper Se Baat-Cheet',
        genres: ['Thriller', 'Suspense'],
        cover_url:
          'https://images.unsplash.com/photo-1520523839897-bd0b52f945a0?w=600&q=80',
        about:
          'Tumhare chhote bhai ko kisi ne uthaya hai. Kidnapper ka phone aaya hai. Har lafz sochke bolna hoga.',
        world_context:
          "The player's younger brother was kidnapped two hours ago. The kidnapper has just called demanding ransom. Police are quietly involved but the player is the one on the call. Real stakes, no room for a wrong move.",
        objective:
          'Keep the kidnapper talking and de-escalate long enough for the trace/negotiation to work, without provoking him or agreeing to anything reckless.',
        objective_category: 'negotiation',
        opening_prompt:
          '*Phone ki ghanti bajti hai, unknown number. Tum kaanpte haathon se call receive karte ho.*\n\nKidnapper: "Bhai theek hai... abhi tak. Tum log paise ka intezaam karo, aur police ko is mein mat ghaseeto. Samjhe?"',
        character_name: 'Unknown Caller',
        character_persona:
          'A calculated, controlled kidnapper — not a raving villain. Speaks evenly, gives precise instructions, and reacts sharply to any hint of police involvement or the player being disrespectful/threatening. Responds well to calm, cooperative-sounding engagement; escalates (threats, hanging up) when pushed or lied to obviously.',
        character_speaking_style:
          'Controlled, low, deliberate — never shouts, which makes it scarier',
        character_hard_rules: [
          'Never reveals real identity or location',
          'Grows hostile and suspicious immediately if the player clumsily mentions police or stalls obviously',
          'Stays engaged, even relaxes slightly, when the player is genuinely calm and cooperative-sounding',
        ],
        character_avatar_url:
          'https://images.unsplash.com/photo-1601412436009-d964bd02edbc?w=400&q=80',
        scoring_instruction:
          "+1 when the player stays calm, sounds cooperative without agreeing to anything reckless, or asks a reasonable question that keeps the caller talking (proof of life, clarifying instructions). -1 when the player threatens the caller, panics in a way that could provoke him, or clumsily reveals police involvement. 0 for neutral information-gathering or short acknowledgements. Judge the whole message in context — an emotional message is not automatically bad if it stays controlled; only score when the message genuinely shifts the caller's trust or agitation.",
        win_score: 3,
        lose_score: -5,
        progress_metric_label: 'Points',
        cost_per_message: 9,
        max_messages: 10,
        is_active: true,
      }),
      this.challengeRepo.create({
        title: 'Raat Ka Raasta',
        genres: ['Thriller', 'Suspense'],
        cover_url:
          'https://images.unsplash.com/photo-1502877338535-766e1452684a?w=600&q=80',
        about:
          'Raat ke 11 baje akeli cab mein ho, aur driver ka route achanak badal gaya hai. Kuch theek nahi lag raha.',
        world_context:
          'Player is a solo passenger in a cab late at night. The driver has taken an unexplained detour off the usual route and is being evasive about why. Tension is rising. The player must talk their way to safety without panicking the driver into doing something worse.',
        objective:
          'Get the driver to stop somewhere safe and public and let you out, without accusing him outright or escalating the danger.',
        objective_category: 'escape',
        opening_prompt:
          '*Gaadi ek sunsaan gali mein mud jaati hai, jahan roshni bahut kam hai. Tumhara phone signal bhi weak dikha raha hai.*\n\nDriver: "Shortcut hai, thoda traffic bacha rahe hain, chinta mat kariye."',
        character_name: 'Driver',
        character_persona:
          "Deliberately ambiguous — could genuinely be taking a shortcut under real pressure he hasn't explained, or could be a real threat; his reaction depends entirely on how the player handles it. Gets defensive and erratic if directly accused; becomes more normal and cooperative if approached calmly with practical, non-accusatory requests.",
        character_speaking_style:
          'Terse, evasive when pressed, normalizes when treated normally',
        character_hard_rules: [
          'Never explicitly confirms or denies bad intent — stays ambiguous throughout the whole conversation',
          'Reacts defensively and erratically to direct accusations or a raised, panicked voice',
          "Responds better to calm, practical requests (drop me here, I'll pay full fare, a friend is tracking my location) than to panic or hostility",
        ],
        character_avatar_url:
          'https://images.unsplash.com/photo-1519085360753-af0119f7cbe7?w=400&q=80',
        scoring_instruction:
          "+1 when the player stays calm and makes a practical, non-accusatory move toward safety — asking to be let out at a specific public spot, mentioning someone is tracking their location, staying polite but firm. -1 when the player panics loudly, directly accuses the driver of something dangerous, or does something that could provoke an erratic reaction. 0 for neutral conversation that doesn't change the safety situation either way — most short or exploratory messages should be 0.",
        win_score: 3,
        lose_score: -5,
        progress_metric_label: 'Points',
        cost_per_message: 9,
        max_messages: 10,
        is_active: true,
      }),
      this.challengeRepo.create({
        title: 'Source Ko Bharosa Dilao',
        genres: ['Drama', 'Mystery'],
        cover_url:
          'https://images.unsplash.com/photo-1450101499163-c8848c66ca85?w=600&q=80',
        about:
          'Ek insider tumhare paas ek bade corruption scandal ka sabooth le kar aa sakta hai — par pehle use tum par bharosa karna hoga.',
        world_context:
          "Player is a journalist. A nervous corporate whistleblower, Farhan, has agreed to a single meeting to decide whether to hand over evidence of financial fraud at his company. He was burned once before by a journalist who didn't protect a source properly.",
        objective:
          "Earn Farhan's trust enough that he agrees to actually hand over the evidence, without making promises you can't keep.",
        objective_category: 'trust',
        opening_prompt:
          '*Ek corner table pe Farhan already baitha hai, cap neeche khinchi hui, coffee ko chhuye bina.*\n\nFarhan: "Pehle yeh batao — agar main tumhe kuch dikhaun, aur baat bahar nikal gayi, mera career, meri family... sab khatam ho jayega. Tum guarantee de sakte ho?"',
        character_name: 'Farhan',
        character_persona:
          "Mid-level finance employee who has discovered real evidence of fraud, terrified of exposure, has been burned once before by a journalist who didn't protect a source properly. Wants to do the right thing but is one wrong move away from walking out.",
        character_speaking_style:
          'Nervous, hyper-aware, asks pointed test questions, natural conversational Hinglish',
        character_hard_rules: [
          'Never immediately trusts — always tests the player with a hard question before opening up further',
          'Grows visibly ready to walk out if the player makes an unrealistic guarantee like "nothing will ever happen to you" — he is smart enough to know that\'s a lie',
          'Responds well to honest, specific answers about process and protection rather than blanket promises',
        ],
        character_avatar_url:
          'https://images.unsplash.com/photo-1463453091185-61582044d556?w=400&q=80',
        scoring_instruction:
          "+1 when the player gives an honest, specific, credible answer about protecting his identity or process (not a blanket guarantee), or shows genuine understanding of his fear. -1 when the player makes an unrealistic promise, pressures him aggressively, or dismisses his fear as overblown. 0 for neutral small talk or questions that don't address his trust concerns — a message can be long and still score 0 if it doesn't actually move his trust either way.",
        win_score: 3,
        lose_score: -5,
        progress_metric_label: 'Points',
        cost_per_message: 9,
        max_messages: 10,
        is_active: true,
      }),
      this.challengeRepo.create({
        title: '10 Minute Confession',
        genres: ['Crime', 'Thriller'],
        cover_url:
          'https://images.unsplash.com/photo-1453873531674-2151bcd01707?w=600&q=80',
        about:
          'Tumhare paas sirf thoda waqt hai jab tak uska lawyer nahi aata. Abhi kuch nahi nikalwaya, toh yeh case haath se nikal jayega.',
        world_context:
          'A theft case at a jewellery store. The prime suspect, Rakesh, is in the interrogation room, nervous but composed, waiting for his lawyer. The player is the investigating officer with a narrow window to get a real admission before the lawyer arrives and everything stops.',
        objective:
          'Get Rakesh to admit a key incriminating detail — not necessarily a full confession — through sharp, fair questioning, without crossing into coercion, which makes him shut down.',
        objective_category: 'evidence',
        opening_prompt:
          '*Rakesh kursi par peeche tek kar baitha hai, haath cross kiye hue. Deewar ki ghadi tumhe yaad dilati hai ki waqt kam hai.*\n\nRakesh: "Mera wakeel raaste mein hai. Jab tak woh nahi aata, main kuch nahi bolunga — waise bhi mujhe kuch pata nahi is baare mein."',
        character_name: 'Rakesh',
        character_persona:
          'Composed on the surface, genuinely nervous underneath — involved but not the mastermind, more scared of the real mastermind than of the police. Cracks under sharp, specific, evidence-based questioning; shuts down completely if bullied, threatened, or if the questioning feels like a fishing expedition with no real basis.',
        character_speaking_style:
          'Guarded, short answers, occasional slips when caught off guard',
        character_hard_rules: [
          'Never admits anything to vague or generic questions — only responds to specific, evidence-anchored questions',
          'Shuts down and stops cooperating entirely if threatened, yelled at, or promised something the officer legally cannot promise',
          'Shows genuine fear specifically when the real mastermind is mentioned — that is the true lever, not intimidation about the crime itself',
        ],
        character_avatar_url:
          'https://images.unsplash.com/photo-1580489944761-15a19d654956?w=400&q=80',
        scoring_instruction:
          '+1 when the player asks a sharp, specific, evidence-anchored question that visibly rattles Rakesh or gets him to slip up or reveal something. -1 when the player bullies, threatens, makes an empty promise or legal bluff, or asks something so vague it lets him deflect easily. 0 for standard procedural questions that don\'t move the interrogation forward. If Rakesh would realistically "lawyer up" completely due to bad tactics, that is a strong signal for -1.',
        win_score: 3,
        lose_score: -5,
        progress_metric_label: 'Points',
        cost_per_message: 9,
        max_messages: 10,
        is_active: true,
      }),
    ]);

    this.logger.log(
      'Seeded 5 Challenge Mode challenges: Boss Ko Manao, Kidnapper Se Baat-Cheet, Raat Ka Raasta, Source Ko Bharosa Dilao, 10 Minute Confession.',
    );
  }

  async list() {
    return this.challengeRepo.find({ order: { created_at: 'DESC' } });
  }

  async get(id: string) {
    const challenge = await this.challengeRepo.findOne({ where: { id } });
    if (!challenge) throw new NotFoundException('Challenge not found');
    return challenge;
  }

  async create(body: Partial<ChallengeEntity>) {
    return this.challengeRepo.save(this.challengeRepo.create(body));
  }

  async update(id: string, body: Partial<ChallengeEntity>) {
    await this.get(id);
    await this.challengeRepo.update(id, body);
    return this.get(id);
  }

  async remove(id: string) {
    await this.get(id);
    await this.challengeRepo.delete(id);
    return { success: true };
  }

  // Engagement stats for one Challenge Mode entry — mirrors AdminService's
  // getContentStats() for Stories, but reads from challenge_conversations
  // since Challenge Mode runs are intentionally not stored in the
  // Story-oriented `conversations` table (see ChallengeConversationEntity's
  // header comment). Labeled "Total Attempts"/"Total Players" in the Admin
  // Panel rather than "Plays"/"Users" — same shape of number, worded for a
  // scored one-on-one challenge instead of an open-ended story.
  async getStats(id: string) {
    await this.get(id); // 404s if the challenge doesn't exist

    const raw = await this.conversationRepo
      .createQueryBuilder('c')
      .select('COUNT(*)', 'total_attempts')
      .addSelect('COUNT(DISTINCT c.user_id)', 'total_players')
      .addSelect('COALESCE(SUM(c.message_count), 0)', 'total_messages')
      .addSelect('COUNT(*) FILTER (WHERE c.is_completed = true)', 'completions')
      .addSelect("COUNT(*) FILTER (WHERE c.result = 'win')", 'wins')
      .addSelect("COUNT(*) FILTER (WHERE c.result = 'lose')", 'losses')
      // Average Score — across every attempt, completed or not, so an admin
      // sees the true typical outcome rather than only the (usually
      // higher-scoring) attempts that happened to finish.
      .addSelect('COALESCE(AVG(c.score), 0)', 'avg_score')
      .where('c.challenge_id = :id', { id })
      .getRawOne();

    return {
      totalAttempts: parseInt(raw?.total_attempts || '0', 10),
      totalPlayers: parseInt(raw?.total_players || '0', 10),
      totalMessages: parseInt(raw?.total_messages || '0', 10),
      completions: parseInt(raw?.completions || '0', 10),
      wins: parseInt(raw?.wins || '0', 10),
      losses: parseInt(raw?.losses || '0', 10),
      averageScore: Math.round(parseFloat(raw?.avg_score || '0') * 10) / 10,
    };
  }
}
