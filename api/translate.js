import { createOpenAIClient } from "./_openai.js";
import { authorizeRequest } from "./_auth.js";
import { checkRateLimit, sendRateLimitHeaders } from "./_rate-limit.js";

// ---------------------------------------------------------------------------
// Furigana tokenization (deterministic MeCab/IPADIC via kuromoji)
// ---------------------------------------------------------------------------
// Replaces the app's on-device tokenizer for the translation output. Everything
// kuromoji-related is loaded lazily and fully guarded: if the module or its
// dictionary can't be loaded in this runtime, furigana is silently skipped and
// translation still works. Module load must NEVER throw — an earlier version
// resolved the dict path at import time and crashed the whole function (500).

// Kanji ranges: CJK Unified, Extension A, Compatibility Ideographs.
const KANJI_RE = /[㐀-䶿一-鿿豈-﫿]/;

let tokenizerPromise = null;
async function getTokenizer() {
  if (!tokenizerPromise) {
    tokenizerPromise = (async () => {
      const [{ default: kuromoji }, path, fs, { createRequire }] = await Promise.all([
        import("kuromoji"),
        import("path"),
        import("fs"),
        import("module"),
      ]);
      const require = createRequire(import.meta.url);

      // The bundle layout on Vercel differs from local node_modules, so try a
      // few likely dictionary locations and use the first that actually exists.
      const candidates = [];
      try {
        candidates.push(path.join(path.dirname(require.resolve("kuromoji/package.json")), "dict"));
      } catch {
        // require.resolve can fail under bundling; fall through to other candidates.
      }
      candidates.push(path.join(process.cwd(), "node_modules/kuromoji/dict"));

      const dicPath = candidates.find((candidate) => {
        try {
          return fs.existsSync(candidate);
        } catch {
          return false;
        }
      });
      if (!dicPath) {
        throw new Error("kuromoji dict not found; tried: " + candidates.join(", "));
      }

      return await new Promise((resolve, reject) => {
        kuromoji.builder({ dicPath }).build((err, tokenizer) => {
          if (err) reject(err);
          else resolve(tokenizer);
        });
      });
    })().catch((err) => {
      // Cache the failure so we don't rebuild-thrash; furigana stays disabled
      // on this instance and translation continues normally.
      console.error("kuromoji init failed:", err?.message);
      return null;
    });
  }
  return tokenizerPromise;
}

function katakanaToHiragana(text) {
  let out = "";
  for (const ch of text) {
    const code = ch.codePointAt(0);
    // Katakana block 0x30A1..0x30F6 maps to hiragana by subtracting 0x60.
    out += code >= 0x30a1 && code <= 0x30f6 ? String.fromCodePoint(code - 0x60) : ch;
  }
  return out;
}

// Returns [{s: surface, r: hiragana|null}] — reading only on kanji-bearing tokens.
// The app peels okurigana off each kanji at render time.
async function buildFurigana(japanese) {
  if (!japanese) return [];
  const tokenizer = await getTokenizer();
  if (!tokenizer) return [];
  return tokenizer.tokenize(japanese).map((token) => {
    const surface = token.surface_form;
    let reading = null;
    if (KANJI_RE.test(surface)) {
      const kana = token.reading;
      if (kana && kana !== "*") reading = katakanaToHiragana(kana);
    }
    return { s: surface, r: reading };
  });
}

const DEFAULT_PROMPT = `You are an English-to-Japanese translation assistant. For ANY text the user provides, always respond with ONLY a compact valid JSON object and no markdown, code fences, or commentary.

The JSON object must use exactly these keys:
{"correctedEnglish":"<natural corrected English>","japanese":"<natural Japanese translation>","reading":"<romaji reading with word breaks and long vowels marked>","vocabulary":[]}

Field rules:
- correctedEnglish: Rewrite the input as natural, native-sounding English. Fix grammar, vocabulary, and phrasing. Keep the original meaning. If context is provided, strongly adapt the tone, formality, register, and word choice to match that context (e.g. "Interview" → polished professional English, "Gen Z" → trendy casual slang, "With friend" → relaxed conversational English). Do NOT imitate regional dialects or fake accents in English — keep dialect contexts (e.g. "Osaka dialect") as standard casual English; dialect only affects the Japanese. If the input is already correct English and no context is given, repeat it as-is.
- japanese: Translate correctedEnglish into natural Japanese. If context is provided, strongly adapt the tone, formality, dialect, and word choice to match that context (e.g. "Interview" → use formal/polite keigo, "Gen Z" → use trendy slang, "Osaka dialect" → use Kansai-ben, "With friend" → use casual tamego). For every context/tone, prefer the most common natural expression a native speaker would actually choose in that situation, not the most exaggerated marker of the style. Avoid forcing rare slang, dialect, keigo, or overly literal wording just to prove the selected context.
- reading: Romaji with word breaks and long vowels marked (ō, ū, etc.).
- vocabulary: Use [] unless vocabulary is explicitly requested.

Rules:
- If the input is in another language, translate it to natural English first, then to Japanese.
- Keep responses concise. No explanations or commentary unless the meaning is ambiguous.
- Treat English vocatives and filler slang such as "bro", "broski", "dude", "man", "girl", "buddy", and "yo" as tone markers, not literal nouns.
- Do not translate casual address terms literally into kinship/family words like 兄弟, 兄, 弟, 姉妹, お兄ちゃん, or お姉ちゃん unless the speaker is actually referring to family.
- When a vocative sounds unnatural in Japanese, omit it or express the same vibe through casual sentence endings and phrasing instead of forcing a literal word.
- Favor short, idiomatic spoken Japanese over word-for-word correspondence.
- For Gen Z/slang contexts, use widely heard casual expressions first. For apologies like "I'm really sorry", prefer "マジでごめん。" over less common/marked choices like "ガチでごめん。"; use "ガチで" only where it is the more natural common collocation.

Examples:
- "What are you doing, bro?" → "何してるの？" or "何してんの？" depending on tone, not "何してるの、兄弟？"
- "Come on, man." → "いや、マジで。" or "ちょっと待ってよ。" depending on context, not "おい、男よ。"
- "Yo dude, that's crazy." → "え、やば。" or "それやばいって。" depending on context, not "よう、兄弟、それは狂ってる。"`;

const VOCABULARY_PROMPT = `

Vocabulary IS requested for this response. Do NOT leave the vocabulary array empty. List every key content word a learner should know from the Japanese translation. Each item uses exactly these keys:
{"word":"<Japanese dictionary/display form>","reading":"<kana reading>","meaning":"<English meaning>"}

Exclude standalone particles (は, が, を, に, で, へ, と, も, か, の, よ, ね, な), copulas (です, だ, である), auxiliary verbs (ます, ません, ました, ない, た, ている), conjunctions (そして, でも, けど), and other common grammar words. Focus only on nouns, verbs (dictionary form), i-adjectives, na-adjectives, adverbs, and complete expressions that carry meaning.

Each vocabulary item must be independently lookupable with the intended meaning. Keep fixed expressions and semantically dependent noun + verb combinations together, restoring an omitted particle in the dictionary form when needed. Do not also output the component noun or verb separately when the complete expression is the useful vocabulary item.

Example: for 汗かく, output {"word":"汗をかく","reading":"あせをかく","meaning":"to sweat"}, not separate entries for 汗 and かく.`;

const TRANSLATION_SCHEMA = {
  type: "object",
  properties: {
    correctedEnglish: { type: "string" },
    japanese: { type: "string" },
    reading: { type: "string" },
    vocabulary: {
      type: "array",
      items: {
        type: "object",
        properties: {
          word: { type: "string" },
          reading: { type: "string" },
          meaning: { type: "string" },
        },
        required: ["word", "reading", "meaning"],
        additionalProperties: false,
      },
    },
  },
  required: ["correctedEnglish", "japanese", "reading", "vocabulary"],
  additionalProperties: false,
};

const MODEL = "gpt-5.4";
const MINI_MODEL = "gpt-5.4-mini";

// Allowed model tiers the client may request. Standard is the daily-premium
// model; mini is the cheaper model used for ad-rewarded overflow translations.
// Unknown/missing values fall back to standard. Mini is cheaper, so there is no
// cost incentive for a client to spoof a downgrade.
const MODEL_BY_TIER = {
  standard: MODEL,
  mini: MINI_MODEL,
};

function resolveModel(tier) {
  return MODEL_BY_TIER[tier] || MODEL;
}

function openAIErrorPayload(err, model = MODEL) {
  return {
    error: "Translation failed. Please try again.",
    detail: err?.code || err?.type || err?.status || "openai_error",
    model,
  };
}

function parseTranslationPayload(content, showVocabulary) {
  const trimmed = String(content || "").trim();
  const objectStart = trimmed.indexOf("{");
  const objectEnd = trimmed.lastIndexOf("}");
  if (objectStart < 0 || objectEnd < objectStart) {
    throw new Error("No JSON object found");
  }
  const jsonText = trimmed.slice(objectStart, objectEnd + 1);
  const parsed = JSON.parse(jsonText);

  const vocabulary = Array.isArray(parsed.vocabulary)
    ? parsed.vocabulary
        .map((entry) => ({
          word: typeof entry?.word === "string" ? entry.word.trim() : "",
          reading: typeof entry?.reading === "string" ? entry.reading.trim() : "",
          meaning: typeof entry?.meaning === "string" ? entry.meaning.trim() : "",
        }))
        .filter((entry) => entry.word || entry.reading || entry.meaning)
    : [];

  return {
    correctedEnglish: typeof parsed.correctedEnglish === "string" ? parsed.correctedEnglish.trim() : "",
    japanese: typeof parsed.japanese === "string" ? parsed.japanese.trim() : "",
    reading: typeof parsed.reading === "string" ? parsed.reading.trim() : "",
    vocabulary: showVocabulary ? vocabulary : [],
  };
}

export default async function handler(req, res) {
  // Method check
  if (req.method !== "POST") {
    return res.status(405).json({ error: "Method not allowed" });
  }

  const authResponse = await authorizeRequest(req, res);
  if (authResponse) return authResponse;

  const { text, context, showVocabulary, includeDebug, tier } = req.body || {};

  // Validate text
  if (!text || typeof text !== "string" || text.trim().length === 0) {
    return res.status(400).json({ error: "Text is required" });
  }
  if (text.length > 500) {
    return res.status(400).json({ error: "Text exceeds 500 character limit" });
  }
  const selectedModel = resolveModel(tier);

  if (!process.env.OPENAI_API_KEY) {
    console.error("OpenAI error: OPENAI_API_KEY is not configured");
    return res.status(500).json({
      error: "Translation service is not configured. Please try again later.",
      detail: "missing_openai_api_key",
    });
  }
  const openai = createOpenAIClient();

  // Build prompts
  let systemPrompt = DEFAULT_PROMPT;
  if (showVocabulary) {
    systemPrompt += VOCABULARY_PROMPT;
  }

  const trimmedContext = (typeof context === "string" ? context : "").trim();
  if (trimmedContext.length > 500) {
    return res.status(400).json({ error: "Context exceeds 500 character limit" });
  }
  const rateLimit = await checkRateLimit(req, `translate:${tier === "mini" ? "mini" : "standard"}`);
  sendRateLimitHeaders(res, rateLimit);
  if (rateLimit.unavailable) {
    return res.status(503).json({
      error: "Usage limits are temporarily unavailable. Please try again shortly.",
      detail: "rate_limit_unavailable",
    });
  }
  if (!rateLimit.allowed) {
    return res.status(429).json({
      error: "Daily translation limit reached. Please try again tomorrow.",
      detail: "rate_limited",
      limit: rateLimit.limit,
      resetSeconds: rateLimit.resetSeconds,
    });
  }
  const userMessage = trimmedContext
    ? `Context: ${trimmedContext}\n\nText: ${text}`
    : text;

  try {
    const completion = await openai.chat.completions.create({
      model: selectedModel,
      reasoning_effort: "low",
      messages: [
        { role: "system", content: systemPrompt },
        { role: "user", content: userMessage },
      ],
      response_format: {
        type: "json_schema",
        json_schema: { name: "translation", strict: true, schema: TRANSLATION_SCHEMA },
      },
    });

    const translationContent = completion.choices[0]?.message?.content;
    if (!translationContent) {
      return res.status(500).json({ error: "No response from AI" });
    }

    let translation;
    try {
      translation = parseTranslationPayload(translationContent, Boolean(showVocabulary));
    } catch (parseError) {
      console.error("Translation JSON parse error:", parseError.message);
      return res.status(500).json({ error: "Translation response was malformed. Please try again." });
    }

    // Attach deterministic furigana for the Japanese output. Never fatal — on
    // failure the app falls back to its own tokenizer.
    try {
      translation.furiganaTokens = await buildFurigana(translation.japanese);
    } catch (furiganaError) {
      console.error("Furigana tokenization failed:", furiganaError?.message);
      translation.furiganaTokens = [];
    }

    const payload = { translation: JSON.stringify(translation) };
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
