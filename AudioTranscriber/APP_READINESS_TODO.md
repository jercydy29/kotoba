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

- [x] Set up Upstash Redis in Vercel (2026-09-29, `upstash-kv-crimson-book`).
- [x] Add Redis env vars to Vercel: the integration set `KV_REST_API_URL` and `KV_REST_API_TOKEN`, which the server also accepts.
- [ ] Add App Attest env vars to Vercel:
  - [ ] `APP_ATTEST_TEAM_ID`
  - [ ] `APP_ATTEST_BUNDLE_ID`
  - [ ] `APP_ATTEST_ALLOW_DEVELOPMENT`
- [ ] Keep `APP_ATTEST_REQUIRED=false` until the new iOS build is tested on a real device.
- [ ] After real-device verification, set `APP_ATTEST_REQUIRED=true`.
- [ ] Add App Store Server API env vars to Vercel (see `transcriber-server/README.md`): `APP_STORE_ENVIRONMENT=Production`, `APP_STORE_APPLE_ID`, `APP_STORE_KEY_ID`, `APP_STORE_ISSUER_ID`, `APP_STORE_PRIVATE_KEY`. Until they're set, every request that carries a Pro subscription fails with 503 ("Subscription verification is temporarily unavailable"), including App Review's sandbox purchase. `APP_STORE_APPLE_ID` exists only after the app is created in App Store Connect.

## Backend Deploy

- [ ] Merge/rebase server work onto `main`.
- [ ] Confirm `main` includes translation tier support.
- [ ] Push server `main` to GitHub.
- [x] Confirm Vercel production deploy succeeds (2026-09-29, deployed with the Vercel CLI from `transcriber-server/`).
- [x] Smoke test production `/api/translate`.
- [x] Smoke test production `/api/suggest-reply`.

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
  - As of October 2, 2026, no ad can run: nothing calls `RewardedOverflow.grantAdReward`, and `.needsReward` falls back to the paywall in `ContentView`. Shipping as-is means free users get five translations a day, then the paywall.
- [ ] Either finish rewarded ads and connect reward credits to backend mini quota, or remove rewarded-credit logic for v1.

## iOS Release Prep

- [ ] Consolidate iOS work onto `main`.
- [ ] Configure App Store subscriptions.
- [ ] Configure TestFlight build metadata.
- [ ] Run Release archive.
- [ ] Run full smoke test on physical device.
- [x] Ship v1 on iPhone only (October 2, 2026): `TARGETED_DEVICE_FAMILY = 1`, and the iPad orientation list is portrait only, so an iPad running the iPhone version stays in portrait like the iPhone. iPad layouts were never tested, and an iPad build would need iPad screenshots and its own review.

## App Review and Privacy

Researched September 28, 2026 against the current App Review Guidelines (3.1.2, 5.1.1(i), 5.1.2(i)) and cross-checked with Codex.

- [x] Paywall and Settings link Terms of Use (Apple standard EULA), Privacy Policy, and Manage subscription (`SubscriptionLinks` in `StoreKitManager.swift`).
- [x] In-app AI agreement (5.1.2(i) asks for explicit permission before sharing personal data with third-party AI, and DeepSeek's Open Platform terms require the developer to get end users' consent or have another legal basis). Since September 30, 2026, the last onboarding page's Start button is the agreement, under "By continuing, you agree to our Privacy Policy & Terms of Use." No translation, suggested reply, or Reply Coach request is sent without it. Settings can withdraw it, and then a "Turn translation back on?" sheet asks again before the next request. Since October 2, 2026, the last page and that sheet both say Kotoba sends your text to DeepSeek, an AI service.
  - [ ] Build and check the October 2 wording on the iPhone, including the last onboarding page at accessibility text sizes. It was written in a cloud session without Xcode.
  - If App Review still rejects under 5.1.2(i), add a separate Not Now / Allow choice instead of treating Start as the agreement.
- [x] App privacy manifest `PrivacyInfo.xcprivacy` (UserDefaults `CA92.1`; no tracking).
- [x] Purpose strings mention Apple speech processing; `ITSAppUsesNonExemptEncryption = NO`.
- [x] Server accepts App Review/TestFlight sandbox purchases in production (`_subscription.js`).
- [ ] Before opening a public TestFlight link, add a separate device or daily limit for sandbox purchases; until then only invited testers and our sandbox accounts can use them.
- [x] Server logs no longer quote model output (translation text).
- [x] Removed the "Coming Soon" rating placeholder.
- [x] Fill `[DATE]`, `[OPERATOR LEGAL NAME]`, `[COUNTRY]` in `transcriber-server/public/privacy.html`.
- [x] Publish it: served by the Vercel project at `https://transcriber-gamma.vercel.app/privacy`. The app links there. `kotoba-app.com` is registered at Cloudflare, but not in either of the owner's known Cloudflare accounts, so it isn't used.
- [ ] Confirm `ekimheng.apps@gmail.com` receives mail (the support address in the app, privacy page, and website).
- [ ] The server always uses DeepSeek (`deepseek-flash`); there is no provider switch. Have the DeepSeek wording in `privacy.html` reviewed: DeepSeek publishes no API retention period and no commitment against training on API inputs. Update App Store Connect privacy answers to name DeepSeek.
- [ ] Confirm export compliance: `NO` assumes only exempt encryption (HTTPS, App Attest). ML Kit's SSZipArchive dependency includes AES zip support that Kotoba doesn't use.
- [ ] After the app exists in App Store Connect, set `SubscriptionLinks.appStoreID` to show the rating row.
- [ ] App Store Connect: Privacy Policy URL; leave the custom EULA empty (Apple standard EULA) and mention it in the description; both subscriptions attached to the first version for review.
- [ ] App Store Connect App Privacy answers (tracking: No):
  - Linked to you: Identifiers › Device ID (App Functionality, Analytics); Purchases › Purchase History (App Functionality).
  - Not linked: User Content › Other User Content (App Functionality, Analytics); Usage Data › Product Interaction; Diagnostics › Performance Data, Other Diagnostic Data; Other Data (all Analytics and App Functionality, from Google ML Kit).
  - Compare with Xcode's privacy report (Organizer › archive › Generate Privacy Report) before submitting.
- [ ] Decide on rewarded ads before adding AdMob: it would change tracking, ATT, the manifest, and the policy.
