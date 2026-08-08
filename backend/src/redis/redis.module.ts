import { Module } from '@nestjs/common';
import Redis from 'ioredis';
import { RedisCacheService } from './redis-cache.service';
import { REDIS_CLIENT } from './redis.constants';

export { REDIS_CLIENT };

// Real root cause of the "CircularDependencyException ... inside
// RedisModule" boot crash, found by tracing actual file imports rather
// than guessing again: this file used to declare REDIS_CLIENT itself and
// import RedisCacheService, while redis-cache.service.ts imported
// REDIS_CLIENT back from this file — a genuine circular file import
// between the two, which is exactly what makes Nest's decorator
// evaluation see one of the two classes as still-undefined and report a
// cycle. REDIS_CLIENT now lives in its own dependency-free
// redis.constants.ts that both files import from, so there is no cycle
// left to detect. (Not marked @Global() — every consumer imports this
// module explicitly, which is the more standard/traceable pattern anyway.)
@Module({
  providers: [
    {
      provide: REDIS_CLIENT,
      useFactory: () => {
        const url = process.env.REDIS_URL || 'redis://localhost:6379';
        const client = new Redis(url, {
          // Don't crash server boot if Redis isn't reachable yet (or ever,
          // in a dev environment without the docker-compose redis service
          // running) — every call site through RedisCacheService already
          // falls back to calling the real fetcher on any Redis error, so
          // a down cache degrades to "no caching," never a hard failure.
          maxRetriesPerRequest: 1,
          retryStrategy: (times) => Math.min(times * 200, 2000),
          lazyConnect: false,
        });
        client.on('error', () => {
          // Swallowed deliberately — RedisCacheService logs/handles this
          // per-operation. An unhandled 'error' event on the ioredis client
          // itself would otherwise crash the whole Node process.
        });
        return client;
      },
    },
    RedisCacheService,
  ],
  exports: [RedisCacheService, REDIS_CLIENT],
})
export class RedisModule {}
