# Transcriber Server

Vercel API functions for Kotoba translation and reply suggestions.

## Required Production Environment

Set these variables in the Vercel project before deploying production builds:

- `AI_PROVIDER`: optional provider selector. Defaults to `openai`; set to `deepseek` to use DeepSeek.
- `OPENAI_API_KEY`: OpenAI API key used when `AI_PROVIDER` is unset or `openai`.
- `DEEPSEEK_API_KEY`: DeepSeek API key used when `AI_PROVIDER=deepseek`.
- `DEEPSEEK_MODEL`: optional DeepSeek model override. Defaults to `deepseek-v4-pro`.
- `DEEPSEEK_MINI_MODEL`: optional DeepSeek model override for mini-tier translation requests. Defaults to `DEEPSEEK_MODEL`.
- `APP_SECRET`: current shared app secret. This is temporary and should be removed after App Attest is live.
- `UPSTASH_REDIS_REST_URL`: Upstash Redis REST URL from the Vercel Upstash integration.
- `UPSTASH_REDIS_REST_TOKEN`: Upstash Redis REST token from the Vercel Upstash integration.
- `APP_ATTEST_TEAM_ID`: Apple Developer Team ID. Current app default is `M8UKN2S624`.
- `APP_ATTEST_BUNDLE_ID`: iOS bundle identifier. Current app default is `com.jercydy.kotoba`.
- `APP_ATTEST_REQUIRED`: set to `true` only after the iOS app sends App Attest assertions.
- `APP_ATTEST_ALLOW_DEVELOPMENT`: set to `true` only for development/testing environments that need Apple App Attest development attestations.

The rate limiter also supports Vercel's legacy Redis env names:

- `KV_REST_API_URL`
- `KV_REST_API_TOKEN`

Prefer the `UPSTASH_REDIS_*` names for new setup.

## Daily API Limits

Defaults:

- `translate:standard`: 20 requests per day
- `translate:mini`: 60 requests per day
- `suggest-reply`: 40 requests per day

Override them in Vercel if needed:

- `RATE_LIMIT_TRANSLATE_STANDARD`
- `RATE_LIMIT_TRANSLATE_MINI`
- `RATE_LIMIT_SUGGEST_REPLY`

Limits reset at midnight UTC. Production should have Upstash Redis configured. If Redis env vars are configured but Redis is unavailable, API requests fail closed with `503` so OpenAI credits are not spent without quota tracking.

## Local Development

Install dependencies:

```sh
npm install
```

Run tests:

```sh
npm test
```

Without Redis env vars, local development and tests use an in-memory counter. This is only for local testing; it is not enough for production Vercel serverless functions.

## Translation Latency Logs

Translation and App Attest challenge requests emit one structured JSON log with
`"event":"api_timing"`. Use the request ID returned in the `X-Request-ID`
response header to correlate a client request with its Vercel log.

Important translation timings:

- `auth_ms`: total request authorization time.
- `rate_limit_ms`: total rate-limit check time.
- `openai_connect_ms`: time until the streaming OpenAI response is established.
- `openai_first_token_ms`: time until the first content token arrives.
- `openai_total_ms`: total OpenAI generation time.
- `furigana_ms`: Sudachi tokenization time.
- `total_ms`: total handler time after module initialization.

`instanceFirstRequest`, `instanceAgeMs`, `processUptimeMs`, and `region` help
compare likely cold requests with warm requests. Logs include request metadata
such as provider, model, tier, and `furiganaMode`. A cold analyzer uses
`client_fallback` so the response is not blocked while Sudachi warms in the
background; later requests can use `server`. Logs never include translation
text or App Attest credentials.

## App Attest API

App Attest is available behind a rollout flag so the current app does not break before the Swift client is updated.

Endpoints:

- `GET /api/app-attest-challenge`
- `POST /api/app-attest-challenge`
- `POST /api/app-attest-register`

Registration flow:

1. The app requests `/api/app-attest-challenge`.
2. The app generates an App Attest key.
3. The app calls `DCAppAttestService.attestKey` with `SHA256(challenge)`.
4. The app posts this body to `/api/app-attest-register`:

```json
{
  "keyId": "apple-generated-key-id",
  "challenge": "server-challenge",
  "attestation": "base64-attestation"
}
```

Request assertion flow:

1. The app requests a fresh `/api/app-attest-challenge`.
2. The app includes that `challenge` in the API request body.
3. The app signs a canonical JSON representation of the request body with sorted object keys.
4. The app sends this header:

```text
X-App-Attest: base64(json({ "keyId": "...", "assertion": "base64-assertion" }))
```

During rollout, requests can still authenticate with `Authorization: Bearer ${APP_SECRET}`. Once Swift sends assertions reliably, set `APP_ATTEST_REQUIRED=true`; at that point the shared secret alone is no longer enough.
