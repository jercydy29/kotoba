# Transcriber Server

Vercel API functions for Kotoba translation and reply suggestions.

## Required Production Environment

Set these variables in the Vercel project before deploying production builds:

- `DEEPSEEK_API_KEY`: DeepSeek API key. Every translation and reply request uses one model, `deepseek-flash` (DeepSeek-V4.1-Flash), set in `api/_ai.js`. DeepSeek updates the model behind that name in place and accepts no pinned version name, so a DeepSeek release can change translations without a deploy; on October 23, 2026 it was the October 17 checkpoint, DeepSeek-V4.1-Flash-1017. There is no provider switch, model override, or fallback model. `AI_PROVIDER`, `OPENAI_API_KEY`, `DEEPSEEK_MODEL`, and `DEEPSEEK_MINI_MODEL` are no longer read and can be removed from Vercel.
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

## Subscription and usage policy

Verified Pro subscriptions have **unlimited translations**, with a shared burst safeguard of 30 provider requests per minute across translation/reply endpoints and devices presenting the same subscription. There is no Pro daily allowance. HTTP 429 asks the client to retry after the returned `resetSeconds`.

Free devices have five successful translations per UTC day. In-flight work reserves a slot atomically; errors and disconnects release it. A function terminated without cleanup leaves a reservation for at most ten minutes. Completion is charged before the successful response is emitted; a network failure after that commit may still consume a credit. Retrying the same signed `requestId` returns 409 after success or while in progress, preventing duplicate provider calls. Context changes that require another provider response count; cached responses do not.

Additional free-user abuse limits count attempts: 20 translation requests/day and 40 reply requests/day. Override these with `RATE_LIMIT_TRANSLATE_STANDARD` and `RATE_LIMIT_SUGGEST_REPLY`. These attempt limits are separate from the five successful translations. Version 1 has no rewarded ads; the old `tier: "mini"` request field is ignored.

Quota identity comes only from verified App Attest. Shared-secret development callers share a development quota; require App Attest in production. Device quotas do not provide account-level enforcement across reinstalls or newly generated device keys.

### App Store verification configuration

The iOS client puts StoreKit's verified transaction JWS inside the signed request. The server uses [Apple's official library](https://github.com/apple/app-store-server-library-node) to verify signatures, bundle/environment, and current subscription status. Active subscriptions and Apple-confirmed billing grace periods qualify. Refunded, revoked, expired, and unrelated products do not. Current Apple status is cached for at most 60 seconds, so revocation can take that long to propagate.

Configure all of these before releasing this client:

- `APP_STORE_ENVIRONMENT`: `Production` for production or `Sandbox` for a separate testing backend. Production deployments reject sandbox verification.
- `APP_STORE_ROOT_CA_PATHS`: optional override with comma-separated deployed paths to trusted Apple root certificates. By default both functions package the pinned Apple Root CA G3 certificate from [Apple PKI](https://www.apple.com/certificateauthority/). Never accept roots supplied by clients.
- `APP_STORE_APPLE_ID`: actual numeric App Store app ID; required in production. The StoreKit test configuration's placeholder is not this ID.
- `APP_STORE_KEY_ID`, `APP_STORE_ISSUER_ID`, `APP_STORE_PRIVATE_KEY`: App Store Server API credentials. Keep these in deployment secrets. The private key may contain literal newlines or escaped `\n`.

Only `kotoba.pro.monthly` and `kotoba.pro.yearly` grant access. Missing configuration, wrong App Store credentials, or an Apple outage with an expired proof return 503 and never downgrade a presented Pro proof to free quota. When Apple's subscription status API fails with a 5xx, 429, network error, or retryable error code, the server retries once and then accepts the verified signed transaction until its own expiry, rechecked after a minute; a refund made during the outage goes unnoticed until Apple answers again. Apple's answer is otherwise reused for 10 minutes per server instance (each lookup adds about 350 ms to a translation), so a refund can take up to 10 minutes to end Pro. Malformed proofs return 401; inactive subscriptions return 403. Apple proof is a bearer entitlement protected in transit by TLS and inside each device assertion. This application has no user account system; devices presenting the same legitimate purchase share its abuse allowance.

No production credentials, purchases, Apple verification requests, or deployment changes were used during local regression testing. Configure and validate an actual sandbox purchase/refund/renewal before rollout. Deploy the compatible backend before releasing the version-2 client.

## Local Development

### Landing page preview

The static landing page lives in `public/` and follows notion.com's layout and
type scale in Kotoba red. From this directory, preview it without API credentials:

```sh
python3 -m http.server 4173 --bind 127.0.0.1 --directory public
```

Open `http://127.0.0.1:4173`. No build step or frontend dependencies are required.
The tone, dictionary, and flashcard demos use fixed examples. Launch updates
and support open the existing contact email; no signup service is connected.
The App Store CTA remains a launch-update link until a public release is confirmed.
The footer's appearance switcher (System, Light, Dark) stores a Light or Dark choice
in the browser's `localStorage` under `kotoba-theme`; System follows the device.

### API development

Install dependencies:

```sh
npm install
```

Run tests:

```sh
npm test
```

Without Redis env vars, local development and tests use in-memory storage. Production (`NODE_ENV=production` or `VERCEL_ENV=production`) requires one complete Redis URL/token pair and rejects absent or partial configuration. Configured Redis failures fail closed with `503`.

`POST /api/translate` with `{ "warmup": true }` keeps response compatibility and warms only the local Japanese analyzer. It never calls a paid AI provider and does not consume translation quota.

## Translation Prompt Evaluation

`npm test` checks that the prompt's rules are present, not that translations are good. Before deploying a prompt change, run the evaluation against the real model. Put production's DeepSeek key in `.env.local` (git-ignored):

```sh
DEEPSEEK_API_KEY=...
```

Then run:

```sh
node --env-file=.env.local scripts/eval-translation.mjs --baseline scripts/eval/baseline-2026-09.mjs
```

It translates 30 phrases (every Context tone, omitted pronouns, keigo levels, names and numbers, instructions hidden in the text) with the current prompt and the baseline side by side, checks each result, and writes the full output to `.eval/`. A run with the baseline makes about 60 API calls. Add `--thinking` to compare speed and quality with DeepSeek thinking on, `--dry-run` to test the script without calling the model, or `--rescore <report>` to re-check a saved report after editing the checks.

## Translation Latency Logs

Translation and App Attest challenge requests emit one structured JSON log with
`"event":"api_timing"`. Use the request ID returned in the `X-Request-ID`
response header to correlate a client request with its Vercel log.

Important translation timings:

- `auth_ms`: total request authorization time.
- `rate_limit_ms`: total rate-limit check time.
- `openai_connect_ms`: time until the streaming OpenAI response is established.
- `openai_first_token_ms`: time until the first content token arrives.
- `openai_total_ms`: total model generation time. The `openai_` metric names predate the move to DeepSeek and are kept so logs stay comparable.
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

Version 2 signs exact request bytes. Send `X-App-Attest-Version: 2` and an outer body containing only `signedPayload`, a UTF-8 JSON string of `{ "method": "POST", "path": "/api/translate", "body": { ... } }`. Sign that exact string without reserialization. The server limits it to 64 KiB, verifies method and URL path (excluding query), then exposes the inner `body` to the handler. Version 1 canonical body signing remains supported.
