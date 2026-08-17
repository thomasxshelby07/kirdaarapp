import {
  CanActivate,
  ExecutionContext,
  HttpException,
  HttpStatus,
  Inject,
  Injectable,
  Logger,
  SetMetadata,
} from '@nestjs/common';
import { Reflector } from '@nestjs/core';
import Redis from 'ioredis';
import { REDIS_CLIENT } from '../redis/redis.constants';

/**
 * Lightweight Redis-backed fixed-window rate limiter — no new npm
 * dependency (the sandbox has no registry access to install one, and this
 * reuses the exact same REDIS_CLIENT the rest of the app already depends
 * on), applied selectively to the handful of endpoints that actually need
 * abuse protection at scale: auth (signup/login/refresh — brute-force and
 * credential-stuffing targets) and message-sending (the most expensive
 * request in the app — each one calls the LLM). Every other endpoint is
 * left alone; this is deliberately NOT a blanket global rate limit, same
 * reasoning as RedisCacheService's "cache only the hot paths that actually
 * benefit" — see redis-cache.service.ts.
 *
 * Fixed-window via INCR+EXPIRE is intentionally simple (not a sliding-window
 * or token-bucket algorithm) — for the scale this app is targeting, the
 * exactness a fancier algorithm buys isn't worth the extra Redis round trips
 * on every single request.
 */
export const RATE_LIMIT_KEY = 'rate_limit_options';

export interface RateLimitOptions {
  limit: number;
  windowSeconds: number;
}

/** Decorate a controller method: @RateLimit(10, 60) = 10 requests / 60s per identity. */
export const RateLimit = (limit: number, windowSeconds: number) =>
  SetMetadata(RATE_LIMIT_KEY, { limit, windowSeconds });

@Injectable()
export class RateLimitGuard implements CanActivate {
  private readonly logger = new Logger(RateLimitGuard.name);

  constructor(
    private readonly reflector: Reflector,
    @Inject(REDIS_CLIENT) private readonly redis: Redis,
  ) {}

  async canActivate(context: ExecutionContext): Promise<boolean> {
    const options = this.reflector.get<RateLimitOptions>(
      RATE_LIMIT_KEY,
      context.getHandler(),
    );
    // No @RateLimit() on this handler — nothing to enforce.
    if (!options) return true;

    const req = context.switchToHttp().getRequest();

    // Prefer the authenticated user's id (set by JwtStrategy once a request
    // is past auth) so a logged-in abuser can't dodge the limit by rotating
    // IPs behind a shared NAT/VPN; anonymous endpoints (signup/login, where
    // there's no user yet) fall back to IP.
    const identity: string =
      req.user?.id || req.ip || req.headers?.['x-forwarded-for'] || 'unknown';
    const routeKey = `${req.method}:${req.route?.path || req.originalUrl || req.url}`;
    const key = `ratelimit:${routeKey}:${identity}`;

    try {
      const count = await this.redis.incr(key);
      if (count === 1) {
        // Only the request that just created the key sets its expiry —
        // avoids resetting the window on every single hit.
        await this.redis.expire(key, options.windowSeconds);
      }
      if (count > options.limit) {
        throw new HttpException(
          'Too many requests — please slow down and try again shortly.',
          HttpStatus.TOO_MANY_REQUESTS,
        );
      }
      return true;
    } catch (e) {
      if (e instanceof HttpException) throw e;
      // Fail open — same philosophy as RedisCacheService: a rate limiter
      // that's temporarily unreachable should degrade to "not enforced,"
      // never take the whole API down alongside it.
      this.logger.warn(
        `Rate limit check failed for "${key}" (failing open): ${e}`,
      );
      return true;
    }
  }
}
