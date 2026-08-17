import {
  Controller,
  Get,
  Post,
  Delete,
  Param,
  Query,
  Body,
  Headers,
  UnauthorizedException,
} from '@nestjs/common';
import { CommentsService } from './comments.service';

// Same auth pattern as every other admin-only controller in this codebase
// (ChallengeAdminController, AdminController) — a shared secret header, not
// JWT, since the Admin Panel is a separate trusted tool, not a logged-in
// end-user session.
@Controller('admin/comments')
export class CommentsAdminController {
  constructor(private readonly commentsService: CommentsService) {}

  private checkAuth(secret: string) {
    const adminSecret = process.env.ADMIN_SECRET || 'kirdar_admin_2024';
    if (secret !== adminSecret) {
      throw new UnauthorizedException('Invalid admin secret');
    }
  }

  @Get()
  async list(
    @Headers('x-admin-secret') secret: string,
    @Query('storyId') storyId?: string,
    @Query('search') search?: string,
    @Query('limit') limit?: string,
    @Query('offset') offset?: string,
  ) {
    this.checkAuth(secret);
    return this.commentsService.adminList(
      storyId || undefined,
      search || undefined,
      limit ? parseInt(limit, 10) : 50,
      offset ? parseInt(offset, 10) : 0,
    );
  }

  @Post()
  async create(
    @Headers('x-admin-secret') secret: string,
    @Body()
    body: {
      storyId: string;
      displayName: string;
      text: string;
      avatarIndex: number;
    },
  ) {
    this.checkAuth(secret);
    return this.commentsService.adminCreate(
      body.storyId,
      body.displayName,
      body.text,
      body.avatarIndex ?? 0,
    );
  }

  @Delete(':id')
  async remove(
    @Headers('x-admin-secret') secret: string,
    @Param('id') id: string,
  ) {
    this.checkAuth(secret);
    return this.commentsService.adminDelete(id);
  }
}
