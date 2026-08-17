import {
  Entity,
  PrimaryGeneratedColumn,
  Column,
  CreateDateColumn,
} from 'typeorm';

// Single source of truth for the Home page's genre chip rows — previously
// these were two separate, mismatched, hardcoded lists in Flutter
// (GenreTagBar's secondary filter row and _PopularGenres' icon row on the
// For You tab both listed different genres). This entity lets an admin
// create/reorder/retire genre chips from the Admin Panel with an uploaded
// icon, and both Flutter chip rows now read from the same
// GET /catalog/genres endpoint instead of drifting independently.
//
// `name` is matched case-insensitively against each story's existing
// `genres` text[] column to decide which stories show under a given genre
// chip — no separate join table needed, since stories already carry their
// own genre tags.
@Entity('popular_genres')
export class PopularGenreEntity {
  @PrimaryGeneratedColumn('increment', { type: 'bigint' })
  id: string;

  @Column({ type: 'varchar', length: 64 })
  name: string;

  // Uploaded via the Admin Panel's image upload widget, same pattern as
  // story cover images. Flutter falls back to a generic icon if unset.
  @Column({ type: 'text', nullable: true })
  icon_url?: string;

  // Lower sorts first. Admin Panel exposes drag-to-reorder or explicit
  // number entry — whichever is simpler to implement in the form.
  @Column({ type: 'int', default: 0 })
  sort_order: number;

  // Lets an admin retire a genre chip without losing its configuration —
  // hidden from the mobile app's GET /catalog/genres response when false.
  @Column({ type: 'boolean', default: true })
  is_active: boolean;

  @CreateDateColumn({ type: 'timestamptz' })
  created_at: Date;
}
