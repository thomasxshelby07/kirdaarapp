import { Controller, Get, Query, Param, Req, UseGuards } from '@nestjs/common';
import { AuthGuard } from '@nestjs/passport';
import { CatalogService } from './catalog.service';

@Controller('catalog')
export class CatalogController {
  constructor(private readonly catalogService: CatalogService) {}

  @Get()
  async getCatalog(@Query('tab') tab: string, @Query('genre') genre?: string) {
    return this.catalogService.getCatalog(tab, genre);
  }

  @Get('featured')
  async getFeaturedStories() {
    return this.catalogService.getFeaturedStories();
  }

  // Single source of truth for both Home page genre chip rows (the
  // secondary filter bar and the For You "Popular Genres" icon row) —
  // replaces two previously hardcoded, mismatched Flutter lists.
  // Admin-managed via /admin/genres (icon, name, order, active).
  @Get('genres')
  async getGenres() {
    return this.catalogService.getPopularGenres();
  }

  // Admin-managed Home page promo banner (Featured/For You section) — see
  // offer-banner.entity.ts. Returns null when no banner is enabled, which
  // the mobile app treats as "render nothing," not an error state.
  @Get('offer-banner')
  async getOfferBanner() {
    return this.catalogService.getOfferBanner();
  }

  // Unified search across stories, challenges, and genres — powers the
  // redesigned Search page. Card-shaped results for all three, not just text.
  @Get('search')
  async search(@Query('q') q: string) {
    return this.catalogService.search(q || '');
  }

  // The real "Continue Story" list — every story this user actually has an
  // in-progress conversation for, read straight from the database instead
  // of a client-side flag that forgot everything on app restart.
  @Get('active')
  @UseGuards(AuthGuard('jwt'))
  async getActiveStories(@Req() req: any) {
    return this.catalogService.getActiveStories(req.user.id);
  }

  @Get('stories/:id')
  async getStoryDetail(@Param('id') id: string) {
    return this.catalogService.getStoryDetail(id);
  }
}
