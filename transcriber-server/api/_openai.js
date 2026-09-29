import OpenAI from "openai";

const DEEPSEEK_BASE_URL = "https://api.deepseek.com";

// The privacy policy (public/privacy.html) names OpenAI as the processor of user text.
// Update it before switching production to another provider.
export function resolveAIProvider() {
  const provider = String(process.env.AI_PROVIDER || "openai").trim().toLowerCase();
  return provider === "deepseek" ? "deepseek" : "openai";
}

export function createOpenAIClient(provider = resolveAIProvider()) {
  if (globalThis.__openAITestClient) {
    return globalThis.__openAITestClient;
  }
  if (provider === "deepseek") {
    return new OpenAI({
      apiKey: process.env.DEEPSEEK_API_KEY,
      baseURL: process.env.DEEPSEEK_BASE_URL || DEEPSEEK_BASE_URL,
    });
  }
  return new OpenAI({ apiKey: process.env.OPENAI_API_KEY });
}

export function isAIProviderConfigured(provider = resolveAIProvider()) {
  return provider === "deepseek"
    ? Boolean(process.env.DEEPSEEK_API_KEY)
    : Boolean(process.env.OPENAI_API_KEY);
}

export function missingAIProviderKeyDetail(provider = resolveAIProvider()) {
  return provider === "deepseek" ? "missing_deepseek_api_key" : "missing_openai_api_key";
}

export function modelForProvider(provider, tier, defaults) {
  if (provider === "deepseek") {
    const standard = process.env.DEEPSEEK_MODEL || "deepseek-v4-pro";
    const mini = process.env.DEEPSEEK_MINI_MODEL || standard;
    return tier === "mini" ? mini : standard;
  }

  const standard = process.env.OPENAI_TRANSLATION_MODEL || process.env.OPENAI_MODEL || defaults.standard;
  const mini = process.env.OPENAI_TRANSLATION_MINI_MODEL || process.env.OPENAI_MINI_MODEL || defaults.mini;
  return tier === "mini" ? mini : standard;
}

export function completionOptionsForProvider(provider, options) {
  const normalized = { ...options };
  if (provider !== "deepseek") {
    return normalized;
  }

  if (normalized.response_format?.type === "json_schema") {
    normalized.response_format = { type: "json_object" };
  }
  if (normalized.max_completion_tokens !== undefined) {
    normalized.max_tokens = normalized.max_completion_tokens;
    delete normalized.max_completion_tokens;
  }
  if (normalized.thinking === undefined) {
    normalized.thinking = { type: "disabled" };
  }
  delete normalized.reasoning_effort;
  return normalized;
}
