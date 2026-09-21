# Kotoba review fixes

This is the implementation follow-up to `PROJECT_REVIEW.md`. Changes are integrated into the shared checkout, uncommitted, and have not been deployed or published. The active backend is `transcriber-server/`; `AudioTranscriber/server/` was not changed.

## Implemented

| Review finding | Result |
| --- | --- |
| 1. Signed-byte mismatch | iOS and backend use a version-2 envelope whose exact UTF-8 payload is signed, including endpoint and method. Version-1 server verification remains available for older clients. |
| 2. Replay races | Challenges use atomic GETDEL. Assertion counters use compare-and-set. Re-registering a key cannot reset its accepted counter. Real generated EC signatures cover concurrency and tampering. |
| 3. Subscription mismatch | StoreKit's verified transaction is included in device-signed requests. Apple's server library verifies the proof and current subscription state. Pro has no daily cap; a shared 30-request/minute safeguard covers translation and reply requests. Production configuration and live purchase validation are still required. |
| 4. Spoofed quota identity | Caller-supplied `x-app-attest-key-id` no longer controls quota. Only the authenticated identity is trusted. |
| 5. Paid warmup bypass | Warmup initializes the Japanese analyzer only. It cannot call the paid AI provider. |
| 6. Redis fallback | Missing production configuration, service errors, malformed results, and invalid counters fail closed. Increment/expiry and usage transitions are atomic. |
| 7. Lost registration | Client serializes authenticated transport through response headers and retries an unknown server key once using a newly registered key and fresh challenge. Other authentication/storage errors do not reset keys. |
| 8. Build reproducibility | Pod targets now inherit at least iOS 16. Dependency lockfile updated without changing package versions. Dictionary installer verifies a pinned size/hash. Artifact distribution remains unresolved. |
| 9. Quota charged on failure | Client charges after success. Server reserves free quota before provider work, commits after valid completion, and releases failures/disconnects. Free quota is five successful provider translations per UTC day; context retranslations count, cached responses do not. |
| 10. Cancellation | Reply tasks are retained and cancelled. Server disconnects abort provider streams/requests, including vocabulary repair. |
| 11. Learning data | Corrupt collections are preserved and cannot be overwritten; the UI reports the storage error. CSV reads/parsing run outside the main actor with a 2 MiB/10,000-row bound. A full versioned database migration remains architectural follow-up. |
| 12. Paywall | Trial text depends on StoreKit eligibility, including refresh after entitlement changes. Product load failures show an error/retry state instead of fabricated prices. |
| 13. Model response integrity | Required translation/reply fields are checked; empty or malformed responses return errors rather than successful blank/raw output. |
| 14. Stale searches | Clearing/dismissing search invalidates its identity; stale results must also match the current query. |
| 15. Handwriting retry | Download success/failure notifications release the in-progress state, allowing retry after failure. |
| 16. Playback race | Completion/cancellation callbacks must match the active utterance before changing audio-session state. |

## Validation

- Backend regression suite: **63 passed, 0 failed**. Includes real App Attest assertion signatures, replay/counter checks, Redis failure handling, cancellation, malformed output, successful-only usage accounting, and subscription lifecycle/configuration cases.
- Six client authentication XCTest cases executed successfully on macOS against copies of the exact working Swift implementation. These cover request ordering, queued cancellation, recovery limits, streaming recovery, signed payload bytes, subscription proof, and stable request IDs.
- Generic iOS simulator Debug app and XCTest bundle, plus the Release app, compile successfully without a command-line deployment-target override. The current Xcode XCTest library produces an iOS 17 versus test-target iOS 16 linker warning.
- Focused native Swift checks pass for corrupt-deck preservation, healthy collection persistence, CSV limits, and quota selection/charging.
- Dictionary SHA-256 matches `ae7c4c04f2694e2894524cce63279e90542efec77f45a3e1dcbbb603f914d97a`. An incorrect checksum is rejected.
- `git diff --check` passes.

At the time of the implementation checks, no simulator devices were installed, so the full iOS XCTest bundle and visual UI behavior were not executed. On 2026-09-21, a first visual pass captured eleven screens/states on the installed iPhone 18 Pro simulator. The original simulator build proved incompatible with its ARM64 runtime; the visual pass used an isolated fixture build with ML Kit disabled. See `PROJECT_UI_REVIEW.md` for findings, screenshots, and the remaining interaction/device coverage. Full iOS tests and handwriting remain unverified. Apple purchase lifecycles and Redis responses were mocked; malformed Apple proofs were additionally rejected by the real Apple verifier using the packaged public trust root. No live Redis Lua execution, production Apple transaction, physical-device attestation, signed archive, or deployment was verified.

## Release prerequisites and remaining work

1. Configure App Store Server API credentials and the actual numeric App Store app ID as described in `transcriber-server/README.md`. Do not use the StoreKit test configuration's placeholder ID. Validate sandbox purchase, renewal, refund, grace period, and restore before production rollout. Deploy the compatible backend before releasing the updated client.
2. Run full iOS tests and inspect the changed paywall, learning-data error state, handwriting retry, and cancellation behavior on a simulator/device. Validate App Attest on a supported physical device and production-like Redis.
3. Choose a distribution destination for the pinned dictionary artifact and a publishing remote for the monorepo. See `AudioTranscriber/docs/BUILD_SETUP.md`. Mutable upstream datasets cannot reconstruct this exact artifact reliably.
4. Migrate learning data to versioned durable storage with export/recovery once release defects are validated. The current patch prevents the known overwrite but does not replace UserDefaults.

The quota policy counts successful server completion, not guaranteed delivery over a disconnected network. A disconnect after the success commit can still consume a credit. Terminated requests retain reservations for at most ten minutes. Device quotas are not account-level enforcement across reinstall/key rotation. Rewarded ads remain unwired and cannot create server credits.

## UI implementation follow-up

The visual review fixes are integrated across ContentView, AppTheme, SettingsView, PaywallView, and FavoritesView. They reserve space for bottom controls, prioritize Japanese output, simplify tone selection, scale key text, identify Pro context, improve unavailable-plan recovery, and explain empty Favorites. Final product Debug and ARM64 fixture builds pass; twelve inspected screenshots cover normal, dark, keyboard, recovery, and selected accessibility states. See `PROJECT_UI_REVIEW.md` for before/after evidence and validation limits. Pro remains unlimited with the existing abuse safeguards.

## Earlier backend delegation state

Sol generations 1 and 3 produced recoverable backend patches; the director integrated and corrected them. Generation 2 ended at its context checkpoint. Generation 4 stopped before implementation after automatic approval review rejected its return-message destination twice. No worker remains running and no background automation was installed. Resuming Sol handoffs requires resolving the pending return-route approval; saved state is under `/private/tmp/kotoba-sol-review-fixes/`.

## UI delegation state

Four Sol light task generations produced the UI patch, followed by a bounded Sol header correction during independent director review. All workers have stopped. The director integrated the changes into the active checkout and owns the build and screenshot evidence. No background automation or deployment was created. The earlier backend return-route failure does not describe the completed UI handoffs.
