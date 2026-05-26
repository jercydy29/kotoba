import OpenAI from "openai";

const DEFAULT_PROMPT = `You are an English-to-Japanese translation assistant. For ANY text the user provides, always respond in this exact format:

✓ Corrected English:
[Rewrite the input as natural, native-sounding English. Fix grammar, vocabulary, and phrasing. Keep the original meaning.]

🇯🇵 Japanese:
[Translate the corrected English into natural Japanese. If context is provided, strongly adapt the tone, formality, dialect, and word choice to match that context (e.g. "Interview" → use formal/polite keigo, "Gen Z" → use trendy slang, "Osaka dialect" → use Kansai-ben, "With friend" → use casual tamego). Prefer expressions native speakers actually use over literal translations.]

📖 How to Read:
[Romaji with word breaks and long vowels marked (ō, ū, etc.)]

Rules:
- Always follow this format, no matter what the input is.
- If the input is already correct English, still include the "Corrected English" section (repeat it as-is).
- If the input is in another language, translate it to natural English first, then to Japanese.
- Keep responses concise. No explanations or commentary unless the meaning is ambiguous.
- Treat English vocatives and filler slang such as "bro", "broski", "dude", "man", "girl", "buddy", and "yo" as tone markers, not literal nouns.
- Do not translate casual address terms literally into kinship/family words like 兄弟, 兄, 弟, 姉妹, お兄ちゃん, or お姉ちゃん unless the speaker is actually referring to family.
- When a vocative sounds unnatural in Japanese, omit it or express the same vibe through casual sentence endings and phrasing instead of forcing a literal word.
- Favor short, idiomatic spoken Japanese over word-for-word correspondence.

Examples:
- "What are you doing, bro?" → "何してるの？" or "何してんの？" depending tone, not "何してるの、兄弟？"
- "Come on, man." → "いや、マジで。" or "ちょっと待ってよ。" depending context, not "おい、男よ。"
- "Yo dude, that's crazy." → "え、やば。" or "それやばいって。" depending context, not "よう、兄弟、それは狂ってる。"`;

const VOCABULARY_PROMPT = `

📝 Vocabulary:
[List the key content words from the Japanese translation that a learner should know. Format each as: word (reading) — English meaning.
Exclude particles (は, が, を, に, で, へ, と, も, か, の, よ, ね, な), copulas (です, だ, である), auxiliary verbs (ます, ません, ました, ない, た, ている), conjunctions (そして, でも, けど), and other common grammar words. Focus only on nouns, verbs (dictionary form), i-adjectives, na-adjectives, and adverbs that carry meaning.]`;

const MODEL = process.env.OPENAI_MODEL || "gpt-5.4-mini";
const ALLOWED_MODELS = new Set(["gpt-5.4-mini", "gpt-5.4", "gpt-5.5"]);

function openAIErrorPayload(err, model = MODEL) {
  return {
    error: "Translation failed. Please try again.",
    detail: err?.code || err?.type || err?.status || "openai_error",
    model,
  };
}

export default async function handler(req, res) {
  // Method check
  if (req.method !== "POST") {
    return res.status(405).json({ error: "Method not allowed" });
  }

  // Auth check
  const auth = req.headers.authorization;
  if (!auth || auth !== `Bearer ${process.env.APP_SECRET}`) {
    return res.status(401).json({ error: "Unauthorized" });
  }

  const { text, context, showVocabulary, model, includeDebug } = req.body || {};

  // Validate text
  if (!text || typeof text !== "string" || text.trim().length === 0) {
    return res.status(400).json({ error: "Text is required" });
  }
  if (text.length > 500) {
    return res.status(400).json({ error: "Text exceeds 500 character limit" });
  }
  const requestedModel = typeof model === "string" ? model.trim() : "";
  if (requestedModel && !ALLOWED_MODELS.has(requestedModel)) {
    return res.status(400).json({ error: "Unsupported translation model" });
  }
  const selectedModel = requestedModel || MODEL;

  if (!process.env.OPENAI_API_KEY) {
    console.error("OpenAI error: OPENAI_API_KEY is not configured");
    return res.status(500).json({
      error: "Translation service is not configured. Please try again later.",
      detail: "missing_openai_api_key",
    });
  }
  const openai = new OpenAI({ apiKey: process.env.OPENAI_API_KEY });

  // Build prompts
  let systemPrompt = DEFAULT_PROMPT;
  if (showVocabulary) {
    systemPrompt += VOCABULARY_PROMPT;
  }

  const trimmedContext = (typeof context === "string" ? context : "").trim();
  if (trimmedContext.length > 500) {
    return res.status(400).json({ error: "Context exceeds 500 character limit" });
  }
  const userMessage = trimmedContext
    ? `Context: ${trimmedContext}\n\nText: ${text}`
    : text;

  try {
    const completion = await openai.chat.completions.create({
      model: selectedModel,
      messages: [
        { role: "system", content: systemPrompt },
        { role: "user", content: userMessage },
      ],
    });

    const translation = completion.choices[0]?.message?.content;
    if (!translation) {
      return res.status(500).json({ error: "No response from AI" });
    }

    const payload = { translation };
    if (includeDebug === true) {
      payload.debug = { model: selectedModel };
    }
    return res.status(200).json(payload);
  } catch (err) {
    console.error("OpenAI error:", {
      message: err?.message,
      status: err?.status,
      code: err?.code,
      type: err?.type,
      model: selectedModel,
    });
    return res.status(500).json(openAIErrorPayload(err, selectedModel));
  }
}
