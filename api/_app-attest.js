import { randomUUID } from "crypto";
import { verifyAssertion, verifyAttestation } from "node-app-attest";
import { redisCommand, redisConfig } from "./_redis.js";

const CHALLENGE_TTL_SECONDS = 5 * 60;
const APP_ATTEST_RECORD_TTL_SECONDS = 60 * 60 * 24 * 120;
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

async function getJSON(key) {
  if (redisConfig()) {
    const raw = await redisCommand("get", key);
    return raw ? JSON.parse(raw) : null;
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

async function deleteKey(key) {
  if (redisConfig()) {
    await redisCommand("del", key);
    return;
  }
  memoryChallenges.delete(key);
  memoryKeys.delete(key);
}

export async function createAppAttestChallenge() {
  const challenge = randomUUID();
  await setJSON(challengeKey(challenge), { challenge, createdAt: new Date().toISOString() }, CHALLENGE_TTL_SECONDS);
  return challenge;
}

async function consumeChallenge(challenge) {
  if (!challenge || typeof challenge !== "string") return false;
  const key = challengeKey(challenge);
  const record = await getJSON(key);
  if (!record) return false;
  await deleteKey(key);
  return true;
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

  await setJSON(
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
  if (!authentication) {
    return { ok: !appAttestRequired(), skipped: true };
  }

  const { keyId, assertion } = authentication;
  const challenge = req.body?.challenge;
  if (!keyId || !assertion || !(await consumeChallenge(challenge))) {
    return { ok: false, error: "invalid_app_attest" };
  }

  const record = await getJSON(keyRecordKey(keyId));
  if (!record?.publicKey) {
    return { ok: false, error: "unknown_app_attest_key" };
  }

  try {
    const verifier = globalThis.__appAttestTestVerifier?.verifyAssertion || verifyAssertion;
    const result = verifier({
      assertion: Buffer.from(assertion, "base64"),
      payload: canonicalJSONStringify(req.body),
      publicKey: record.publicKey,
      bundleIdentifier: bundleIdentifier(),
      teamIdentifier: teamIdentifier(),
      signCount: Number(record.signCount) || 0,
    });

    await setJSON(
      keyRecordKey(keyId),
      {
        ...record,
        signCount: result.signCount,
        updatedAt: new Date().toISOString(),
      },
      APP_ATTEST_RECORD_TTL_SECONDS
    );

    return { ok: true, keyId };
  } catch (err) {
    console.error("App Attest assertion failed:", err?.message);
    return { ok: false, error: "invalid_app_attest" };
  }
}

export function sendAppAttestUnauthorized(res) {
  return res.status(401).json({ error: "Unauthorized", detail: "invalid_app_attest" });
}

export function resetAppAttestMemory() {
  memoryChallenges.clear();
  memoryKeys.clear();
}
