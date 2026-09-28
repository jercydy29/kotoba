# Kotoba visual UI review — 2026-09-21

> Historical validation record of the pre-Notion Kotoba UI. Preserve its functional findings and stated coverage limits; do not restore its appearance or count its screenshots as evidence for the new redesign. Current visual authority: [Notion-inspired blueprint](../plans/notion-app-redesign-prompt.md).

## Implementation follow-up

The reviewed UI changes are now integrated into the shared checkout, uncommitted. The original findings below are retained as the before-state evidence; they are not all outstanding defects.

| Finding | Implemented change |
| --- | --- |
| Result obstruction | Bottom controls occupy reserved layout space. Japanese appears first, and completion scrolls to the output when an input is not focused. |
| Text scaling | Home labels, quota, tone chips, translation text/actions, paywall features, and empty-state guidance use semantic text styles. Furigana reserves a scaled reading slot. Accessibility-size translation actions sit below the title. |
| Settings overlap | Removed the dictionary shortcut from Settings. |
| Pro clarity | Added a persistent Custom context label and PRO badge. |
| Unlimited promise | Preserved Unlimited translations; subtitle now says No daily translation limit. Existing abuse safeguards remain unchanged. |
| Home hierarchy | Input precedes collapsed tone choices. Recording instructions appear in a wrapping label. Quota says remaining today. |
| Recovery | Unavailable-product paywalls prioritize Retry loading plans and retain Restore Purchases. No prices are invented. |
| Favorites guidance | Empty collections explain how to save content and offer Back to translation. |

Validation details and final evidence are recorded below after the original review. These changes do not resolve the ML Kit simulator architecture blocker or constitute a full accessibility or release sign-off.

## Original review

The app has a consistent visual identity, but layout hierarchy and accessibility need work before more decoration. The most important observed problem is that the floating controls cover the Japanese translation. I would fix that and Dynamic Type first, then simplify the home screen.

## Scope and evidence

This is a completed first visual pass, not a complete interaction or release sign-off. Eleven screenshots were inspected from an iPhone 18 Pro simulator running iOS 27.0. They cover the home screen, a populated translation, a synthetic connection error, Settings, empty Favorites, empty Dictionary, and the unavailable-products paywall. Home and translation were inspected in light and dark appearances; home and Settings were also captured with an injected accessibility3 Dynamic Type environment.

The review app was built from an isolated copy at `/private/tmp/kotoba-visual-review/source`. It uses a fixed coffee-order translation, intercepts calls to the production backend with local responses, and skips startup audio permission requests. Screen presentation is selected by launch environment variables. No paid translation, recording, or purchase was performed. Product availability was not mocked, so the paywall shows its real unavailable-products state in this simulator environment.

Device Hub's computer-use interface repeatedly timed out. Screens were therefore presented through temporary app fixtures and captured with Apple's `simctl io screenshot`. Gestures, keyboard interactions, focus, VoiceOver, recording, handwriting, populated learning collections, dictionary results/details, lower sections requiring scrolling, smaller devices, and iPad layouts remain unverified. These screenshots do not prove those interactions work.

## Changes I recommend, in order

### 1. Keep the Japanese result clear of the floating controls — P2

In both appearances, the microphone, favorites, settings, and dictionary buttons cover the Japanese sentence in the initial populated view. The Japanese action row also competes with the microphone above it. This makes the main result harder to read immediately after translation.

The bottom bar is layered over the scroll view in [ContentView.swift](/Users/jercydy/ClaudeCode/temp/AudioTranscriber/AudioTranscriber/ContentView.swift:288). The fixed 180-point bottom padding allows eventual scrolling but does not keep the currently visible result clear of that overlay. Reserve actual layout space for the controls, then position the Japanese output above them when a translation completes. Keep the output before optional reference English.

Evidence: [light translation](/Users/jercydy/.codex/visualizations/2026/09/20/01a0be0f-d487-76c1-a3b1-12b7def21032/ui-review/translation.png), [dark translation](/Users/jercydy/.codex/visualizations/2026/09/20/01a0be0f-d487-76c1-a3b1-12b7def21032/ui-review/translation-dark.png).

### 2. Make text scaling consistent — P2

At accessibility3, the home input prompt grows and truncates to “Tap to type or hold…”, while the context labels, chips, quota, and other custom text stay small. The critical microphone instruction disappears. Fixed point-size fonts are widespread, including the chips in [ContentView.swift](/Users/jercydy/ClaudeCode/temp/AudioTranscriber/AudioTranscriber/ContentView.swift:613).

Use semantic text styles or fonts scaled relative to a semantic style. Allow controls to grow or stack. Put the recording instruction in a wrapping label rather than relying only on a placeholder. Verify the resulting layouts with the actual system text-size setting and VoiceOver; this pass only injected the SwiftUI environment.

Evidence: [default home](/Users/jercydy/.codex/visualizations/2026/09/20/01a0be0f-d487-76c1-a3b1-12b7def21032/ui-review/home.png), [large-text home](/Users/jercydy/.codex/visualizations/2026/09/20/01a0be0f-d487-76c1-a3b1-12b7def21032/ui-review/home-large.png), [large-text Settings](/Users/jercydy/.codex/visualizations/2026/09/20/01a0be0f-d487-76c1-a3b1-12b7def21032/ui-review/settings-large.png).

### 3. Move dictionary access out of the Settings content area — P2

The floating dictionary button sits over the Translate Button section, between its segmented control and preview. It reads like an unrelated control inside that setting. Put dictionary access in a clearly separated toolbar or remove the shortcut from Settings. A transparent floating button is not enough separation here.

The attachment is in [SettingsView.swift](/Users/jercydy/ClaudeCode/temp/AudioTranscriber/AudioTranscriber/SettingsView.swift:425); the shared inset is in [DictionaryView.swift](/Users/jercydy/ClaudeCode/temp/AudioTranscriber/AudioTranscriber/DictionaryView.swift:2244).

Evidence: [Settings](/Users/jercydy/.codex/visualizations/2026/09/20/01a0be0f-d487-76c1-a3b1-12b7def21032/ui-review/settings.png).

### 4. Explain Pro access before users tap a locked field — P2

Free users see a prominent Custom context field and a normal-looking Set button, with no visible Pro label. The field is disabled and its surrounding tap handler opens the paywall. That behavior is established by code, not by a tap test in this pass. The screenshot does not explain the limitation before interaction.

Add a visible Pro badge and brief explanation, or collapse custom context into a clearly labeled upgrade action. Keep the free tone controls easy to distinguish. See [ContentView.swift](/Users/jercydy/ClaudeCode/temp/AudioTranscriber/AudioTranscriber/ContentView.swift:659).

Evidence: [free home](/Users/jercydy/.codex/visualizations/2026/09/20/01a0be0f-d487-76c1-a3b1-12b7def21032/ui-review/home.png).

### 5. Match the unlimited promise to the agreed safeguards — P2

The paywall still says “No daily limits or restrictions.” Pro has no daily cap, but the implemented backend has a shared 30-request/minute abuse safeguard. Keep “Unlimited translations” and change the subtitle to “No daily translation limit.” Explain fair-use safeguards in the supporting terms/help copy. This preserves the user's explicit unlimited-Pro decision.

Source: [PaywallView.swift](/Users/jercydy/ClaudeCode/temp/AudioTranscriber/AudioTranscriber/PaywallView.swift:233). Evidence: [paywall](/Users/jercydy/.codex/visualizations/2026/09/20/01a0be0f-d487-76c1-a3b1-12b7def21032/ui-review/paywall.png).

### 6. Put the primary task above advanced tone choices — P3

Nine tone chips, the applied-tone summary, and custom context occupy most of the area before the input. The filled result then places Refined English before Japanese. For a speech-to-Japanese app, entering a phrase and reading Japanese should dominate.

Move the input first. Show the current tone compactly and expand the full choices on demand. Put Japanese first in the result, with reference English and vocabulary below or collapsible. Label the idle input “What would you like to say?” instead of “Transcription,” which currently also contains typed text. Clarify “5 free” as translations remaining today.

Source: [ContentView.swift](/Users/jercydy/ClaudeCode/temp/AudioTranscriber/AudioTranscriber/ContentView.swift:256). Evidence: home and translation screenshots above.

### 7. Strengthen secondary text and recovery actions — P3

The light theme's blue-gray section headings, gray helper text, placeholders, and paywall Retry action look faint against pale surfaces. Dark mode's input placeholder is also subdued. Increase the contrast of text needed to understand or complete a task; retain subtle decoration where it is nonessential. No formal contrast-ratio audit was performed, so this is a visual recommendation rather than a WCAG conformance finding.

In the unavailable-products paywall, make Retry the clear primary action while plans are unavailable. The current disabled Continue remains the largest button. The previous fix correctly avoids invented prices and prevents an unavailable purchase.

Evidence: [dark home](/Users/jercydy/.codex/visualizations/2026/09/20/01a0be0f-d487-76c1-a3b1-12b7def21032/ui-review/home-dark.png), Settings and paywall above.

### 8. Give the Favorites empty state a next step — P3

“No saved sentences yet” explains the state but not how to change it. Add “Translate a phrase, then tap its heart to save it,” with a return-to-translation action. The empty Dictionary is better: it names the next task and provides a search field.

Evidence: [Favorites](/Users/jercydy/.codex/visualizations/2026/09/20/01a0be0f-d487-76c1-a3b1-12b7def21032/ui-review/favorites.png), [Dictionary](/Users/jercydy/.codex/visualizations/2026/09/20/01a0be0f-d487-76c1-a3b1-12b7def21032/ui-review/dictionary.png).

## Simulator build blocker

The unmodified dependency configuration produces an x86_64-only simulator app. Installation on the booted iOS 27 device failed because that architecture is not runnable there. The generated Pods configuration excludes arm64, and the test target also excludes it. A successful generic simulator compile in the earlier review therefore did not prove the app could run on this installed simulator.

For this visual pass only, the isolated copy removes CocoaPods linkage and disables the existing conditional ML Kit code. The resulting ARM64 app builds, installs, and launches. The product checkout's dependency configuration was not changed by this visual review. Handwriting cannot be validated with this temporary build.

Resolve the dependency's supported simulator architectures, or add a documented simulator-only fallback that retains the device implementation, before calling simulator testing complete. Do not simply remove the architecture exclusion without checking the linked frameworks. Build logs are in `/private/tmp/kotoba-visual-review/build.log` and `/private/tmp/kotoba-visual-review/arm-build.log`.

## Recommended implementation sequence

1. Reserve space for bottom controls and show the Japanese result first.
2. Scale typography and verify accessibility layouts.
3. Separate Settings navigation from form content.
4. Label Pro features and correct the unlimited subtitle.
5. Simplify tone selection, strengthen text contrast, and improve empty states.
6. Fix simulator dependency support, then run interactive keyboard, gesture, audio, handwriting, StoreKit, and multi-device checks.

The original pass added documentation and screenshots. The implementation follow-up above now applies the UI changes to product source.


## Final validation and remaining limits

Both the final product workspace Debug build and the ARM64 visual fixture build passed. `git diff --check` passed, and no review fixture code was added to product source. The final UI patch is `/private/tmp/kotoba-ui-fixes/final/ui.patch`, SHA-256 `5c798b1c2a9fc5f9a70980c20d669acdef8f3fed47bf7095312a76362f7dc4f5`. The product build log is `/private/tmp/kotoba-ui-fixes/product-debug-build-final.log`; the final fixture log is `/private/tmp/kotoba-ui-fixes/director-render-4/build.log`.

Twelve inspected screenshots are preserved in [the evidence manifest](/Users/jercydy/.codex/visualizations/2026/09/20/01a0be0f-d487-76c1-a3b1-12b7def21032/ui-fixes/validation-manifest.json):

- [Home](/Users/jercydy/.codex/visualizations/2026/09/20/01a0be0f-d487-76c1-a3b1-12b7def21032/ui-fixes/home-light.png), [expanded tones and Pro context](/Users/jercydy/.codex/visualizations/2026/09/20/01a0be0f-d487-76c1-a3b1-12b7def21032/ui-fixes/tones-light.png), and [keyboard visible](/Users/jercydy/.codex/visualizations/2026/09/20/01a0be0f-d487-76c1-a3b1-12b7def21032/ui-fixes/keyboard-light.png).
- [Japanese output](/Users/jercydy/.codex/visualizations/2026/09/20/01a0be0f-d487-76c1-a3b1-12b7def21032/ui-fixes/translation-light.png) and [dark output](/Users/jercydy/.codex/visualizations/2026/09/20/01a0be0f-d487-76c1-a3b1-12b7def21032/ui-fixes/translation-dark.png). The Japanese sentence is unobstructed at normal size; lower content remains scrollable.
- [Large-text home](/Users/jercydy/.codex/visualizations/2026/09/20/01a0be0f-d487-76c1-a3b1-12b7def21032/ui-fixes/home-light-large.png) and [large-text translation completion](/Users/jercydy/.codex/visualizations/2026/09/20/01a0be0f-d487-76c1-a3b1-12b7def21032/ui-fixes/translation-complete-light-large.png). Completion reveals the output, and the Translation title no longer breaks around action buttons. Long output still requires scrolling.
- [Settings](/Users/jercydy/.codex/visualizations/2026/09/20/01a0be0f-d487-76c1-a3b1-12b7def21032/ui-fixes/settings-light.png), [large-text Settings](/Users/jercydy/.codex/visualizations/2026/09/20/01a0be0f-d487-76c1-a3b1-12b7def21032/ui-fixes/settings-light-large.png), [empty Favorites](/Users/jercydy/.codex/visualizations/2026/09/20/01a0be0f-d487-76c1-a3b1-12b7def21032/ui-fixes/favorites-light.png), and [large-text Favorites](/Users/jercydy/.codex/visualizations/2026/09/20/01a0be0f-d487-76c1-a3b1-12b7def21032/ui-fixes/favorites-light-large.png).
- [Unavailable-product paywall](/Users/jercydy/.codex/visualizations/2026/09/20/01a0be0f-d487-76c1-a3b1-12b7def21032/ui-fixes/paywall-light.png), with the unlimited promise intact and Retry loading plans prominent.

The final large-text translation, Settings, and Favorites captures use the simulator's actual `accessibility-extra-large` setting, restored to `large` afterward. The home large-text capture uses the earlier SwiftUI accessibility3 override. Earlier sheet captures with that override did not scale and are not counted as large-text evidence. Blank startup frames were replaced after the UI settled. The manifest identifies each capture's source build; unaffected screens retain valid earlier captures.

The reviewed visual fixes are accepted for these states, not for a release-wide accessibility sign-off. Fixed-size navigation controls, smaller screens, the maximum text size, VoiceOver, lower scrolled content, and populated learning collections still need coverage. The keyboard screenshot verifies layout after programmatic focus; it does not prove typing or gesture behavior. Retry and dismissal actions were inspected in code, not exercised through a complete interaction test. Product purchases remain unavailable in this environment.

The original ML Kit architecture blocker remains. Rendered screens use an isolated build with ML Kit disabled, local translation data, and deferred startup microphone permission. Live recording, handwriting, physical-device App Attest, purchases, full iOS tests, and release deployment remain outside this validation. Supporting terms/help copy should explain the existing abuse safeguards without introducing a daily Pro cap.
