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
} from '@nestjs/common';
import { ChallengeAdminService } from './challenge-admin.service';

// Route prefix is deliberately NOT /admin/challenges — that path already
// belongs to the legacy, story-table-backed Challenge CRUD in
// admin.controller.ts, which stays live and untouched during the
// transition window. This is the new, independent-schema Challenge CRUD.
// Once every legacy challenge has been moved over (a decision for later,
// not made yet), the legacy routes can retire and this can move to the
// shorter /admin/challenges path.
@Controller('admin/challenge-mode')
export class ChallengeAdminController {
  constructor(private readonly challengeAdminService: ChallengeAdminService) {}

  private checkAuth(secret: string) {
    const adminSecret = process.env.ADMIN_SECRET || 'kirdar_admin_2024';
    if (secret !== adminSecret) {
      throw new UnauthorizedException('Invalid admin secret');
    }
  }

  @Get()
  async list(@Headers('x-admin-secret') secret: string) {
    this.checkAuth(secret);
    return this.challengeAdminService.list();
  }

  @Get(':id')
  async get(
    @Headers('x-admin-secret') secret: string,
    @Param('id') id: string,
  ) {
    this.checkAuth(secret);
    return this.challengeAdminService.get(id);
  }

  @Get(':id/stats')
  async getStats(
    @Headers('x-admin-secret') secret: string,
    @Param('id') id: string,
  ) {
    this.checkAuth(secret);
    return this.challengeAdminService.getStats(id);
  }

  @Post()
  async create(@Headers('x-admin-secret') secret: string, @Body() body: any) {
    this.checkAuth(secret);
    return this.challengeAdminService.create(body);
  }

  @Put(':id')
  async update(
    @Headers('x-admin-secret') secret: string,
    @Param('id') id: string,
    @Body() body: any,
  ) {
    this.checkAuth(secret);
    return this.challengeAdminService.update(id, body);
  }

  @Delete(':id')
  async remove(
    @Headers('x-admin-secret') secret: string,
    @Param('id') id: string,
  ) {
    this.checkAuth(secret);
    return this.challengeAdminService.remove(id);
  }
}
