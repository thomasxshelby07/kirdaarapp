# Product Requirements Document (PRD)
## AI-Powered Interactive Roleplay Chat Application
**(Flutter + NestJS + WebSocket + PostgreSQL + Redis — "Kavana-style" Story Chat Platform)**

**Version:** 2.0 (revised: JWT auth, PostgreSQL, NestJS backend, Railway deployment, scaled for 10L–30L users)
**Document Owner:** Product/Engineering
**Status:** Draft for Build

---

## Table of Contents

1. Executive Summary
2. Product Vision & Goals
3. Target Users & Use Cases
4. Feature Requirements
5. System Architecture (High-Level)
6. Authentication & Session Management (JWT)
7. Database Design (PostgreSQL)
8. Caching Layer (Redis)
9. WebSocket Chat Architecture (Core System)
10. AI / LLM Integration Layer
11. Media Handling (Cloudinary)
12. Monetization System (Coins/Credits)
13. Scalability Strategy — Target: 10L–30L Users, 10K Concurrent
14. Trust, Safety & Content Moderation
15. Non-Functional Requirements
16. API Specification
17. Tech Stack Summary
18. Deployment on Railway
19. Milestones & Roadmap
20. Appendix

---

## 1. Executive Summary

This PRD defines requirements and architecture for an AI-powered interactive fiction / roleplay chat application. Users browse a catalog of pre-authored "shows" (character + scenario templates), enter a chat with an AI character, and drive an evolving narrative through conversation. The AI responds in-character with mixed narration (italic action text) and dialogue (plain text), remembers facts about the user, and maintains persistent scene state across sessions.

**Revised stack (v2.0):**
- **Flutter** — cross-platform mobile client
- **NestJS (Node.js/TypeScript)** — backend framework, both REST API and WebSocket gateway
- **PostgreSQL** — primary relational datastore
- **Redis** — cache, queue, pub/sub for horizontal WebSocket scaling
- **Cloudinary** — media storage/delivery
- **Custom JWT auth** — username/password, no third-party auth provider
- **Railway** — hosting for backend service, PostgreSQL, and Redis

**Target scale:** system must be designed to grow to **10–30 lakh (1–3 million) registered users**, with a realistic **peak concurrency target of ~10,000 simultaneous active connections** (registered users and concurrently-online users are very different numbers — see Section 13 for how this distinction drives every capacity decision below).

---

## 2. Product Vision & Goals

**Vision:** Let anyone step into a story and have a living conversation with a character who reacts, remembers, and drives the plot forward — powered by an LLM but designed to feel authored, not generic.

**Primary goals:**
- Deliver low-latency, streaming AI chat that feels alive (token-by-token typing).
- Support persistent character memory and scene state across sessions.
- Support many simultaneous "shows" per user, each with isolated state.
- Be resilient to LLM provider outages/rate limits via multi-key/multi-provider failover.
- Be safe to operate at scale: content moderation, coin-based cost control, abuse prevention.
- **Be built from day one with an explicit, testable path to 10,000 concurrent users and low-millions of registered users** — not retrofitted later.

**Non-goals (v1):**
- Voice/video calling with characters.
- User-generated character creation marketplace (v2+).
- Web app (mobile-first for v1).

---

## 3. Target Users & Use Cases
*(unchanged from v1 — see personas: Casual Entertainer, Story Explorer, Challenge Player)*

**Core use cases:**
1. Browse catalog → select a show → read "About Story" → start chatting.
2. Send a message → receive a streamed, in-character reply with narration + dialogue.
3. Regenerate a reply, or fast-forward the AI to auto-advance the plot.
4. Return later and have the character "remember" prior context.
5. Run low on coins → top up via store → continue chatting.
6. Report a conversation/character for abusive or policy-violating content.

---

## 4. Feature Requirements
*(unchanged from v1 — Content Catalog, Chat Experience, Memory & Continuity, Monetization, Account & Profile, Safety — see Section 4 details below)*

### 4.1 Content Catalog
Tabs: For You, New Release, Top Rank, Story, Challenges. Cards show cover art, genre tags, message-count badge.

### 4.2 Chat Experience
Real-time streamed replies over WebSocket. Two-part message format (italic narration + plain dialogue) in one bubble. Retry/Regenerate and Fast-Forward controls. Typing indicator. Graceful reconnect.

### 4.3 Memory & Continuity
Long-term memory facts per user-per-character. Scene-state tracking. Automatic summarization past a token budget.

### 4.4 Monetization
Coin balance, per-message cost, coin store with IAP receipt validation, free daily allowance.

### 4.5 Account & Profile
Username/password signup and login (JWT-based — see Section 6). Profile, chat history, favorites.

### 4.6 Safety
Report/block. Input/output content moderation.

---

## 5. System Architecture (High-Level)

```
                                   ┌─────────────────────────┐
                                   │        Flutter App       │
                                   │  (Android / iOS client)  │
                                   └────────────┬─────────────┘
                                                │
                       HTTPS (REST: auth, catalog, store)
                       WSS (WebSocket: chat)
                                                │
                          ┌─────────────────────▼─────────────────────┐
                          │         Railway Load Balancer / Edge        │
                          │              (TLS termination)              │
                          └───────────┬─────────────────────┬──────────┘
                                      │                     │
                     ┌────────────────▼───────┐  ┌───────────▼─────────────┐
                     │   NestJS REST Modules    │  │  NestJS WebSocket        │
                     │  Auth, catalog, store,    │  │  Gateway (Socket.IO      │
                     │  profile, coins            │  │  adapter) — stateless,   │
                     │  (horizontally scaled)     │  │  horizontally scaled     │
                     └────────────┬─────────────┘  └───────────┬─────────────┘
                                  │                             │
                    ┌─────────────▼─────────────┐   ┌───────────▼─────────────┐
                    │        Redis (Railway)      │   │   Chat Orchestrator      │
                    │ - session cache              │   │   Module + BullMQ Queue  │
                    │ - rate limiting               │◄──┤  - builds prompt         │
                    │ - Socket.IO Redis adapter      │   │  - calls LLM provider    │
                    │   (pub/sub, multi-instance)    │   │  - streams tokens back   │
                    │ - hot cache (persona, history)  │   └───────────┬─────────────┘
                    └─────────────┬─────────────┘               │
                                  │                 ┌────────────▼────────────┐
                                  │                 │   LLM Provider Layer     │
                                  │                 │  (multi-key, multi-      │
                                  │                 │   provider abstraction)  │
                                  │                 └───────────────────────────┘
                                  │
                    ┌─────────────▼─────────────┐        ┌─────────────────────┐
                    │     PostgreSQL (Railway)     │        │      Cloudinary      │
                    │ users, stories, conversations,│        │  images, trailers,   │
                    │ messages (partitioned),        │        │  character art       │
                    │ memory_facts, transactions      │        └─────────────────────┘
                    │ + read replica(s) at scale       │
                    └─────────────────────────────┘
```

**Key change from v1:** everything backend-side is now one **NestJS application** organized into modules (`AuthModule`, `CatalogModule`, `ChatGateway`, `OrchestratorModule`, `BillingModule`), which can still be deployed as separate Railway services (e.g., a dedicated worker service for the orchestrator queue consumer) so REST traffic, WebSocket traffic, and LLM-processing load can scale independently even though they share one codebase.

---

## 6. Authentication & Session Management (JWT)

Per your requirement: simple, self-hosted JWT auth — username + password, no third-party auth provider.

### 6.1 Signup/Login flow
1. **Signup:** client sends `{ username, password }` (and optionally email) → NestJS `AuthModule` hashes the password with **bcrypt** (cost factor 10–12) → creates a row in `users` → issues tokens.
2. **Login:** client sends `{ username, password }` → server looks up user by username, compares bcrypt hash → on success, issues tokens.
3. **Tokens issued:**
   - **Access token** — short-lived JWT (15–30 min), signed with a server secret (`JWT_ACCESS_SECRET`), contains `{ user_id, username, iat, exp }`.
   - **Refresh token** — long-lived (7–30 days), stored **hashed** in a `refresh_tokens` table (so it can be revoked/rotated), returned to client, sent back to get a new access token when the old one expires.

### 6.2 Request authentication
- REST requests: `Authorization: Bearer <access_token>` header, verified via NestJS `AuthGuard` + `@nestjs/jwt`.
- WebSocket: access token passed at connection handshake (`auth: { token }` in Socket.IO), verified in the gateway's `handleConnection`; connection rejected if invalid/expired.

### 6.3 Refresh flow
- `POST /auth/refresh` with the refresh token → server checks it against the hashed value in `refresh_tokens`, confirms not revoked/expired → issues a new access token (and optionally rotates the refresh token — recommended: **refresh token rotation**, where each use invalidates the old one and issues a new one, limiting damage if a refresh token leaks).

### 6.4 Password & account security basics
- bcrypt (never plain text, never reversible encryption) for password storage.
- Rate-limit login attempts per username/IP (Redis counter) to prevent brute force.
- `POST /auth/logout` revokes the refresh token (delete/mark revoked in `refresh_tokens`).

### 6.5 Why this is enough for your scale
Custom JWT is simple to reason about and fully within your control — appropriate since you're not requiring social login or enterprise SSO. The only discipline required as you scale: rotate `JWT_ACCESS_SECRET` never mid-flight without a migration plan, and keep the `refresh_tokens` table indexed and pruned of expired rows (a scheduled cleanup job).

---

## 7. Database Design (PostgreSQL)

Moving from MongoDB to PostgreSQL means the schema becomes properly relational, with foreign keys and indexes doing the heavy lifting for both correctness and speed at scale.

### 7.1 Core tables (DDL sketch)

```sql
CREATE TABLE users (
  id              BIGSERIAL PRIMARY KEY,
  username        VARCHAR(32) UNIQUE NOT NULL,
  password_hash   TEXT NOT NULL,
  email           VARCHAR(255) UNIQUE,
  display_name    VARCHAR(64),
  avatar_url      TEXT,
  coin_balance    INTEGER NOT NULL DEFAULT 0,
  created_at      TIMESTAMPTZ NOT NULL DEFAULT now(),
  last_active     TIMESTAMPTZ
);
CREATE INDEX idx_users_username ON users(username);

CREATE TABLE refresh_tokens (
  id              BIGSERIAL PRIMARY KEY,
  user_id         BIGINT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  token_hash      TEXT NOT NULL,
  expires_at      TIMESTAMPTZ NOT NULL,
  revoked         BOOLEAN NOT NULL DEFAULT FALSE,
  created_at      TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX idx_refresh_tokens_user ON refresh_tokens(user_id);

CREATE TABLE stories (
  id                  BIGSERIAL PRIMARY KEY,
  title               VARCHAR(120) NOT NULL,
  genres              TEXT[] NOT NULL,
  cover_url           TEXT,
  about               TEXT,
  cost_per_message    INTEGER NOT NULL DEFAULT 9,
  is_challenge        BOOLEAN NOT NULL DEFAULT FALSE,
  message_count       BIGINT NOT NULL DEFAULT 0,
  created_at          TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE characters (
  id                  BIGSERIAL PRIMARY KEY,
  story_id            BIGINT NOT NULL REFERENCES stories(id) ON DELETE CASCADE,
  name                VARCHAR(64) NOT NULL,
  persona_prompt       TEXT NOT NULL,
  tone_rules           TEXT NOT NULL,
  hard_rules           TEXT NOT NULL,
  avatar_url           TEXT
);

CREATE TABLE conversations (
  id                  BIGSERIAL PRIMARY KEY,
  user_id             BIGINT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  story_id            BIGINT NOT NULL REFERENCES stories(id) ON DELETE CASCADE,
  scene_state         TEXT,
  message_count       INTEGER NOT NULL DEFAULT 0,
  started_at          TIMESTAMPTZ NOT NULL DEFAULT now(),
  last_active         TIMESTAMPTZ NOT NULL DEFAULT now(),
  status              VARCHAR(16) NOT NULL DEFAULT 'active'
);
CREATE UNIQUE INDEX idx_conv_user_story ON conversations(user_id, story_id);
CREATE INDEX idx_conv_last_active ON conversations(last_active);

CREATE TABLE memory_facts (
  id                  BIGSERIAL PRIMARY KEY,
  conversation_id     BIGINT NOT NULL REFERENCES conversations(id) ON DELETE CASCADE,
  fact                TEXT NOT NULL,
  added_at            TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX idx_memory_conv ON memory_facts(conversation_id);

-- MESSAGES: the highest-volume table by far. Partitioned by created_at
-- (monthly range partitions) so indexes stay small and old data can be
-- archived/dropped cheaply without a slow DELETE on a huge table.
CREATE TABLE messages (
  id                  BIGSERIAL,
  conversation_id     BIGINT NOT NULL REFERENCES conversations(id) ON DELETE CASCADE,
  role                VARCHAR(10) NOT NULL, -- 'user' | 'assistant'
  content             TEXT NOT NULL,
  token_count         INTEGER,
  created_at          TIMESTAMPTZ NOT NULL DEFAULT now(),
  PRIMARY KEY (id, created_at)
) PARTITION BY RANGE (created_at);

-- Example partition (create one per month via a scheduled job):
CREATE TABLE messages_2026_08 PARTITION OF messages
  FOR VALUES FROM ('2026-08-01') TO ('2026-09-01');

CREATE INDEX idx_messages_conv_created
  ON messages (conversation_id, created_at DESC);

CREATE TABLE transactions (
  id                  BIGSERIAL PRIMARY KEY,
  user_id             BIGINT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  type                VARCHAR(16) NOT NULL, -- 'purchase' | 'spend' | 'refund'
  amount              INTEGER NOT NULL,
  reason              VARCHAR(64),
  conversation_id     BIGINT REFERENCES conversations(id),
  created_at          TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX idx_transactions_user ON transactions(user_id, created_at DESC);
```

### 7.2 Indexing strategy — this is the part that matters most at your target scale

| Query pattern | Index | Why |
|---|---|---|
| "Get last N messages for a conversation" (every chat turn) | `(conversation_id, created_at DESC)` composite on `messages` | Turns the hottest query in the whole system into an index-only range scan instead of a full table scan |
| "Find a user's conversation for a story" | unique `(user_id, story_id)` on `conversations` | O(log n) lookup, also enforces one-conversation-per-user-per-story at the DB level |
| "Login by username" | unique index on `users.username` | Required for both correctness and speed |
| "Recent transactions for a user" | `(user_id, created_at DESC)` on `transactions` | Fast account/billing history and dispute lookups |
| Table growth over time | **monthly range partitioning on `messages`** | At 10L–30L users with active chatting, `messages` easily becomes the largest table by 1–2 orders of magnitude; partitioning keeps each partition's indexes small (fast) and lets you archive/drop old partitions instead of expensive row-by-row deletes |

**Connection pooling:** NestJS instances should never open raw Postgres connections per-request at this scale — use **PgBouncer** (transaction pooling mode) in front of Postgres, or an ORM/driver with a well-tuned pool (e.g., `pg` pool sized per instance, coordinated so total connections across all instances stay under Postgres's max). This is the single most common cause of "database fell over" incidents at this scale, and it's cheap to prevent upfront.

**Read replicas:** once read load (catalog browsing, history loads) grows meaningfully, add one or more PostgreSQL read replicas and route non-critical reads (catalog listing, "for you" feed) to them, keeping the primary free for writes (messages, transactions) and reads that must be strongly consistent (coin balance checks before spend).

---

## 8. Caching Layer (Redis)
*(same four roles as v1, re-confirmed for the new stack)*

1. **Session/presence cache** — `session:{user_id} → { socket_instance_id, current_conversation_id }`.
2. **Rate limiting** — sliding-window counters per user for messages/minute and login attempts.
3. **Socket.IO Redis adapter (pub/sub)** — required the moment you run more than one NestJS gateway instance, so a message from the orchestrator reaches the correct instance holding that user's socket.
4. **Hot-path caching** — persona/tone-rule prompts (rarely change, read every turn) and the last ~20 messages of active conversations, write-through to Postgres asynchronously.

---

## 9. WebSocket Chat Architecture (Core System)

Same core lifecycle and message protocol as v1 (see the companion document `AI_Chat_Engine_Walkthrough.md` for the full turn-by-turn breakdown), implemented now specifically as a **NestJS `@WebSocketGateway`** using the **Socket.IO Redis adapter** for multi-instance support, with **BullMQ** (Redis-backed) as the job queue between the gateway and the orchestrator worker(s).

**Why the queue remains non-negotiable at your target scale:** at 10,000 concurrent users, even a small fraction messaging simultaneously means dozens-to-hundreds of LLM calls in flight at once. A gateway that called the LLM directly, synchronously, per socket event would collapse under this. The queue absorbs bursts, lets you scale orchestrator workers independently of gateway instances, and gives you natural retry/backoff and prioritization.

---

## 10. AI / LLM Integration Layer
*(unchanged in principle from v1 — multi-key/multi-provider round-robin router, streaming, format validation, periodic memory/scene summarization — see the companion walkthrough document for the exact prompt structure)*

At your target concurrency, size the **key pool and worker pool together**: each LLM API key has its own requests-per-minute ceiling, so the number of orchestrator workers you can usefully run in parallel is bounded by `(number of keys) × (requests/min per key) ÷ (avg seconds per response)`. Track this explicitly as a capacity number, not a guess — it tells you exactly when you need another key or a higher provider tier.

---

## 11. Media Handling (Cloudinary)
*(unchanged from v1 — all static story/character art lives in Cloudinary, only URLs stored in Postgres)*

---

## 12. Monetization System (Coins/Credits)
*(unchanged in principle — `users.coin_balance` mutated only via `transactions` ledger rows, IAP receipts verified server-side before crediting, Redis cache for fast pre-spend balance checks with Postgres as source of truth)*

---

## 13. Scalability Strategy — Target: 10L–30L Users, 10K Concurrent

This is the core design change from v1. Two numbers matter and they are **not the same thing**:

- **Registered users (10–30 lakh / 1–3 million):** drives database size, storage, and background job volume (memory summarization, analytics) — but most of these users are not online at any given moment.
- **Peak concurrent users (10,000):** drives WebSocket connection count, LLM call throughput, and real-time infrastructure sizing — this is the number that determines how many gateway instances, orchestrator workers, and LLM keys you need *right now*, at peak.

### 13.1 Capacity plan by layer

| Layer | Design for 10K concurrent |
|---|---|
| **WebSocket gateways** | Each NestJS instance can typically hold several thousand idle-ish socket connections comfortably (real ceiling depends on message rate, not just connection count). Plan for **3–5 gateway instances** behind the load balancer at peak, auto-scaled by connection count / CPU, each stateless and backed by the Redis Socket.IO adapter so any instance can serve any user. |
| **Orchestrator workers** | Sized by LLM throughput, not connection count. If each LLM call takes ~3–5s and you have, say, 500 messages/minute at peak, you need enough concurrent worker capacity (and enough API keys) to keep the queue from backing up — monitor **queue depth** as your primary autoscaling signal for this tier. |
| **PostgreSQL** | One primary (writes) + 1–2 read replicas once read load justifies it. PgBouncer in front for connection pooling. Monthly partitioning on `messages` from day one so it never needs a painful retrofit. |
| **Redis** | One managed instance (Railway Redis or Upstash) is sufficient at this scale; monitor memory usage since it holds session cache + hot prompt cache + queue jobs — set eviction policies (`allkeys-lru`) for the cache portions, keep queue data separate/persistent. |
| **LLM provider capacity** | Multiple API keys round-robined (Section 10); track per-key usage in Redis; request a higher rate-limit tier from the provider once you have real usage data rather than over-provisioning keys speculatively. |

### 13.2 Auto-scaling approach
- **Horizontal, stateless scaling** for both REST and WebSocket gateway instances — this is only possible *because* all session/presence state lives in Redis, not in server memory. Never store per-user state in a Node.js process variable; always in Redis or Postgres, or the moment you add a second instance, users get randomly disconnected/inconsistent state.
- Scale triggers: CPU/memory for REST instances; concurrent connection count + message throughput for gateway instances; **queue depth** for orchestrator workers (this is the most meaningful signal — a growing queue means you need more worker capacity, not more gateways).
- Database does **not** auto-scale horizontally in the same way — plan its capacity ahead of traffic (vertical scaling of the Postgres instance, then read replicas, then partitioning/sharding if you ever exceed single-primary write capacity, which is unlikely at 10K concurrent for a chat-message workload).

### 13.3 Realistic note on Railway specifically
Railway is a strong choice to start and iterate quickly, and everything above (multiple gateway instances, a separate worker service, managed Postgres, managed Redis) maps cleanly onto Railway services. Worth knowing as you plan for the top end of your target (10K concurrent, low-millions of users): Railway's autoscaling and multi-region capabilities are simpler than a full cloud provider's (e.g., AWS ECS/Kubernetes with autoscaling groups) — perfectly adequate for a single-region deployment at this scale, but if you later need multi-region latency optimization or very fine-grained autoscaling policies, that's the point where a migration to a more configurable cloud platform becomes worth evaluating. Nothing in this architecture (stateless services, Redis-backed state, Postgres with pooling) locks you into Railway — it's a deployment choice, not an architectural one, so this migration path stays open without a redesign.

---

## 14. Trust, Safety & Content Moderation
*(unchanged from v1 — required, not optional, given the roleplay content category)*

- Age gating at signup.
- Input moderation (self-harm, illegal content, prompt-injection attempts).
- Output moderation (block/regenerate policy-violating AI replies before delivery).
- Story-template review before publishing to the catalog.
- Report & block on any conversation.
- Rate limiting & abuse detection.
- Data privacy: encrypt sensitive data at rest, define retention/deletion policy.

---

## 15. Non-Functional Requirements

- **Latency:** first token streaming within ~1–2s under normal load.
- **Availability:** 99.5%+ for chat; graceful queued degradation over hard failure during LLM provider issues.
- **Security:** TLS everywhere, JWT verified on every request/socket connection, secrets in Railway environment variables (never committed to git), bcrypt for passwords, refresh-token rotation.
- **Observability:** structured logs, request tracing gateway → queue → worker → LLM, dashboards for queue depth, LLM latency, Postgres connection pool saturation, error rates, coin-spend anomalies.
- **Data retention:** define retention window for `messages` partitions before archival/deletion.

---

## 16. API Specification (Summary)

**REST endpoints:**
- `POST /auth/signup` — `{ username, password }` → creates user, returns access + refresh tokens
- `POST /auth/login` — `{ username, password }` → returns access + refresh tokens
- `POST /auth/refresh` — `{ refresh_token }` → new access token (rotates refresh token)
- `POST /auth/logout` — revokes refresh token
- `GET /catalog?tab=new_release|top_rank|story|challenges`
- `GET /stories/:id`
- `GET /conversations/:id/history`
- `POST /store/purchase` — verify IAP receipt, credit coins
- `GET /users/me`

**WebSocket events:** `join_conversation`, `user_message`, `ai_message_start/chunk/end`, `regenerate`, `fast_forward`, `error` — protocol details in the companion walkthrough document.

---

## 17. Tech Stack Summary

| Layer | Choice |
|---|---|
| Client | Flutter (Android/iOS) |
| Backend framework | **NestJS (Node.js/TypeScript)** |
| Realtime transport | WebSocket via NestJS Gateway (Socket.IO + Redis adapter) |
| Auth | **Custom JWT (username/password, bcrypt, access + refresh tokens)** |
| Primary database | **PostgreSQL** (partitioned `messages` table, read replicas at scale) |
| Connection pooling | PgBouncer |
| Cache / queue / pub-sub | Redis + BullMQ |
| Media storage | Cloudinary |
| LLM provider(s) | Anthropic Claude API (primary), OpenAI API (fallback), multi-key router |
| Payments | Google Play Billing / Apple StoreKit + server-side receipt validation |
| **Hosting** | **Railway** — separate services for NestJS API+Gateway, NestJS worker (orchestrator), PostgreSQL, Redis |

---

## 18. Deployment on Railway

**Recommended service layout (each a separate Railway service, same repo via monorepo or shared package):**

1. **`api-gateway` service** — NestJS app exposing REST endpoints + WebSocket gateway. Scaled horizontally (multiple Railway replicas) behind Railway's load balancing.
2. **`worker` service** — NestJS app running only the BullMQ queue consumer (orchestrator logic: prompt building, LLM calls, DB writes). Scaled independently based on queue depth.
3. **`postgres` service** — Railway-managed PostgreSQL. Enable automated backups; add a read replica service once read load justifies it.
4. **`redis` service** — Railway-managed Redis (or Upstash if you want serverless Redis pricing), used for cache, sessions, and as the BullMQ/Socket.IO adapter backend.

**Environment variables (per service, via Railway's variable management):**
- `DATABASE_URL` (Postgres connection string, routed through PgBouncer if configured as a separate proxy)
- `REDIS_URL`
- `JWT_ACCESS_SECRET`, `JWT_REFRESH_SECRET`
- `LLM_API_KEYS` (comma-separated pool, or one var per key)
- `CLOUDINARY_URL`

**Scaling on Railway:** configure horizontal replica counts on the `api-gateway` and `worker` services independently; set replica count/limits based on the capacity plan in Section 13.1, and monitor Railway's built-in metrics (CPU, memory, replica count) alongside your own queue-depth and connection-count dashboards to decide when to raise limits.

**CI/CD:** connect the Railway project to your Git repo; push-to-deploy on `main` for a staging environment, manual promote (or a protected branch) for production, matching Railway's standard environment model.

---

## 19. Milestones & Roadmap

**Phase 1 — Core chat MVP**
- JWT auth, catalog browsing, single-story chat with streaming, basic coin deduction. Single Railway instance each for api-gateway/worker/postgres/redis.

**Phase 2 — Persistence & memory**
- Scene-state tracking, memory summarization job, conversation resume. Introduce `messages` partitioning from the start even at low volume, so it's never a retrofit.

**Phase 3 — Scale-out**
- Multiple `api-gateway` and `worker` replicas, Redis Socket.IO adapter live, PgBouncer in front of Postgres, queue-depth-based worker autoscaling, multi-key/provider LLM failover.

**Phase 4 — Safety & monetization polish**
- Full moderation pipeline, IAP receipt validation, reporting tools, admin content-review dashboard.

**Phase 5 — Growth features**
- Read replicas, refined autoscaling policies, push notifications, creator tools (v2).

---

## 20. Appendix

- **Glossary:** Scene state, Memory facts, Orchestrator, Persona prompt, Coin ledger, Partitioning, Connection pooling.
- **Open questions:** exact LLM provider primary/fallback choice; when to introduce a read replica (define a concrete read-QPS threshold); target retention window for old `messages` partitions.
