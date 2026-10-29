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

- [x] Remove Debug fallback before production App Attest enforcement (2026-10-02: Debug builds now use App Attest in the production environment, like Release).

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
- [x] Add App Attest env vars to Vercel (present in production on 2026-10-02):
  - [x] `APP_ATTEST_TEAM_ID`
  - [x] `APP_ATTEST_BUNDLE_ID`
  - [x] `APP_ATTEST_ALLOW_DEVELOPMENT`
- [x] Keep `APP_ATTEST_REQUIRED=false` until the new iOS build is tested on a real device (a Release build with a sandbox Pro purchase worked on the iPhone 16, October 2).
- [x] After real-device verification, set `APP_ATTEST_REQUIRED=true`. Confirmed on October 7: an unauthenticated production request gets `invalid_app_attest`, which the server only returns when App Attest is required.

## Backend Deploy

- [x] Merge/rebase server work onto `main` (the monorepo's `main` carries `transcriber-server/`, October 8, 2026).
- [x] Confirm `main` includes translation tier support (only `standard` remains since `translate:mini` was removed on October 2).
- [x] Push server `main` to GitHub. Production still deploys with the Vercel CLI, not from Git.
- [x] Confirm Vercel production deploy succeeds (2026-09-29, deployed with the Vercel CLI from `transcriber-server/`).
- [x] Smoke test production `/api/translate`.
- [x] Smoke test production `/api/suggest-reply`.

## iOS Verification

- [x] Confirm iOS simulator build succeeds.
- [x] Confirm iOS test bundle build succeeds.
- [x] Confirm Debug physical iPhone build/install/launch works with personal-team signing.
- [x] Confirm Debug translation path no longer tries App Attest registration.
- [x] Test App Attest flow on a physical iPhone (production log on October 8, 2026: `appAttest: verified`).
- [x] Confirm translation works without the old shared secret (same log: `authMethod: app_attest`).
- [x] Confirm suggest-reply works without the old shared secret (October 22, 2026: TestFlight build 1.0 (2), sandbox Pro trial, Reply returned a suggestion).
- [ ] Confirm rate-limit errors display acceptably in the app. On October 22, 2026 the free limit worked on the app side: the counter went from 4 to 0 and the next Translate opened the paywall. The server's `429` message for Pro users was not seen.

## Monetization / v1 Scope

- [x] Decide whether rewarded ads ship in v1: no (October 2, 2026).
- [x] Removed the rewarded-credit logic from the app and the `translate:mini` tier from the server (October 2, 2026).

## iOS Release Prep

- [x] Consolidate iOS work onto `main` (October 2, 2026).
- [x] iPhone only for v1 (`TARGETED_DEVICE_FAMILY = 1`, portrait on iPad), so App Store Connect needs iPhone screenshots only (October 2, 2026).
- [x] Configure App Store subscriptions (September 30 to October 1, 2026; each plan still needs a review screenshot).
- [x] App Store screenshots: 7 iPhone 6.9" images (1320×2868, no alpha) in `docs/appstore-screenshots/`, from the Figma file https://www.figma.com/design/rmIhLSp2WKT5l7Mz7BZjUj (page "Notion style v2", iPhone row) (October 2, 2026).
- [x] Draft App Store listing text and App Review notes: `docs/appstore-listing.md` (October 2, 2026). Paste into App Store Connect after confirming the free-trial wording.
- [ ] Configure TestFlight build metadata.
- [x] Run Release archive: the build (1.0) is on TestFlight (October 20, 2026).
- [x] Upload build 1.0 (2) (October 21, 2026): archived with `xcodebuild archive`, uploaded from Xcode Organizer. A command-line upload first failed with "Invalid credentials in keychain … missing Xcode-Username" and "App Store Connect access … is required"; Organizer showed the same error until the Apple account was signed in again.
- [x] Upload build 1.0 (3): the owner uploaded it on October 22, 2026. Archived the same day with `xcodebuild archive` (Release, `AudioTranscriber 2026-10-22, 22.01.xcarchive` in Xcode's Archives, 308 MB like build 2, pinned dictionary included). It carries the Session 3 fixes. Local `.ipa` export: 95 MB.
- [x] Upload build 1.0 (4): the owner uploaded it on October 23, 2026 (App Store Connect upload status Complete at 10:57). Archived the same day with `xcodebuild archive` (Release, `AudioTranscriber 2026-10-23, 10.52.xcarchive` in Xcode's Archives, 308 MB, pinned dictionary included). It adds the App Attest challenge prefetch and Refined English off by default, and replaces build 3 for the first submission.
- [x] Upload build 1.0 (5): on October 27, 2026 the owner chose to replace build 4 in the first submission with a build made with Xcode 27.1 (iOS 27.1 SDK), for iPhone Duo support and the App Store badge (build 4 used Xcode 27.0). It adds the iPhone Duo layout, the handwriting pad fix, the Home scroll fix (F1), the example-sentence fixes, and the rating prompt planned for 1.0.1. Build 4 stays in review until build 5 is uploaded, checked on the iPhone 16, and has iPhone Duo screenshots. Done on October 29, 2026: version 1.0 with build 5, the 7 iPhone Duo screenshots, and both Pro subscriptions are Waiting for Review.
- [ ] Version 1.0.1: automatic App Store rating prompt after the 3rd successful translation, at most once per version; a later version asks again only 2 weeks after the last request and after 3 more translations (October 23, 2026, uncommitted). Unit tests and an iPhone check passed; details in `docs/plans/feature-test-handoff.md` › Automatic rating prompt. Before uploading, set `MARKETING_VERSION` to 1.0.1 and raise the build number.
- [x] Run full smoke test on physical device. On October 22, 2026, TestFlight build 1.0 (2) on the iPhone 16 passed translation, the free counter and limit, the paywall from Reply, Favorites and the limit, paywall legal links, dictionary search, history, the Privacy Policy link, and, after starting a sandbox trial, Reply coach and saving favorites. The owner confirmed voice input (spoken English appeared as text), Listen (Japanese audio played), and onboarding after a reinstall the same day. Unconfirmed: on the dictionary word detail, the automation tree (XCUITest) still lists the covered header "Done" and the results list. That tree also lists views VoiceOver skips, so this is not a confirmed VoiceOver bug. `.accessibilityHidden` was added to the covered page (`DictionaryView.swift:200`) and the tree didn't change. The change still needs a real VoiceOver check.
- Second device pass on October 22, 2026 (developer build of 1.0 (2) plus the `DictionaryView.swift` change): Restore Purchases, Favorites and flashcards, all 9 tones, custom context, copy buttons, Cancel, the 500-character cap, Reply coach and its practice sheet, History, Dictionary (including handwriting and kanji stroke order), Settings, and all four import paths passed. Five bugs and the open items are listed in `docs/plans/feature-test-handoff.md` ("Session 2 results"). The worst: "Update existing cards" erases fields missing from the import file.
- Fixes for build 3 (October 22, 2026, uncommitted; each checked on the iPhone 16 except the handwriting download-failure message): import update keeps fields the file doesn't supply and counts unchanged rows as skipped; a multi-line paste into the phrase field becomes one line with spaces and doesn't translate, while Return still translates; Return in Add Card's Example fields moves to the next field; handwriting recognizes the drawing once the model download finishes; the Privacy Policy link opens `https://kotobajapanese.com/privacy` (verified identical to the old page with `curl`). Unit tests on the iPhone: 157 of 163 passed; the 6 failures are the known dictionary tests below. Also fixed and checked on the phone the same night: the custom context field gets the same paste/Return handling, and Return over selected text no longer deletes the selection. Details: `docs/plans/feature-test-handoff.md` ("Session 3").
- For sandbox testing a TestFlight build, sign out of Media & Purchases as well as signing in under Settings › Developer › Sandbox Apple Account; otherwise purchases stay on the real Apple ID. Sandbox tester: Kotoba Tester1 (`kimhenge754+kotoba1@gmail.com`, region Japan; the paywall showed euros anyway).

## App Review and Privacy

Researched September 28, 2026 against the current App Review Guidelines (3.1.2, 5.1.1(i), 5.1.2(i)) and cross-checked with Codex.

- [x] Paywall and Settings link Terms of Use (Apple standard EULA), Privacy Policy, and Manage subscription (`SubscriptionLinks` in `StoreKitManager.swift`).
- [ ] Decided against an in-app AI permission prompt (5.1.2(i) asks for explicit permission before sharing personal data with third-party AI). The privacy policy discloses DeepSeek. Revisit this: DeepSeek's Open Platform terms require the developer to get end users' consent (or have another legal basis) for processing their personal information. On October 7, 2026 the owner again chose to keep the onboarding agreement line as is ("By continuing, you agree to our Privacy Policy & Terms of Use."), without mentioning AI. If App Review rejects under 5.1.2(i), add a one-time system alert on the first Translate tap: "Translate with AI? Kotoba sends your text to DeepSeek to translate it." (Not Now / Allow).
- [x] App privacy manifest `PrivacyInfo.xcprivacy` (UserDefaults `CA92.1`; no tracking).
- [x] Purpose strings mention Apple speech processing; `ITSAppUsesNonExemptEncryption = NO`.
- [x] Server accepts App Review/TestFlight sandbox purchases in production (`_subscription.js`).
- [x] Pro keeps working through Apple status outages (October 8, 2026): Apple's status API answered 500 / `5000001` for a sandbox purchase and the app showed "Subscription verification is temporarily unavailable." The server now retries once, then trusts the verified signed transaction until its expiry. Wrong credentials still return 503.
- [ ] Before opening a public TestFlight link, add a separate device or daily limit for sandbox purchases; until then only invited testers and our sandbox accounts can use them.
- [x] Server logs no longer quote model output (translation text).
- [x] Removed the "Coming Soon" rating placeholder.
- [x] Fill `[DATE]`, `[OPERATOR LEGAL NAME]`, `[COUNTRY]` in `transcriber-server/public/privacy.html`.
- [x] Publish it: served by the Vercel project at `https://transcriber-gamma.vercel.app/privacy`. The app links there, and that address keeps working.
- [x] Domain (October 21, 2026): bought `kotobajapanese.com` on Vercel ($11.25 a year, auto-renew on, expires October 21, 2027) and attached it to the `transcriber` project. It serves the landing page and `/privacy` over HTTPS with a Let's Encrypt certificate that Vercel renews. `www.kotobajapanese.com` redirects to it with a 308. `kotoba-app.com` belongs to someone else; the owner never bought it.
- [x] Search engines (October 21, 2026): the landing page and privacy page name `kotobajapanese.com` as their canonical address, and `robots.txt` and `sitemap.xml` are live (commit a0af7d8, deployed with the Vercel CLI from a clean checkout; the API still answers `401 invalid_app_attest` without App Attest). Google Search Console has the Domain property `kotobajapanese.com`, verified with a DNS TXT record on Vercel DNS. After an indexing request, URL Inspection shows the homepage as "URL is on Google" and "Page is indexed".
- [ ] Recheck the sitemap in Search Console › Sitemaps. Right after submission it showed "Couldn't fetch" with 0 discovered pages, although the file returns 200 `application/xml` to Googlebot. If it still says that, run a live test of `https://kotobajapanese.com/sitemap.xml` in URL Inspection and resubmit.
- [ ] Optional: switch App Store Connect's support and marketing URLs to `https://kotobajapanese.com`. This needs no new build.
- [ ] Confirm `ekimheng.apps@gmail.com` receives mail (the support address in the app, privacy page, and website).
- [ ] The server always uses DeepSeek (`deepseek-flash`); there is no provider switch. Have the DeepSeek wording in `privacy.html` reviewed: DeepSeek publishes no API retention period and no commitment against training on API inputs. Update App Store Connect privacy answers to name DeepSeek.
- [ ] Confirm export compliance: `NO` assumes only exempt encryption (HTTPS, App Attest). ML Kit's SSZipArchive dependency includes AES zip support that Kotoba doesn't use.
- [x] Set `SubscriptionLinks.appStoreID` to 6817398004, which shows the Settings rating row (October 2, 2026). The link only opens a working page once the app is live.
- [ ] October 22, 2026, through Codex: saved the version 1.0 promotional text, description, keywords, Support and Marketing URLs (`https://kotobajapanese.com`), copyright, review contact and notes, and unchecked "Sign-in required". App Information has the subtitle, the Education category, and Privacy Policy URL `https://kotobajapanese.com/privacy`. The EULA is Apple's standard one. The owner published the App Privacy answers below the same day. The owner uploaded the 7 screenshots to the iPhone with Dynamic Island (large display) slot (7 of 10, in order 01 to 07); the medium slot rejects 1320×2868. The owner saved the age rating questionnaire: 4+ in 172 countries or regions, with regional equivalents for Brazil, Korea, and Vietnam. The owner kept profanity and drug/alcohol at a rating that came out 4+, although the bundled dictionary has 229 senses tagged vulgar and 388 that mention alcohol, tobacco, or drugs. If App Review asks for a re-rating, change Step 2 to Infrequent. Content Rights: the owner answered Yes (contains third-party content) and Yes (has the rights), based on the JMdict/KANJIDIC2, KanjiVG, and Tatoeba licenses and the in-app Credits. Subscription review screenshots: the owner uploaded `docs/appstore-review/subscription-paywall.png` (the paywall, 1320×2868; Apple rejected the 1178-wide crop as "The dimensions of one or more screenshots are wrong."). Still open: attaching a build, and selecting both subscriptions on the version page. Also on October 22: the owner declared trader status under the EU Digital Services Act (email and phone verified, document uploaded, and the Business page banner is gone). The Paid and Free Apps Agreements show Active from October 22, 2026 to September 29, 2027, and the updated Program License Agreement banner no longer shows on Business.
- [x] Submitted for App Review on October 23, 2026 at 13:49 JST through Codex, with the owner's approval: version 1.0 with build 1.0 (4), the Kotoba Pro group, and both subscriptions in one submission (ID `b2075fc9-4f37-4a15-820f-d74b36470d01`). Status: Waiting for Review (Apple says up to 48 hours). Release: automatic on approval. The version page has no subscriptions section for first-time subscriptions; they were added to the same draft with Add for Review on the group and on each subscription. Before submitting, the keywords, secondary category (Reference, previously empty), free-trial sentence, and the description's privacy link (now `https://kotobajapanese.com/privacy`) were updated; see `docs/appstore-aso-research.md`.
- [ ] App Store Connect: Privacy Policy URL; leave the custom EULA empty (Apple standard EULA) and mention it in the description; both subscriptions attached to the first version for review.
- [ ] App Store Connect App Privacy answers (tracking: No):
  - Linked to you: Identifiers › Device ID (App Functionality, Analytics); Purchases › Purchase History (App Functionality).
  - Not linked: User Content › Other User Content (App Functionality, Analytics); Usage Data › Product Interaction; Diagnostics › Performance Data, Other Diagnostic Data; Other Data (all Analytics and App Functionality, from Google ML Kit).
  - Compare with Xcode's privacy report (Organizer › archive › Generate Privacy Report) before submitting.
- [x] No rewarded ads or AdMob in v1, so tracking, ATT, the manifest, and the policy stay as they are.
- [x] Credit the bundled data and libraries: Settings › About › Credits names JMdict/KANJIDIC2 (EDRDG, CC BY-SA 4.0), KanjiVG (CC BY-SA 3.0), Tatoeba (CC BY 2.0 FR), Inter, Lucide, GRDB, Zstandard, and ML Kit, with links (October 7, 2026).

## Known test failures

- Six `DictionaryDatabaseSearchTests` (12 assertions) fail on iOS 27, the same six recorded before the redesign: search order for "easy", "so", and one exact-match case, and three furigana-tokenizer cases (来ます, 念のため, 何を). The tokenizer cases cover the on-device fallback only; translations get readings from the server and example sentences from the dictionary. Not a release blocker.
- iOS 27 simulators are arm64 only and ML Kit has no arm64 simulator slice, so the workspace can't run on them. Run the suite from a scratch copy without CocoaPods (drop `libPods`, the Pods xcconfigs, the `[CP]` phases, and the arm64 simulator exclusion; ML Kit is skipped by `#if canImport`) on the Kotoba UI QA simulator, with `-test-timeouts-enabled YES`. On October 7, 2026: 150 passed, 7 failed (the six above, plus the next item).
- Faster: run the workspace directly on the paired iPhone 16 (`-destination id=00008140-001115240C40801C`); iPhone Mirroring can stay connected. Skip the five `DictionaryDatabaseSearchTests/testSearchHistory…` tests, which clear the app's real dictionary search history (`SearchHistoryStore.shared`); the other 55 dictionary tests run there with the same six known failures. `PaywallStoreKitTests` (8 tests) can't run on the phone: `SKTestSession` can't find `Kotoba.storekit`, a path on the Mac, so each test throws "File not found" in `setUp` and then crashes in `tearDown` on the missing session; run them on the simulator. The subscription flag and search history were unchanged after that run (the app's preferences were compared before and after). The remaining classes use temporary storage. On October 21, 2026: 99 tests passed in 47 seconds, while the same run on the simulator spent about 20 minutes starting up.
- Pro rechecks itself (October 8, 2026): a subscription that ended while the app was open kept showing Pro, while requests went out without proof and the server answered "Your five free translations are used for today" (seen with a sandbox subscription on the iPhone). The app now rechecks at the expiry time, on returning to the app, and when the server reports `free_quota_exhausted` or `subscription_inactive`. `PaywallStoreKitTests` covers all three; the expiry test fails without the timer.
- `PaywallStoreKitTests.testLoadsBothPlansWithLocalizedPricesAndVerifiedTrialEligibility` fails in a full run because it runs after a test that buys the monthly plan, and the StoreKit test session still counts the trial as used. It passes on its own.
