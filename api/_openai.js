import OpenAI from "openai";

export function createOpenAIClient() {
  if (globalThis.__openAITestClient) {
    return globalThis.__openAITestClient;
  }
  return new OpenAI({ apiKey: process.env.OPENAI_API_KEY });
}
