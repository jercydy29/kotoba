import { registerAppAttestKey } from "./_app-attest.js";

export default async function handler(req, res) {
  if (req.method !== "POST") {
    return res.status(405).json({ error: "Method not allowed" });
  }

  try {
    const { keyId, challenge, attestation } = req.body || {};
    const result = await registerAppAttestKey({ keyId, challenge, attestation });
    return res.status(200).json(result);
  } catch (err) {
    console.error("App Attest registration failed:", err?.message);
    return res.status(401).json({ error: "Unauthorized", detail: "invalid_app_attest" });
  }
}
