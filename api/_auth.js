import { sendAppAttestUnauthorized, verifyAppAttestRequest } from "./_app-attest.js";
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
  const appAttest = await verifyAppAttestRequest(req);
  recordTiming(req, "auth_ms", startedAt);
  setTimingMetadata(req, {
    authMethod: appAttest.keyId ? "app_attest" : sharedSecretAuthorized(req) ? "shared_secret" : "none",
  });
  if (appAttest.keyId) {
    req.appAttestKeyId = appAttest.keyId;
  }

  if (!appAttest.ok && (process.env.APP_ATTEST_REQUIRED === "true" || hasAppAttestHeader(req))) {
    return sendAppAttestUnauthorized(res);
  }

  if (sharedSecretAuthorized(req) || appAttest.keyId) {
    return null;
  }

  return res.status(401).json({ error: "Unauthorized" });
}
