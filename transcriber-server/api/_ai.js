import OpenAI from "openai";

// Every AI request goes to this one DeepSeek model. There is no provider switch,
// no model override, and no fallback model.
// The privacy policy (public/privacy.html) names DeepSeek as the processor of user text.
export const AI_PROVIDER = "deepseek";
export const AI_MODEL = "deepseek-flash";

const DEEPSEEK_BASE_URL = "https://api.deepseek.com";

export function createAIClient() {
  if (globalThis.__openAITestClient) {
    return globalThis.__openAITestClient;
  }
  // DeepSeek's API is OpenAI-compatible, so the OpenAI SDK is used as the client.
  return new OpenAI({ apiKey: process.env.DEEPSEEK_API_KEY, baseURL: DEEPSEEK_BASE_URL });
}

export function isAIConfigured() {
  return Boolean(process.env.DEEPSEEK_API_KEY);
}

export const MISSING_AI_KEY_DETAIL = "missing_deepseek_api_key";

// Chat completion options shared by every request. DeepSeek's JSON mode takes no
// schema, so each prompt must say "JSON" and show the object's shape. Thinking
// stays off: it adds latency these prompts don't need.
export function chatCompletionOptions(options) {
  return {
    model: AI_MODEL,
    response_format: { type: "json_object" },
    thinking: { type: "disabled" },
    ...options,
  };
}
