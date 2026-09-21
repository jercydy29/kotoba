import { authorizeSubscription } from "./_subscription.js";
import { bindRequestCancellation } from "./_request-lifecycle.js";
import {
  completionOptionsForProvider,
  createOpenAIClient,
  isAIProviderConfigured,
  missingAIProviderKeyDetail,
  modelForProvider,
  resolveAIProvider,
} from "./_openai.js";
import { authorizeRequest } from "./_auth.js";
import { checkRateLimit, sendRateLimitHeaders } from "./_rate-limit.js";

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
- Treat the explicit tone and custom context as additive guidance. Tone controls formality, dialect, slang, and register. Context supplies background such as the setting or relationship. If context implies a conflicting style, the explicit tone wins.
- "Easy Japanese" means beginner-friendly common vocabulary, short sentences, simple grammar, and avoiding rare kanji, idioms, slang, or advanced phrasing unless the meaning requires them.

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

Output:
Respond with ONLY one compact valid JSON object. No markdown, code fences, or commentary.

The JSON object must use exactly these keys:
{"reply":"<Japanese reply>","translation":"<natural English translation>"}`;

const DEFAULT_OPENAI_MODEL = "gpt-5.4-mini";

function resolveModel(provider) {
  return modelForProvider(provider, "standard", {
    standard: DEFAULT_OPENAI_MODEL,
    mini: DEFAULT_OPENAI_MODEL,
  });
}

const REPLY_SCHEMA = {
  type: "object",
  properties: {
    reply: { type: "string" },
    translation: { type: "string" },
  },
  required: ["reply", "translation"],
  additionalProperties: false,
};

function openAIErrorPayload(err, provider, model) {
  return {
    error: "Suggestion failed. Please try again.",
    detail: err?.code || err?.type || err?.status || "openai_error",
    provider,
    model,
  };
}

async function handleSuggestion(req, res) {
  if (req.method !== "POST") {
    return res.status(405).json({ error: "Method not allowed" });
  }

  const authResponse = await authorizeRequest(req, res);
  if (authResponse) return authResponse;

  const { japanese, tone, context, customContext, previousReplies, thread, targetSpeaker } = req.body || {};
  const provider = resolveAIProvider();
  const model = resolveModel(provider);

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

  const trimmedTone = (typeof tone === "string" ? tone : "").trim();
  if (trimmedTone.length > 100) {
    return res.status(400).json({ error: "Tone exceeds 100 character limit" });
  }
  const rawContext = typeof customContext === "string" ? customContext : context;
  const trimmedContext = (typeof rawContext === "string" ? rawContext : "").trim();
  if (trimmedContext.length > 500) {
    return res.status(400).json({ error: "Context exceeds 500 character limit" });
  }
  if (!isAIProviderConfigured(provider)) {
    console.error("AI provider error: API key is not configured", { provider });
    return res.status(500).json({
      error: "Suggestion service is not configured. Please try again later.",
      detail: missingAIProviderKeyDetail(provider),
    });
  }
  const subscriptionResponse = await authorizeSubscription(req, res);
  if (subscriptionResponse) return subscriptionResponse;
  const rateLimit = await checkRateLimit(req, "suggest-reply");
  sendRateLimitHeaders(res, rateLimit);
  if (rateLimit.unavailable) {
    return res.status(503).json({
      error: "Usage limits are temporarily unavailable. Please try again shortly.",
      detail: "rate_limit_unavailable",
    });
  }
  if (!rateLimit.allowed) {
    return res.status(429).json({
      error: req.subscription ? "Too many requests. Please try again shortly." : "Daily suggestion limit reached. Please try again tomorrow.",
      detail: "rate_limited",
      limit: rateLimit.limit,
      resetSeconds: rateLimit.resetSeconds,
    });
  }
  const openai = createOpenAIClient(provider);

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
  const guidanceBlock = [
    trimmedTone ? `Tone: ${trimmedTone}` : "",
    trimmedContext ? `Context: ${trimmedContext}` : "",
  ].filter(Boolean).join("\n");
  const userMessage = guidanceBlock
    ? `${guidanceBlock}\n\n${threadBlock}${previousReplyBlock}`
    : `${threadBlock}${previousReplyBlock}`;

  try {
    const completion = await openai.chat.completions.create(completionOptionsForProvider(provider, {
      model,
      reasoning_effort: "low",
      messages: [
        { role: "system", content: SYSTEM_PROMPT },
        { role: "user", content: userMessage },
      ],
      response_format: {
        type: "json_schema",
        json_schema: { name: "reply", strict: true, schema: REPLY_SCHEMA },
      },
    }), { signal: req.apiAbortSignal });

    const raw = completion.choices[0]?.message?.content?.trim();
    if (!raw) {
      return res.status(502).json({ error: "Suggestion response was malformed. Please try again." });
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
      return res.status(502).json({ error: "Suggestion response was malformed. Please try again." });
    }

    if (!reply || !translation) {
      return res.status(502).json({ error: "Suggestion response was malformed. Please try again." });
    }

    return res.status(200).json({ reply, translation });
  } catch (err) {
    if (req.apiAbortSignal?.aborted) return;
    console.error("OpenAI error:", {
      message: err?.message,
      status: err?.status,
      code: err?.code,
      type: err?.type,
      provider,
      model,
    });
    return res.status(500).json(openAIErrorPayload(err, provider, model));
  }
}

export default async function handler(req, res) {
  const disposeCancellation = bindRequestCancellation(req, res);
  try { return await handleSuggestion(req, res); }
  finally { disposeCancellation(); }
}
