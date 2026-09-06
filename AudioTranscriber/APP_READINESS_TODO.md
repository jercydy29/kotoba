# App Readiness TODO

## Backend Security

- [x] Add server-side daily rate limits.
  - [x] Limit by verified App Attest device key when available.
  - [x] Add fallback limit by IP address.
  - [x] Track `translate:standard`, `translate:mini`, and `suggest-reply` separately.
  - [x] Return `429` with a clear error when the daily limit is reached.

- [x] Add persistent quota storage support.
  - [x] Add Upstash Redis / Vercel Redis REST support in code.
  - [x] Use Redis for daily counters when env vars are configured.
  - [x] Fail closed with `503` if Redis is configured but unavailable.

- [x] Add Apple App Attest backend support.
  - [x] Add endpoint to issue server challenges.
  - [x] Add endpoint to register/verify App Attest keys.
  - [x] Store verified public keys/sign counters server-side.
  - [x] Allow signed assertions for translation and suggest-reply requests.
  - [x] Add rollout flag so App Attest can be required after iOS testing.

- [x] Remove shared app secret from Swift production path.
  - [x] Remove shared-secret auth from Release API requests.
  - [x] Replace Release API requests with App Attest signed request headers.
  - [x] Add Debug-only shared-secret fallback for personal-team device testing.
  - [x] Keep Debug fallback secret out of Release binaries.

- [ ] Remove Debug fallback before production App Attest enforcement.

## Backend Tests

- [x] Add test harness for API handlers.
- [x] Test unauthorized requests.
- [x] Test successful standard translation request.
- [x] Test successful mini translation request.
- [x] Test standard translation rate limit.
- [x] Test mini translation rate limit.
- [x] Test suggest-reply rate limit.
- [x] Test App Attest key registration.
- [x] Test App Attest-required rejection.
- [x] Test valid App Attest request without shared secret.

## Backend Production Setup

- [ ] Set up Upstash Redis in Vercel.
- [ ] Add Redis env vars to Vercel:
  - [ ] `UPSTASH_REDIS_REST_URL`
  - [ ] `UPSTASH_REDIS_REST_TOKEN`
- [ ] Add App Attest env vars to Vercel:
  - [ ] `APP_ATTEST_TEAM_ID`
  - [ ] `APP_ATTEST_BUNDLE_ID`
  - [ ] `APP_ATTEST_ALLOW_DEVELOPMENT`
- [ ] Keep `APP_ATTEST_REQUIRED=false` until the new iOS build is tested on a real device.
- [ ] After real-device verification, set `APP_ATTEST_REQUIRED=true`.

## Backend Deploy

- [ ] Merge/rebase server work onto `main`.
- [ ] Confirm `main` includes translation tier support.
- [ ] Push server `main` to GitHub.
- [ ] Confirm Vercel production deploy succeeds.
- [ ] Smoke test production `/api/translate`.
- [ ] Smoke test production `/api/suggest-reply`.

## iOS Verification

- [x] Confirm iOS simulator build succeeds.
- [x] Confirm iOS test bundle build succeeds.
- [x] Confirm Debug physical iPhone build/install/launch works with personal-team signing.
- [x] Confirm Debug translation path no longer tries App Attest registration.
- [ ] Test App Attest flow on a physical iPhone.
- [ ] Confirm translation works without the old shared secret.
- [ ] Confirm suggest-reply works without the old shared secret.
- [ ] Confirm rate-limit errors display acceptably in the app.

## Monetization / v1 Scope

- [ ] Decide whether rewarded ads ship in v1.
- [ ] Either finish rewarded ads and connect reward credits to backend mini quota, or remove rewarded-credit logic for v1.

## iOS Release Prep

- [ ] Consolidate iOS work onto `main`.
- [ ] Configure App Store subscriptions.
- [ ] Configure TestFlight build metadata.
- [ ] Run Release archive.
- [ ] Run full smoke test on physical device.
