import {
  Controller,
  Get,
  Post,
  Param,
  Query,
  Body,
  Req,
  UseGuards,
} from '@nestjs/common';
import { AuthGuard } from '@nestjs/passport';
import { CommentsService } from './comments.service';

// Mounted under the same /catalog/stories prefix the Story Details endpoint
// already lives at (see CatalogController's GET /catalog/stories/:id) —
// comments are just another facet of a story's detail data, not an
// independent resource with its own top-level namespace.
@Controller('catalog/stories/:storyId/comments')
export class CommentsController {
  constructor(private readonly commentsService: CommentsService) {}

  // Public — no auth required to READ comments, same as story details
  // itself. Only posting/liking needs to know who you are.
  @Get()
  async list(
    @Param('storyId') storyId: string,
    @Query('beforeId') beforeId?: string,
    @Query('limit') limit?: string,
  ) {
    return this.commentsService.list(
      storyId,
      beforeId,
      limit ? parseInt(limit, 10) : 20,
    );
  }

  @Post()
  @UseGuards(AuthGuard('jwt'))
  async create(
    @Param('storyId') storyId: string,
    @Req() req: any,
    @Body() body: { text: string },
  ) {
    return this.commentsService.create(storyId, req.user.id, body.text);
  }

  @Post(':commentId/like')
  @UseGuards(AuthGuard('jwt'))
  async like(@Param('commentId') commentId: string) {
    return this.commentsService.like(commentId);
  }
}
