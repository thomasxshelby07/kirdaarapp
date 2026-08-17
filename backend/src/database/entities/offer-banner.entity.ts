import {
  Entity,
  PrimaryGeneratedColumn,
  Column,
  UpdateDateColumn,
} from 'typeorm';

// The Home page's admin-controlled promotional banner, shown inside the
// Featured/For You section. Deliberately a single-row config table (an
// admin edits "the banner," there's never a list to browse/paginate) rather
// than following PopularGenreEntity's multi-row pattern — this is closer to
// a settings object than a catalog of things.
//
// `cta_type` decides how the mobile app interprets `cta_value` when the
// button is tapped:
//   'external_url' → cta_value is a full https:// URL, opened in an
//                     external browser/webview.
//   'story'        → cta_value is a Story id, opens that story directly
//                     (same navigation StoryCard.onTap uses).
//   'challenge'     → cta_value is a Challenge id, opens that challenge.
//   'wallet'        → cta_value ignored, opens the Wallet/Coin Store screen.
//   'none'          → banner renders with no tappable CTA at all (a pure
//                     announcement), cta_label/cta_value both ignored.
// This is intentionally extensible — adding a new destination later (e.g.
// 'profile', 'settings') only ever means adding one more case to the
// mobile-side switch, never a schema change.
export type OfferBannerCtaType =
  'external_url' | 'story' | 'challenge' | 'wallet' | 'none';

@Entity('offer_banner')
export class OfferBannerEntity {
  @PrimaryGeneratedColumn('increment', { type: 'bigint' })
  id: string;

  // Admin on/off switch — the mobile app's GET /catalog/offer-banner
  // returns null (not an error) whenever this is false, so the Home page
  // simply omits the banner section entirely rather than showing a
  // disabled/greyed-out placeholder.
  @Column({ type: 'boolean', default: false })
  enabled: boolean;

  @Column({ type: 'text', nullable: true })
  image_url?: string;

  @Column({ type: 'varchar', length: 120, default: '' })
  title: string;

  @Column({ type: 'text', nullable: true })
  subtitle?: string;

  @Column({ type: 'varchar', length: 40, default: '' })
  cta_label: string;

  @Column({ type: 'varchar', length: 20, default: 'none' })
  cta_type: OfferBannerCtaType;

  @Column({ type: 'text', nullable: true })
  cta_value?: string;

  @UpdateDateColumn({ type: 'timestamptz' })
  updated_at: Date;
}
