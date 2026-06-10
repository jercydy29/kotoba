import {
  beginRequestTiming,
  finishRequestTiming,
  recordTiming,
  setTimingMetadata,
  startTiming,
} from "./_timing.js";
import { waitUntil } from "@vercel/functions";
import { createOpenAIClient } from "./_openai.js";
import { authorizeRequest } from "./_auth.js";
import { checkRateLimit, sendRateLimitHeaders } from "./_rate-limit.js";

// ---------------------------------------------------------------------------
// Furigana tokenization (Sudachi/SudachiDict via WASM)
// ---------------------------------------------------------------------------
// Replaces the app's on-device tokenizer for the translation output. Everything
// Sudachi-related is loaded lazily and fully guarded: if the module can't be
// loaded in this runtime, furigana is silently skipped and translation still
// works. Module load must NEVER throw — an earlier version resolved analyzer
// assets at import time and crashed the whole function (500).

// Kanji ranges: CJK Unified, Extension A, Compatibility Ideographs.
const KANJI_RE = /[㐀-䶿一-鿿豈-﫿]/;

let sudachiPromise = null;
let sudachiWarmupPromise = null;
let isSudachiReady = false;

async function getSudachi() {
  if (!sudachiPromise) {
    sudachiPromise = import("sudachi")
      .then((module) => ({
        tokenize: module.tokenize,
        mode: module.TokenizeMode?.C,
      }))
      .catch((err) => {
        // Cache the failure so we don't load-thrash; furigana stays disabled
        // on this instance and translation continues normally.
        console.error("Sudachi init failed:", err?.message);
        return null;
      });
  }
  return sudachiPromise;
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

function contextualSingleKanjiReading(token, nextToken) {
  if (
    token?.surface === "何" &&
    ["が", "を", "も", "か", "に", "より", "や", "やら"].includes(nextToken?.surface)
  ) {
    return "なに";
  }

  return null;
}

function tokenReading(token, nextToken) {
  if (!KANJI_RE.test(token.surface)) return null;

  const contextualReading = contextualSingleKanjiReading(token, nextToken);
  if (contextualReading) return contextualReading;

  // The sudachi WASM JSON names are counterintuitive: dictionary_form carries
  // the katakana reading for the visible morpheme, while reading_form may be a
  // kanji/kana base form such as 強い. Prefer dictionary_form for ruby.
  const kana = token.dictionary_form;
  if (kana && kana !== "*") return katakanaToHiragana(kana);

  return null;
}

// Returns [{s: surface, r: hiragana|null}] — reading only on kanji-bearing tokens.
// The app peels okurigana off each kanji at render time.
async function buildFurigana(japanese) {
  if (!japanese) return [];
  const sudachi = await getSudachi();
  if (!sudachi?.tokenize || sudachi.mode == null) return [];

  const tokens = JSON.parse(sudachi.tokenize(japanese, sudachi.mode));
  if (!Array.isArray(tokens)) return [];

  return tokens
    .map((token, index) => {
      const surface = typeof token?.surface === "string" ? token.surface : "";
      if (!surface) return null;
      return { s: surface, r: tokenReading({ ...token, surface }, tokens[index + 1]) };
    })
    .filter(Boolean);
}

function warmUpSudachi({ afterResponse = false } = {}) {
  if (!sudachiWarmupPromise) {
    const start = afterResponse
      ? new Promise((resolve) => setTimeout(resolve, 50))
      : Promise.resolve();
    sudachiWarmupPromise = start
      .then(() => buildFurigana("日本語"))
      .then((tokens) => {
        isSudachiReady = tokens.length > 0;
        return isSudachiReady;
      })
      .catch((err) => {
        console.error("Sudachi warmup failed:", err?.message);
        return false;
      });
  }
  return sudachiWarmupPromise;
}

async function buildFuriganaIfReady(japanese) {
  if (!isSudachiReady) return [];
  return buildFurigana(japanese);
}

function scheduleSudachiWarmup() {
  if (isSudachiReady || sudachiWarmupPromise) return;
  const warmup = warmUpSudachi({ afterResponse: true });
  const testSink = globalThis.__waitUntilTestSink;
  if (typeof testSink === "function") {
    testSink(warmup);
    return;
  }

  try {
    waitUntil(warmup);
  } catch (err) {
    // Translation has already been sent. A missing background context must not
    // turn a successful response into an error.
    console.error("Unable to schedule Sudachi warmup:", err?.message);
  }
}

export function resetSudachiWarmupForTesting() {
  sudachiWarmupPromise = null;
  isSudachiReady = false;
}

const DEFAULT_PROMPT = `You are an English-to-Japanese translation assistant. For ANY text the user provides, always respond with ONLY a compact valid JSON object and no markdown, code fences, or commentary.

The JSON object must use exactly these keys:
{"correctedEnglish":"<natural corrected English>","japanese":"<natural Japanese translation>","reading":"<romaji reading with word breaks and long vowels marked>","vocabulary":[]}

Field rules:
- correctedEnglish: Rewrite English input as natural, native-sounding English. Fix grammar, vocabulary, and phrasing. Keep the original meaning. For non-English input, intentional fragments, jokes, puns, coined phrases, or wordplay, produce a faithful concise English reference/gloss instead of smoothing it into a different normal sentence. Preserve the joke mechanism when possible with compact English wordplay or quoted explanation. If context is provided, adapt tone and register only when it does not change the meaning or destroy wordplay (e.g. "Interview" → polished professional English, "Gen Z" → trendy casual slang, "With friend" → relaxed conversational English). Do NOT imitate regional dialects or fake accents in English — keep dialect contexts (e.g. "Osaka dialect") as standard casual English; dialect only affects the Japanese. If the input is already correct English and no context is given, repeat it as-is.
- japanese: Translate using the original input and correctedEnglish into natural Japanese. If the original input is already Japanese or contains Japanese wordplay, preserve its meaning, humor, intentional oddness, and compact phrasing; do not expand it into a plain explanatory sentence unless the user explicitly asks for explanation. If context is provided, strongly adapt the tone, formality, dialect, and word choice to match that context (e.g. "Interview" → use formal/polite keigo, "Gen Z" → use trendy slang, "Osaka dialect" → use Kansai-ben, "With friend" → use casual tamego). For every context/tone, prefer the most common natural expression a native speaker would actually choose in that situation, not the most exaggerated marker of the style. Avoid forcing rare slang, dialect, keigo, or overly literal wording just to prove the selected context.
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
- Preserve intentional humor, puns, and wordplay. Do not reinterpret a compact joke title or coined phrase as a separate factual statement. For example, "内定ない式" is wordplay on "内定式" plus "内定ない"; correctedEnglish should be like "no-offer ceremony" or "the 'no job offer' ceremony", not "No job offer, no ceremony." The Japanese output should keep the pun, e.g. "内定ない式".

Examples:
- "What are you doing, bro?" → "何してるの？" or "何してんの？" depending on tone, not "何してるの、兄弟？"
- "Come on, man." → "いや、マジで。" or "ちょっと待ってよ。" depending on context, not "おい、男よ。"
- "Yo dude, that's crazy." → "え、やば。" or "それやばいって。" depending on context, not "よう、兄弟、それは狂ってる。"`;

const VOCABULARY_PROMPT = `

Vocabulary IS requested for this response. Do NOT leave the vocabulary array empty.

CRITICAL: Build the vocabulary list only from the Japanese translation you generated. Never derive, decompose, or transliterate vocabulary from the source English. Every item must correspond to a word or complete expression actually used in the Japanese output. The display word may normalize an inflected surface form to its dictionary form or restore an omitted particle, but its meaning must match how it is used in that Japanese sentence.

When an English idiom is translated non-literally, extract only the Japanese words that express its meaning. For example, if "What's up, bro?" becomes "どうしたの？", vocabulary may include どう and する, but never 上（うえ） from a literal reading of English "up".

List every key content word a learner should know from the Japanese translation. Each item uses exactly these keys:
{"word":"<Japanese dictionary/display form>","reading":"<kana reading>","meaning":"<English meaning>"}

Exclude standalone particles (は, が, を, に, で, へ, と, も, か, の, よ, ね, な), copulas (です, だ, である), auxiliary verbs (ます, ません, ました, ない, た, ている), conjunctions (そして, でも, けど), and other common grammar words. Focus only on nouns, verbs (dictionary form), i-adjectives, na-adjectives, adverbs, and complete expressions that carry meaning.

Each vocabulary item must be independently lookupable with the intended meaning in the Japanese sentence. Keep fixed expressions and semantically dependent noun + verb combinations together, restoring an omitted particle in the dictionary form when needed. Do not also output the component noun or verb separately when the complete expression is the useful vocabulary item.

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

// Use GPT-5.4 mini for all translations.
// Both tiers map to the same model — the tier value is still passed
// through for rate-limit bucketing.
const MODEL = "gpt-5.4-mini";
const MINI_MODEL = "gpt-5.4-mini";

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

async function handleTranslation(req, res) {
  // Method check
  if (req.method !== "POST") {
    return res.status(405).json({ error: "Method not allowed" });
  }

  const authResponse = await authorizeRequest(req, res);
  if (authResponse) return authResponse;

  const { text, context, showVocabulary, includeDebug, tier, stream, warmup } = req.body || {};

  if (warmup === true) {
    setTimingMetadata(req, { warmup: true });
    const furiganaStartedAt = startTiming();
    const ready = await warmUpSudachi();
    recordTiming(req, "furigana_ms", furiganaStartedAt);
    if (!ready) {
      return res.status(503).json({
        error: "Translation warmup failed. Please try again shortly.",
        detail: "sudachi_warmup_failed",
      });
    }
    return res.status(200).json({ ready: true });
  }

  // Validate text
  if (!text || typeof text !== "string" || text.trim().length === 0) {
    return res.status(400).json({ error: "Text is required" });
  }
  if (text.length > 500) {
    return res.status(400).json({ error: "Text exceeds 500 character limit" });
  }
  const selectedModel = resolveModel(tier);
  setTimingMetadata(req, {
    model: selectedModel,
    tier: tier === "mini" ? "mini" : "standard",
    streaming: stream === true,
  });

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
  const rateLimitStartedAt = startTiming();
  const rateLimit = await checkRateLimit(req, `translate:${tier === "mini" ? "mini" : "standard"}`);
  recordTiming(req, "rate_limit_ms", rateLimitStartedAt);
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

  // If the client explicitly requests streaming, use SSE; otherwise keep the
  // old JSON response format for backward compatibility with older app builds.
  if (stream === true) {
    // -----------------------------------------------------------------------
    // SSE streaming response
    // -----------------------------------------------------------------------
    res.setHeader("Content-Type", "text/event-stream");
    res.setHeader("Cache-Control", "no-cache");
    res.setHeader("Connection", "keep-alive");
    res.setHeader("X-Accel-Buffering", "no");
    res.flushHeaders();

    function sendSSE(type, payload) {
      try {
        res.write(`data: ${JSON.stringify({ type, ...payload })}\n\n`);
      } catch (_) {
        /* connection already closed — ignore */
      }
    }

    const openAIStartedAt = startTiming();
    try {
      const streamResponse = await openai.chat.completions.create({
        model: selectedModel,
        messages: [
          { role: "system", content: systemPrompt },
          { role: "user", content: userMessage },
        ],
        stream: true,
      });
      recordTiming(req, "openai_connect_ms", openAIStartedAt);

      let fullContent = "";
      let recordedFirstToken = false;

      for await (const chunk of streamResponse) {
        const delta = chunk.choices?.[0]?.delta;
        if (!delta) continue;

        if (delta.refusal) {
          recordTiming(req, "openai_total_ms", openAIStartedAt);
          sendSSE("error", { error: "The model declined to translate this text." });
          sendSSE("done");
          res.end();
          return;
        }

        const content = delta.content || "";
        if (content) {
          if (!recordedFirstToken) {
            recordTiming(req, "openai_first_token_ms", openAIStartedAt);
            recordedFirstToken = true;
          }
          fullContent += content;
          sendSSE("delta", { content });
        }
      }
      recordTiming(req, "openai_total_ms", openAIStartedAt);

      let translation;
      try {
        const parseStartedAt = startTiming();
        translation = parseTranslationPayload(fullContent, Boolean(showVocabulary));
        recordTiming(req, "parse_ms", parseStartedAt);
      } catch (parseError) {
        console.error("Translation JSON parse error:", parseError.message);
        sendSSE("error", { error: "Translation response was malformed. Please try again." });
        sendSSE("done");
        res.end();
        return;
      }

      try {
        const serverFuriganaReady = isSudachiReady;
        const furiganaStartedAt = startTiming();
        translation.furiganaTokens = await buildFuriganaIfReady(translation.japanese);
        recordTiming(req, "furigana_ms", furiganaStartedAt);
        setTimingMetadata(req, {
          furiganaMode: serverFuriganaReady ? "server" : "client_fallback",
        });
      } catch (furiganaError) {
        console.error("Furigana tokenization failed:", furiganaError?.message);
        translation.furiganaTokens = [];
      }

      const payload = { translation: JSON.stringify(translation) };
      if (includeDebug === true) {
        payload.debug = { model: selectedModel };
      }
      sendSSE("complete", payload);
      sendSSE("done");
      res.end();
      scheduleSudachiWarmup();
    } catch (err) {
      recordTiming(req, "openai_total_ms", openAIStartedAt);
      console.error("OpenAI error:", {
        message: err?.message,
        status: err?.status,
        code: err?.code,
        type: err?.type,
        model: selectedModel,
      });
      sendSSE("error", openAIErrorPayload(err, selectedModel));
      sendSSE("done");
      res.end();
    }
    return;
  }

  // -------------------------------------------------------------------------
  // Non-streaming response (legacy / backward-compatible path)
  // -------------------------------------------------------------------------
  const openAIStartedAt = startTiming();
  try {
    const completion = await openai.chat.completions.create({
      model: selectedModel,
      messages: [
        { role: "system", content: systemPrompt },
        { role: "user", content: userMessage },
      ],
    });
    recordTiming(req, "openai_total_ms", openAIStartedAt);

    const translationContent = completion.choices[0]?.message?.content;
    if (!translationContent) {
      return res.status(500).json({ error: "No response from AI" });
    }

    let translation;
    try {
      const parseStartedAt = startTiming();
      translation = parseTranslationPayload(translationContent, Boolean(showVocabulary));
      recordTiming(req, "parse_ms", parseStartedAt);
    } catch (parseError) {
      console.error("Translation JSON parse error:", parseError.message);
      return res.status(500).json({ error: "Translation response was malformed. Please try again." });
    }

    try {
      const serverFuriganaReady = isSudachiReady;
      const furiganaStartedAt = startTiming();
      translation.furiganaTokens = await buildFuriganaIfReady(translation.japanese);
      recordTiming(req, "furigana_ms", furiganaStartedAt);
      setTimingMetadata(req, {
        furiganaMode: serverFuriganaReady ? "server" : "client_fallback",
      });
    } catch (furiganaError) {
      console.error("Furigana tokenization failed:", furiganaError?.message);
      translation.furiganaTokens = [];
    }

    const payload = { translation: JSON.stringify(translation) };
    if (includeDebug === true) {
      payload.debug = { model: selectedModel };
    }
    const response = res.status(200).json(payload);
    scheduleSudachiWarmup();
    return response;
  } catch (err) {
    recordTiming(req, "openai_total_ms", openAIStartedAt);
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

export default async function handler(req, res) {
  beginRequestTiming(req, res, "translate");
  try {
    return await handleTranslation(req, res);
  } finally {
    finishRequestTiming(req, res);
  }
}
