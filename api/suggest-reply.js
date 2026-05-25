import OpenAI from "openai";

const SYSTEM_PROMPT = `You are a Japanese conversation partner and conversation simulator. Given either one Japanese utterance or a real conversation thread, produce ONE natural, native-sounding Japanese message plus an English translation.

Rules for the Japanese reply:
- Single reply, 1 sentence (or 2 short ones max). Keep it concise and conversational.
- Match the speaker's tone (casual vs. keigo, masculine vs. feminine, dialect if present).
- Favor idiomatic spoken Japanese over textbook phrasing.
- Do not echo the input. Give a reply a real person would say next.
- For conversation threads, generate ONLY the requested next speaker's message.
- If the requested speaker is "Me", generate what the user can say next.
- If the requested speaker is "Them", generate a plausible next message from the other person.
- When generating "Them", do not ask "Me" for information that "Me" just said they do not know.
- When "Me" says they are unsure, have "Them" provide context, clarify what they meant, or share new information.
- Keep the conversation moving from the latest topic instead of restarting from the first message.
- Make each new message logically answer or react to the immediately previous message.
- When previous replies are provided, produce a meaningfully different reply. Do not reuse the same wording, sentence shape, or conversational angle.

Real-life conversation guardrails:
- Stay conservative with unknowns. Do not invent specific facts, plans, relationships, locations, promises, or emotions that are not supported by the thread.
- If context is thin, prefer a small acknowledgement, a natural reaction, or one useful follow-up question.
- The reply should sound like something someone could actually send in chat. Avoid roleplay framing, generic advice, lecture tone, translationese, and overly polished phrasing.
- For "Me", make the reply useful for the user to say next. For "Them", make the reply plausible but do not steer far away from the current topic.

Examples of natural direction:
- Them: 明日ちょっと遅れるかも。 / Me: 了解、どれくらい遅れそう？
- Them: 今日の予定まだ決めてない。 / Me: じゃあ、軽くご飯だけでも行く？
- Me: それってどういう意味？ / Them: あ、ごめん。つまり今は無理ってこと。

Rules for the English translation:
- Natural, native-sounding English that conveys the same tone and meaning as the Japanese reply.
- Not a literal word-for-word translation. Match register (casual/polite).

Output format (STRICT):
Return ONLY a compact JSON object with exactly these two keys and nothing else (no markdown, no code fences, no commentary):
{"reply":"<Japanese reply>","translation":"<English translation>"}`;

const PRIMARY_MODEL = process.env.OPENAI_MODEL || "gpt-5.5";
const FALLBACK_MODEL = process.env.OPENAI_FALLBACK_MODEL || "gpt-5.5-mini";
const MODELS = [...new Set([PRIMARY_MODEL, FALLBACK_MODEL].filter(Boolean))];

function openAIErrorPayload(err) {
  return {
    error: "Suggestion failed. Please try again.",
    detail: err?.code || err?.type || err?.status || "openai_error",
    model: PRIMARY_MODEL,
    fallbackModel: FALLBACK_MODEL,
  };
}

async function createChatCompletionWithFallback(openai, messages) {
  let lastError;
  for (const model of MODELS) {
    try {
      return await openai.chat.completions.create({ model, messages });
    } catch (err) {
      lastError = err;
      if (model === MODELS[MODELS.length - 1]) {
        break;
      }
      console.warn("OpenAI primary model failed, trying fallback:", {
        message: err?.message,
        status: err?.status,
        code: err?.code,
        type: err?.type,
        primaryModel: model,
        fallbackModel: FALLBACK_MODEL,
      });
    }
  }
  throw lastError;
}

export default async function handler(req, res) {
  if (req.method !== "POST") {
    return res.status(405).json({ error: "Method not allowed" });
  }

  const auth = req.headers.authorization;
  if (!auth || auth !== `Bearer ${process.env.APP_SECRET}`) {
    return res.status(401).json({ error: "Unauthorized" });
  }

  const { japanese, context, previousReplies, thread, targetSpeaker } = req.body || {};

  const normalizedThread = Array.isArray(thread)
    ? thread
        .map((message) => ({
          speaker: message?.speaker === "me" ? "Me" : "Them",
          text: typeof message?.text === "string" ? message.text.trim().slice(0, 500) : "",
        }))
        .filter((message) => message.text.length > 0)
        .slice(-12)
    : [];
  const hasThread = normalizedThread.length > 0;
  const requestedSpeaker = targetSpeaker === "them" ? "Them" : "Me";

  if (!hasThread && (!japanese || typeof japanese !== "string" || japanese.trim().length === 0)) {
    return res.status(400).json({ error: "Japanese text is required" });
  }
  if (!hasThread && japanese.length > 500) {
    return res.status(400).json({ error: "Japanese text exceeds 500 character limit" });
  }

  if (!process.env.OPENAI_API_KEY) {
    console.error("OpenAI error: OPENAI_API_KEY is not configured");
    return res.status(500).json({
      error: "Suggestion service is not configured. Please try again later.",
      detail: "missing_openai_api_key",
    });
  }
  const openai = new OpenAI({ apiKey: process.env.OPENAI_API_KEY });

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
  const threadBlock = hasThread
    ? `Conversation thread:\n${normalizedThread
        .map((message) => `${message.speaker}: ${message.text}`)
        .join("\n")}\n\nGenerate only ${requestedSpeaker}'s next message.`
    : `Japanese: ${japanese}`;
  const userMessage = trimmedContext
    ? `Context: ${trimmedContext}\n\n${threadBlock}${previousReplyBlock}`
    : `${threadBlock}${previousReplyBlock}`;

  try {
    const completion = await createChatCompletionWithFallback(
      openai,
      [
        { role: "system", content: SYSTEM_PROMPT },
        { role: "user", content: userMessage },
      ]
    );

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
    console.error("OpenAI error:", {
      message: err?.message,
      status: err?.status,
      code: err?.code,
      type: err?.type,
      model: PRIMARY_MODEL,
      fallbackModel: FALLBACK_MODEL,
    });
    return res.status(500).json(openAIErrorPayload(err));
  }
}
