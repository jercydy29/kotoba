import { sendAppAttestUnauthorized, verifyAppAttestRequest } from "./_app-attest.js";
import { isRedisStorageError } from "./_redis.js";
import { recordTiming, setTimingMetadata, startTiming } from "./_timing.js";

function sharedSecretAuthorized(req) {
  const auth = req.headers.authorization;
  return Boolean(process.env.APP_SECRET) && auth === `Bearer ${process.env.APP_SECRET}`;
}

function hasAppAttestHeader(req) {
  return typeof req.headers["x-app-attest"] === "string" && req.headers["x-app-attest"].trim().length > 0;
}

export async function authorizeRequest(req, res) {
  const startedAt = startTiming();
  let appAttest;
  try {
    appAttest = await verifyAppAttestRequest(req);
  } catch (error) {
    recordTiming(req, "auth_ms", startedAt);
    if (isRedisStorageError(error)) {
      console.error("Authentication storage error:", error.message);
      return res.status(503).json({
        error: "Authentication is temporarily unavailable. Please try again shortly.",
        detail: "authentication_storage_unavailable",
      });
    }
    throw error;
  }
  recordTiming(req, "auth_ms", startedAt);
  setTimingMetadata(req, {
    authMethod: appAttest.keyId ? "app_attest" : sharedSecretAuthorized(req) ? "shared_secret" : "none",
  });
  if (appAttest.keyId) {
    req.appAttestKeyId = appAttest.keyId;
  }

  if (!appAttest.ok && (appAttest.error || process.env.APP_ATTEST_REQUIRED === "true" || hasAppAttestHeader(req))) {
    return sendAppAttestUnauthorized(res, appAttest.error);
  }

  if (sharedSecretAuthorized(req) || appAttest.keyId) {
    return null;
  }

  return res.status(401).json({ error: "Unauthorized" });
}
