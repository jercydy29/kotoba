import { recordTiming, setTimingMetadata, startTiming } from "./_timing.js";
import { randomUUID } from "crypto";
import { verifyAssertion, verifyAttestation } from "node-app-attest";
import { redisCommand, redisConfig, RedisStorageError } from "./_redis.js";

const CHALLENGE_TTL_SECONDS = 5 * 60;
const APP_ATTEST_RECORD_TTL_SECONDS = 60 * 60 * 24 * 120;
const MAX_SIGNED_PAYLOAD_BYTES = 64 * 1024;
const memoryChallenges = new Map();
const memoryKeys = new Map();

function bundleIdentifier() {
  return process.env.APP_ATTEST_BUNDLE_ID || "com.jercydy.kotoba";
}

function teamIdentifier() {
  return process.env.APP_ATTEST_TEAM_ID || "M8UKN2S624";
}

function appAttestRequired() {
  return process.env.APP_ATTEST_REQUIRED === "true";
}

function allowDevelopmentEnvironment() {
  return process.env.APP_ATTEST_ALLOW_DEVELOPMENT === "true";
}

function nowMs() {
  return Date.now();
}

function challengeKey(challenge) {
  return `app-attest:challenge:${challenge}`;
}

function keyRecordKey(keyId) {
  return `app-attest:key:${keyId}`;
}

async function setJSON(key, value, ttlSeconds) {
  const serialized = JSON.stringify(value);
  if (redisConfig()) {
    await redisCommand("set", key, serialized, "EX", ttlSeconds);
    return;
  }
  const store = key.startsWith("app-attest:challenge:") ? memoryChallenges : memoryKeys;
  store.set(key, { value, expiresAt: nowMs() + ttlSeconds * 1000 });
}

async function setJSONIfAbsent(key, value, ttlSeconds) {
  const serialized = JSON.stringify(value);
  if (redisConfig()) {
    return (await redisCommand("set", key, serialized, "EX", ttlSeconds, "NX")) === "OK";
  }
  const existing = memoryKeys.get(key);
  if (existing?.expiresAt > nowMs()) return false;
  if (existing) memoryKeys.delete(key);
  memoryKeys.set(key, { value, expiresAt: nowMs() + ttlSeconds * 1000 });
  return true;
}

async function getJSON(key) {
  if (redisConfig()) {
    const raw = await redisCommand("get", key);
    if (!raw) return null;
    try {
      return JSON.parse(raw);
    } catch (error) {
      throw new RedisStorageError("Redis stored invalid JSON", { cause: error });
    }
  }
  const store = key.startsWith("app-attest:challenge:") ? memoryChallenges : memoryKeys;
  const entry = store.get(key);
  if (!entry) return null;
  if (entry.expiresAt <= nowMs()) {
    store.delete(key);
    return null;
  }
  return entry.value;
}

export async function createAppAttestChallenge(req) {
  const challenge = randomUUID();
  const storeStartedAt = startTiming();
  await setJSON(challengeKey(challenge), { challenge, createdAt: new Date().toISOString() }, CHALLENGE_TTL_SECONDS);
  recordTiming(req, "challenge_store_ms", storeStartedAt);
  setTimingMetadata(req, { redisConfigured: Boolean(redisConfig()) });
  return challenge;
}

async function consumeChallenge(challenge, req) {
  if (!challenge || typeof challenge !== "string") return false;
  const key = challengeKey(challenge);
  const consumeStartedAt = startTiming();
  let record;
  if (redisConfig()) {
    const raw = await redisCommand("getdel", key);
    if (raw !== null) {
      try { record = JSON.parse(raw); }
      catch (error) { throw new RedisStorageError("Redis stored invalid JSON", { cause: error }); }
    }
  } else {
    const entry = memoryChallenges.get(key);
    memoryChallenges.delete(key);
    if (entry?.expiresAt > nowMs()) record = entry.value;
  }
  recordTiming(req, "app_attest_challenge_consume_ms", consumeStartedAt);
  return Boolean(record);
}

export async function registerAppAttestKey({ keyId, challenge, attestation }) {
  if (!keyId || typeof keyId !== "string") {
    throw new Error("keyId is required");
  }
  if (!(await consumeChallenge(challenge))) {
    throw new Error("invalid challenge");
  }
  if (!attestation || typeof attestation !== "string") {
    throw new Error("attestation is required");
  }

  const verifier = globalThis.__appAttestTestVerifier?.verifyAttestation || verifyAttestation;
  const result = verifier({
    attestation: Buffer.from(attestation, "base64"),
    challenge,
    keyId,
    bundleIdentifier: bundleIdentifier(),
    teamIdentifier: teamIdentifier(),
    allowDevelopmentEnvironment: allowDevelopmentEnvironment(),
  });

  await setJSONIfAbsent(
    keyRecordKey(keyId),
    {
      keyId,
      publicKey: result.publicKey,
      signCount: 0,
      environment: result.environment || "unknown",
      createdAt: new Date().toISOString(),
      updatedAt: new Date().toISOString(),
    },
    APP_ATTEST_RECORD_TTL_SECONDS
  );

  return { keyId, environment: result.environment || "unknown" };
}

function plainObject(value) {
  return Boolean(value) && typeof value === "object" && !Array.isArray(value);
}

function version2Request(req) {
  const version = req.headers["x-app-attest-version"];
  const hasEnvelope = plainObject(req.body) && Object.hasOwn(req.body, "signedPayload");
  if (version !== "2") return hasEnvelope || version !== undefined ? { error: "invalid_app_attest" } : null;
  if (!plainObject(req.body) || Object.keys(req.body).length !== 1 || typeof req.body.signedPayload !== "string") {
    return { error: "invalid_app_attest" };
  }
  const signedPayload = req.body.signedPayload;
  if (Buffer.byteLength(signedPayload, "utf8") > MAX_SIGNED_PAYLOAD_BYTES) return { error: "invalid_app_attest" };
  let envelope;
  try { envelope = JSON.parse(signedPayload); } catch { return { error: "invalid_app_attest" }; }
  if (!plainObject(envelope) || envelope.method !== "POST" || typeof envelope.path !== "string" || !plainObject(envelope.body)) {
    return { error: "invalid_app_attest" };
  }
  let actualPath;
  try { actualPath = new URL(req.url || "", "https://app-attest.local").pathname; }
  catch { return { error: "invalid_app_attest" }; }
  if (req.method !== envelope.method || envelope.path !== actualPath) return { error: "invalid_app_attest" };
  return { payload: signedPayload, body: envelope.body };
}

async function compareAndSetKeyRecord(key, expectedSignCount, nextRecord) {
  if (redisConfig()) {
    const script = "local current = redis.call('GET', KEYS[1]); if not current then return 0 end; local record = cjson.decode(current); if tonumber(record.signCount or 0) ~= tonumber(ARGV[1]) then return 0 end; redis.call('SET', KEYS[1], ARGV[2], 'EX', ARGV[3]); return 1";
    const result = await redisCommand("eval", script, 1, key, expectedSignCount, JSON.stringify(nextRecord), APP_ATTEST_RECORD_TTL_SECONDS);
    if (result !== 0 && result !== 1) throw new RedisStorageError("Redis App Attest CAS returned an invalid result");
    return result === 1;
  }
  const entry = memoryKeys.get(key);
  if (!entry || entry.expiresAt <= nowMs() || Number(entry.value.signCount) !== expectedSignCount) return false;
  memoryKeys.set(key, { value: nextRecord, expiresAt: nowMs() + APP_ATTEST_RECORD_TTL_SECONDS * 1000 });
  return true;
}

function canonicalJSONStringify(value) {
  if (Array.isArray(value)) {
    return `[${value.map(canonicalJSONStringify).join(",")}]`;
  }
  if (value && typeof value === "object") {
    const entries = Object.keys(value)
      .sort()
      .map((key) => `${JSON.stringify(key)}:${canonicalJSONStringify(value[key])}`);
    return `{${entries.join(",")}}`;
  }
  return JSON.stringify(value);
}

function parseAuthenticationHeader(req) {
  const raw = req.headers["x-app-attest"];
  if (!raw || typeof raw !== "string") {
    return null;
  }
  try {
    return JSON.parse(Buffer.from(raw, "base64").toString("utf8"));
  } catch {
    return null;
  }
}

export async function verifyAppAttestRequest(req) {
  const authentication = parseAuthenticationHeader(req);
  const v2 = version2Request(req);
  if (v2?.error) return { ok: false, error: v2.error };
  if (!authentication) {
    if (v2 || req.headers["x-app-attest"] !== undefined) return { ok: false, error: "invalid_app_attest" };
    setTimingMetadata(req, {
      appAttest: "skipped",
      redisConfigured: Boolean(redisConfig()),
    });
    return { ok: !appAttestRequired(), skipped: true };
  }

  setTimingMetadata(req, {
    appAttest: "present",
    redisConfigured: Boolean(redisConfig()),
  });
  const { keyId, assertion } = authentication;
  const verifiedBody = v2?.body || req.body;
  const signedPayload = v2?.payload || canonicalJSONStringify(req.body);
  const challenge = verifiedBody?.challenge;
  if (typeof keyId !== "string" || !keyId || typeof assertion !== "string" || !assertion || !(await consumeChallenge(challenge, req))) {
    setTimingMetadata(req, { appAttest: "invalid" });
    return { ok: false, error: "invalid_app_attest" };
  }

  const keyLookupStartedAt = startTiming();
  const record = await getJSON(keyRecordKey(keyId));
  recordTiming(req, "app_attest_key_get_ms", keyLookupStartedAt);
  if (!record?.publicKey) {
    setTimingMetadata(req, { appAttest: "unknown_key" });
    return { ok: false, error: "unknown_app_attest_key" };
  }

  try {
    const verifier = globalThis.__appAttestTestVerifier?.verifyAssertion || verifyAssertion;
    const verificationStartedAt = startTiming();
    const result = verifier({
      assertion: Buffer.from(assertion, "base64"),
      payload: signedPayload,
      publicKey: record.publicKey,
      bundleIdentifier: bundleIdentifier(),
      teamIdentifier: teamIdentifier(),
      signCount: Number(record.signCount) || 0,
    });
    recordTiming(req, "app_attest_verify_ms", verificationStartedAt);

    const keyUpdateStartedAt = startTiming();
    if (!Number.isSafeInteger(result.signCount) || result.signCount <= Number(record.signCount || 0)) {
      throw new Error("invalid signCount");
    }
    const updatedRecord = {
        ...record,
        signCount: result.signCount,
        updatedAt: new Date().toISOString(),
      };
    if (!(await compareAndSetKeyRecord(keyRecordKey(keyId), Number(record.signCount) || 0, updatedRecord))) {
      throw new Error("App Attest counter changed concurrently");
    }
    recordTiming(req, "app_attest_key_update_ms", keyUpdateStartedAt);
    setTimingMetadata(req, {
      appAttest: "verified",
      redisConfigured: Boolean(redisConfig()),
    });

    if (v2) req.body = verifiedBody;
    return { ok: true, keyId };
  } catch (err) {
    if (err instanceof RedisStorageError) throw err;
    setTimingMetadata(req, { appAttest: "invalid" });
    console.error("App Attest assertion failed:", err?.message);
    return { ok: false, error: "invalid_app_attest" };
  }
}

export function sendAppAttestUnauthorized(res, detail = "invalid_app_attest") {
  return res.status(401).json({ error: "Unauthorized", detail });
}

export function resetAppAttestMemory() {
  memoryChallenges.clear();
  memoryKeys.clear();
}
