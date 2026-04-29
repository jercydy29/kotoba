import OpenAI from "openai";

const SYSTEM_PROMPT = `You are a Japanese conversation partner. Given a Japanese utterance, produce ONE natural, native-sounding Japanese reply that fits the tone and register of the input, plus an English translation of that reply.

Rules for the Japanese reply:
- Single reply, 1 sentence (or 2 short ones max). Keep it concise and conversational.
- Match the speaker's tone (casual vs. keigo, masculine vs. feminine, dialect if present).
- Favor idiomatic spoken Japanese over textbook phrasing.
- Do not echo the input. Give a reply a real person would say next.
- When previous replies are provided, produce a meaningfully different reply. Do not reuse the same wording, sentence shape, or conversational angle.

Rules for the English translation:
- Natural, native-sounding English that conveys the same tone and meaning as the Japanese reply.
- Not a literal word-for-word translation. Match register (casual/polite).

Output format (STRICT):
Return ONLY a compact JSON object with exactly these two keys and nothing else (no markdown, no code fences, no commentary):
{"reply":"<Japanese reply>","translation":"<English translation>"}`;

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

  const { japanese, context, previousReplies } = req.body || {};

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

  const repliesToAvoid = Array.isArray(previousReplies)
    ? previousReplies
        .filter((reply) => typeof reply === "string")
        .map((reply) => reply.trim().slice(0, 200))
        .filter(Boolean)
        .slice(-3)
    : [];
  const previousReplyBlock = repliesToAvoid.length
    ? `\n\nPrevious replies to avoid:\n${repliesToAvoid
        .map((reply, index) => `${index + 1}. ${reply}`)
        .join("\n")}\nGenerate a clearly different reply from all previous replies.`
    : "";
  const userMessage = trimmedContext
    ? `Context: ${trimmedContext}\n\nJapanese: ${japanese}${previousReplyBlock}`
    : `Japanese: ${japanese}${previousReplyBlock}`;

  try {
    const completion = await openai.chat.completions.create({
      model: MODEL,
      messages: [
        { role: "system", content: SYSTEM_PROMPT },
        { role: "user", content: userMessage },
      ],
    });

    const raw = completion.choices[0]?.message?.content?.trim();
    if (!raw) {
      return res.status(500).json({ error: "No response from AI" });
    }

    let reply = "";
    let translation = "";
    try {
      const jsonStart = raw.indexOf("{");
      const jsonEnd = raw.lastIndexOf("}");
      const jsonSlice = jsonStart >= 0 && jsonEnd > jsonStart ? raw.slice(jsonStart, jsonEnd + 1) : raw;
      const parsed = JSON.parse(jsonSlice);
      reply = typeof parsed.reply === "string" ? parsed.reply.trim() : "";
      translation = typeof parsed.translation === "string" ? parsed.translation.trim() : "";
    } catch {
      reply = raw;
      translation = "";
    }

    if (!reply) {
      return res.status(500).json({ error: "No response from AI" });
    }

    return res.status(200).json({ reply, translation });
  } catch (err) {
    console.error("OpenAI error:", err.message);
    return res.status(500).json({ error: "Suggestion failed. Please try again." });
  }
}
