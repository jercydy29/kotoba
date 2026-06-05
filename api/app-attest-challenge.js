import { createAppAttestChallenge } from "./_app-attest.js";

export default async function handler(req, res) {
  if (req.method !== "POST" && req.method !== "GET") {
    return res.status(405).json({ error: "Method not allowed" });
  }

  try {
    const challenge = await createAppAttestChallenge();
    return res.status(200).json({ challenge });
  } catch (err) {
    console.error("App Attest challenge error:", err?.message);
    return res.status(503).json({
      error: "Could not create verification challenge. Please try again shortly.",
      detail: "app_attest_challenge_unavailable",
    });
  }
}
