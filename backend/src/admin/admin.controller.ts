import {
  Controller,
  Get,
  Post,
  Put,
  Delete,
  Param,
  Body,
  Headers,
  UnauthorizedException,
  Query,
  BadRequestException,
} from '@nestjs/common';
import { AdminService } from './admin.service';
import { GeminiService } from './gemini.service';
import {
  IsArray,
  IsBoolean,
  IsEnum,
  IsInt,
  IsOptional,
  IsString,
  Max,
  Min,
} from 'class-validator';

export class GenerateAiStoryDto {
  @IsString()
  prompt: string;

  @IsBoolean()
  @IsOptional()
  includeScenes?: boolean;

  @IsBoolean()
  @IsOptional()
  includeExitConditions?: boolean;

  // Which language the ENTIRE generated story (narration + every
  // character's dialogue) should be written in. Optional — defaults to
  // 'hinglish' in GeminiService.generateStory so existing admin-panel
  // callers that don't send this yet keep behaving exactly as before.
  @IsEnum([
    'hinglish',
    'hindi',
    'english',
    'tamil',
    'telugu',
    'kannada',
    'bengali',
    'marathi',
    'malayalam',
  ])
  @IsOptional()
  language?: string;
}

export class GenerateAiChallengeDto {
  @IsString()
  prompt: string;

  @IsEnum([
    'hinglish',
    'hindi',
    'english',
    'tamil',
    'telugu',
    'kannada',
    'bengali',
    'marathi',
    'malayalam',
  ])
  @IsOptional()
  language?: string;

  @IsString()
  @IsOptional()
  rosterMode?: string;
}

export class GenerateAiBookDto {
  @IsString()
  prompt: string;

  @IsEnum(['hinglish', 'hindi', 'english', 'kannada'])
  @IsOptional()
  language?: string;

  @IsInt()
  @IsOptional()
  chaptersCount?: number;

  @IsString()
  @IsOptional()
  tone?: string;

  @IsString()
  @IsOptional()
  targetAudience?: string;

  @IsString()
  @IsOptional()
  customCharacters?: string;

  @IsString()
  @IsOptional()
  plotPoints?: string;
}

export class GenerateAiChapterDto {
  @IsString()
  book_title: string;

  @IsString()
  book_synopsis: string;

  @IsInt()
  chapter_number: number;

  @IsString()
  chapter_title: string;

  @IsString()
  chapter_summary: string;

  @IsEnum(['hinglish', 'hindi', 'english'])
  @IsOptional()
  language?: string;

  // When generating a chapter for a book that already exists in the DB,
  // the controller auto-loads every earlier chapter's content for
  // continuity — the admin panel doesn't need to send it. See
  // AdminController.generateBookChapter below.
  @IsString()
  @IsOptional()
  book_id?: string;

  @IsInt()
  @IsOptional()
  total_chapters?: number;

  // Used by the pre-save AI Book Outline flow, where chapters don't have a
  // book_id yet — the admin panel sends whichever earlier chapters it has
  // already generated client-side (see admin-panel/index.html
  // generateSingleChapterText / generateAllChaptersSequentially).
  @IsArray()
  @IsOptional()
  previous_chapters?: Array<{
    chapter_number: number;
    title?: string;
    synopsis?: string;
    content?: string;
  }>;
}

export class SetGeminiKeyDto {
  @IsString()
  key: string;
}

export class SetOpenRouterKeysDto {
  @IsString()
  key: string;
}

export class SetOpenRouterModelDto {
  @IsString()
  model: string;
}

export class UpdateUserStatusDto {
  @IsEnum(['active', 'suspended'])
  status: 'active' | 'suspended';
}

export class UpdateUserDto {
  @IsString()
  @IsOptional()
  display_name?: string;

  @IsString()
  @IsOptional()
  email?: string;

  @IsInt()
  @IsOptional()
  age?: number;

  @IsString()
  @IsOptional()
  gender?: string;

  @IsEnum(['active', 'suspended'])
  @IsOptional()
  status?: 'active' | 'suspended';
}

export class AdjustCoinsDto {
  @IsEnum(['add', 'remove'])
  action: 'add' | 'remove';

  @IsInt()
  @Min(1)
  @Max(1000000)
  amount: number;

  @IsString()
  @IsOptional()
  reason?: string;
}

@Controller('admin')
export class AdminController {
  constructor(
    private readonly adminService: AdminService,
    private readonly geminiService: GeminiService,
  ) {}

  private checkAuth(secret: string) {
    const adminSecret = process.env.ADMIN_SECRET || 'kirdar_admin_2024';
    if (secret !== adminSecret) {
      throw new UnauthorizedException('Invalid admin secret');
    }
  }

  // ─── Stats ────────────────────────────────────────────────────────────────

  @Get('stats')
  async getStats(@Headers('x-admin-secret') secret: string) {
    this.checkAuth(secret);
    return this.adminService.getStats();
  }

  // ─── Analytics ────────────────────────────────────────────────────────────

  @Get('analytics')
  async getAnalytics(@Headers('x-admin-secret') secret: string) {
    this.checkAuth(secret);
    return this.adminService.getAnalytics();
  }

  // ─── User Management ──────────────────────────────────────────────────────

  @Get('users')
  async listUsers(
    @Headers('x-admin-secret') secret: string,
    @Query('search') search?: string,
    @Query('sort') sort?: string,
    @Query('order') order?: 'ASC' | 'DESC',
    @Query('page') page?: string,
    @Query('limit') limit?: string,
    @Query('status') status?: string,
  ) {
    this.checkAuth(secret);
    return this.adminService.listUsers({
      search,
      sort,
      order,
      page: page ? parseInt(page, 10) : 1,
      limit: limit ? parseInt(limit, 10) : 20,
      status,
    });
  }

  @Get('users/:id')
  async getUserDetail(
    @Headers('x-admin-secret') secret: string,
    @Param('id') id: string,
  ) {
    this.checkAuth(secret);
    return this.adminService.getUserDetail(id);
  }

  @Put('users/:id/status')
  async updateUserStatus(
    @Headers('x-admin-secret') secret: string,
    @Param('id') id: string,
    @Body() body: UpdateUserStatusDto,
  ) {
    this.checkAuth(secret);
    return this.adminService.updateUserStatus(id, body.status);
  }

  @Put('users/:id')
  async updateUser(
    @Headers('x-admin-secret') secret: string,
    @Param('id') id: string,
    @Body() body: UpdateUserDto,
  ) {
    this.checkAuth(secret);
    return this.adminService.updateUser(id, body);
  }

  @Post('users/:id/coins')
  async adjustUserCoins(
    @Headers('x-admin-secret') secret: string,
    @Param('id') id: string,
    @Body() body: AdjustCoinsDto,
  ) {
    this.checkAuth(secret);
    return this.adminService.adjustUserCoins(
      id,
      body.action,
      Number(body.amount),
      body.reason,
    );
  }

  // Admin/Super Admin subscription controls — view is already covered by
  // GET users/:id (returns subscriptionSummary + subscriptionHistory), this
  // is the write side: immediately revoke a user's subscription.
  @Post('users/:id/subscription/deactivate')
  async deactivateUserSubscription(
    @Headers('x-admin-secret') secret: string,
    @Param('id') id: string,
  ) {
    this.checkAuth(secret);
    return this.adminService.deactivateUserSubscription(id);
  }

  // ─── Payments (Razorpay, read-only) ────────────────────────────────────

  @Get('payments')
  async listPayments(
    @Headers('x-admin-secret') secret: string,
    @Query('status') status?: string,
    @Query('page') page?: string,
    @Query('limit') limit?: string,
  ) {
    this.checkAuth(secret);
    return this.adminService.listPayments({
      status,
      page: page ? parseInt(page, 10) : 1,
      limit: limit ? parseInt(limit, 10) : 30,
    });
  }

  // ─── Stories CRUD ─────────────────────────────────────────────────────────

  @Get('stories')
  async listStories(@Headers('x-admin-secret') secret: string) {
    this.checkAuth(secret);
    return this.adminService.listStories();
  }

  @Get('stories/:id')
  async getStory(
    @Headers('x-admin-secret') secret: string,
    @Param('id') id: string,
  ) {
    this.checkAuth(secret);
    return this.adminService.getStory(id);
  }

  @Post('stories')
  async createStory(
    @Headers('x-admin-secret') secret: string,
    @Body() body: any,
  ) {
    this.checkAuth(secret);
    return this.adminService.createStory(body);
  }

  @Put('stories/:id')
  async updateStory(
    @Headers('x-admin-secret') secret: string,
    @Param('id') id: string,
    @Body() body: any,
  ) {
    this.checkAuth(secret);
    return this.adminService.updateStory(id, body);
  }

  @Delete('stories/:id')
  async deleteStory(
    @Headers('x-admin-secret') secret: string,
    @Param('id') id: string,
  ) {
    this.checkAuth(secret);
    return this.adminService.deleteStory(id);
  }

  // Shared by Story and Challenge edit modals — see getContentStats() for
  // why one route covers both content types.
  @Get('stories/:id/stats')
  async getStoryStats(
    @Headers('x-admin-secret') secret: string,
    @Param('id') id: string,
  ) {
    this.checkAuth(secret);
    return this.adminService.getContentStats(id);
  }

  // ─── AI Story Generation (Gemini) ──────────────────────────────────────

  // Never returns the stored key itself — only whether one is configured —
  // so a saved key can't be read back out over HTTP once set.
  @Get('settings/gemini-api-key')
  async getGeminiKeyStatus(@Headers('x-admin-secret') secret: string) {
    this.checkAuth(secret);
    return { configured: await this.geminiService.hasApiKey() };
  }

  @Put('settings/gemini-api-key')
  async setGeminiKey(
    @Headers('x-admin-secret') secret: string,
    @Body() body: SetGeminiKeyDto,
  ) {
    this.checkAuth(secret);
    await this.geminiService.setApiKey(body.key);
    return { configured: true };
  }

  @Get('settings/openrouter-keys')
  async getOpenRouterKeysStatus(@Headers('x-admin-secret') secret: string) {
    this.checkAuth(secret);
    const keys = await this.geminiService.getOpenRouterKeys();
    const maskedKeys = keys.map((k) => {
      if (k.length <= 12) return 'sk-or-...';
      return `${k.slice(0, 10)}...${k.slice(-4)}`;
    });
    return { keys: maskedKeys };
  }

  @Post('settings/openrouter-keys')
  async addOpenRouterKey(
    @Headers('x-admin-secret') secret: string,
    @Body() body: SetOpenRouterKeysDto,
  ) {
    this.checkAuth(secret);
    const keys = await this.geminiService.getOpenRouterKeys();
    keys.push(body.key);
    await this.geminiService.setOpenRouterKeys(keys);
    return { success: true };
  }

  @Delete('settings/openrouter-keys/:index')
  async deleteOpenRouterKey(
    @Headers('x-admin-secret') secret: string,
    @Param('index') indexStr: string,
  ) {
    this.checkAuth(secret);
    const index = parseInt(indexStr, 10);
    if (isNaN(index)) throw new BadRequestException('Invalid key index');
    const keys = await this.geminiService.getOpenRouterKeys();
    if (index >= 0 && index < keys.length) {
      keys.splice(index, 1);
      await this.geminiService.setOpenRouterKeys(keys);
    }
    return { success: true };
  }

  @Get('settings/openrouter-model')
  async getOpenRouterModel(@Headers('x-admin-secret') secret: string) {
    this.checkAuth(secret);
    const model = await this.geminiService.getOpenRouterModel();
    return { model: model || 'deepseek/deepseek-v4.1-flash' };
  }

  @Put('settings/openrouter-model')
  async setOpenRouterModel(
    @Headers('x-admin-secret') secret: string,
    @Body() body: SetOpenRouterModelDto,
  ) {
    this.checkAuth(secret);
    await this.geminiService.setOpenRouterModel(body.model);
    return { success: true };
  }

  @Post('ai/generate-story')
  async generateAiStory(
    @Headers('x-admin-secret') secret: string,
    @Body() body: GenerateAiStoryDto,
  ) {
    this.checkAuth(secret);
    return this.geminiService.generateStory({
      prompt: body.prompt,
      includeScenes: body.includeScenes !== false,
      language: body.language || 'hinglish',
      includeExitConditions: body.includeExitConditions !== false,
    });
  }

  @Post('ai/generate-challenge')
  async generateAiChallenge(
    @Headers('x-admin-secret') secret: string,
    @Body() body: GenerateAiChallengeDto,
  ) {
    this.checkAuth(secret);
    return this.geminiService.generateChallenge({
      prompt: body.prompt,
      language: body.language || 'hinglish',
      rosterMode: body.rosterMode || 'single',
    });
  }

  // ─── Challenges CRUD ──────────────────────────────────────────────────────

  @Get('challenges')
  async listChallenges(@Headers('x-admin-secret') secret: string) {
    this.checkAuth(secret);
    return this.adminService.listChallenges();
  }

  @Get('challenges/:id')
  async getChallenge(
    @Headers('x-admin-secret') secret: string,
    @Param('id') id: string,
  ) {
    this.checkAuth(secret);
    return this.adminService.getChallenge(id);
  }

  @Post('challenges')
  async createChallenge(
    @Headers('x-admin-secret') secret: string,
    @Body() body: any,
  ) {
    this.checkAuth(secret);
    return this.adminService.createChallenge(body);
  }

  @Put('challenges/:id')
  async updateChallenge(
    @Headers('x-admin-secret') secret: string,
    @Param('id') id: string,
    @Body() body: any,
  ) {
    this.checkAuth(secret);
    return this.adminService.updateChallenge(id, body);
  }

  @Delete('challenges/:id')
  async deleteChallenge(
    @Headers('x-admin-secret') secret: string,
    @Param('id') id: string,
  ) {
    this.checkAuth(secret);
    return this.adminService.deleteChallenge(id);
  }

  // ─── Popular Genres CRUD ──────────────────────────────────────────────────

  @Get('genres')
  async listGenres(@Headers('x-admin-secret') secret: string) {
    this.checkAuth(secret);
    return this.adminService.listGenres();
  }

  @Post('genres')
  async createGenre(
    @Headers('x-admin-secret') secret: string,
    @Body() body: any,
  ) {
    this.checkAuth(secret);
    return this.adminService.createGenre(body);
  }

  @Put('genres/reorder')
  async reorderGenres(
    @Headers('x-admin-secret') secret: string,
    @Body() body: { ids: string[] },
  ) {
    this.checkAuth(secret);
    return this.adminService.reorderGenres(body.ids || []);
  }

  @Put('genres/:id')
  async updateGenre(
    @Headers('x-admin-secret') secret: string,
    @Param('id') id: string,
    @Body() body: any,
  ) {
    this.checkAuth(secret);
    return this.adminService.updateGenre(id, body);
  }

  @Delete('genres/:id')
  async deleteGenre(
    @Headers('x-admin-secret') secret: string,
    @Param('id') id: string,
  ) {
    this.checkAuth(secret);
    return this.adminService.deleteGenre(id);
  }

  // ─── Home Offer Banner (single-row config) ─────────────────────────────

  @Get('offer-banner')
  async getOfferBanner(@Headers('x-admin-secret') secret: string) {
    this.checkAuth(secret);
    return this.adminService.getOfferBannerAdmin();
  }

  @Put('offer-banner')
  async updateOfferBanner(
    @Headers('x-admin-secret') secret: string,
    @Body() body: any,
  ) {
    this.checkAuth(secret);
    return this.adminService.updateOfferBanner(body);
  }

  // ─── Coin Packs CRUD (Wallet page) ─────────────────────────────────────

  @Get('coin-packs')
  async listCoinPacks(@Headers('x-admin-secret') secret: string) {
    this.checkAuth(secret);
    return this.adminService.listCoinPacks();
  }

  @Post('coin-packs')
  async createCoinPack(
    @Headers('x-admin-secret') secret: string,
    @Body() body: any,
  ) {
    this.checkAuth(secret);
    return this.adminService.createCoinPack(body);
  }

  @Put('coin-packs/reorder')
  async reorderCoinPacks(
    @Headers('x-admin-secret') secret: string,
    @Body() body: { ids: string[] },
  ) {
    this.checkAuth(secret);
    return this.adminService.reorderCoinPacks(body.ids || []);
  }

  @Put('coin-packs/:id')
  async updateCoinPack(
    @Headers('x-admin-secret') secret: string,
    @Param('id') id: string,
    @Body() body: any,
  ) {
    this.checkAuth(secret);
    return this.adminService.updateCoinPack(id, body);
  }

  @Delete('coin-packs/:id')
  async deleteCoinPack(
    @Headers('x-admin-secret') secret: string,
    @Param('id') id: string,
  ) {
    this.checkAuth(secret);
    return this.adminService.deleteCoinPack(id);
  }

  // ─── Limited Offers CRUD (Wallet page) ─────────────────────────────────

  @Get('limited-offers')
  async listLimitedOffers(@Headers('x-admin-secret') secret: string) {
    this.checkAuth(secret);
    return this.adminService.listLimitedOffers();
  }

  @Post('limited-offers')
  async createLimitedOffer(
    @Headers('x-admin-secret') secret: string,
    @Body() body: any,
  ) {
    this.checkAuth(secret);
    return this.adminService.createLimitedOffer(body);
  }

  @Put('limited-offers/reorder')
  async reorderLimitedOffers(
    @Headers('x-admin-secret') secret: string,
    @Body() body: { ids: string[] },
  ) {
    this.checkAuth(secret);
    return this.adminService.reorderLimitedOffers(body.ids || []);
  }

  @Put('limited-offers/:id')
  async updateLimitedOffer(
    @Headers('x-admin-secret') secret: string,
    @Param('id') id: string,
    @Body() body: any,
  ) {
    this.checkAuth(secret);
    return this.adminService.updateLimitedOffer(id, body);
  }

  @Delete('limited-offers/:id')
  async deleteLimitedOffer(
    @Headers('x-admin-secret') secret: string,
    @Param('id') id: string,
  ) {
    this.checkAuth(secret);
    return this.adminService.deleteLimitedOffer(id);
  }

  // ─── Characters CRUD ──────────────────────────────────────────────────────

  @Get('stories/:storyId/characters')
  async listCharacters(
    @Headers('x-admin-secret') secret: string,
    @Param('storyId') storyId: string,
  ) {
    this.checkAuth(secret);
    return this.adminService.listCharacters(storyId);
  }

  @Post('stories/:storyId/characters')
  async createCharacter(
    @Headers('x-admin-secret') secret: string,
    @Param('storyId') storyId: string,
    @Body() body: any,
  ) {
    this.checkAuth(secret);
    return this.adminService.createCharacter(storyId, body);
  }

  @Put('characters/:id')
  async updateCharacter(
    @Headers('x-admin-secret') secret: string,
    @Param('id') id: string,
    @Body() body: any,
  ) {
    this.checkAuth(secret);
    return this.adminService.updateCharacter(id, body);
  }

  @Delete('characters/:id')
  async deleteCharacter(
    @Headers('x-admin-secret') secret: string,
    @Param('id') id: string,
  ) {
    this.checkAuth(secret);
    return this.adminService.deleteCharacter(id);
  }

  // ─── Settings Configuration Routing ───────────────────────────────────────

  @Get('settings')
  async getSettings(@Headers('x-admin-secret') secret: string) {
    this.checkAuth(secret);
    return this.adminService.listSettings();
  }

  @Post('settings')
  async updateSetting(
    @Headers('x-admin-secret') secret: string,
    @Body('key') key: string,
    @Body('value') value: string,
  ) {
    this.checkAuth(secret);
    return this.adminService.updateSetting(key, value);
  }

  // ─── Subscription Packs Routing ───────────────────────────────────────────

  @Get('subscription-packs')
  async getSubscriptionPacks(@Headers('x-admin-secret') secret: string) {
    this.checkAuth(secret);
    return this.adminService.listSubscriptionPacks();
  }

  @Post('subscription-packs')
  async createSubscriptionPack(
    @Headers('x-admin-secret') secret: string,
    @Body() body: any,
  ) {
    this.checkAuth(secret);
    return this.adminService.createSubscriptionPack(body);
  }

  @Put('subscription-packs/:id')
  async updateSubscriptionPack(
    @Headers('x-admin-secret') secret: string,
    @Param('id') id: string,
    @Body() body: any,
  ) {
    this.checkAuth(secret);
    return this.adminService.updateSubscriptionPack(id, body);
  }

  @Delete('subscription-packs/:id')
  async deleteSubscriptionPack(
    @Headers('x-admin-secret') secret: string,
    @Param('id') id: string,
  ) {
    this.checkAuth(secret);
    return this.adminService.deleteSubscriptionPack(id);
  }

  // ─── Razorpay Accounts Routing ────────────────────────────────────────────

  @Get('razorpay-accounts')
  async getRazorpayAccounts(@Headers('x-admin-secret') secret: string) {
    this.checkAuth(secret);
    return this.adminService.listRazorpayAccounts();
  }

  @Post('razorpay-accounts')
  async createRazorpayAccount(
    @Headers('x-admin-secret') secret: string,
    @Body() body: any,
  ) {
    this.checkAuth(secret);
    return this.adminService.createRazorpayAccount(body);
  }

  @Put('razorpay-accounts/:id')
  async updateRazorpayAccount(
    @Headers('x-admin-secret') secret: string,
    @Param('id') id: string,
    @Body() body: any,
  ) {
    this.checkAuth(secret);
    return this.adminService.updateRazorpayAccount(id, body);
  }

  @Delete('razorpay-accounts/:id')
  async deleteRazorpayAccount(
    @Headers('x-admin-secret') secret: string,
    @Param('id') id: string,
  ) {
    this.checkAuth(secret);
    return this.adminService.deleteRazorpayAccount(id);
  }

  @Post('razorpay-accounts/:id/activate')
  async activateRazorpayAccount(
    @Headers('x-admin-secret') secret: string,
    @Param('id') id: string,
  ) {
    this.checkAuth(secret);
    return this.adminService.activateRazorpayAccount(id);
  }

  // ─── Books & Chapters CRUD & AI Generation ─────────────────────────────────

  @Get('books')
  async listBooks(@Headers('x-admin-secret') secret: string) {
    this.checkAuth(secret);
    return this.adminService.listBooks();
  }

  @Get('books/:id')
  async getBookDetail(
    @Headers('x-admin-secret') secret: string,
    @Param('id') id: string,
  ) {
    this.checkAuth(secret);
    return this.adminService.getBook(id);
  }

  @Post('books')
  async createBook(
    @Headers('x-admin-secret') secret: string,
    @Body() body: any,
  ) {
    this.checkAuth(secret);
    return this.adminService.createBook(body);
  }

  @Put('books/:id')
  async updateBook(
    @Headers('x-admin-secret') secret: string,
    @Param('id') id: string,
    @Body() body: any,
  ) {
    this.checkAuth(secret);
    return this.adminService.updateBook(id, body);
  }

  @Delete('books/:id')
  async deleteBook(
    @Headers('x-admin-secret') secret: string,
    @Param('id') id: string,
  ) {
    this.checkAuth(secret);
    return this.adminService.deleteBook(id);
  }

  @Post('books/:id/chapters')
  async addChapter(
    @Headers('x-admin-secret') secret: string,
    @Param('id') bookId: string,
    @Body() body: any,
  ) {
    this.checkAuth(secret);
    return this.adminService.addChapter(bookId, body);
  }

  @Put('books/chapters/:id')
  async updateChapter(
    @Headers('x-admin-secret') secret: string,
    @Param('id') id: string,
    @Body() body: any,
  ) {
    this.checkAuth(secret);
    return this.adminService.updateChapter(id, body);
  }

  @Delete('books/chapters/:id')
  async deleteChapter(
    @Headers('x-admin-secret') secret: string,
    @Param('id') id: string,
  ) {
    this.checkAuth(secret);
    return this.adminService.deleteChapter(id);
  }

  @Post('ai/generate-book-outline')
  async generateBookOutline(
    @Headers('x-admin-secret') secret: string,
    @Body() body: GenerateAiBookDto,
  ) {
    this.checkAuth(secret);
    return this.geminiService.generateBookOutline({
      prompt: body.prompt,
      language: body.language || 'hinglish',
      chaptersCount: body.chaptersCount,
      tone: body.tone,
      targetAudience: body.targetAudience,
      customCharacters: body.customCharacters,
      plotPoints: body.plotPoints,
    });
  }

  @Post('ai/generate-book-chapter')
  async generateBookChapter(
    @Headers('x-admin-secret') secret: string,
    @Body() body: GenerateAiChapterDto,
  ) {
    this.checkAuth(secret);

    // Continuity context: for a book that already exists, pull every
    // earlier chapter straight from the DB (source of truth, always
    // up to date) rather than trusting the client to have sent it. This is
    // what fixes "regenerate chapter 3" from the book edit modal actually
    // continuing from chapters 1-2 instead of starting the story over.
    let previousChapters = body.previous_chapters;
    let totalChapters = body.total_chapters;
    if (body.book_id) {
      const existingChapters = await this.adminService.getChaptersForContinuity(
        body.book_id,
        body.chapter_number,
      );
      if (existingChapters.length > 0) {
        const fromDb = existingChapters.map((c) => ({
          chapter_number: c.chapter_number,
          title: c.title,
          content: c.content,
        }));
        // Merge in anything the client sent that the DB doesn't have yet
        // (e.g. a chapter generated moments ago in the same session that
        // hasn't been saved) rather than one fully replacing the other.
        const dbNumbers = new Set(fromDb.map((c) => c.chapter_number));
        const extra = (previousChapters || []).filter(
          (c) => !dbNumbers.has(c.chapter_number),
        );
        previousChapters = [...fromDb, ...extra];
      }
      if (!totalChapters) {
        const book = await this.adminService.getBook(body.book_id).catch(() => null);
        if (book?.chapters?.length) {
          totalChapters = Math.max(
            book.chapters.length,
            body.chapter_number,
          );
        }
      }
    }

    return this.geminiService.generateChapterContent({
      bookTitle: body.book_title,
      synopsis: body.book_synopsis,
      chapterNumber: body.chapter_number,
      chapterTitle: body.chapter_title,
      chapterSummary: body.chapter_summary,
      language: body.language || 'hinglish',
      totalChapters,
      previousChapters,
    });
  }
}
