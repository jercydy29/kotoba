import { randomUUID } from "node:crypto";
import { redisCommand, redisConfig, RedisStorageError } from "./_redis.js";

const FREE_LIMIT = 5;
const RESERVATION_SECONDS = 600;
const memory = new Map();
// One bounded hash per device/day: successful requests plus in-flight reservations.
const SCRIPT = `
local key, id, action = KEYS[1], ARGV[1], ARGV[2]
local now, ttl, limit, lease = tonumber(ARGV[3]), tonumber(ARGV[4]), tonumber(ARGV[5]), tonumber(ARGV[6])
local entries = redis.call('HGETALL', key)
local count = 0
for i=1,#entries,2 do
  local value = entries[i+1]
  if string.sub(value,1,2) == 'p:' and tonumber(string.sub(value,3)) <= now-lease then
    redis.call('HDEL', key, entries[i])
  else count = count + 1 end
end
local current = redis.call('HGET', key, id)
if action == 'reserve' then
  if current then return 2 end
  if count >= limit then return 0 end
  redis.call('HSET', key, id, 'p:' .. now)
  redis.call('EXPIRE', key, ttl)
  return 1
end
if not current or string.sub(current,1,2) ~= 'p:' then return 0 end
if action == 'commit' then redis.call('HSET', key, id, 'done')
else redis.call('HDEL', key, id) end
return 1`;

async function transition(key, id, action, ttl) {
  const now = Math.floor(Date.now() / 1000);
  if (redisConfig()) {
    const result = await redisCommand("eval", SCRIPT, 1, key, id, action, now, ttl, FREE_LIMIT, RESERVATION_SECONDS);
    if (![0, 1, 2].includes(result)) throw new RedisStorageError("Invalid usage reservation result");
    return result;
  }
  for (const [storedKey, value] of memory) if (value.expiresAt <= now) memory.delete(storedKey);
  let state = memory.get(key);
  if (!state) { state = { entries: new Map(), expiresAt: now + ttl }; memory.set(key, state); }
  for (const [requestId, value] of state.entries) if (value !== "done" && value <= now - RESERVATION_SECONDS) state.entries.delete(requestId);
  const current = state.entries.get(id);
  if (action === "reserve") {
    if (current !== undefined) return 2;
    if (state.entries.size >= FREE_LIMIT) return 0;
    state.entries.set(id, now);
    return 1;
  }
  if (current === undefined || current === "done") return 0;
  if (action === "commit") state.entries.set(id, "done"); else state.entries.delete(id);
  return 1;
}

export async function reserveTranslation(req, res) {
  if (req.subscription) return null;
  const requestId = req.body?.requestId ?? randomUUID();
  if (typeof requestId !== "string" || !/^[a-zA-Z0-9-]{1,100}$/.test(requestId)) return res.status(400).json({ error: "Invalid request ID" });
  const now = new Date();
  const tomorrow = new Date(now); tomorrow.setUTCHours(24, 0, 0, 0);
  const ttl = Math.ceil((tomorrow - now) / 1000) + 60;
  // Shared-secret development callers share one quota. Production uses verified device identity.
  const key = `usage:${now.toISOString().slice(0, 10)}:${req.appAttestKeyId || "development"}`;
  try {
    const result = await transition(key, requestId, "reserve", ttl);
    if (result === 2) return res.status(409).json({ error: "This request was already submitted.", detail: "duplicate_request" });
    if (!result) return res.status(429).json({ error: "Your five free translations are used for today.", detail: "free_quota_exhausted", resetSeconds: ttl - 60 });
    req.translationReservation = { key, requestId, ttl };
    return null;
  } catch {
    return res.status(503).json({ error: "Usage tracking is temporarily unavailable.", detail: "usage_unavailable" });
  }
}

export async function commitTranslation(req) {
  const reservation = req.translationReservation;
  if (!reservation) return;
  const { key, requestId, ttl } = reservation;
  if (await transition(key, requestId, "commit", ttl) !== 1) throw new RedisStorageError("Translation reservation expired");
  req.translationReservation = null;
}

export async function releaseTranslation(req) {
  const reservation = req.translationReservation;
  if (!reservation) return;
  const { key, requestId, ttl } = reservation;
  try { await transition(key, requestId, "release", ttl); }
  catch { console.error("Translation reservation release failed; lease will expire"); }
  req.translationReservation = null;
}
export function resetUsageForTesting() { memory.clear(); }
