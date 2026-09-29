import { redisCommand, redisConfig, RedisStorageError } from "./_redis.js";
import { recordTiming, setTimingMetadata, startTiming } from "./_timing.js";

const DEFAULT_LIMITS = {
  "translate:standard": 20,
  "translate:mini": 60,
  "suggest-reply": 40,
};

let memoryStore = new Map();

function limitForKind(kind) {
  const envKey = `RATE_LIMIT_${kind.toUpperCase().replace(/[^A-Z0-9]+/g, "_")}`;
  const raw = process.env[envKey];
  const parsed = Number.parseInt(raw || "", 10);
  return Number.isFinite(parsed) && parsed > 0 ? parsed : DEFAULT_LIMITS[kind] || 20;
}

function secondsUntilTomorrow(now = new Date()) {
  const tomorrow = new Date(now);
  tomorrow.setUTCHours(24, 0, 0, 0);
  return Math.max(1, Math.ceil((tomorrow.getTime() - now.getTime()) / 1000));
}

function dailyKey(kind, identifier, now = new Date()) {
  const day = now.toISOString().slice(0, 10);
  return `rate:${day}:${kind}:${identifier}`;
}

function clientIp(req) {
  const forwarded = req.headers["x-forwarded-for"];
  if (typeof forwarded === "string" && forwarded.trim()) {
    return forwarded.split(",")[0].trim();
  }
  const realIp = req.headers["x-real-ip"];
  if (typeof realIp === "string" && realIp.trim()) {
    return realIp.trim();
  }
  return req.socket?.remoteAddress || "unknown";
}

function clientIdentifier(req) {
  if (req.subscription) return `subscription:${req.subscription.environment || "unknown"}:${req.subscription.originalTransactionId}`;
  if (req.appAttestKeyId) {
    return `device:${req.appAttestKeyId}`;
  }
  return `ip:${clientIp(req)}`;
}

async function incrementRedis(key, ttlSeconds) {
  const script = "local count = redis.call('INCR', KEYS[1]); if count == 1 then redis.call('EXPIRE', KEYS[1], ARGV[1]); end; return count";
  const count = await redisCommand("eval", script, 1, key, ttlSeconds);
  if (!Number.isSafeInteger(count) || count <= 0) {
    throw new RedisStorageError("Redis rate limit returned an invalid count");
  }
  return count;
}

async function incrementMemory(key, ttlSeconds, now = Date.now()) {
  for (const [storedKey, value] of memoryStore) if (value.expiresAt <= now) memoryStore.delete(storedKey);
  const existing = memoryStore.get(key);
  if (!existing || existing.expiresAt <= now) {
    memoryStore.set(key, { count: 1, expiresAt: now + ttlSeconds * 1000 });
    return 1;
  }
  existing.count += 1;
  return existing.count;
}

export async function checkRateLimit(req, kind) {
  const isPro = Boolean(req.subscription);
  const limit = isPro ? 30 : limitForKind(kind);
  // Pro has no daily allowance. A shared one-minute burst window limits automation.
  const ttlSeconds = isPro ? 60 - Math.floor(Date.now() / 1000) % 60 : secondsUntilTomorrow();
  const identifier = clientIdentifier(req);
  const key = isPro ? `abuse:${Math.floor(Date.now() / 60_000)}:${identifier}` : dailyKey(kind, identifier);
  let hasRedis;
  try {
    hasRedis = Boolean(redisConfig());
  } catch (err) {
    console.error("Rate limit Redis configuration error:", err?.message);
    return {
      allowed: false, unavailable: true, count: 0, limit, remaining: 0,
      resetSeconds: ttlSeconds,
      identifierType: identifier.startsWith("device:") ? "device" : "ip",
    };
  }
  setTimingMetadata(req, {
    rateLimitKind: kind,
    rateLimitStore: hasRedis ? "redis" : "memory",
  });

  let count;
  const storeStartedAt = startTiming();
  try {
    count = hasRedis ? await incrementRedis(key, ttlSeconds) : null;
  } catch (err) {
    console.error("Rate limit Redis error:", err?.message);
    if (hasRedis) {
      return {
        allowed: false,
        unavailable: true,
        count: 0,
        limit,
        remaining: 0,
        resetSeconds: ttlSeconds,
        identifierType: identifier.startsWith("device:") ? "device" : "ip",
      };
    }
  } finally {
    recordTiming(req, "rate_limit_store_ms", storeStartedAt);
  }
  if (count == null) {
    const memoryStartedAt = startTiming();
    count = await incrementMemory(key, ttlSeconds);
    recordTiming(req, "rate_limit_store_ms", memoryStartedAt);
  }

  return {
    allowed: count <= limit,
    count,
    limit,
    remaining: Math.max(0, limit - count),
    resetSeconds: ttlSeconds,
    identifierType: identifier.startsWith("device:") ? "device" : "ip",
  };
}

export function sendRateLimitHeaders(res, result) {
  res.setHeader("RateLimit-Limit", String(result.limit));
  res.setHeader("RateLimit-Remaining", String(result.remaining));
  res.setHeader("RateLimit-Reset", String(result.resetSeconds));
}

export function resetRateLimitMemory() {
  memoryStore = new Map();
}
