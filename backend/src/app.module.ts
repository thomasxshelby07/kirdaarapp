import { Module } from '@nestjs/common';
import { ConfigModule } from '@nestjs/config';
import { TypeOrmModule } from '@nestjs/typeorm';
import { UserEntity } from './database/entities/user.entity';
import { RefreshTokenEntity } from './database/entities/refresh-token.entity';
import { StoryEntity } from './database/entities/story.entity';
import { CharacterEntity } from './database/entities/character.entity';
import { ConversationEntity } from './database/entities/conversation.entity';
import { MemoryFactEntity } from './database/entities/memory-fact.entity';
import { MessageEntity } from './database/entities/message.entity';
import { TransactionEntity } from './database/entities/transaction.entity';
import { ChallengeEntity } from './database/entities/challenge.entity';
import { ChallengeConversationEntity } from './database/entities/challenge_conversation.entity';
import { ChallengeMessageEntity } from './database/entities/challenge_message.entity';
import { PopularGenreEntity } from './database/entities/popular-genre.entity';
import { CoinPackEntity } from './database/entities/coin-pack.entity';
import { LimitedOfferEntity } from './database/entities/limited-offer.entity';
import { PaymentOrderEntity } from './database/entities/payment-order.entity';
import { UserSubscriptionEntity } from './database/entities/user-subscription.entity';
import { CommentEntity } from './database/entities/comment.entity';
import { OfferBannerEntity } from './database/entities/offer-banner.entity';
import { AdminSettingEntity } from './database/entities/admin-setting.entity';
import { SubscriptionPackEntity } from './database/entities/subscription-pack.entity';
import { RazorpayAccountEntity } from './database/entities/razorpay-account.entity';
import { BookEntity } from './database/entities/book.entity';
import { ChapterEntity } from './database/entities/chapter.entity';
import { UserLibraryProgressEntity } from './database/entities/user-library-progress.entity';
import { AuthModule } from './auth/auth.module';
import { CatalogModule } from './catalog/catalog.module';
import { LibraryModule } from './library/library.module';
import { OrchestratorModule } from './orchestrator/orchestrator.module';
import { ChatModule } from './chat/chat.module';
import { BillingModule } from './billing/billing.module';
import { UsersModule } from './users/users.module';
import { AdminModule } from './admin/admin.module';
import { ChallengeModule } from './challenge/challenge.module';
import { CommentsModule } from './comments/comments.module';
import { RedisModule } from './redis/redis.module';

// ─────────────────────────────────────────────────────────────────────────
// Core API vs Chat API workload separation
// ─────────────────────────────────────────────────────────────────────────
// Every feature module in this app is already fully self-contained — each
// does its own TypeOrmModule.forFeature() and none of Catalog/Users/Admin/
// Billing/Comments/Auth ever imports a service from Chat/Orchestrator/
// Challenge (or vice versa). That made it possible to split which modules
// actually get wired into Nest's DI container per-process using one env
// var, WORKLOAD_ROLE, with zero changes to any service or controller:
//
//   WORKLOAD_ROLE=core  → Catalog, Users, Admin, Billing, Comments, Auth.
//                          Cheap, high-QPS, DB-bound reads/writes. Scale
//                          this out horizontally behind a normal load
//                          balancer for browsing/profile/wallet traffic.
//   WORKLOAD_ROLE=chat  → Chat (WebSocket gateway + Orchestrator/LLM),
//                          Challenge (chat gameplay + its own gateway),
//                          Auth (JWT verification is needed here too).
//                          Expensive, long-lived, LLM-bound. Scale this
//                          independently — more replicas, bigger instances,
//                          whatever the LLM request volume needs — without
//                          that cost ever being paid by Core traffic, and
//                          without a slow LLM provider ever queuing up
//                          Catalog/Wallet/Admin requests behind it.
//   WORKLOAD_ROLE=all   → everything in one process (the default — this is
//                          exactly the current single-service deployment,
//                          unchanged unless the env var is set).
//
// Both roles talk to the same Postgres and the same Redis, so this is a
// process/deployment split, not a data split — running two processes from
// this same image with different WORKLOAD_ROLE values and a router in
// front (path-based: /ws/chat + /ws/challenge + POST .../chat go to `chat`
// instances, everything else to `core`) is the actual migration path to
// "Chat/LLM traffic can never block Core API traffic," achievable with no
// code changes beyond this file and how the image is deployed.
//
// One known gap, called out honestly rather than papered over: Challenge's
// admin CRUD (ChallengeAdminController — create/edit/delete challenges from
// the Admin Panel) lives inside ChallengeModule alongside the actual chat
// gameplay engine, because it was built as one self-contained module before
// this split existed. That means it only loads under the `chat` role.
// Running `core`-only and `chat`-only processes side by side today, the
// Admin Panel's Challenge management screens need to be pointed at a
// `chat`-role instance. A follow-up refactor extracting
// ChallengeAdminController + ChallengeAdminService into AdminModule would
// close that gap cleanly; not done here to avoid touching working,
// already-verified Challenge code as part of an infra-only change.
const WORKLOAD_ROLE = (process.env.WORKLOAD_ROLE || 'all').toLowerCase();
const LOAD_CORE_MODULES = WORKLOAD_ROLE === 'all' || WORKLOAD_ROLE === 'core';
const LOAD_CHAT_MODULES = WORKLOAD_ROLE === 'all' || WORKLOAD_ROLE === 'chat';

@Module({
  imports: [
    ConfigModule.forRoot({
      isGlobal: true,
    }),
    RedisModule,
    TypeOrmModule.forRootAsync({
      useFactory: () => {
        // Every concurrent turn holds a handful of sequential queries
        // (session load, recent messages, post-turn writes) — with the
        // `pg` driver's own default pool (max 10), turns start queuing
        // behind each other once roughly 10 are in flight across ALL users
        // on the process. Configurable via env so it can be tuned per
        // deployment size without a code change; default raised well above
        // the driver default for a chat app expected to hold many
        // concurrent conversations.
        const poolMax = parseInt(process.env.DB_POOL_MAX || '20', 10);
        const pgPoolExtra = {
          max: poolMax,
          connectionTimeoutMillis: 10_000,
          idleTimeoutMillis: 30_000,
        };

        const dbUrl = process.env.DATABASE_URL;
        if (dbUrl) {
          // Railway or production PostgreSQL string
          return {
            type: 'postgres',
            url: dbUrl,
            entities: [
              UserEntity,
              RefreshTokenEntity,
              StoryEntity,
              CharacterEntity,
              ConversationEntity,
              MemoryFactEntity,
              MessageEntity,
              TransactionEntity,
              ChallengeEntity,
              ChallengeConversationEntity,
              ChallengeMessageEntity,
              PopularGenreEntity,
              CoinPackEntity,
              LimitedOfferEntity,
              PaymentOrderEntity,
              UserSubscriptionEntity,
              CommentEntity,
              OfferBannerEntity,
              AdminSettingEntity,
              SubscriptionPackEntity,
              RazorpayAccountEntity,
              BookEntity,
              ChapterEntity,
              UserLibraryProgressEntity,
            ],
            synchronize: true, // Auto-create tables for development
            ssl:
              process.env.DB_SSL === 'true'
                ? { rejectUnauthorized: false }
                : false,
            extra: pgPoolExtra,
          };
        }

        // Local PostgreSQL or SQLite configuration
        const isPostgres =
          process.env.DB_TYPE === 'postgres' || process.env.POSTGRES_HOST;
        if (isPostgres) {
          return {
            type: 'postgres',
            host: process.env.POSTGRES_HOST || 'localhost',
            port: parseInt(process.env.POSTGRES_PORT || '5432', 10),
            username: process.env.POSTGRES_USER || 'postgres',
            password: process.env.POSTGRES_PASSWORD || 'postgres',
            database: process.env.POSTGRES_DB || 'kchat',
            entities: [
              UserEntity,
              RefreshTokenEntity,
              StoryEntity,
              CharacterEntity,
              ConversationEntity,
              MemoryFactEntity,
              MessageEntity,
              TransactionEntity,
              ChallengeEntity,
              ChallengeConversationEntity,
              ChallengeMessageEntity,
              PopularGenreEntity,
              CoinPackEntity,
              LimitedOfferEntity,
              PaymentOrderEntity,
              UserSubscriptionEntity,
              CommentEntity,
              OfferBannerEntity,
              AdminSettingEntity,
              SubscriptionPackEntity,
              RazorpayAccountEntity,
              BookEntity,
              ChapterEntity,
              UserLibraryProgressEntity,
            ],
            synchronize: true,
            extra: pgPoolExtra,
          };
        }

        // Default SQLite local database file for instant zero-config startup
        return {
          type: 'better-sqlite3',
          database: 'kchat_local.sqlite',
          entities: [
            UserEntity,
            RefreshTokenEntity,
            StoryEntity,
            CharacterEntity,
            ConversationEntity,
            MemoryFactEntity,
            MessageEntity,
            TransactionEntity,
            ChallengeEntity,
            ChallengeConversationEntity,
            ChallengeMessageEntity,
            PopularGenreEntity,
            CoinPackEntity,
            LimitedOfferEntity,
            PaymentOrderEntity,
            UserSubscriptionEntity,
            CommentEntity,
            OfferBannerEntity,
            AdminSettingEntity,
            SubscriptionPackEntity,
            RazorpayAccountEntity,
            BookEntity,
            ChapterEntity,
            UserLibraryProgressEntity,
          ],
          synchronize: true,
        };
      },
    }),
    // Needed by both roles — Core issues/refreshes tokens, Chat verifies
    // them on every WebSocket connection and HTTP call, so it's never
    // conditional.
    AuthModule,

    // ── Core API modules ────────────────────────────────────────────────
    ...(LOAD_CORE_MODULES
      ? [CatalogModule, BillingModule, UsersModule, AdminModule, CommentsModule, LibraryModule]
      : []),

    // ── Chat API modules ────────────────────────────────────────────────
    ...(LOAD_CHAT_MODULES
      ? [OrchestratorModule, ChatModule, ChallengeModule]
      : []),
  ],
})
export class AppModule {}
