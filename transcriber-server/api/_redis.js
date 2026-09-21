const DEFAULT_TIMEOUT_MS = 3000;

export class RedisStorageError extends Error {
  constructor(message, options) {
    super(message, options);
    this.name = "RedisStorageError";
  }
}

export function isRedisStorageError(error) {
  return error instanceof RedisStorageError;
}

function productionEnvironment() {
  return process.env.NODE_ENV === "production" || process.env.VERCEL_ENV === "production";
}

export function redisConfig() {
  const configurations = [
    [process.env.UPSTASH_REDIS_REST_URL, process.env.UPSTASH_REDIS_REST_TOKEN],
    [process.env.KV_REST_API_URL, process.env.KV_REST_API_TOKEN],
  ];
  const complete = configurations.find(([url, token]) => url && token);
  const partial = configurations.some(([url, token]) => Boolean(url) !== Boolean(token));
  if (partial) {
    throw new RedisStorageError("Redis configuration is incomplete");
  }
  if (!complete) {
    if (productionEnvironment()) {
      throw new RedisStorageError("Redis configuration is required in production");
    }
    return null;
  }
  return { url: complete[0].replace(/\/$/, ""), token: complete[1] };
}

function validateResult(command, payload, args) {
  if (!payload || typeof payload !== "object" || Array.isArray(payload)) {
    throw new RedisStorageError(`Redis ${command} returned an invalid response`);
  }
  if (payload.error != null) {
    throw new RedisStorageError(`Redis ${command} failed: ${String(payload.error)}`);
  }
  if (!("result" in payload)) {
    throw new RedisStorageError(`Redis ${command} returned no result`);
  }
  const result = payload.result;
  if (["get", "getdel"].includes(command) && result !== null && typeof result !== "string") {
    throw new RedisStorageError(`Redis ${command} returned an invalid result`);
  }
  const setUsesNX = command === "set" && args.some((arg) => String(arg).toUpperCase() === "NX");
  if (command === "set" && result !== "OK" && !(setUsesNX && result === null)) {
    throw new RedisStorageError("Redis set returned an invalid result");
  }
  if (["del", "expire", "incr"].includes(command)) {
    const integerLike = typeof result === "number" || (typeof result === "string" && /^(0|[1-9]\d*)$/.test(result));
    const number = integerLike ? Number(result) : NaN;
    const minimum = command === "incr" ? 1 : 0;
    if (!Number.isSafeInteger(number) || number < minimum) {
      throw new RedisStorageError(`Redis ${command} returned an invalid result`);
    }
    return number;
  }
  return result;
}

export async function redisCommand(...args) {
  const config = redisConfig();
  if (!config) return null;

  const command = String(args[0] || "").toLowerCase();
  const path = args.map((arg) => encodeURIComponent(String(arg))).join("/");
  let response;
  try {
    response = await fetch(`${config.url}/${path}`, {
      headers: { Authorization: `Bearer ${config.token}` },
      signal: AbortSignal.timeout(DEFAULT_TIMEOUT_MS),
    });
  } catch (error) {
    throw new RedisStorageError(`Redis ${command} request failed`, { cause: error });
  }
  if (!response.ok) {
    throw new RedisStorageError(`Redis ${command} failed with ${response.status}`);
  }
  let payload;
  try {
    payload = await response.json();
  } catch (error) {
    throw new RedisStorageError(`Redis ${command} returned invalid JSON`, { cause: error });
  }
  return validateResult(command, payload, args);
}
