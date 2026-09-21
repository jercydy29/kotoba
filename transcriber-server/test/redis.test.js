import assert from "node:assert/strict";
import test from "node:test";
import { checkRateLimit, resetRateLimitMemory } from "../api/_rate-limit.js";
import { redisCommand, redisConfig, RedisStorageError } from "../api/_redis.js";

const nativeFetch = globalThis.fetch;

function clearEnvironment() {
  for (const key of ["UPSTASH_REDIS_REST_URL", "UPSTASH_REDIS_REST_TOKEN", "KV_REST_API_URL", "KV_REST_API_TOKEN", "NODE_ENV", "VERCEL_ENV"]) delete process.env[key];
  resetRateLimitMemory();
}

test.afterEach(() => { clearEnvironment(); globalThis.fetch = nativeFetch; });

test("development uses memory without Redis", async () => {
  clearEnvironment();
  assert.equal(redisConfig(), null);
  const result = await checkRateLimit({ headers: {}, socket: { remoteAddress: "127.0.0.1" } }, "translate:standard");
  assert.equal(result.allowed, true);
});

test("verified device IDs have separate quotas", async () => {
  clearEnvironment();
  process.env.RATE_LIMIT_TRANSLATE_STANDARD = "1";
  const request = (appAttestKeyId) => ({ appAttestKeyId, headers: {}, socket: { remoteAddress: "127.0.0.1" } });
  assert.equal((await checkRateLimit(request("device-one"), "translate:standard")).allowed, true);
  assert.equal((await checkRateLimit(request("device-one"), "translate:standard")).allowed, false);
  assert.equal((await checkRateLimit(request("device-two"), "translate:standard")).allowed, true);
  delete process.env.RATE_LIMIT_TRANSLATE_STANDARD;
});

test("production rejects absent and partial Redis configuration", () => {
  clearEnvironment();
  process.env.NODE_ENV = "production";
  assert.throws(() => redisConfig(), RedisStorageError);
  process.env.UPSTASH_REDIS_REST_URL = "https://redis.example";
  assert.throws(() => redisConfig(), /incomplete/);
});

test("Redis rejects HTTP 200 errors, missing results, and invalid counters", async () => {
  clearEnvironment();
  process.env.UPSTASH_REDIS_REST_URL = "https://redis.example";
  process.env.UPSTASH_REDIS_REST_TOKEN = "token";
  for (const payload of [null, [], { error: "ERR failure" }, {}, { result: "not-a-counter" }, { result: null }, { result: false }, { result: "" }, { result: {} }, { result: 0 }]) {
    globalThis.fetch = async () => ({ ok: true, json: async () => payload });
    await assert.rejects(redisCommand("incr", "key"), RedisStorageError);
  }
});

test("configured Redis failure fails closed without memory fallback", async () => {
  clearEnvironment();
  process.env.UPSTASH_REDIS_REST_URL = "https://redis.example";
  process.env.UPSTASH_REDIS_REST_TOKEN = "token";
  globalThis.fetch = async () => { throw new Error("offline"); };
  const result = await checkRateLimit({ headers: {}, socket: { remoteAddress: "127.0.0.1" } }, "translate:standard");
  assert.equal(result.allowed, false);
  assert.equal(result.unavailable, true);
});

test("rate limit uses one atomic Redis eval command with timeout", async () => {
  clearEnvironment();
  process.env.UPSTASH_REDIS_REST_URL = "https://redis.example";
  process.env.UPSTASH_REDIS_REST_TOKEN = "token";
  const calls = [];
  globalThis.fetch = async (url, options) => {
    calls.push({ url, options });
    return { ok: true, json: async () => ({ result: 1 }) };
  };
  const result = await checkRateLimit({ headers: {}, socket: { remoteAddress: "127.0.0.1" } }, "translate:standard");
  assert.equal(result.allowed, true);
  assert.equal(calls.length, 1);
  assert.match(calls[0].url, /\/eval\//);
  assert.ok(calls[0].options.signal instanceof AbortSignal);
});
