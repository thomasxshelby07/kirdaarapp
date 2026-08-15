import { Entity, PrimaryColumn, Column, UpdateDateColumn } from 'typeorm';

// A tiny generic key/value store for Admin Panel-configured settings that
// don't warrant their own dedicated table — right now just the Gemini API
// key for AI story generation (see gemini.service.ts), but built as
// key/value rather than a one-off "gemini_api_key" column so any future
// admin-configurable secret/setting (another provider's API key, a feature
// flag) is a new row, not a new migration. `key` is the primary key, so an
// upsert is just save() with the same key.
@Entity('admin_settings')
export class AdminSettingEntity {
  @PrimaryColumn({ type: 'varchar', length: 100 })
  key: string;

  @Column({ type: 'text', nullable: true })
  value: string | null;

  @UpdateDateColumn({ type: 'timestamptz' })
  updated_at: Date;
}
