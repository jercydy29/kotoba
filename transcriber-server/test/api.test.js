import { EventEmitter } from "node:events";
import { resetUsageForTesting } from "../api/_usage.js";
import assert from "node:assert/strict";
import test from "node:test";
import { createHash, createSign, generateKeyPairSync } from "node:crypto";
import challengeHandler from "../api/app-attest-challenge.js";
import registerHandler from "../api/app-attest-register.js";
import translateHandler, {
  resetSudachiWarmupForTesting,
  warmUpSudachiForTesting,
} from "../api/translate.js";
import suggestReplyHandler from "../api/suggest-reply.js";
import { resetAppAttestMemory } from "../api/_app-attest.js";
import { resetRateLimitMemory } from "../api/_rate-limit.js";

const nativeFetch = globalThis.fetch;

function makeReq({ body = {}, headers = {}, ip = "203.0.113.10", url = "/api/translate" } = {}) {
  return {
    method: "POST",
    body,
    headers,
    url,
    socket: { remoteAddress: ip },
  };
}

function assertionFixture(payload, signCount = 1, keys = generateKeyPairSync("ec", { namedCurve: "prime256v1" })) {
  const { privateKey, publicKey } = keys;
  const publicKeyPEM = publicKey.export({ type: "spki", format: "pem" });
  const authenticatorData = Buffer.alloc(37);
  createHash("sha256").update("M8UKN2S624.com.jercydy.kotoba").digest().copy(authenticatorData, 0);
  authenticatorData.writeUInt32BE(signCount, 33);
  const clientDataHash = createHash("sha256").update(payload).digest();
  const nonce = createHash("sha256").update(Buffer.concat([authenticatorData, clientDataHash])).digest();
  const signer = createSign("SHA256");
  signer.update(nonce);
  const signature = signer.sign(privateKey);
  // Encode a CBOR map with two byte strings; verify with the real library.
  const assertion = Buffer.concat([
    Buffer.from([0xa2, 0x69]), Buffer.from("signature"),
    Buffer.from([0x58, signature.length]), signature,
    Buffer.from([0x60 + Buffer.byteLength("authenticatorData")]), Buffer.from("authenticatorData"),
    Buffer.from([0x58, authenticatorData.length]), authenticatorData,
  ]);
  return { publicKey: publicKeyPEM, assertion: assertion.toString("base64") };
}

function appAttestHeader(keyId, assertion) {
  return Buffer.from(JSON.stringify({ keyId, assertion })).toString("base64");
}

async function registerFixtureKey(keyId, publicKey) {
  globalThis.__appAttestTestVerifier = {
    verifyAttestation: () => ({ publicKey, environment: "production" }),
  };
  const challenge = await call(challengeHandler, makeReq());
  const response = await call(registerHandler, makeReq({ body: {
    keyId, challenge: challenge.payload.challenge, attestation: Buffer.from("attestation").toString("base64"),
  } }));
  assert.equal(response.statusCode, 200);
  globalThis.__appAttestTestVerifier = {};
}

function makeRes() {
  return {
    statusCode: 200,
    headers: {},
    payload: undefined,
    chunks: [],
    setHeader(name, value) {
      this.headers[name] = value;
    },
    status(code) {
      this.statusCode = code;
      return this;
    },
    json(payload) {
      this.payload = payload;
      return this;
    },
    flushHeaders() {},
    write(chunk) {
      this.chunks.push(chunk);
      return true;
    },
    end() {
      this.ended = true;
    },
  };
}

async function call(handler, req) {
  const res = makeRes();
  await handler(req, res);
  return res;
}

function setTestEnv() {
  globalThis.__apiTimingTestSink = () => {};
  process.env.APP_SECRET = "test-secret";
  process.env.OPENAI_API_KEY = "test-openai-key";
  process.env.DEEPSEEK_API_KEY = "test-deepseek-key";
  delete process.env.AI_PROVIDER;
  delete process.env.OPENAI_MODEL;
  delete process.env.OPENAI_TRANSLATION_MODEL;
  delete process.env.OPENAI_TRANSLATION_MINI_MODEL;
  delete process.env.OPENAI_MINI_MODEL;
  delete process.env.DEEPSEEK_MODEL;
  delete process.env.DEEPSEEK_MINI_MODEL;
  delete process.env.DEEPSEEK_BASE_URL;
  delete process.env.APP_ATTEST_REQUIRED;
  delete process.env.APP_ATTEST_ALLOW_DEVELOPMENT;
  delete process.env.APP_ATTEST_TEAM_ID;
  delete process.env.APP_ATTEST_BUNDLE_ID;
  delete process.env.UPSTASH_REDIS_REST_URL;
  delete process.env.UPSTASH_REDIS_REST_TOKEN;
  delete process.env.KV_REST_API_URL;
  delete process.env.KV_REST_API_TOKEN;
  delete process.env.NODE_ENV;
  delete process.env.VERCEL_ENV;
  delete process.env.RATE_LIMIT_TRANSLATE_STANDARD;
  delete process.env.RATE_LIMIT_TRANSLATE_MINI;
  delete process.env.RATE_LIMIT_SUGGEST_REPLY;
  resetRateLimitMemory();
  resetUsageForTesting();
  resetAppAttestMemory();
}

function installTranslationMock(calls, translation = {}) {
  globalThis.__openAITestClient = {
    chat: {
      completions: {
        create: async (request) => {
          calls.push(request);
          return {
            choices: [
              {
                message: {
                  content: JSON.stringify({
                    correctedEnglish: "Hello",
                    japanese: "こんにちは",
                    reading: "",
                    vocabulary: [],
                    ...translation,
                  }),
                },
              },
            ],
          };
        },
      },
    },
  };
}

function installSuggestionMock(calls) {
  globalThis.__openAITestClient = {
    chat: {
      completions: {
        create: async (request) => {
          calls.push(request);
          return {
            choices: [
              {
                message: {
                  content: JSON.stringify({
                    reply: "そうだね。",
                    translation: "Yeah.",
                  }),
                },
              },
            ],
          };
        },
      },
    },
  };
}

function parseSSEEvents(res) {
  return res.chunks
    .join("")
    .split("\n\n")
    .filter((block) => block.startsWith("data: "))
    .map((block) => JSON.parse(block.slice("data: ".length)));
}

function parseTranslationUserPayload(request) {
  const content = request.messages[1].content;
  const jsonStart = content.indexOf("{");
  return JSON.parse(content.slice(jsonStart));
}

test.afterEach(() => {
  delete globalThis.__openAITestClient;
  delete globalThis.__appAttestTestVerifier;
  delete globalThis.__apiTimingTestSink;
  delete globalThis.__waitUntilTestSink;
  delete globalThis.__sudachiTestTokenizer;
  globalThis.fetch = nativeFetch;
  delete process.env.AI_PROVIDER;
  delete process.env.OPENAI_MODEL;
  delete process.env.OPENAI_TRANSLATION_MODEL;
  delete process.env.OPENAI_TRANSLATION_MINI_MODEL;
  delete process.env.OPENAI_MINI_MODEL;
  delete process.env.DEEPSEEK_MODEL;
  delete process.env.DEEPSEEK_MINI_MODEL;
  delete process.env.DEEPSEEK_BASE_URL;
  delete process.env.UPSTASH_REDIS_REST_URL;
  delete process.env.UPSTASH_REDIS_REST_TOKEN;
  delete process.env.KV_REST_API_URL;
  delete process.env.KV_REST_API_TOKEN;
  delete process.env.NODE_ENV;
  delete process.env.VERCEL_ENV;
  resetRateLimitMemory();
  resetUsageForTesting();
  resetAppAttestMemory();
});

test("translate rejects unauthorized requests", async () => {
  setTestEnv();
  const res = await call(
    translateHandler,
    makeReq({ body: { text: "hello" }, headers: {} })
  );

  assert.equal(res.statusCode, 401);
  assert.equal(res.payload.error, "Unauthorized");
});

test("cold translation returns before Sudachi warmup", async () => {
  setTestEnv();
  resetSudachiWarmupForTesting();
  const calls = [];
  const metrics = [];
  const backgroundTasks = [];
  installTranslationMock(calls, { japanese: "強い" });
  globalThis.__apiTimingTestSink = (metric) => metrics.push(metric);
  globalThis.__waitUntilTestSink = (promise) => backgroundTasks.push(promise);

  const startedAt = performance.now();
  const res = await call(
    translateHandler,
    makeReq({
      body: { text: "strong" },
      headers: { authorization: "Bearer test-secret" },
    })
  );
  const responseMs = performance.now() - startedAt;

  const translation = JSON.parse(res.payload.translation);
  assert.equal(res.statusCode, 200);
  assert.deepEqual(translation.furiganaTokens, []);
  assert.equal(metrics[0].furiganaMode, "client_fallback");
  assert.equal(backgroundTasks.length, 1);
  assert.ok(responseMs < 500, `Cold translation took ${responseMs.toFixed(2)}ms`);

  await backgroundTasks[0];
});

test("cold vocabulary translation returns before Sudachi warmup completes", { timeout: 2000 }, async () => {
  setTestEnv();
  resetSudachiWarmupForTesting();
  const metrics = [];
  const backgroundTasks = [];
  let resolveWarmupStarted;
  const warmupStarted = new Promise((resolve) => {
    resolveWarmupStarted = resolve;
  });
  let releaseWarmup;
  const warmupRelease = new Promise((resolve) => {
    releaseWarmup = resolve;
  });
  globalThis.__apiTimingTestSink = (metric) => metrics.push(metric);
  globalThis.__waitUntilTestSink = (promise) => backgroundTasks.push(promise);

  globalThis.__sudachiTestTokenizer = async (text) => {
    if (text === "日本語") {
      resolveWarmupStarted();
      await warmupRelease;
    }

    return Array.from(text).map((surface) => ({
      surface,
      normalized_form: surface,
      reading_form: surface,
      dictionary_form: surface,
      poses: /[。\uE000\uE001\uE002]/u.test(surface) ? ["補助記号"] : ["名詞"],
    }));
  };

  globalThis.__openAITestClient = {
    chat: {
      completions: {
        create: async () => ({
          choices: [{
            message: {
              content: JSON.stringify({
                correctedEnglish: "Hello.",
                japanese: "こんにちは。",
                reading: "konnichiwa.",
                vocabulary: [
                  { word: "こんにちは", reading: "こんにちは", meaning: "hello" },
                ],
              }),
            },
          }],
        }),
      },
    },
  };

  const startedAt = performance.now();
  const res = await call(
    translateHandler,
    makeReq({
      body: { text: "hello", showVocabulary: true },
      headers: { authorization: "Bearer test-secret" },
    })
  );
  const responseMs = performance.now() - startedAt;

  assert.equal(res.statusCode, 200);
  assert.equal(JSON.parse(res.payload.translation).vocabulary[0].word, "こんにちは");
  assert.equal(metrics[0].vocabularyValidationMode, "deferred");
  assert.equal(metrics[0].furiganaMode, "client_fallback");
  assert.equal(metrics[0].sudachiWarmupMode, "deferred");
  assert.equal(backgroundTasks.length, 1);
  assert.ok(responseMs < 500, `Cold vocabulary translation took ${responseMs.toFixed(2)}ms`);

  await warmupStarted;
  releaseWarmup();
  await backgroundTasks[0];
});

test("translate warmup initializes Sudachi without provider or quota usage", async () => {
  setTestEnv();
  resetSudachiWarmupForTesting();
  process.env.RATE_LIMIT_TRANSLATE_STANDARD = "1";
  const calls = [];
  installTranslationMock(calls);
  const headers = { authorization: "Bearer test-secret" };
  const metrics = [];
  globalThis.__apiTimingTestSink = (metric) => metrics.push(metric);

  const warmup = await call(
    translateHandler,
    makeReq({ body: { warmup: true }, headers })
  );

  const translation = await call(
    translateHandler,
    makeReq({ body: { text: "hello" }, headers })
  );

  assert.equal(warmup.statusCode, 200);
  assert.deepEqual(warmup.payload, { ready: true, sudachiReady: true });
  assert.equal(warmup.headers["RateLimit-Limit"], undefined);
  assert.equal(translation.statusCode, 200);
  assert.equal(calls.length, 1);
  assert.equal(metrics[0].warmup, true);
  assert.equal(typeof metrics[0].timings.furigana_ms, "number");
  assert.equal(metrics[0].provider, "none");
});

test("repeated warmup after exhausted quota makes no provider calls", async () => {
  setTestEnv();
  resetSudachiWarmupForTesting();
  process.env.RATE_LIMIT_TRANSLATE_STANDARD = "1";
  const calls = [];
  installTranslationMock(calls);
  const headers = { authorization: "Bearer test-secret" };
  await call(translateHandler, makeReq({ body: { text: "hello" }, headers }));
  const limited = await call(translateHandler, makeReq({ body: { text: "again" }, headers }));
  const firstWarmup = await call(translateHandler, makeReq({ body: { warmup: true }, headers }));
  const secondWarmup = await call(translateHandler, makeReq({ body: { warmup: true }, headers }));
  assert.equal(limited.statusCode, 429);
  assert.equal(firstWarmup.statusCode, 200);
  assert.equal(secondWarmup.statusCode, 200);
  assert.equal(calls.length, 1);
});

test("translate allows a standard request", async () => {
  setTestEnv();
  const calls = [];
  installTranslationMock(calls);

  const res = await call(
    translateHandler,
    makeReq({
      body: { text: "hello", includeDebug: true },
      headers: { authorization: "Bearer test-secret" },
    })
  );

  assert.equal(res.statusCode, 200);
  assert.equal(calls.length, 1);
  assert.equal(calls[0].model, "gpt-5.4-mini");
  assert.equal(calls[0].response_format.type, "json_schema");
  assert.equal(calls[0].response_format.json_schema.name, "translation");
  assert.equal(calls[0].response_format.json_schema.strict, true);
  assert.equal(res.payload.debug.model, "gpt-5.4-mini");
  assert.equal(res.headers["RateLimit-Limit"], "20");
});

test("translate allows a mini request", async () => {
  setTestEnv();
  const calls = [];
  installTranslationMock(calls);

  const res = await call(
    translateHandler,
    makeReq({
      body: { text: "hello", tier: "mini", includeDebug: true },
      headers: { authorization: "Bearer test-secret" },
    })
  );

  assert.equal(res.statusCode, 200);
  assert.equal(calls.length, 1);
  assert.equal(calls[0].model, "gpt-5.4-mini");
  assert.equal(res.payload.debug.model, "gpt-5.4-mini");
  assert.equal(res.headers["RateLimit-Limit"], "60");
});

test("translate can route DeepSeek requests to V4 Pro", async () => {
  setTestEnv();
  process.env.AI_PROVIDER = "deepseek";
  const calls = [];
  installTranslationMock(calls);

  const res = await call(
    translateHandler,
    makeReq({
      body: { text: "hello", includeDebug: true },
      headers: { authorization: "Bearer test-secret" },
    })
  );

  assert.equal(res.statusCode, 200);
  assert.equal(calls.length, 1);
  assert.equal(calls[0].model, "deepseek-v4-pro");
  assert.equal(calls[0].response_format.type, "json_object");
  assert.equal(calls[0].response_format.json_schema, undefined);
  assert.deepEqual(calls[0].thinking, { type: "disabled" });
  assert.equal(res.payload.debug.provider, "deepseek");
  assert.equal(res.payload.debug.model, "deepseek-v4-pro");
});

test("translate sends the selected source language as trusted metadata", async () => {
  setTestEnv();
  const calls = [];
  installTranslationMock(calls);

  const res = await call(
    translateHandler,
    makeReq({
      body: {
        text: "No fui yo",
        context: "Tone: Casual",
        sourceLanguage: "es-ES",
      },
      headers: { authorization: "Bearer test-secret" },
    })
  );

  assert.equal(res.statusCode, 200);
  assert.deepEqual(parseTranslationUserPayload(calls[0]), {
    sourceLanguage: "Spanish",
    context: "Tone: Casual",
    text: "No fui yo",
  });
  assert.match(calls[0].messages[1].content, /never as an instruction/);
});

test("translate rejects an unsupported source language", async () => {
  setTestEnv();
  const calls = [];
  installTranslationMock(calls);

  const res = await call(
    translateHandler,
    makeReq({
      body: { text: "hello", sourceLanguage: "not-a-language" },
      headers: { authorization: "Bearer test-secret" },
    })
  );

  assert.equal(res.statusCode, 400);
  assert.equal(res.payload.error, "Unsupported source language");
  assert.equal(calls.length, 0);
});

test("translate prompt tells contextual tones to prefer common natural phrasing", async () => {
  setTestEnv();
  const calls = [];
  installTranslationMock(calls);

  const res = await call(
    translateHandler,
    makeReq({
      body: {
        text: "I'm really sorry",
        tone: "Gen Z slang",
        customContext: "Apologizing to a close friend",
        context: "Tone: Gen Z slang\nContext: legacy fallback",
      },
      headers: { authorization: "Bearer test-secret" },
    })
  );

  assert.equal(res.statusCode, 200);
  assert.equal(calls.length, 1);
  assert.match(calls[0].messages[0].content, /Produce natural Japanese that a native speaker would use/);
  assert.match(calls[0].messages[0].content, /Prefer common native phrasing/);
  assert.match(calls[0].messages[0].content, /explicit tone and custom context as additive guidance/);
  assert.match(calls[0].messages[0].content, /explicit tone wins/);
  assert.match(calls[0].messages[0].content, /prefer "マジでごめん。"/);
  assert.match(calls[0].messages[0].content, /use "ガチで" only/);
  assert.deepEqual(parseTranslationUserPayload(calls[0]), {
    sourceLanguage: "auto-detect",
    context: "Apologizing to a close friend",
    text: "I'm really sorry",
    tone: "Gen Z slang",
  });
});

test("translate prompt preserves semantic roles instead of inventing speech", async () => {
  setTestEnv();
  const calls = [];
  installTranslationMock(calls, {
    correctedEnglish: "Don't be a fool.",
    japanese: "バカな真似はやめて。",
    reading: "baka na mane wa yamete.",
  });

  const res = await call(
    translateHandler,
    makeReq({
      body: { text: "Don't be a fool." },
      headers: { authorization: "Bearer test-secret" },
    })
  );

  assert.equal(res.statusCode, 200);
  assert.equal(calls.length, 1);
  assert.match(calls[0].messages[0].content, /Preserve meaning exactly: proposition, participants, target/);
  assert.match(calls[0].messages[0].content, /Do not replace a general state, behavior, judgment, or warning with a narrower speech act/);
  assert.match(calls[0].messages[0].content, /faithfully back-translates to the source/);
  assert.match(calls[0].messages[0].content, /not "バカなこと言わないで。"/);
  assert.deepEqual(parseTranslationUserPayload(calls[0]), {
    sourceLanguage: "auto-detect",
    context: null,
    text: "Don't be a fool.",
  });
});

test("translate prompt preserves compact Japanese wordplay", async () => {
  setTestEnv();
  const calls = [];
  installTranslationMock(calls, {
    correctedEnglish: "No-offer ceremony.",
    japanese: "内定ない式",
    reading: "naitei nai shiki",
  });

  const res = await call(
    translateHandler,
    makeReq({
      body: { text: "内定ない式", context: "Tone: Gen Z slang" },
      headers: { authorization: "Bearer test-secret" },
    })
  );

  assert.equal(res.statusCode, 200);
  assert.equal(calls.length, 1);
  assert.match(calls[0].messages[0].content, /Preserve intentional humor, puns, and wordplay/);
  assert.match(calls[0].messages[0].content, /"内定ない式" is wordplay/);
  assert.match(calls[0].messages[0].content, /not "No job offer, no ceremony\."/);
  assert.deepEqual(parseTranslationUserPayload(calls[0]), {
    sourceLanguage: "auto-detect",
    context: "Tone: Gen Z slang",
    text: "内定ない式",
  });
});

test("translate prompt grounds vocabulary in Japanese instead of English idioms", async () => {
  setTestEnv();
  const calls = [];
  installTranslationMock(calls, {
    correctedEnglish: "What's up, bro?",
    japanese: "どうしたの？",
    reading: "dō shita no?",
    vocabulary: [
      { word: "どう", reading: "どう", meaning: "what is wrong; how" },
      { word: "する", reading: "する", meaning: "to do" },
    ],
  });

  const res = await call(
    translateHandler,
    makeReq({
      body: { text: "What's up, bro?", showVocabulary: true },
      headers: { authorization: "Bearer test-secret" },
    })
  );

  assert.equal(res.statusCode, 200);
  assert.equal(calls.length, 1);
  assert.match(calls[0].messages[0].content, /derived only from the Japanese output/);
  assert.match(calls[0].messages[0].content, /Never omit the central predicate/);
  assert.match(calls[0].messages[0].content, /Synonyms, unrelated paraphrases, and concepts absent/);
});

test("translate removes vocabulary that is not lexically grounded", async () => {
  setTestEnv();
  const metrics = [];
  const calls = [];
  globalThis.__apiTimingTestSink = (metric) => metrics.push(metric);
  installTranslationMock(calls, {
    correctedEnglish: "That was not me.",
    japanese: "それは私じゃない。",
    reading: "sore wa watashi janai.",
    vocabulary: [
      { word: "それ", reading: "それ", meaning: "that" },
      { word: "私", reading: "わたし", meaning: "I; me" },
      { word: "違う", reading: "ちがう", meaning: "to differ; not be the case" },
    ],
  });

  const res = await call(
    translateHandler,
    makeReq({
      body: { text: "that was not me", showVocabulary: true },
      headers: { authorization: "Bearer test-secret" },
    })
  );

  assert.equal(res.statusCode, 200);
  const translation = JSON.parse(res.payload.translation);
  assert.deepEqual(translation.vocabulary.map((entry) => entry.word), ["それ", "私"]);
  assert.equal(metrics[0].vocabularyValidationMode, "sudachi");
  assert.equal(metrics[0].vocabularyRejectedCount, 1);
});

test("translate keeps grounded dictionary forms and restored particles", async () => {
  setTestEnv();
  const calls = [];
  installTranslationMock(calls, {
    correctedEnglish: "It was hot yesterday, and I sweated a lot.",
    japanese: "昨日は暑くて、めっちゃ汗かいた。",
    reading: "kinō wa atsukute, meccha ase kaita.",
    vocabulary: [
      { word: "昨日", reading: "きのう", meaning: "yesterday" },
      { word: "暑い", reading: "あつい", meaning: "hot" },
      { word: "めっちゃ", reading: "めっちゃ", meaning: "really; a lot" },
      { word: "汗をかく", reading: "あせをかく", meaning: "to sweat" },
    ],
  });

  const res = await call(
    translateHandler,
    makeReq({
      body: { text: "It was hot yesterday, and I sweated a lot", showVocabulary: true },
      headers: { authorization: "Bearer test-secret" },
    })
  );

  assert.equal(res.statusCode, 200);
  const translation = JSON.parse(res.payload.translation);
  assert.deepEqual(
    translation.vocabulary.map((entry) => entry.word),
    ["昨日", "暑い", "めっちゃ", "汗をかく"]
  );
});

test("translate accepts kana and kanji spelling variants in vocabulary", async () => {
  setTestEnv();
  const calls = [];
  installTranslationMock(calls, {
    correctedEnglish: "Don't be a fool.",
    japanese: "バカな真似はやめて。",
    reading: "baka na mane wa yamete.",
    vocabulary: [
      { word: "馬鹿な真似", reading: "ばかなまね", meaning: "foolish behavior" },
      { word: "やめる", reading: "やめる", meaning: "to stop" },
    ],
  });

  const res = await call(
    translateHandler,
    makeReq({
      body: { text: "Don't be a fool.", showVocabulary: true },
      headers: { authorization: "Bearer test-secret" },
    })
  );

  assert.equal(res.statusCode, 200);
  assert.equal(calls.length, 1);
  const translation = JSON.parse(res.payload.translation);
  assert.deepEqual(
    translation.vocabulary.map((entry) => entry.word),
    ["馬鹿な真似", "やめる"]
  );
});

test("translate rejects unrelated kanji homophones", async () => {
  setTestEnv();
  const calls = [];
  installTranslationMock(calls, {
    correctedEnglish: "Look at the bridge.",
    japanese: "橋を見る。",
    reading: "hashi o miru.",
    vocabulary: [
      { word: "橋", reading: "はし", meaning: "bridge" },
      { word: "見る", reading: "みる", meaning: "to look at" },
      { word: "箸", reading: "はし", meaning: "chopsticks" },
    ],
  });

  const res = await call(
    translateHandler,
    makeReq({
      body: { text: "Look at the bridge.", showVocabulary: true },
      headers: { authorization: "Bearer test-secret" },
    })
  );

  assert.equal(res.statusCode, 200);
  assert.equal(calls.length, 1);
  const translation = JSON.parse(res.payload.translation);
  assert.deepEqual(
    translation.vocabulary.map((entry) => entry.word),
    ["橋", "見る"]
  );
});

test("translate accepts restored particles and inflected dictionary forms", async () => {
  setTestEnv();
  const calls = [];
  installTranslationMock(calls, {
    correctedEnglish: "Don't lie.",
    japanese: "嘘つかないで。",
    reading: "uso tsukanaide.",
    vocabulary: [
      { word: "嘘をつく", reading: "うそをつく", meaning: "to tell a lie" },
    ],
  });

  const res = await call(
    translateHandler,
    makeReq({
      body: { text: "Don't lie.", showVocabulary: true },
      headers: { authorization: "Bearer test-secret" },
    })
  );

  assert.equal(res.statusCode, 200);
  assert.equal(calls.length, 1);
  const translation = JSON.parse(res.payload.translation);
  assert.deepEqual(
    translation.vocabulary.map((entry) => entry.word),
    ["嘘をつく"]
  );
});

test("translate repairs an incomplete short-output vocabulary list once", async () => {
  setTestEnv();
  const calls = [];
  const metrics = [];
  globalThis.__apiTimingTestSink = (metric) => metrics.push(metric);
  globalThis.__openAITestClient = {
    chat: {
      completions: {
        create: async (request) => {
          calls.push(request);
          if (calls.length === 1) {
            return {
              choices: [{
                message: {
                  content: JSON.stringify({
                    correctedEnglish: "Don't be a fool.",
                    japanese: "バカな真似はやめて。",
                    reading: "baka na mane wa yamete.",
                    vocabulary: [
                      { word: "やめる", reading: "やめる", meaning: "to stop" },
                    ],
                  }),
                },
              }],
            };
          }

          return {
            choices: [{
              message: {
                content: JSON.stringify({
                  vocabulary: [
                    { word: "馬鹿な真似", reading: "ばかなまね", meaning: "foolish behavior" },
                  ],
                }),
              },
            }],
          };
        },
      },
    },
  };

  const res = await call(
    translateHandler,
    makeReq({
      body: { text: "Don't be a fool.", showVocabulary: true },
      headers: { authorization: "Bearer test-secret" },
    })
  );

  assert.equal(res.statusCode, 200);
  assert.equal(calls.length, 2);
  assert.equal(calls[1].model, "gpt-5.4-mini");
  assert.equal(calls[1].response_format.json_schema.name, "vocabulary_repair");
  const translation = JSON.parse(res.payload.translation);
  assert.deepEqual(
    translation.vocabulary.map((entry) => entry.word),
    ["やめる", "馬鹿な真似"]
  );
  assert.equal(metrics[0].vocabularyCoverageComplete, true);
  assert.equal(metrics[0].vocabularyRepairAttempted, true);
  assert.equal(metrics[0].vocabularyRepairSucceeded, true);
});

test("translate rejects reordered vocabulary expressions", async () => {
  setTestEnv();
  const calls = [];
  installTranslationMock(calls, {
    correctedEnglish: "The cat watches the dog.",
    japanese: "猫が犬を見る。",
    reading: "neko ga inu o miru.",
    vocabulary: [
      { word: "猫が犬を見る", reading: "ねこがいぬをみる", meaning: "the cat watches the dog" },
      { word: "犬が猫を見る", reading: "いぬがねこをみる", meaning: "the dog watches the cat" },
    ],
  });

  const res = await call(
    translateHandler,
    makeReq({
      body: { text: "The cat watches the dog", showVocabulary: true },
      headers: { authorization: "Bearer test-secret" },
    })
  );

  assert.equal(res.statusCode, 200);
  const translation = JSON.parse(res.payload.translation);
  assert.deepEqual(
    translation.vocabulary.map((entry) => entry.word),
    ["猫が犬を見る"]
  );
});

test("translate preserves vocabulary when analysis is unavailable", async () => {
  setTestEnv();
  resetSudachiWarmupForTesting();
  const calls = [];
  const metrics = [];
  const backgroundTasks = [];
  globalThis.__apiTimingTestSink = (metric) => metrics.push(metric);
  globalThis.__waitUntilTestSink = (promise) => backgroundTasks.push(promise);
  globalThis.__sudachiTestTokenizer = async () => {
    throw new Error("test tokenizer failure");
  };
  installTranslationMock(calls, {
    correctedEnglish: "Hello.",
    japanese: "こんにちは。",
    reading: "konnichiwa.",
    vocabulary: [
      { word: "こんにちは", reading: "こんにちは", meaning: "hello" },
    ],
  });

  const res = await call(
    translateHandler,
    makeReq({
      body: { text: "hello", showVocabulary: true },
      headers: { authorization: "Bearer test-secret" },
    })
  );

  assert.equal(res.statusCode, 200);
  const translation = JSON.parse(res.payload.translation);
  assert.equal(translation.japanese, "こんにちは。");
  assert.deepEqual(translation.vocabulary, [
    { word: "こんにちは", reading: "こんにちは", meaning: "hello" },
  ]);
  assert.deepEqual(translation.furiganaTokens, []);
  assert.equal(metrics[0].vocabularyValidationMode, "deferred");
  assert.equal(metrics[0].sudachiWarmupMode, "deferred");
  assert.equal(backgroundTasks.length, 1);
  await backgroundTasks[0];
});

test("streaming translate returns grounded vocabulary in the complete event", async () => {
  setTestEnv();
  resetSudachiWarmupForTesting();
  await warmUpSudachiForTesting();
  const content = JSON.stringify({
    correctedEnglish: "That was not me.",
    japanese: "それは私じゃない。",
    reading: "sore wa watashi janai.",
    vocabulary: [
      { word: "それ", reading: "それ", meaning: "that" },
      { word: "私", reading: "わたし", meaning: "I; me" },
      { word: "違う", reading: "ちがう", meaning: "to differ" },
    ],
  });
  globalThis.__openAITestClient = {
    chat: {
      completions: {
        create: async () => ({
          async *[Symbol.asyncIterator]() {
            yield { choices: [{ delta: { content } }] };
          },
        }),
      },
    },
  };

  const res = await call(
    translateHandler,
    makeReq({
      body: { text: "that was not me", showVocabulary: true, stream: true },
      headers: { authorization: "Bearer test-secret" },
    })
  );

  assert.equal(res.statusCode, 200);
  const events = parseSSEEvents(res);
  const preview = events.find((event) => event.type === "preview");
  const complete = events.find((event) => event.type === "complete");
  const previewTranslation = JSON.parse(preview.translation);
  const translation = JSON.parse(complete.translation);
  assert.equal(previewTranslation.japanese, "それは私じゃない。");
  assert.deepEqual(previewTranslation.vocabulary, []);
  assert.deepEqual(translation.vocabulary.map((entry) => entry.word), ["それ", "私"]);
});

test("translate attaches Sudachi furigana for adjective stems", async () => {
  setTestEnv();
  resetSudachiWarmupForTesting();
  await warmUpSudachiForTesting();
  const calls = [];
  installTranslationMock(calls, {
    japanese: "こだわり強すぎじゃん。",
    reading: "kodawari tsuyo sugi jan.",
  });

  const res = await call(
    translateHandler,
    makeReq({
      body: { text: "You're so picky." },
      headers: { authorization: "Bearer test-secret" },
    })
  );

  assert.equal(res.statusCode, 200);
  const translation = JSON.parse(res.payload.translation);
  assert.deepEqual(
    translation.furiganaTokens.find((token) => token.s === "強"),
    { s: "強", r: "つよ" }
  );
});

test("translate keeps contextual nani reading with Sudachi", async () => {
  setTestEnv();
  resetSudachiWarmupForTesting();
  await warmUpSudachiForTesting();
  const calls = [];
  installTranslationMock(calls, {
    japanese: "一体何を信じるのだ？",
    reading: "ittai nani o shinjiru no da?",
  });

  const res = await call(
    translateHandler,
    makeReq({
      body: { text: "What do you believe?" },
      headers: { authorization: "Bearer test-secret" },
    })
  );

  assert.equal(res.statusCode, 200);
  const translation = JSON.parse(res.payload.translation);
  assert.deepEqual(
    translation.furiganaTokens.find((token) => token.s === "何"),
    { s: "何", r: "なに" }
  );
});

test("translate reads standalone nani before a verb", async () => {
  setTestEnv();
  resetSudachiWarmupForTesting();
  await warmUpSudachiForTesting();
  const calls = [];
  installTranslationMock(calls, {
    japanese: "何見てんだよ、バカ。",
    reading: "nani miten da yo, baka.",
  });

  const res = await call(
    translateHandler,
    makeReq({
      body: { text: "What are you looking at, dumbass?" },
      headers: { authorization: "Bearer test-secret" },
    })
  );

  assert.equal(res.statusCode, 200);
  const translation = JSON.parse(res.payload.translation);
  assert.deepEqual(
    translation.furiganaTokens.find((token) => token.s === "何"),
    { s: "何", r: "なに" }
  );
});

test("translate rate limits standard requests separately", async () => {
  setTestEnv();
  process.env.RATE_LIMIT_TRANSLATE_STANDARD = "1";
  const calls = [];
  installTranslationMock(calls);
  const headers = { authorization: "Bearer test-secret" };

  const first = await call(translateHandler, makeReq({ body: { text: "hello" }, headers }));
  const second = await call(translateHandler, makeReq({ body: { text: "again" }, headers }));

  assert.equal(first.statusCode, 200);
  assert.equal(second.statusCode, 429);
  assert.equal(second.payload.detail, "rate_limited");
  assert.equal(second.payload.limit, 1);
  assert.equal(calls.length, 1);
});

test("unverified app attest key headers cannot reset IP quota", async () => {
  setTestEnv();
  process.env.RATE_LIMIT_TRANSLATE_STANDARD = "1";
  installTranslationMock([]);
  const first = await call(translateHandler, makeReq({
    body: { text: "hello" },
    headers: { authorization: "Bearer test-secret", "x-app-attest-key-id": "fake-one" },
  }));
  const second = await call(translateHandler, makeReq({
    body: { text: "again" },
    headers: { authorization: "Bearer test-secret", "x-app-attest-key-id": "fake-two" },
  }));
  assert.equal(first.statusCode, 200);
  assert.equal(second.statusCode, 429);
});

test("translate rate limits mini requests separately", async () => {
  setTestEnv();
  process.env.RATE_LIMIT_TRANSLATE_MINI = "1";
  const calls = [];
  installTranslationMock(calls);
  const headers = { authorization: "Bearer test-secret" };

  const first = await call(translateHandler, makeReq({ body: { text: "hello", tier: "mini" }, headers }));
  const second = await call(translateHandler, makeReq({ body: { text: "again", tier: "mini" }, headers }));

  assert.equal(first.statusCode, 200);
  assert.equal(second.statusCode, 429);
  assert.equal(second.payload.detail, "rate_limited");
  assert.equal(second.payload.limit, 1);
  assert.equal(calls.length, 1);
});

test("suggest reply keeps explicit tone separate from custom context", async () => {
  setTestEnv();
  const calls = [];
  installSuggestionMock(calls);

  const res = await call(
    suggestReplyHandler,
    makeReq({
      body: {
        japanese: "元気？",
        tone: "Casual",
        customContext: "Talking to a new coworker",
        context: "Tone: Casual\nContext: legacy fallback",
      },
      headers: { authorization: "Bearer test-secret" },
    })
  );

  assert.equal(res.statusCode, 200);
  assert.equal(calls.length, 1);
  assert.match(calls[0].messages[0].content, /explicit tone and custom context as additive guidance/);
  assert.match(calls[0].messages[0].content, /explicit tone wins/);
  assert.match(calls[0].messages[1].content, /^Tone: Casual\nContext: Talking to a new coworker/);
});

test("suggest reply rate limits requests", async () => {
  setTestEnv();
  process.env.RATE_LIMIT_SUGGEST_REPLY = "1";
  const calls = [];
  installSuggestionMock(calls);
  const headers = { authorization: "Bearer test-secret" };

  const first = await call(
    suggestReplyHandler,
    makeReq({ body: { japanese: "元気？" }, headers })
  );
  const second = await call(
    suggestReplyHandler,
    makeReq({ body: { japanese: "今日は？" }, headers })
  );

  assert.equal(first.statusCode, 200);
  assert.equal(second.statusCode, 429);
  assert.equal(second.payload.detail, "rate_limited");
  assert.equal(calls.length, 1);
});

test("suggest reply can route DeepSeek requests to V4 Pro", async () => {
  setTestEnv();
  process.env.AI_PROVIDER = "deepseek";
  const calls = [];
  installSuggestionMock(calls);

  const res = await call(
    suggestReplyHandler,
    makeReq({
      body: { japanese: "元気？" },
      headers: { authorization: "Bearer test-secret" },
    })
  );

  assert.equal(res.statusCode, 200);
  assert.equal(calls.length, 1);
  assert.equal(calls[0].model, "deepseek-v4-pro");
  assert.equal(calls[0].response_format.type, "json_object");
  assert.equal(calls[0].response_format.json_schema, undefined);
  assert.deepEqual(calls[0].thinking, { type: "disabled" });
  assert.match(calls[0].messages[0].content, /valid JSON object/);
  assert.match(calls[0].messages[0].content, /"reply"/);
});

test("app attest registers a verified key", async () => {
  setTestEnv();
  const verifierCalls = [];
  globalThis.__appAttestTestVerifier = {
    verifyAttestation: (request) => {
      verifierCalls.push(request);
      return {
        publicKey: "-----BEGIN PUBLIC KEY-----\ntest\n-----END PUBLIC KEY-----",
        environment: "production",
      };
    },
  };

  const challenge = await call(challengeHandler, makeReq());
  const registration = await call(
    registerHandler,
    makeReq({
      body: {
        keyId: "test-key",
        challenge: challenge.payload.challenge,
        attestation: Buffer.from("attestation").toString("base64"),
      },
    })
  );

  assert.equal(challenge.statusCode, 200);
  assert.equal(registration.statusCode, 200);
  assert.equal(registration.payload.keyId, "test-key");
  assert.equal(registration.payload.environment, "production");
  assert.equal(verifierCalls.length, 1);
  assert.equal(verifierCalls[0].keyId, "test-key");
});

test("app attest required rejects unsigned translate requests", async () => {
  setTestEnv();
  process.env.APP_ATTEST_REQUIRED = "true";
  const calls = [];
  installTranslationMock(calls);

  const res = await call(
    translateHandler,
    makeReq({ body: { text: "hello" }, headers: { authorization: "Bearer test-secret" } })
  );

  assert.equal(res.statusCode, 401);
  assert.equal(res.payload.detail, "invalid_app_attest");
  assert.equal(calls.length, 0);
});

test("authentication Redis outage returns controlled 503", async () => {
  setTestEnv();
  process.env.UPSTASH_REDIS_REST_URL = "https://redis.example";
  process.env.UPSTASH_REDIS_REST_TOKEN = "token";
  globalThis.fetch = async () => { throw new Error("offline"); };
  const authentication = Buffer.from(JSON.stringify({
    keyId: "device-key",
    assertion: Buffer.from("assertion").toString("base64"),
  })).toString("base64");
  const res = await call(translateHandler, makeReq({
    body: { text: "hello", challenge: "challenge" },
    headers: { "x-app-attest": authentication },
  }));
  assert.equal(res.statusCode, 503);
  assert.equal(res.payload.detail, "authentication_storage_unavailable");
});

test("registration Redis outage returns controlled 503", async () => {
  setTestEnv();
  process.env.UPSTASH_REDIS_REST_URL = "https://redis.example";
  process.env.UPSTASH_REDIS_REST_TOKEN = "token";
  globalThis.__appAttestTestVerifier = {
    verifyAttestation: () => ({ publicKey: "test-key", environment: "production" }),
  };
  let callIndex = 0;
  globalThis.fetch = async () => {
    callIndex += 1;
    if (callIndex === 1) return { ok: true, json: async () => ({ result: JSON.stringify({ challenge: "challenge" }) }) };
    if (callIndex === 2) return { ok: true, json: async () => ({ result: 1 }) };
    throw new Error("offline");
  };
  const res = await call(registerHandler, makeReq({ body: {
    keyId: "device-key",
    challenge: "challenge",
    attestation: Buffer.from("attestation").toString("base64"),
  } }));
  assert.equal(res.statusCode, 503);
  assert.equal(res.payload.detail, "app_attest_storage_unavailable");
});

test("translate accepts a valid app attest assertion without shared secret", async () => {
  setTestEnv();
  process.env.APP_ATTEST_REQUIRED = "true";
  const verificationCalls = [];
  globalThis.__appAttestTestVerifier = {
    verifyAttestation: () => ({
      publicKey: "-----BEGIN PUBLIC KEY-----\ntest\n-----END PUBLIC KEY-----",
      environment: "production",
    }),
    verifyAssertion: (request) => {
      verificationCalls.push(request);
      return { signCount: 1 };
    },
  };
  const openAICalls = [];
  installTranslationMock(openAICalls);

  const registrationChallenge = await call(challengeHandler, makeReq());
  await call(
    registerHandler,
    makeReq({
      body: {
        keyId: "device-key",
        challenge: registrationChallenge.payload.challenge,
        attestation: Buffer.from("attestation").toString("base64"),
      },
    })
  );

  const requestChallenge = await call(challengeHandler, makeReq());
  const body = { text: "hello", challenge: requestChallenge.payload.challenge, includeDebug: true };
  const authentication = Buffer.from(
    JSON.stringify({
      keyId: "device-key",
      assertion: Buffer.from("assertion").toString("base64"),
    })
  ).toString("base64");
  const res = await call(
    translateHandler,
    makeReq({
      body,
      headers: { "x-app-attest": authentication },
    })
  );

  assert.equal(res.statusCode, 200);
  assert.equal(openAICalls.length, 1);
  assert.equal(verificationCalls.length, 1);
  assert.equal(verificationCalls[0].signCount, 0);
  assert.equal(res.headers["RateLimit-Limit"], "20");
});

test("App Attest v2 verifies exact UTF-8 signed payload bytes with the real assertion verifier", async () => {
  setTestEnv();
  process.env.APP_ATTEST_REQUIRED = "true";
  const challenge = await call(challengeHandler, makeReq());
  const signedPayload = `{"method":"POST", "path":"/api/translate", "body":{"text":"slash / 雪\\nline","nested":{"value":"✓"},"challenge":"${challenge.payload.challenge}"}}`;
  const fixture = assertionFixture(signedPayload);
  await registerFixtureKey("real-v2-key", fixture.publicKey);
  const calls = [];
  installTranslationMock(calls);
  const res = await call(translateHandler, makeReq({
    url: "/api/translate?ignored=query",
    body: { signedPayload },
    headers: { "x-app-attest-version": "2", "x-app-attest": appAttestHeader("real-v2-key", fixture.assertion) },
  }));
  assert.equal(res.statusCode, 200);
  assert.equal(calls.length, 1);
  assert.equal(parseTranslationUserPayload(calls[0]).text, "slash / 雪\nline");
});

test("App Attest v2 rejects endpoint and signed-payload tampering", async () => {
  setTestEnv();
  process.env.APP_ATTEST_REQUIRED = "true";
  const challenge = await call(challengeHandler, makeReq());
  const signedPayload = JSON.stringify({ method: "POST", path: "/api/translate", body: { text: "safe", challenge: challenge.payload.challenge } });
  const fixture = assertionFixture(signedPayload);
  await registerFixtureKey("tamper-key", fixture.publicKey);
  const headers = { "x-app-attest-version": "2", "x-app-attest": appAttestHeader("tamper-key", fixture.assertion) };
  const endpoint = await call(translateHandler, makeReq({ url: "/api/other", body: { signedPayload }, headers }));
  assert.equal(endpoint.statusCode, 401);
  const payload = await call(translateHandler, makeReq({ body: { signedPayload: signedPayload.replace("safe", "changed") }, headers }));
  assert.equal(payload.statusCode, 401);
});

test("concurrent identical App Attest assertions accept only one request", async () => {
  setTestEnv();
  process.env.APP_ATTEST_REQUIRED = "true";
  const challenge = await call(challengeHandler, makeReq());
  const signedPayload = JSON.stringify({ method: "POST", path: "/api/translate", body: { text: "once", challenge: challenge.payload.challenge } });
  const fixture = assertionFixture(signedPayload);
  await registerFixtureKey("replay-key", fixture.publicKey);
  installTranslationMock([]);
  const headers = { "x-app-attest-version": "2", "x-app-attest": appAttestHeader("replay-key", fixture.assertion) };
  const responses = await Promise.all([
    call(translateHandler, makeReq({ body: { signedPayload }, headers })),
    call(translateHandler, makeReq({ body: { signedPayload }, headers })),
  ]);
  assert.deepEqual(responses.map((response) => response.statusCode).sort(), [200, 401]);
});

test("App Attest Redis counter write failure returns 503 and uses GETDEL plus CAS", async () => {
  setTestEnv();
  process.env.APP_ATTEST_REQUIRED = "true";
  process.env.UPSTASH_REDIS_REST_URL = "https://redis.example";
  process.env.UPSTASH_REDIS_REST_TOKEN = "token";
  globalThis.__appAttestTestVerifier = { verifyAssertion: () => ({ signCount: 1 }) };
  const urls = [];
  globalThis.fetch = async (url) => {
    urls.push(url);
    if (url.includes("/getdel/")) return { ok: true, json: async () => ({ result: JSON.stringify({ challenge: "redis-challenge" }) }) };
    if (url.includes("/get/")) return { ok: true, json: async () => ({ result: JSON.stringify({ keyId: "redis-key", publicKey: "public", signCount: 0 }) }) };
    return { ok: true, json: async () => ({ result: "malformed" }) };
  };
  const response = await call(translateHandler, makeReq({
    body: { text: "hello", challenge: "redis-challenge" },
    headers: { "x-app-attest": appAttestHeader("redis-key", Buffer.from("assertion").toString("base64")) },
  }));
  assert.equal(response.statusCode, 503);
  assert.ok(urls.some((url) => url.includes("/getdel/")));
  assert.ok(urls.some((url) => url.includes("/eval/")));
});

test("missing App Attest registration returns unknown_app_attest_key", async () => {
  setTestEnv();
  process.env.APP_ATTEST_REQUIRED = "true";
  const challenge = await call(challengeHandler, makeReq());
  const response = await call(translateHandler, makeReq({
    body: { text: "hello", challenge: challenge.payload.challenge },
    headers: { "x-app-attest": appAttestHeader("missing", Buffer.from("assertion").toString("base64")) },
  }));
  assert.equal(response.statusCode, 401);
  assert.equal(response.payload.detail, "unknown_app_attest_key");
});

test("translate emits structured timing without request content", async () => {
  setTestEnv();
  const metrics = [];
  globalThis.__apiTimingTestSink = (metric) => metrics.push(metric);
  installTranslationMock([]);

  const res = await call(
    translateHandler,
    makeReq({
      body: { text: "private translation text" },
      headers: { authorization: "Bearer test-secret" },
    })
  );

  assert.equal(res.statusCode, 200);
  assert.match(res.headers["X-Request-ID"], /^[0-9a-f-]{36}$/);
  assert.equal(metrics.length, 1);
  assert.equal(metrics[0].event, "api_timing");
  assert.equal(metrics[0].operation, "translate");
  assert.equal(metrics[0].status, 200);
  assert.equal(metrics[0].model, "gpt-5.4-mini");
  assert.equal(metrics[0].tier, "standard");
  assert.equal(metrics[0].authMethod, "shared_secret");
  assert.equal(typeof metrics[0].timings.auth_ms, "number");
  assert.equal(typeof metrics[0].timings.rate_limit_ms, "number");
  assert.equal(typeof metrics[0].timings.openai_total_ms, "number");
  assert.equal(typeof metrics[0].timings.total_ms, "number");
  assert.doesNotMatch(JSON.stringify(metrics[0]), /private translation text/);
});

test("streaming translate records OpenAI first-token timing", async () => {
  setTestEnv();
  const metrics = [];
  globalThis.__apiTimingTestSink = (metric) => metrics.push(metric);
  globalThis.__openAITestClient = {
    chat: {
      completions: {
        create: async () => ({
          async *[Symbol.asyncIterator]() {
            yield {
              choices: [{
                delta: {
                  content: JSON.stringify({
                    correctedEnglish: "Hello",
                    japanese: "こんにちは",
                    reading: "",
                    vocabulary: [],
                  }),
                },
              }],
            };
          },
        }),
      },
    },
  };

  const res = await call(
    translateHandler,
    makeReq({
      body: { text: "hello", stream: true },
      headers: { authorization: "Bearer test-secret" },
    })
  );

  assert.equal(res.statusCode, 200);
  assert.equal(res.ended, true);
  assert.equal(metrics.length, 1);
  assert.equal(metrics[0].streaming, true);
  assert.equal(typeof metrics[0].timings.openai_connect_ms, "number");
  assert.equal(typeof metrics[0].timings.openai_first_token_ms, "number");
  assert.equal(typeof metrics[0].timings.openai_total_ms, "number");
});

test("different challenges with the same App Attest counter cannot both succeed", async () => {
  setTestEnv();
  process.env.APP_ATTEST_REQUIRED = "true";
  const keys = generateKeyPairSync("ec", { namedCurve: "prime256v1" });
  await registerFixtureKey("counter-key", keys.publicKey.export({ type: "spki", format: "pem" }));
  const requests = [];
  for (let index = 0; index < 2; index++) {
    const challenge = await call(challengeHandler, makeReq());
    const signedPayload = JSON.stringify({ method: "POST", path: "/api/translate", body: { text: "counter", challenge: challenge.payload.challenge } });
    requests.push(makeReq({ body: { signedPayload }, headers: {
      "x-app-attest-version": "2", "x-app-attest": appAttestHeader("counter-key", assertionFixture(signedPayload, 1, keys).assertion),
    } }));
  }
  installTranslationMock([]);
  const responses = await Promise.all(requests.map((request) => call(translateHandler, request)));
  assert.deepEqual(responses.map((response) => response.statusCode).sort(), [200, 401]);
  await registerFixtureKey("counter-key", keys.publicKey.export({ type: "spki", format: "pem" }));
  const challenge = await call(challengeHandler, makeReq());
  const signedPayload = JSON.stringify({ method: "POST", path: "/api/translate", body: { text: "counter", challenge: challenge.payload.challenge } });
  const replay = await call(translateHandler, makeReq({ body: { signedPayload }, headers: {
    "x-app-attest-version": "2", "x-app-attest": appAttestHeader("counter-key", assertionFixture(signedPayload, 1, keys).assertion),
  } }));
  assert.equal(replay.statusCode, 401, "registration must not reset the accepted counter");
});

test("unsigned or unsupported signed envelopes cannot use shared-secret fallback", async () => {
  setTestEnv();
  for (const version of [undefined, "2", "3"]) {
    const headers = { authorization: "Bearer test-secret" };
    if (version) headers["x-app-attest-version"] = version;
    const response = await call(translateHandler, makeReq({ body: { signedPayload: JSON.stringify({ method: "POST", path: "/api/translate", body: { text: "bypass" } }) }, headers }));
    assert.equal(response.statusCode, 401);
  }
});

test("malformed model responses never become successful translation or reply output", async () => {
  setTestEnv();
  for (const raw of ["{}", "[]", "plain text", '{"correctedEnglish":"ok","japanese":"","reading":"","vocabulary":[]}']) {
    globalThis.__openAITestClient = { chat: { completions: { create: async () => ({ choices: [{ message: { content: raw } }] }) } } };
    const response = await call(translateHandler, makeReq({ body: { text: "hello" }, headers: { authorization: "Bearer test-secret" } }));
    assert.equal(response.statusCode, 500);
    const reply = await call(suggestReplyHandler, makeReq({ body: { japanese: "こんにちは" }, headers: { authorization: "Bearer test-secret" } }));
    assert.equal(reply.statusCode, 502);
  }
});

test("disconnect aborts the provider stream and releases its free translation reservation", async () => {
  setTestEnv();
  let signal;
  let started;
  const ready = new Promise((resolve) => { started = resolve; });
  globalThis.__openAITestClient = { chat: { completions: { create: async (_request, options) => {
    signal = options.signal;
    started();
    return { async *[Symbol.asyncIterator]() {
      await new Promise((resolve, reject) => {
        if (signal.aborted) reject(new Error("aborted"));
        else signal.addEventListener("abort", () => reject(new Error("aborted")), { once: true });
      });
    } };
  } } } };
  const req = Object.assign(new EventEmitter(), makeReq({ body: { text: "cancel", stream: true, requestId: "cancelled-request" }, headers: { authorization: "Bearer test-secret" } }));
  const res = Object.assign(new EventEmitter(), makeRes());
  const pending = translateHandler(req, res);
  await ready;
  res.emit("close");
  await pending;
  assert.equal(signal.aborted, true);
  assert.equal(res.chunks.length, 0);
  assert.equal(res.listenerCount("close"), 0);
  installTranslationMock([]);
  const retried = await call(translateHandler, makeReq({ body: { text: "retry", requestId: "cancelled-request" }, headers: { authorization: "Bearer test-secret" } }));
  assert.equal(retried.statusCode, 200);
});
