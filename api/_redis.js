export function redisConfig() {
  const url = process.env.UPSTASH_REDIS_REST_URL || process.env.KV_REST_API_URL;
  const token = process.env.UPSTASH_REDIS_REST_TOKEN || process.env.KV_REST_API_TOKEN;
  return url && token ? { url: url.replace(/\/$/, ""), token } : null;
}

export async function redisCommand(...args) {
  const config = redisConfig();
  if (!config) return null;

  const path = args.map((arg) => encodeURIComponent(String(arg))).join("/");
  const response = await fetch(`${config.url}/${path}`, {
    headers: { Authorization: `Bearer ${config.token}` },
  });
  if (!response.ok) {
    throw new Error(`Redis ${args[0]} failed with ${response.status}`);
  }
  const payload = await response.json();
  return payload.result;
}
