import OpenAI from "openai";

const SYSTEM_PROMPT = `You are a Japanese conversation partner. Given a Japanese utterance, produce ONE natural, native-sounding Japanese reply that fits the tone and register of the input.

Rules:
- Output Japanese only. No English, no romaji, no explanations, no quotes, no labels.
- Single reply, 1 sentence (or 2 short ones max). Keep it concise and conversational.
- Match the speaker's tone (casual vs. keigo, masculine vs. feminine, dialect if present).
- Favor idiomatic spoken Japanese over textbook phrasing.
- Do not echo the input. Give a reply a real person would say next.`;

const openai = new OpenAI({ apiKey: process.env.OPENAI_API_KEY });
const MODEL = process.env.OPENAI_MODEL || "gpt-5.4";

export default async function handler(req, res) {
  if (req.method !== "POST") {
    return res.status(405).json({ error: "Method not allowed" });
  }

  const auth = req.headers.authorization;
  if (!auth || auth !== `Bearer ${process.env.APP_SECRET}`) {
    return res.status(401).json({ error: "Unauthorized" });
  }

  const { japanese, context } = req.body || {};

  if (!japanese || typeof japanese !== "string" || japanese.trim().length === 0) {
    return res.status(400).json({ error: "Japanese text is required" });
  }
  if (japanese.length > 500) {
    return res.status(400).json({ error: "Japanese text exceeds 500 character limit" });
  }

  const trimmedContext = (typeof context === "string" ? context : "").trim();
  if (trimmedContext.length > 500) {
    return res.status(400).json({ error: "Context exceeds 500 character limit" });
  }

  const userMessage = trimmedContext
    ? `Context: ${trimmedContext}\n\nJapanese: ${japanese}`
    : japanese;

  try {
    const completion = await openai.chat.completions.create({
      model: MODEL,
      messages: [
        { role: "system", content: SYSTEM_PROMPT },
        { role: "user", content: userMessage },
      ],
    });

    const reply = completion.choices[0]?.message?.content?.trim();
    if (!reply) {
      return res.status(500).json({ error: "No response from AI" });
    }

    return res.status(200).json({ reply });
  } catch (err) {
    console.error("OpenAI error:", err.message);
    return res.status(500).json({ error: "Suggestion failed. Please try again." });
  }
}
