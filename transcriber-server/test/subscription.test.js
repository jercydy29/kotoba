import assert from "node:assert/strict";
import test from "node:test";
import { authorizeSubscription, resetSubscriptionForTesting } from "../api/_subscription.js";
import { checkRateLimit, resetRateLimitMemory } from "../api/_rate-limit.js";
import { reserveTranslation, commitTranslation, releaseTranslation, resetUsageForTesting } from "../api/_usage.js";

const response = () => ({ statusCode: 200, status(code) { this.statusCode = code; return this; }, json(body) { this.body = body; return this; } });
function setup() {
  process.env.NODE_ENV = "test";
  for (const key of ["VERCEL_ENV", "UPSTASH_REDIS_REST_URL", "UPSTASH_REDIS_REST_TOKEN", "KV_REST_API_URL", "KV_REST_API_TOKEN"]) delete process.env[key];
  resetSubscriptionForTesting(); resetRateLimitMemory(); resetUsageForTesting();
}
test.afterEach(() => { delete globalThis.__subscriptionTestServices; delete process.env.NODE_ENV; setup(); });

function installServices({ transaction = {}, status = 1, failAPI = false, failProof = false } = {}) {
  const active = { productId: "kotoba.pro.monthly", type: "Auto-Renewable Subscription", expiresDate: Date.now() + 3600_000, originalTransactionId: "purchase-1", ...transaction };
  globalThis.__subscriptionTestServices = {
    verifier: { verifyAndDecodeTransaction: async () => { if (failProof) throw new Error("bad signature"); return active; } },
    client: { getAllSubscriptionStatuses: async () => { if (failAPI) throw new Error("offline"); return { data: [{ lastTransactions: [{ status, signedTransactionInfo: "current" }] }] }; } },
  };
}
const proRequest = () => ({ appAttestKeyId: "device", headers: {}, body: { subscriptionTransaction: "signed-transaction" } });

test("verified Pro passes the old daily cap; burst safeguard applies across devices and endpoints", async () => {
  setup(); installServices();
  const request = proRequest();
  assert.equal(await authorizeSubscription(request, response()), null);
  assert.equal(request.subscription.originalTransactionId, "purchase-1");
  for (let index = 0; index < 30; index++) {
    request.appAttestKeyId = `device-${index}`;
    const limit = await checkRateLimit(request, index % 2 ? "suggest-reply" : "translate:standard");
    assert.equal(limit.allowed, true);
    assert.ok(limit.resetSeconds <= 60);
    assert.equal(await reserveTranslation(request, response()), null);
    assert.equal(request.translationReservation, undefined);
  }
});

test("Apple's status is reused for 10 minutes; a proof trusted during an outage for 1 minute", async () => {
  const realNow = Date.now;
  let now = realNow();
  Date.now = () => now;
  try {
    setup(); installServices();
    let lookups = 0, failAPI = false;
    globalThis.__subscriptionTestServices.client.getAllSubscriptionStatuses = async () => {
      lookups += 1;
      if (failAPI) throw new Error("offline");
      return { data: [{ lastTransactions: [{ status: 1, signedTransactionInfo: "current" }] }] };
    };
    const authorize = async () => {
      const request = proRequest(), res = response();
      await authorizeSubscription(request, res);
      assert.equal(res.statusCode, 200);
    };

    await authorize();
    now += 9 * 60_000;
    await authorize();
    assert.equal(lookups, 1);
    now += 2 * 60_000;
    await authorize();
    assert.equal(lookups, 2);

    // During an outage the proof is trusted, and Apple is asked again a minute later.
    setup(); installServices();
    globalThis.__subscriptionTestServices.client.getAllSubscriptionStatuses = async () => {
      lookups += 1;
      if (failAPI) throw new Error("offline");
      return { data: [{ lastTransactions: [{ status: 1, signedTransactionInfo: "current" }] }] };
    };
    lookups = 0; failAPI = true;
    await authorize();
    assert.equal(lookups, 2);
    failAPI = false;
    now += 61_000;
    await authorize();
    assert.equal(lookups, 3);
  } finally {
    Date.now = realNow;
  }
});

test("inactive, refunded, wrong-product and unverified subscriptions cannot grant Pro", async () => {
  for (const scenario of [
    { transaction: { expiresDate: Date.now() - 1 } },
    { transaction: { revocationDate: Date.now() } },
    { transaction: { productId: "other.app.product" } },
    { status: 5 }, { failProof: true },
  ]) {
    setup(); installServices(scenario);
    const request = proRequest(), res = response();
    await authorizeSubscription(request, res);
    assert.ok([401, 403].includes(res.statusCode));
    assert.equal(request.subscription, undefined);
  }
  setup(); installServices();
  const request = proRequest(); delete request.appAttestKeyId;
  const res = response(); await authorizeSubscription(request, res);
  assert.equal(res.statusCode, 401);
});

test("Apple outage retries, then trusts the unexpired signed proof; bad credentials and config fail closed", async () => {
  const apple = (httpStatusCode, apiError) => Object.assign(new Error(""), { httpStatusCode, apiError });
  const run = async (failures, transaction = {}) => {
    setup(); installServices({ transaction });
    let lookups = 0;
    globalThis.__subscriptionTestServices.client.getAllSubscriptionStatuses = async () => {
      if (lookups++ < failures.length) throw failures[lookups - 1];
      return { data: [{ lastTransactions: [{ status: 1, signedTransactionInfo: "current" }] }] };
    };
    const request = proRequest(), res = response();
    await authorizeSubscription(request, res);
    return { request, res, lookups };
  };

  // One Apple 500 (the 5000001 seen in production) is retried and Apple's answer is used.
  let result = await run([apple(500, 5000001)]);
  assert.equal(result.lookups, 2);
  assert.equal(result.request.subscription.originalTransactionId, "purchase-1");

  // Apple still failing: the verified, unexpired proof keeps Pro working.
  for (const failure of [apple(500, 5000001), apple(503), apple(429), new Error("offline")]) {
    result = await run([failure, failure]);
    assert.equal(result.lookups, 2);
    assert.equal(result.res.statusCode, 200);
    assert.ok(result.request.subscription.expiresAt > Date.now());
  }

  // Wrong credentials never retry or fall back.
  result = await run([apple(401, 4010000)]);
  assert.equal(result.lookups, 1);
  assert.equal(result.res.statusCode, 503);
  assert.equal(result.request.subscription, undefined);

  // An outage cannot extend a proof that has already expired; Apple must confirm a renewal.
  result = await run([apple(500, 5000001), apple(500, 5000001)], { expiresDate: Date.now() - 1 });
  assert.equal(result.res.statusCode, 503);
  assert.equal(result.request.subscription, undefined);

  delete globalThis.__subscriptionTestServices;
  const missing = response(); await authorizeSubscription(proRequest(), missing);
  assert.equal(missing.statusCode, 503);
});

test("free quota reserves concurrent requests, charges success and releases failure exactly once", async () => {
  setup();
  const requests = Array.from({ length: 6 }, (_, index) => ({ appAttestKeyId: "free-device", body: { requestId: `request-${index}` } }));
  const responses = requests.map(response);
  await Promise.all(requests.map((req, index) => reserveTranslation(req, responses[index])));
  assert.deepEqual(responses.map((res) => res.statusCode), [200, 200, 200, 200, 200, 429]);
  const duplicate = response(); await reserveTranslation({ ...requests[0] }, duplicate);
  assert.equal(duplicate.statusCode, 409);
  await releaseTranslation(requests[0]); await releaseTranslation(requests[0]);
  assert.equal(await reserveTranslation(requests[5], response()), null);
  for (const req of requests.slice(1)) await commitTranslation(req);
  const exhausted = response();
  await reserveTranslation({ appAttestKeyId: "free-device", body: { requestId: "sixth-success" } }, exhausted);
  assert.equal(exhausted.statusCode, 429);
  const replay = response(); await reserveTranslation({ appAttestKeyId: "free-device", body: { requestId: "request-1" } }, replay);
  assert.equal(replay.statusCode, 409);
});

test("Apple-confirmed billing grace period keeps Pro active", async () => {
  setup();
  const transaction = { productId: "kotoba.pro.yearly", type: "Auto-Renewable Subscription", expiresDate: Date.now() - 1000, originalTransactionId: "grace-purchase" };
  globalThis.__subscriptionTestServices = {
    verifier: {
      verifyAndDecodeTransaction: async () => transaction,
      verifyAndDecodeRenewalInfo: async () => ({ originalTransactionId: "grace-purchase", gracePeriodExpiresDate: Date.now() + 100_000 }),
    },
    client: { getAllSubscriptionStatuses: async () => ({ data: [{ lastTransactions: [{ status: 4, signedTransactionInfo: "transaction", signedRenewalInfo: "renewal" }] }] }) },
  };
  const request = proRequest();
  assert.equal(await authorizeSubscription(request, response()), null);
  assert.equal(request.subscription.originalTransactionId, "grace-purchase");
});

test("Redis quota reservation uses atomic transitions and rejects malformed replies", async () => {
  setup();
  process.env.UPSTASH_REDIS_REST_URL = "https://redis.example";
  process.env.UPSTASH_REDIS_REST_TOKEN = "test-token";
  const nativeFetch = globalThis.fetch;
  const commands = [];
  try {
    globalThis.fetch = async (url) => {
      commands.push(new URL(url).pathname.slice(1).split("/").map(decodeURIComponent));
      return { ok: true, json: async () => ({ result: 1 }) };
    };
    const request = { appAttestKeyId: "device", body: { requestId: "redis-request" } };
    assert.equal(await reserveTranslation(request, response()), null);
    await commitTranslation(request);
    await releaseTranslation(request);
    assert.equal(commands.length, 2);
    assert.equal(commands[0][0], "eval");
    assert.ok(commands[0][1].includes("HGETALL"));
    assert.equal(commands[0][5], "reserve");
    assert.equal(commands[1][5], "commit");
    globalThis.fetch = async () => ({ ok: true, json: async () => ({ result: false }) });
    const unavailable = response();
    await reserveTranslation({ appAttestKeyId: "device", body: {} }, unavailable);
    assert.equal(unavailable.statusCode, 503);
  } finally { globalThis.fetch = nativeFetch; }
});

test("real Apple verifier rejects malformed proof with the packaged trust root", async () => {
  const { readFileSync } = await import("node:fs");
  const { createHash } = await import("node:crypto");
  const { SignedDataVerifier, Environment } = await import("@apple/app-store-server-library");
  const root = readFileSync(new URL("../certificates/AppleRootCA-G3.cer", import.meta.url));
  assert.equal(createHash("sha256").update(root).digest("hex"), "63343abfb89a6a03ebb57e9b3f5fa7be7c4f5c756f3017b3a8c488c3653e9179");
  const verifier = new SignedDataVerifier([root], true, Environment.SANDBOX, "com.jercydy.kotoba");
  await assert.rejects(verifier.verifyAndDecodeTransaction("not.a.valid-apple-transaction"));
});

test("retryable Apple certificate-status failure is unavailable rather than invalid subscription", async () => {
  setup(); installServices();
  globalThis.__subscriptionTestServices.verifier.verifyAndDecodeTransaction = async () => { throw { status: 2 }; };
  const res = response();
  await authorizeSubscription(proRequest(), res);
  assert.equal(res.statusCode, 503);
  assert.equal(res.body.detail, "subscription_unavailable");
});

test("production cannot accept sandbox subscriptions but a separate preview can verify them", async () => {
  setup();
  const keys = ["APP_STORE_ENVIRONMENT", "APP_STORE_KEY_ID", "APP_STORE_ISSUER_ID", "APP_STORE_PRIVATE_KEY", "APP_STORE_ROOT_CA_PATHS", "NODE_ENV", "VERCEL_ENV"];
  const previous = Object.fromEntries(keys.map((key) => [key, process.env[key]]));
  try {
    process.env.APP_STORE_ENVIRONMENT = "Sandbox";
    process.env.APP_STORE_KEY_ID = "test-key";
    process.env.APP_STORE_ISSUER_ID = "test-issuer";
    process.env.APP_STORE_PRIVATE_KEY = "not-used-before-proof-verification";
    delete process.env.APP_STORE_ROOT_CA_PATHS;
    process.env.NODE_ENV = "production";
    process.env.VERCEL_ENV = "production";
    const production = response();
    await authorizeSubscription(proRequest(), production);
    assert.equal(production.statusCode, 503);
    resetSubscriptionForTesting();
    process.env.VERCEL_ENV = "preview";
    const preview = response();
    await authorizeSubscription(proRequest(), preview);
    // Malformed proof reaches the real verifier, not a configuration failure.
    assert.equal(preview.statusCode, 401);
  } finally {
    for (const [key, value] of Object.entries(previous)) {
      if (value === undefined) delete process.env[key]; else process.env[key] = value;
    }
  }
});

test("production verifies App Review sandbox purchases with sandbox services", async () => {
  setup(); installServices();
  const production = globalThis.__subscriptionTestServices;
  let sandboxLookups = 0;
  production.verifier.verifyAndDecodeTransaction = async () => { throw { status: 4 }; };
  production.client.getAllSubscriptionStatuses = async () => { throw new Error("production API must not be used"); };
  production.sandbox = {
    verifier: { verifyAndDecodeTransaction: async () => ({ productId: "kotoba.pro.yearly", type: "Auto-Renewable Subscription", expiresDate: Date.now() + 3600_000, originalTransactionId: "review-1", environment: "Sandbox" }) },
    client: { getAllSubscriptionStatuses: async () => { sandboxLookups += 1; return { data: [{ lastTransactions: [{ status: 1, signedTransactionInfo: "current" }] }] }; } },
  };
  const request = proRequest();
  assert.equal(await authorizeSubscription(request, response()), null);
  assert.equal(request.subscription.originalTransactionId, "review-1");
  assert.equal(sandboxLookups, 1);

  // Other verification failures never fall back to the sandbox.
  resetSubscriptionForTesting();
  production.verifier.verifyAndDecodeTransaction = async () => { throw { status: 1 }; };
  const invalid = response();
  await authorizeSubscription(proRequest(), invalid);
  assert.equal(invalid.statusCode, 401);
});

test("App Store key survives dashboard pastes that mangle its PEM format", async () => {
  const { generateKeyPairSync, createPrivateKey } = await import("node:crypto");
  const { normalizePrivateKey } = await import("../api/_subscription.js");
  const pem = generateKeyPairSync("ec", { namedCurve: "P-256" }).privateKey.export({ type: "pkcs8", format: "pem" });
  const body = pem.split("\n").filter((line) => line && !line.startsWith("-----")).join("");
  const pastes = [
    pem,
    pem.replace(/\n/g, "\\n"),
    pem.replace(/\n/g, " "),
    pem.replace(/\n/g, ""),
    `"${pem.trim()}"`,
    pem.replace(/\n/g, "\r\n"),
    body,
  ];
  for (const paste of pastes) {
    const key = createPrivateKey(normalizePrivateKey(paste));
    assert.equal(key.asymmetricKeyType, "ec");
  }
});
