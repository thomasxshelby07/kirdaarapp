import {
  Controller,
  Get,
  Post,
  Body,
  Param,
  Query,
  Req,
  UseGuards,
  ParseIntPipe,
} from '@nestjs/common';
import { AuthGuard } from '@nestjs/passport';
import { LibraryService } from './library.service';
import { SaveProgressDto } from './dto/save-progress.dto';

@Controller('library')
export class LibraryController {
  constructor(private readonly libraryService: LibraryService) {}

  @Get('catalog')
  @UseGuards(AuthGuard('jwt'))
  async getCatalog(@Req() req: any) {
    return this.libraryService.getCatalog(req.user.id);
  }

  @Get('books')
  @UseGuards(AuthGuard('jwt'))
  async getBooks(
    @Req() req: any,
    @Query('genre') genre?: string,
    @Query('search') search?: string,
  ) {
    return this.libraryService.getBooks(genre, search, req.user.id);
  }

  @Get('books/:id')
  @UseGuards(AuthGuard('jwt'))
  async getBook(@Req() req: any, @Param('id') id: string) {
    return this.libraryService.getBook(id, req.user.id);
  }

  @Get('books/:id/chapters/:num')
  @UseGuards(AuthGuard('jwt'))
  async getChapter(
    @Req() req: any,
    @Param('id') id: string,
    @Param('num', ParseIntPipe) chapterNumber: number,
  ) {
    return this.libraryService.getChapter(id, chapterNumber, req.user.id);
  }

  @Post('books/:id/save')
  @UseGuards(AuthGuard('jwt'))
  async saveBook(@Req() req: any, @Param('id') id: string) {
    return this.libraryService.saveBook(id, req.user.id, true);
  }

  @Post('books/:id/unsave')
  @UseGuards(AuthGuard('jwt'))
  async unsaveBook(@Req() req: any, @Param('id') id: string) {
    return this.libraryService.saveBook(id, req.user.id, false);
  }

  @Post('books/:id/progress')
  @UseGuards(AuthGuard('jwt'))
  async saveProgress(
    @Req() req: any,
    @Param('id') id: string,
    @Body() dto: SaveProgressDto,
  ) {
    return this.libraryService.saveProgress(
      id,
      req.user.id,
      dto.chapter_number,
      dto.scroll_position,
    );
  }
}
