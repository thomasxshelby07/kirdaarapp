import { Inject, Injectable, Logger } from '@nestjs/common';
import Redis from 'ioredis';
import { REDIS_CLIENT } from './redis.constants';

/**
 * Cache-aside helper for read-heavy, expensive-to-compute endpoints
 * (catalog listings, story detail, featured stories, popular genres —
 * see catalog.service.ts). Deliberately NOT a generic "cache everything"
 * layer — only wired into the specific hot paths that actually benefit,
 * per the "optimize based on actual query patterns... not blindly caching
 * everything" brief.
 *
 * Three things this exists to get right that a naive
 * `redis.get() ?? computeAndSet()` wouldn't:
 *
 * 1. TTL jitter — every cached key gets a randomized TTL within ±20% of
 *    the requested value instead of the exact same number every time.
 *    Without this, everything cached in the same request burst (e.g. a
 *    cold-start warming the catalog cache) expires in the same second,
 *    which then sends a synchronized wave of cache-miss traffic straight
 *    at Postgres — exactly the "sudden Redis memory-release event" /
 *    "cascading load on the backend" this was asked to avoid.
 *
 * 2. Request coalescing (single-flight) — if 50 requests hit a cold key at
 *    the same moment (e.g. right after that key's jittered TTL expires),
 *    only the FIRST one actually calls the expensive fetcher; the other 49
 *    await the same in-flight Promise instead of firing 50 identical DB
 *    queries. This is in-process (a Map of key -> Promise), which is
 *    sufficient here since each Node process already serializes its own
 *    event loop — it doesn't need a distributed lock for what this app
 *    actually needs.
 *
 * 3. Fail open — any Redis error (down, timeout, connection refused)
 *    degrades to "just call the fetcher," never a thrown error the caller
 *    has to handle. A cache is a performance optimization; it should never
 *    be a new way for a read endpoint to break.
 */
@Injectable()
export class RedisCacheService {
  private readonly logger = new Logger(RedisCacheService.name);
  private readonly inFlight = new Map<string, Promise<any>>();

  constructor(@Inject(REDIS_CLIENT) private readonly redis: Redis) {}

  async getOrSet<T>(
    key: string,
    ttlSeconds: number,
    fetcher: () => Promise<T>,
  ): Promise<T> {
    try {
      const cached = await this.redis.get(key);
      if (cached !== null) {
        return JSON.parse(cached) as T;
      }
    } catch (e) {
      this.logger.warn(
        `Redis GET failed for "${key}" — falling back to direct fetch: ${e}`,
      );
      return fetcher();
    }

    // Single-flight: piggyback on an already-in-progress fetch for this
    // exact key rather than starting a second one.
    const existing = this.inFlight.get(key);
    if (existing) return existing;

    const promise = (async () => {
      try {
        const fresh = await fetcher();
        // Jitter: ±20% around the requested TTL, minimum 1s so a very
        // short TTL can never round down to "never expires."
        const jitterFactor = 0.8 + Math.random() * 0.4;
        const jitteredTtl = Math.max(1, Math.round(ttlSeconds * jitterFactor));
        this.redis
          .set(key, JSON.stringify(fresh), 'EX', jitteredTtl)
          .catch((e) => {
            this.logger.warn(`Redis SET failed for "${key}" (non-fatal): ${e}`);
          });
        return fresh;
      } finally {
        this.inFlight.delete(key);
      }
    })();

    this.inFlight.set(key, promise);
    return promise;
  }

  /** Explicit invalidation for the (rarer) cases a write needs to bust a specific cached key immediately rather than waiting out its TTL. */
  async invalidate(key: string): Promise<void> {
    try {
      await this.redis.del(key);
    } catch (e) {
      this.logger.warn(`Redis DEL failed for "${key}" (non-fatal): ${e}`);
    }
  }

  /** Same as invalidate() but for every key matching a prefix — e.g. clearing all `catalog:*` entries after a bulk admin change. Uses SCAN, not KEYS, so it never blocks Redis on a large keyspace. */
  async invalidatePrefix(prefix: string): Promise<void> {
    try {
      const stream = this.redis.scanStream({ match: `${prefix}*`, count: 100 });
      const keysToDelete: string[] = [];
      for await (const keys of stream) {
        keysToDelete.push(...(keys as string[]));
      }
      if (keysToDelete.length > 0) {
        await this.redis.del(...keysToDelete);
      }
    } catch (e) {
      this.logger.warn(
        `Redis prefix invalidation failed for "${prefix}*" (non-fatal): ${e}`,
      );
    }
  }
}
