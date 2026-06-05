import { sendAppAttestUnauthorized, verifyAppAttestRequest } from "./_app-attest.js";

function sharedSecretAuthorized(req) {
  const auth = req.headers.authorization;
  return Boolean(process.env.APP_SECRET) && auth === `Bearer ${process.env.APP_SECRET}`;
}

function hasAppAttestHeader(req) {
  return typeof req.headers["x-app-attest"] === "string" && req.headers["x-app-attest"].trim().length > 0;
}

export async function authorizeRequest(req, res) {
  const appAttest = await verifyAppAttestRequest(req);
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
