// Split out from redis.module.ts on purpose. redis-cache.service.ts needs
// this token and redis.module.ts needs the RedisCacheService class — having
// each file import directly from the other created a genuine circular file
// import (module.ts -> service.ts -> module.ts). That's the real,
// classic cause of Nest's "CircularDependencyException ... inside
// RedisModule": at decorator-evaluation time, one of the two classes could
// come back `undefined` depending on which file finished initializing
// first, which is exactly what forwardRef() exists to paper over — but the
// actual fix is to not have the cycle at all. Both files now import this
// tiny, dependency-free constant file instead of each other.
export const REDIS_CLIENT = 'REDIS_CLIENT';
