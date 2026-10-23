# Handoff: automatic App Store rating prompt (October 23, 2026)

The owner asked for an automatic rating prompt in Kotoba, started in a new session. Follow `AGENTS.md` and `AudioTranscriber/AGENTS.md`. The owner has ADHD mode on: lead with the next action, number steps, restate where things stand each turn.

## Why

Apple says ratings and reviews "can influence how your app ranks in App Store search" ([Apple](https://developer.apple.com/app-store/search/)). Kotoba only has a "Rate on the App Store" link in Settings (`SettingsView.swift:384`) and never asks. Research and sources: `AudioTranscriber/docs/appstore-aso-research.md`, section 5 (written by another session, uncommitted; leave it alone).

## Task

Add a prompt that asks for an App Store rating after a success moment. It ships in version 1.0.1 (a later build). Version 1.0 build 4 is already in an App Store draft submission.

Requirements:

1. Use SwiftUI's `@Environment(\.requestReview)` (StoreKit, iOS 16+; the deployment target is iOS 16.0).
2. Ask after a success moment, not at launch. Suggested: after the 5th successful translation (`requestGate.recordSuccessfulTranslation`, `ContentView.swift:1752`, is where a translation succeeds). Confirm the number with the owner before building.
3. At most once per app version (store the last asked version in `UserDefaults`). The system also limits it to 3 prompts per user per year.
4. Never call it from a button tap (Apple's docs say the alert may not appear then), never while a sheet, the paywall, or onboarding is showing, and never offer anything in return (App Review Guideline 3.2.2(x)).
5. Keep the Settings link as it is.
6. Put the decision logic (count, version check) in a small testable type and add unit tests for it in `AudioTranscriberTests`.

## How to test

- Unit tests run on the iPhone 16 (udid `00008140-001115240C40801C`); the simulator can't run this app (ML Kit has no arm64 simulator slice). Skip `PaywallStoreKitTests` and the 5 `DictionaryDatabaseSearchTests/testSearchHistory…` tests (they clear real search history). Six `DictionaryDatabaseSearchTests` failures are known.
- Device check: build Debug and install with `xcrun devicectl device install app` **without uninstalling**, so the owner's data stays. Drive the phone with the `/iphone-use` skill. In development builds the rating prompt always appears and submits nothing; in TestFlight it never appears.
- The phone is on the free plan (4 translations left on October 23). Ask the owner before using several. Delete test translations from History afterwards.

## Don't

- Don't touch App Store Connect or the browser (Codex may be using Edge for it).
- Don't bump the build number, archive, or upload.
- Don't commit or push unless the owner asks.

## When done

Record the outcome in `AudioTranscriber/docs/plans/feature-test-handoff.md` and `AudioTranscriber/APP_READINESS_TODO.md`, and report test results honestly, including known failures.
