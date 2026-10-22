import { readFileSync } from "node:fs";
import { AppStoreServerAPIClient, Environment, SignedDataVerifier, VerificationStatus } from "@apple/app-store-server-library";

const PRODUCTS = new Set(["kotoba.pro.monthly", "kotoba.pro.yearly"]);
// How long Apple's answer is reused before asking again. Each lookup adds about 350 ms to a
// translation, so a confirmed status is kept 10 minutes: a refund can go unnoticed that long.
// A proof trusted during an Apple outage is rechecked after a minute.
const STATUS_RECHECK_MS = 10 * 60_000;
const OUTAGE_RECHECK_MS = 60_000;
const cache = new Map();
let configured;

// Rebuild the .p8 key as PEM; dashboard pastes can lose line breaks, gain quotes, or drop the header.
export function normalizePrivateKey(value) {
  const body = value.replace(/\\n/g, "").replace(/-----(BEGIN|END) PRIVATE KEY-----/g, "").replace(/["'\s]/g, "");
  return `-----BEGIN PRIVATE KEY-----\n${body.match(/.{1,64}/g).join("\n")}\n-----END PRIVATE KEY-----\n`;
}

function services() {
  if (process.env.NODE_ENV === "test" && globalThis.__subscriptionTestServices) return globalThis.__subscriptionTestServices;
  if (configured) return configured;
  const required = ["APP_STORE_ENVIRONMENT", "APP_STORE_KEY_ID", "APP_STORE_ISSUER_ID", "APP_STORE_PRIVATE_KEY"];
  if (required.some((key) => !process.env[key])) throw new Error("App Store verification is not configured");
  const environment = process.env.APP_STORE_ENVIRONMENT;
  if (![Environment.PRODUCTION, Environment.SANDBOX].includes(environment)) throw new Error("Invalid App Store environment");
  const isProduction = process.env.VERCEL_ENV === "production"
    || (!process.env.VERCEL_ENV && process.env.NODE_ENV === "production");
  if (isProduction && environment !== Environment.PRODUCTION) throw new Error("Production must verify production subscriptions");
  const appAppleId = Number(process.env.APP_STORE_APPLE_ID);
  if (environment === Environment.PRODUCTION && (!Number.isSafeInteger(appAppleId) || appAppleId <= 0)) throw new Error("Production App Store app ID is required");
  const roots = process.env.APP_STORE_ROOT_CA_PATHS
    ? process.env.APP_STORE_ROOT_CA_PATHS.split(",").map((path) => readFileSync(path.trim()))
    : [readFileSync(new URL("../certificates/AppleRootCA-G3.cer", import.meta.url))];
  const bundleId = process.env.APP_ATTEST_BUNDLE_ID || "com.jercydy.kotoba";
  const privateKey = normalizePrivateKey(process.env.APP_STORE_PRIVATE_KEY);
  const servicesFor = (target) => ({
    environment: target,
    verifier: new SignedDataVerifier(roots, true, target, bundleId, target === Environment.PRODUCTION ? appAppleId : undefined),
    client: new AppStoreServerAPIClient(privateKey, process.env.APP_STORE_KEY_ID, process.env.APP_STORE_ISSUER_ID, bundleId, target),
  });
  configured = servicesFor(environment);
  // App Review and TestFlight buy in the sandbox against the production build, so production
  // also verifies sandbox transactions, as Apple recommends, with sandbox status lookups.
  if (environment === Environment.PRODUCTION) configured.sandbox = servicesFor(Environment.SANDBOX);
  return configured;
}

// Log only error shape, never the transaction or keys.
function logFailure(stage, error) {
  console.error("Subscription verification failed:", JSON.stringify({
    stage,
    name: error?.name,
    message: error?.message,
    status: error?.status,
    httpStatusCode: error?.httpStatusCode,
    apiError: error?.apiError,
    errorMessage: error?.errorMessage,
  }));
}

// Apple outages, throttling and network errors; 4xx such as bad credentials still fail closed.
const RETRYABLE_API_ERRORS = new Set([4040002, 4040004, 4040006, 5000001]);
function isTransientAppleFailure(error) {
  const status = error?.httpStatusCode;
  return status === undefined || status === 429 || status >= 500 || RETRYABLE_API_ERRORS.has(error?.apiError);
}

// Returns null when Apple is still unreachable after one retry.
async function lookupStatuses(client, originalId) {
  for (let attempt = 0; ; attempt++) {
    try { return await client.getAllSubscriptionStatuses(originalId); }
    catch (error) {
      if (!isTransientAppleFailure(error)) throw error;
      logFailure(attempt ? "status_lookup_unavailable" : "status_lookup_retry", error);
      if (attempt) return null;
      await new Promise((resolve) => setTimeout(resolve, process.env.NODE_ENV === "test" ? 0 : 300));
    }
  }
}

function eligibleProduct(transaction) {
  return PRODUCTS.has(transaction.productId) && transaction.type === "Auto-Renewable Subscription"
    && !transaction.revocationDate && !transaction.isUpgraded;
}

export async function authorizeSubscription(req, res) {
  const proof = req.body?.subscriptionTransaction;
  if (proof === undefined) return null;
  if (typeof proof !== "string" || !proof || proof.length > 32_768 || !req.appAttestKeyId) {
    return res.status(401).json({ error: "Subscription verification requires a verified device and signed transaction.", detail: "invalid_subscription" });
  }
  let configuredServices;
  try { configuredServices = services(); }
  catch (error) {
    logFailure("configuration", error);
    return res.status(503).json({ error: "Subscription verification is temporarily unavailable.", detail: "subscription_unavailable" }); }
  let { verifier, client } = configuredServices;
  let transaction;
  try {
    try { transaction = await verifier.verifyAndDecodeTransaction(proof); }
    catch (error) {
      if (error?.status !== VerificationStatus.INVALID_ENVIRONMENT || !configuredServices.sandbox) throw error;
      ({ verifier, client } = configuredServices.sandbox);
      transaction = await verifier.verifyAndDecodeTransaction(proof);
    }
  } catch (error) {
    if (error?.status === VerificationStatus.RETRYABLE_VERIFICATION_FAILURE) {
      logFailure("verification", error);
      return res.status(503).json({ error: "Subscription verification is temporarily unavailable.", detail: "subscription_unavailable" });
    }
    return res.status(401).json({ error: "Could not verify subscription.", detail: "invalid_subscription" });
  }
  if (!transaction.originalTransactionId || !eligibleProduct(transaction)) {
    return res.status(403).json({ error: "This subscription is no longer active. Restore purchases or choose a plan.", detail: "subscription_inactive" });
  }
  const originalId = transaction.originalTransactionId;
  // Sandbox and production purchases are cached and rate limited separately.
  const cacheKey = `${transaction.environment || "unknown"}:${originalId}`;
  const cached = cache.get(cacheKey);
  let expiresAt = cached?.expiresAt;
  if (!cached || cached.checkedUntil <= Date.now() || expiresAt <= Date.now()) {
    try {
      // Re-check current Apple status; a previously signed transaction may have been refunded.
      const status = await lookupStatuses(client, originalId);
      expiresAt = 0;
      // While Apple is down, trust the Apple-signed proof until its own expiry; only a refund
      // made during the outage goes unnoticed, and the outage recheck asks Apple again soon.
      if (!status && transaction.expiresDate > Date.now()) expiresAt = transaction.expiresDate;
      for (const group of status?.data || []) {
        for (const entry of group.lastTransactions || []) {
          if (![1, 4].includes(entry.status) || !entry.signedTransactionInfo) continue;
          const current = await verifier.verifyAndDecodeTransaction(entry.signedTransactionInfo);
          if (current.originalTransactionId !== originalId || !eligibleProduct(current)) continue;
          let currentExpiry = current.expiresDate;
          if (entry.status === 4 && entry.signedRenewalInfo) {
            const renewal = await verifier.verifyAndDecodeRenewalInfo(entry.signedRenewalInfo);
            currentExpiry = renewal.originalTransactionId === originalId ? renewal.gracePeriodExpiresDate : 0;
          }
          if (Number.isFinite(currentExpiry) && currentExpiry > Date.now()) {
            expiresAt = Math.max(expiresAt, currentExpiry);
          }
        }
      }
      if (!status && !expiresAt) throw new Error("Apple unavailable and signed transaction expired");
      if (!expiresAt) return res.status(403).json({ error: "This subscription is no longer active.", detail: "subscription_inactive" });
      // All devices presenting one purchase share this entry and its abuse allowance.
      if (cache.size >= 1000) cache.delete(cache.keys().next().value);
      const recheckMs = status ? STATUS_RECHECK_MS : OUTAGE_RECHECK_MS;
      cache.set(cacheKey, { expiresAt, checkedUntil: Math.min(Date.now() + recheckMs, expiresAt) });
    } catch (error) {
      logFailure("status_lookup", error);
      return res.status(503).json({ error: "Subscription verification is temporarily unavailable.", detail: "subscription_unavailable" });
    }
  }
  req.subscription = { originalTransactionId: originalId, environment: transaction.environment || "unknown", expiresAt };
  return null;
}

export function resetSubscriptionForTesting() { cache.clear(); configured = undefined; }
