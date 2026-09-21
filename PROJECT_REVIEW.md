# Kotoba project review

Reviewed 2026-09-20. Scope: the active Swift iOS application, backend API, landing page, dictionary generation, persistence, purchase flow, and build/test configuration. The retained `AudioTranscriber/server/` is not the active backend. This section records the initial review before source changes. Implementation progress and release prerequisites are recorded in `PROJECT_FIXES.md`.

## Overall assessment

The project has useful foundations: offline dictionary search, structured translation output, streaming previews, StoreKit verification on the device, request timing, and meaningful regression tests. Keep these foundations.

The highest-value work is production hardening. Authentication has reproducible correctness and replay defects. Subscription promises do not match backend behavior. Failure paths consume quota or leave clients unable to recover. Build setup depends on local state. Address these before expanding features or redesigning screens.

The code also concentrates too much behavior in views. Refactor incrementally after covering these failures with tests; a wholesale rewrite would discard working behavior without solving the release risks first.

## Verification performed

- `npm test` in `transcriber-server/`: **37 passed, 0 failed**.
- Foundation serialization probe: `.sortedKeys` emits `tea\/coffee`; JavaScript serialization emits `tea/coffee`.
- Local cryptographic assertion probe using a generated EC key and the installed real assertion verifier: the JavaScript payload passed; the Swift-style escaped payload failed with `invalid signature`. Registration was stubbed to install the local public key; no Apple attestation service was contacted.
- Concurrent replay probe with that real assertion verifier: two identical assertions were both accepted. This demonstrates a state-management race, not a break in the cryptography.
- Rate-limit probe: a second request from the same IP was blocked, but adding a new unverified `x-app-attest-key-id` made the request eligible again.
- Warmup probe: after exhausting standard quota, three warmup requests returned HTTP 200 and made three provider calls. Provider calls were mocked; no paid API was called.
- Redis failure probe: a mocked HTTP 200 response containing an error object fell back to process memory and allowed the request.
- iOS baseline `build-for-testing` failed under **Xcode 27.0, build 27A266a**, because installed CocoaPods targets specify unsupported deployment versions, including iOS 9.0, 10.0, and 12.0.
- The same Debug app and test bundle **compiled successfully** with a command-line-only `IPHONEOS_DEPLOYMENT_TARGET=16.0` override. No project configuration was edited.
- No concrete iOS simulator destination was available. The 107 declared XCTest methods were **not executed**. Physical-device App Attest, StoreKit sandbox purchases, Release archive/signing, deployed environment variables, and visual UI behavior remain unverified.

Build command used:

```sh
xcodebuild build-for-testing \
  -workspace AudioTranscriber/AudioTranscriber.xcworkspace \
  -scheme AudioTranscriber \
  -destination 'generic/platform=iOS Simulator' \
  -derivedDataPath /tmp/kotoba-review-build \
  CODE_SIGNING_ALLOWED=NO
```

The diagnostic retry added `IPHONEOS_DEPLOYMENT_TARGET=16.0`.

## High-priority changes

### 1. Use identical signed request bytes on iOS and the server — P1

Evidence: [AppAttestClient.swift:152](/Users/jercydy/ClaudeCode/temp/AudioTranscriber/AudioTranscriber/AppAttestClient.swift:152), [_app-attest.js:132](/Users/jercydy/ClaudeCode/temp/transcriber-server/api/_app-attest.js:132), [_app-attest.js:191](/Users/jercydy/ClaudeCode/temp/transcriber-server/api/_app-attest.js:191).

The client hashes Foundation JSON, while the backend reparses and serializes the body using JavaScript. Their escaping differs. An ordinary slash in input, context, or a conversation message changes the signed bytes and causes Release requests to fail authentication. Debug builds always use shared-secret authentication, hiding this defect.

Define one byte-level signing protocol. Prefer verifying the exact transmitted body bytes, with appropriate endpoint binding, or implement a rigorously shared canonical format. Add cross-language fixtures for slashes, URLs, Unicode, newlines, and nested messages. A slash-escaping adjustment alone should not be treated as a complete canonicalization specification.

### 2. Make challenge consumption and assertion counters atomic — P1

Evidence: [_app-attest.js:82](/Users/jercydy/ClaudeCode/temp/transcriber-server/api/_app-attest.js:82), [_app-attest.js:178](/Users/jercydy/ClaudeCode/temp/transcriber-server/api/_app-attest.js:178).

Challenge consumption uses separate read and delete operations. Counter verification uses separate read and write operations. Concurrent copies of one signed request can both read the challenge and old counter, pass verification, and reach billable work. Concurrent different assertions can also overwrite a newer counter with an older value.

Consume challenges atomically. Commit counter advances using compare-and-set or a Redis script, and reject requests whose atomic commit fails. Serialize client signed-request dispatch where needed so legitimate requests do not arrive out of counter order. Add concurrent duplicate and out-of-order tests.

### 3. Connect subscriptions and usage policy to the backend — P1

Evidence: [_rate-limit.js:4](/Users/jercydy/ClaudeCode/temp/transcriber-server/api/_rate-limit.js:4), [PaywallView.swift:226](/Users/jercydy/ClaudeCode/temp/AudioTranscriber/AudioTranscriber/PaywallView.swift:226), [FreeTranslationQuota.swift:5](/Users/jercydy/ClaudeCode/temp/AudioTranscriber/AudioTranscriber/FreeTranslationQuota.swift:5).

The paywall advertises unlimited translations and no daily restrictions. The backend has no subscription verification or subscription-specific quota. With defaults, every verified device gets 20 standard translations and 40 suggestions daily, including paying customers. Raising those environment limits raises them for free users too.

Free usage is also inconsistent: the client grants five daily translations using local calendar days; the backend allows 20 standard requests and resets at midnight UTC. Tone retranslations skip the client quota but consume the backend quota.

Define one product policy, verify purchase entitlement on the backend, and return authoritative remaining usage and reset time. Distinguish commercial usage allowances from protective abuse limits. Make paywall and website promises match actual behavior.

### 4. Remove caller-selected quota identities — P1 during shared-secret rollout

Evidence: [_rate-limit.js:42](/Users/jercydy/ClaudeCode/temp/transcriber-server/api/_rate-limit.js:42), [_auth.js:24](/Users/jercydy/ClaudeCode/temp/transcriber-server/api/_auth.js:24), [AppAttestClient.swift:41](/Users/jercydy/ClaudeCode/temp/AudioTranscriber/AudioTranscriber/AppAttestClient.swift:41).

Without a verified App Attest identity, the rate limiter trusts `x-app-attest-key-id`. A caller already authorized through the shared-secret path can choose a fresh value for every request and evade the daily quota. This does not bypass required App Attest authentication; it breaks the supported rollout/fallback path.

Use only the identity produced by successful verification, otherwise a trusted network identity. Remove the unverified header fallback. The Debug secret is committed in source; rotate it if deployed, remove shared-secret access from production after testing, and use a separate development environment.

### 5. Put provider warmup behind a server-side budget — P1

Evidence: [translate.js:669](/Users/jercydy/ClaudeCode/temp/transcriber-server/api/translate.js:669), [translate.js:805](/Users/jercydy/ClaudeCode/temp/transcriber-server/api/translate.js:805), [translate.js:900](/Users/jercydy/ClaudeCode/temp/transcriber-server/api/translate.js:900).

Authenticated `warmup: true` requests perform real model completions before reaching any rate-limit check. They remain available after normal quota is exhausted. The five-minute client cooldown is not a server security or cost boundary.

Remove paid model warmups unless measurements justify them. Otherwise enforce a small shared server budget, deduplicate concurrent warmups, and rate-limit challenge/registration traffic separately. Add explicit provider timeouts, output limits, and cost metrics to billable operations.

### 6. Fail closed for every configured Redis failure — P1

Evidence: [_redis.js:15](/Users/jercydy/ClaudeCode/temp/transcriber-server/api/_redis.js:15), [_rate-limit.js:53](/Users/jercydy/ClaudeCode/temp/transcriber-server/api/_rate-limit.js:53), [_rate-limit.js:107](/Users/jercydy/ClaudeCode/temp/transcriber-server/api/_rate-limit.js:107).

Only HTTP failures throw. An error object or missing/invalid result in a successful HTTP response falls through to in-memory quota tracking. Each serverless instance then has its own allowance. Missing or partial Redis environment configuration also silently selects memory.

Validate Redis command responses and result types, set a bounded timeout, and require complete durable-store configuration in production. Allow memory storage only in an explicit local/test mode. Make increment-plus-expiry atomic. Return a controlled 503 for storage failures in authentication as well as quota checks.

### 7. Recover automatically when a registered App Attest key disappears — P1

Evidence: [_app-attest.js:7](/Users/jercydy/ClaudeCode/temp/transcriber-server/api/_app-attest.js:7), [AppAttestClient.swift:68](/Users/jercydy/ClaudeCode/temp/AudioTranscriber/AudioTranscriber/AppAttestClient.swift:68), [TranslationService.swift:241](/Users/jercydy/ClaudeCode/temp/AudioTranscriber/AudioTranscriber/TranslationService.swift:241).

Server key records expire after 120 days without renewal. The client retains its key ID indefinitely and does not clear it after an unknown-key response. A returning user can generate valid local assertions forever while the server rejects them forever. A Redis reset produces the same failure.

Return a specific recovery code for unknown registrations. Invalidate the cached registration, coordinate one new registration, then retry once with a fresh challenge. Avoid unbounded registration loops and distinguish transient service failures from invalid keys.

### 8. Make builds reproducible from a clean checkout — P1 for release preparation

Evidence: [Podfile:1](/Users/jercydy/ClaudeCode/temp/AudioTranscriber/Podfile:1), [.gitignore](/Users/jercydy/ClaudeCode/temp/AudioTranscriber/.gitignore), [DictionaryDatabase.swift:1063](/Users/jercydy/ClaudeCode/temp/AudioTranscriber/AudioTranscriber/DictionaryDatabase.swift:1063), [build_dictionary_db.py:36](/Users/jercydy/ClaudeCode/temp/AudioTranscriber/scripts/build_dictionary_db.py:36).

The baseline test build fails with the installed Xcode/Pods combination. A deployment-target override permits compilation, confirming a configuration problem rather than an observed Swift compile failure.

The required 255 MB dictionary exists locally but is ignored by Git. A generator exists, but the root setup instructions do not explain producing it. Downloads use mutable source exports and have no checksum verification. The Xcode project expects the generated file, and dictionary initialization uses `fatalError` if the resource is missing or invalid.

Pin and document the supported Xcode, CocoaPods, Node, Python, and dictionary tooling. Resolve Pod deployment targets through supported dependency/configuration changes. Provide one bootstrap command that downloads a versioned, checksummed database or builds one from pinned inputs. Build from a clean checkout in CI, validate database schema/content, and compile Debug and Release. Update the root README to use the CocoaPods workspace.

## Correctness and reliability changes

### 9. Charge quota only according to an explicit success policy — P2

Evidence: [ContentView.swift:1778](/Users/jercydy/ClaudeCode/temp/AudioTranscriber/AudioTranscriber/ContentView.swift:1778), [ContentView.swift:1800](/Users/jercydy/ClaudeCode/temp/AudioTranscriber/AudioTranscriber/ContentView.swift:1800).

The client consumes free or rewarded usage before authentication, input validation by the server, and network completion. No rollback exists. Five offline attempts can use all five free translations without returning one result. Inputs exceeding the server's 500-character limit also consume local usage.

Validate input before submitting. Separate abuse-attempt counters from customer credits. Use a request ID with server reservation/commit or another idempotent usage policy, and settle the client display from the server response. Define how retries, cancellations, cached results, and tone variants count.

### 10. Make cancellation stop underlying work — P2

Evidence: [SuggestReplyService.swift:44](/Users/jercydy/ClaudeCode/temp/AudioTranscriber/AudioTranscriber/SuggestReplyService.swift:44), [SuggestReplyService.swift:182](/Users/jercydy/ClaudeCode/temp/AudioTranscriber/AudioTranscriber/SuggestReplyService.swift:182), [translate.js:955](/Users/jercydy/ClaudeCode/temp/transcriber-server/api/translate.js:955).

Both reply services declare `currentTask`, but never assign the request task to it. `cancel()` suppresses stale UI updates while the network request continues. The streaming backend also keeps generating after a client disconnect; catching write failures does not abort the provider stream.

Give request tasks clear ownership and propagate cancellation to URLSession and the provider operation. Keep request-generation checks for stale responses. Test cancelling during authentication, generation, and navigation.

### 11. Store learning data in durable, versioned storage — P2

Evidence: [FavoritesStore.swift:443](/Users/jercydy/ClaudeCode/temp/AudioTranscriber/AudioTranscriber/FavoritesStore.swift:443), [FavoritesStore.swift:461](/Users/jercydy/ClaudeCode/temp/AudioTranscriber/AudioTranscriber/FavoritesStore.swift:461), [FavoritesView.swift:538](/Users/jercydy/ClaudeCode/temp/AudioTranscriber/AudioTranscriber/FavoritesView.swift:538).

Favorites and decks are encoded as entire arrays in UserDefaults, with errors silently ignored. If deck decoding fails, `load()` continues to `syncSavedWordsDeck()`, which saves a replacement deck collection over the unreadable data. This destroys the opportunity to recover custom decks. CSV import also loads and parses the entire file synchronously without a file-size or row limit.

Use a separate writable database, for example through the already-adopted GRDB, with schema migrations and transactions. Preserve undecodable data for recovery, report failures, and provide export. Move bounded import/parsing off the main actor and use indexed duplicate detection for large decks.

### 12. Check free-trial eligibility before advertising a trial — P2

Evidence: [PaywallView.swift:193](/Users/jercydy/ClaudeCode/temp/AudioTranscriber/AudioTranscriber/PaywallView.swift:193).

The button and price detail depend only on whether the product defines an introductory offer. They do not check whether this customer is eligible. A returning subscriber can see “Start free trial” even when the purchase will use the regular price.

Query eligibility and render the actual applicable offer. Display a clear retry state when products fail to load instead of showing fallback dollar prices alongside a disabled purchase button.

### 13. Validate model output before returning success — P2

Evidence: [translate.js:756](/Users/jercydy/ClaudeCode/temp/transcriber-server/api/translate.js:756), [suggest-reply.js:187](/Users/jercydy/ClaudeCode/temp/transcriber-server/api/suggest-reply.js:187).

Translation parsing accepts an arbitrary JSON object and converts missing fields to empty strings. Suggestion parsing falls back to returning malformed raw model output as the reply. These cases can appear successful to the client and enter history. The DeepSeek adapter uses JSON-object mode, so application-level validation is especially necessary.

Validate required nonempty fields and bounded lengths after parsing. Return a consistent typed error when validation fails. Use a bounded retry only where appropriate, and do not cache invalid output or charge it as a successful customer operation.

### 14. Invalidate submitted dictionary searches when input is cleared — P2

Evidence: [DictionaryView.swift:1569](/Users/jercydy/ClaudeCode/temp/AudioTranscriber/AudioTranscriber/DictionaryView.swift:1569), [DictionaryView.swift:1580](/Users/jercydy/ClaudeCode/temp/AudioTranscriber/AudioTranscriber/DictionaryView.swift:1580), [DictionaryView.swift:1608](/Users/jercydy/ClaudeCode/temp/AudioTranscriber/AudioTranscriber/DictionaryView.swift:1608).

Submitted searches run in detached tasks. Clearing the input calls `resetSearchState()`, but does not change `activeSearchID`. A pending submitted search can therefore repopulate results for the old text after the field is empty. This is a code-path finding; no simulator interaction was run.

Invalidate the search generation on reset and dismissal, retain task ownership, and verify both the generation and current query before applying results.

### 15. Add a retry lifecycle for handwriting model download — P2

Evidence: [DictionaryView.swift:2077](/Users/jercydy/ClaudeCode/temp/AudioTranscriber/AudioTranscriber/DictionaryView.swift:2077), [DictionaryView.swift:2101](/Users/jercydy/ClaudeCode/temp/AudioTranscriber/AudioTranscriber/DictionaryView.swift:2101).

The download-request flag is set before completion and never reset on failure. Download progress and failure are not observed. If the attempt fails, later handwriting attempts keep reporting “Downloading” while the app refuses to initiate another attempt during that process lifetime.

Track download states, observe completion/failure, offer retry, and use the existing fallback where appropriate. Validate behavior on first launch without connectivity and after connectivity returns.

### 16. Ignore stale speech playback completion callbacks — P2

Evidence: [SpeechPlaybackService.swift:27](/Users/jercydy/ClaudeCode/temp/AudioTranscriber/AudioTranscriber/SpeechPlaybackService.swift:27), [SpeechPlaybackService.swift:65](/Users/jercydy/ClaudeCode/temp/AudioTranscriber/AudioTranscriber/SpeechPlaybackService.swift:65).

Every finish/cancel callback clears playback state and deactivates the shared audio session without checking the utterance identity. Cancelling one utterance and immediately starting another can let the first utterance's delayed callback clear the new playback state. A callback can also arrive after microphone recording has taken over the audio session.

Track the active utterance and audio-session owner. Apply callbacks only to the matching active operation. Test rapid playback switches and playback-to-recording transitions on a device.

## Architecture and product work after the release defects

1. **Extract behavior from views.** `ContentView.swift` is 3,438 lines, `DictionaryDatabase.swift` 3,819, `DictionaryView.swift` 2,289, and `WordDetailView.swift` 2,091. Move translation orchestration, quota policy, search coordination, handwriting, and persistence into focused services/controllers. Separate dictionary access, ranking, tokenization, and domain models. File size alone is not a defect; mixed responsibilities and difficult integration testing are the reasons to split them.
2. **Create one typed API client and contract.** Base URLs, authentication setup, request/error handling, and reply behavior are duplicated. Use environment configuration and injected dependencies. Replace JSON-stringified JSON responses with typed objects in a versioned migration that preserves old saved translations.
3. **Expand tests at system boundaries.** Keep existing dictionary, recording-policy, parsing, and quota tests. Add real assertion fixtures, Redis command-error and concurrency tests, purchase/usage integration, authentication recovery, dropped SSE streams, stale search responses, persistence corruption, and request cancellation. Mocked prompt substring tests do not establish translation quality.
4. **Add a curated language evaluation set.** Cover supported source languages, casual/polite registers, ambiguous readings, irregular conjugations, vocabulary grounding, and reply relevance. Track quality alongside first-result latency and provider cost. The client and server both contain substantial language heuristics; regression examples should be shared and reviewed by a competent Japanese speaker.
5. **Reduce unfinished product paths.** Rewarded overflow accounting exists, but the ad offer still falls back to the paywall. Choose whether to finish the feature with server-verified rewards or remove it from v1. Avoid carrying an unused second quota system.
6. **Complete release content and operations.** The repository's readiness checklist still lists production setup and device verification as unfinished; that is not proof of the live deployment state. Verify them against the actual environment. Confirm the configured privacy/terms URLs are published, add applicable dataset acknowledgments and provenance, and make the website describe user-visible data handling. Its current privacy section discusses implementation details rather than explaining where speech/text goes.

## Suggested order

1. Fix signing, replay protection, recovery, quota identity, Redis failure behavior, and paid warmup.
2. Define the subscription/usage contract and make paywall, client, and server agree.
3. Establish reproducible builds and CI; run device-based authentication and purchase tests.
4. Fix quota failure handling, persistence recovery, cancellation, and asynchronous UI races.
5. Refactor the large components behind the new regression coverage, then expand features.

Production configuration, actual usage/cost, App Store setup, legal-page availability, and physical-device behavior were not inspected. Findings about those areas are verification tasks, not claims about the deployed service.
