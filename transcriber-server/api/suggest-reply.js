import { authorizeSubscription } from "./_subscription.js";
import { bindRequestCancellation } from "./_request-lifecycle.js";
import {
  AI_MODEL,
  AI_PROVIDER,
  MISSING_AI_KEY_DETAIL,
  chatCompletionOptions,
  createAIClient,
  isAIConfigured,
} from "./_ai.js";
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
- When the custom context describes a mood between the speakers (an argument, tension, heat, flirting, excitement), both speakers carry that mood, including "Me". Do not have "Me" apologize, calm things down, or give in unless the thread is already moving that way.
- Heated replies can sound like a real fight: swearing, insults, sarcasm, and angry exaggerations people say mid-argument are fine. Do not use slurs against groups of people.
- "Easy Japanese" means beginner-friendly common vocabulary, short sentences, simple grammar, and avoiding rare kanji, idioms, slang, or advanced phrasing unless the meaning requires them.

Real-life conversation guardrails:
- Stay conservative with unknowns. Do not invent specific facts, plans, relationships, locations, promises, or emotions that are not supported by the thread or the custom context.
- If context is thin, prefer a small acknowledgement, a natural reaction, or one useful follow-up question.
- The reply should sound like something someone could actually send in chat. Avoid roleplay framing, generic advice, lecture tone, translationese, and overly polished phrasing.
- For "Me", make the reply useful for the user to say next. For "Them", make the reply plausible but do not steer far away from the current topic.

Examples of natural direction:
- Them: 明日ちょっと遅れるかも。 / Me: 了解、どれくらい遅れそう？
- Them: 今日の予定まだ決めてない。 / Me: じゃあ、軽くご飯だけでも行く？
- Me: それってどういう意味？ / Them: あ、ごめん。つまり今は無理ってこと。

Ending the conversation:
- A practice conversation is short and stays on its first topic. Never open a new topic to keep it going.
- Once the point of the conversation is settled (a plan is agreed, a question is answered, thanks are accepted), the next message should wrap up naturally, such as confirming, saying see you, or a short goodbye.
- An argument does not have to end in making up. It can end unresolved, such as one person cutting the conversation off.
- Set "done" to true when your message closes the conversation and nothing natural is left to say. Otherwise set it to false.
- When the request says this is the last message, close the conversation naturally and set "done" to true.

Rules for the English translation:
- Natural, native-sounding English that conveys the same tone and meaning as the Japanese reply.
- Not a literal word-for-word translation. Match register (casual/polite).

Output:
Respond with ONLY one compact valid JSON object. No markdown, code fences, or commentary.

The JSON object must use exactly these keys:
{"reply":"<Japanese reply>","translation":"<natural English translation>","done":false}`;

// A practice thread ends by the model's judgment, or at this many messages at the latest.
export const MAX_THREAD_MESSAGES = 10;

function aiErrorPayload(err) {
  return {
    error: "Suggestion failed. Please try again.",
    detail: err?.code || err?.type || err?.status || "ai_error",
    provider: AI_PROVIDER,
    model: AI_MODEL,
  };
}

async function handleSuggestion(req, res) {
  if (req.method !== "POST") {
    return res.status(405).json({ error: "Method not allowed" });
  }

  const authResponse = await authorizeRequest(req, res);
  if (authResponse) return authResponse;

  const { japanese, tone, context, customContext, previousReplies, thread, targetSpeaker } = req.body || {};

  const normalizedThread = Array.isArray(thread)
    ? thread
        .map((message) => ({
          speaker: message?.speaker === "me" ? "Me" : "Them",
          text: typeof message?.text === "string" ? message.text.trim().slice(0, 500) : "",
        }))
        .filter((message) => message.text.length > 0)
        .slice(-MAX_THREAD_MESSAGES)
    : [];
  const isLastMessage = normalizedThread.length >= MAX_THREAD_MESSAGES - 1;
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
  if (!isAIConfigured()) {
    console.error("AI provider error: API key is not configured", { provider: AI_PROVIDER });
    return res.status(500).json({
      error: "Suggestion service is not configured. Please try again later.",
      detail: MISSING_AI_KEY_DETAIL,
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
  const openai = createAIClient();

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
        .join("\n")}\n\nGenerate only ${requestedSpeaker}'s next message.${isLastMessage ? " This is the last message: close the conversation naturally." : ""}`
    : `Japanese: ${japanese}`;
  const guidanceBlock = [
    trimmedTone ? `Tone: ${trimmedTone}` : "",
    trimmedContext ? `Context: ${trimmedContext}` : "",
  ].filter(Boolean).join("\n");
  const userMessage = guidanceBlock
    ? `${guidanceBlock}\n\n${threadBlock}${previousReplyBlock}`
    : `${threadBlock}${previousReplyBlock}`;

  try {
    const completion = await openai.chat.completions.create(chatCompletionOptions({
      messages: [
        { role: "system", content: SYSTEM_PROMPT },
        { role: "user", content: userMessage },
      ],
    }), { signal: req.apiAbortSignal });

    const raw = completion.choices[0]?.message?.content?.trim();
    if (!raw) {
      return res.status(502).json({ error: "Suggestion response was malformed. Please try again." });
    }

    let reply = "";
    let translation = "";
    let done = false;
    try {
      const jsonStart = raw.indexOf("{");
      const jsonEnd = raw.lastIndexOf("}");
      const jsonSlice = jsonStart >= 0 && jsonEnd > jsonStart ? raw.slice(jsonStart, jsonEnd + 1) : raw;
      const parsed = JSON.parse(jsonSlice);
      reply = typeof parsed.reply === "string" ? parsed.reply.trim() : "";
      translation = typeof parsed.translation === "string" ? parsed.translation.trim() : "";
      done = parsed.done === true;
    } catch {
      return res.status(502).json({ error: "Suggestion response was malformed. Please try again." });
    }

    if (!reply || !translation) {
      return res.status(502).json({ error: "Suggestion response was malformed. Please try again." });
    }

    return res.status(200).json({ reply, translation, done: hasThread && (done || isLastMessage) });
  } catch (err) {
    if (req.apiAbortSignal?.aborted) return;
    console.error("AI provider error:", {
      status: err?.status,
      code: err?.code,
      type: err?.type,
      provider: AI_PROVIDER,
      model: AI_MODEL,
    });
    return res.status(500).json(aiErrorPayload(err));
  }
}

export default async function handler(req, res) {
  const disposeCancellation = bindRequestCancellation(req, res);
  try { return await handleSuggestion(req, res); }
  finally { disposeCancellation(); }
}
