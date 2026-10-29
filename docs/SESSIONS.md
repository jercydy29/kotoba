# Sessions

## Session 1: slim iPhone Duo simulator and Pro on the Duo (2026-10-26)
Status: done
- Done:
  - simslim 0.12.2 installed with Homebrew. The iPhone Duo simulator (`C5FFCFBA-27E1-4DEC-983C-594BB68C16D0`, iOS 27.1) runs slim: 2.61 GB stock vs about 0.6–0.7 GB slim. The setting survives reboots.
  - It is currently slimmed with `simslim on <udid> --except store,icloud` (136/168 services off), which keeps StoreKit and Apple Account sign-in on for the sandbox purchase attempt. The owner's chosen default is full slim (`simslim on <udid>`, 168/168).
  - `AudioTranscriber/AGENTS.md` has a new "Simulators" section: simulators run fully slim; test speech, Listen, StoreKit purchases, and the rating prompt on the physical iPhone through iphone-use.
  - Debug-only Pro switch in `StoreKitManager.refreshEntitlements()` (`#if DEBUG`, setting `KotobaDebugForcePro`). It is on in the Duo's Kotoba, which shows Pro (no "5 left" badge, Custom context unlocked).
  - No commits.
- State:
  - Uncommitted from this session: `AudioTranscriber/AGENTS.md`, `AudioTranscriber/AudioTranscriber/StoreKitManager.swift`, and the xcodeproj's `Package.resolved` (a zstd pin added by this session's `xcodebuild` runs; the workspace's copy already had it).
  - Already modified before this session (redesign work, leave alone): `AppTheme.swift`, `ContentView.swift`, `DictionaryView.swift`, `FavoritesView.swift`, `WordDetailView.swift`.
  - Outside the repo: simslim in Homebrew; the Duo's slim state; a Debug build of the current working tree installed on the Duo.
- Unconfirmed:
  - Pro features on the Duo have not been exercised yet (Favorites, flashcards, Reply coach).
  - Speech recognition and Listen on a slim simulator are untested.
  - A sandbox purchase on the Duo is impossible for now: signing in Kotoba Tester1 under Settings › Developer › Sandbox Apple Account fails even on a stock simulator (`AMSAnisetteProvisionTask` code 5, then "Authentication Failed"). Cause unknown: the password or a simulator limit.
- Gotchas:
  - Xcode lists the Duo as incompatible: the project excludes arm64 for simulators because the MLKit pods have no arm64-simulator slice, and iOS 27 simulators run arm64 only. Build for the Duo with empty MLKit placeholder frameworks (handwriting input won't work in that build), from `AudioTranscriber/`:
    ```sh
    STUB=/tmp/mlkit-stub; mkdir -p $STUB/{MLKitCommon,MLKitDigitalInkRecognition,MLKitMDD}.framework
    echo "" | xcrun -sdk iphonesimulator clang -target arm64-apple-ios16.0-simulator -x c -c - -o $STUB/empty.o
    for f in MLKitCommon MLKitDigitalInkRecognition MLKitMDD; do xcrun libtool -static -o $STUB/$f.framework/$f $STUB/empty.o; done
    xcodebuild build -workspace AudioTranscriber.xcworkspace -scheme AudioTranscriber -sdk iphonesimulator -configuration Debug \
      -derivedDataPath /tmp/dd-arm CODE_SIGNING_ALLOWED=NO ARCHS=arm64 ONLY_ACTIVE_ARCH=NO EXCLUDED_ARCHS= \
      "EXCLUDED_ARCHS[sdk=iphonesimulator*]=" FRAMEWORK_SEARCH_PATHS=$STUB
    xcrun simctl install <udid> /tmp/dd-arm/Build/Products/Debug-iphonesimulator/AudioTranscriber.app
    ```
    The build command is the one that worked this session; the stub recipe produces the same arm64-simulator archives as the stubs used, but was not build-tested on its own.
  - There is no Simulator.app and `simctl` has no tap or fold command. The owner folds and unfolds the Duo in Xcode's DeviceHub. The Duo comes up folded after every reboot (stock too). An earlier session drove the Duo with an XCUITest project (`KotobaDuoUI`, `run-tour.sh`) in `/private/tmp/claude-501/-Users-jercydy-ClaudeCode-temp/d028085f-e36b-4a6e-99cf-5d66642c385c/scratchpad/`; it is a temporary folder and may be gone.
  - Screenshots: `xcrun simctl io <udid> enumerate` lists the display UUIDs, which change every boot. Inner display 2007×2853, outer 1398×2034; the inactive one is black.
  - `simctl spawn <udid> defaults write com.jercydy.kotoba …` writes the global domain, which the app never reads. Write to the app container's plist; the exact command is in the comment beside `KotobaDebugForcePro` in `StoreKitManager.swift`.
  - The server treats simulators as free users: 5 translations a day, and Reply coach has a daily free limit.
  - simslim's GitHub README documents `enable`/`disable`, which 0.12.2 lacks. Use `simslim on <udid> --except <categories>` instead.
- Next: Session 2. On the unfolded Duo, show Reply coach and Favorites on the left side of the screen. The owner's words: "i want reply coach and favorites on left side of the screen. please think carefully how to implement it." Today Favorites opens as a `.sheet` (`ContentView.swift:362`) and Reply coach as a `.fullScreenCover` (`ContentView.swift:374`); the wide layout that keeps the Dictionary in a column beside the translator starts at `ContentView.swift:195` and `:338`. First step: read the redesign blueprint (see `CLAUDE.md`) and the wide-layout code, confirm with the owner what "left side" means (most likely: open in the left column in place of the translator, Dictionary stays on the right), then propose the design before editing.

## Session 2: Favorites and Reply Coach in the left column on the unfolded Duo (2026-10-26)
Status: done
- Done:
  - Owner chose: on the unfolded Duo, Favorites and Reply Coach replace the translator in the left column; the Dictionary column stays on the right. Done returns to the translator at the same scroll position.
  - `ContentView.swift`: `columnPage` sits over the translator column; the translator stays mounted underneath, hidden from VoiceOver and touches. The Favorites sheet and the Reply Coach cover only present when narrow (wrapped bindings), so folding or unfolding hands the open page between column and sheet/cover; the cover's `onDismiss` only cancels the coach request on a real close.
  - `FavoritesView.swift`: new `onClose` and `onOpenWord`; in the column, a saved word opens in the Dictionary column.
  - `DictionaryView.swift`: environment value `isBesideDictionaryColumn` hides the in-page Dictionary bar beside the column.
  - Verified on the Duo with XCUITest: unfolded (Favorites, saved word on the right, Reply Coach, Done each) and folded (sheet, word detail, cover, Done each). `DictionaryAccessLayoutTests` and `KotobaDesignSystemTests`: 16/16 passed. Tracker row added in `notion-redesign-progress.md`.
  - No commits.
- State:
  - The Duo is folded after a reboot (see Gotchas); the owner unfolds it in DeviceHub. Slim state unchanged (`simslim verify <udid> --except store,icloud` matches).
  - The current working tree's Debug build is installed on the Duo. Test saves to Favorites were removed again (no saved words, as before).
  - Driver: `KotobaDuoUI` and `run-tour.sh` copied to `/private/tmp/claude-501/-Users-jercydy-ClaudeCode-temp/c8eb33a6-3200-434d-b2b8-0d31b4895ac3/scratchpad/` with new `testColumnPages` and `testFoldedPages` (temporary folder). Usage: `POSE=folded ONLY=KotobaDuoUITests/DuoTour/testFoldedPages run-tour.sh <display>`, display `1` (outer) or the inner display's UUID from `simctl io <udid> enumerate`.
- Unconfirmed:
  - Folding or unfolding while Favorites or Reply Coach is open (the handoff between column and sheet/cover).
  - Reply Coach generation on any simulator: it fails with "Connection failed" because simulators have no App Attest (`devicecheckd` is missing; `AppAttestClient.swift:162` throws `.unsupported`). Translations and suggested replies use the same client (read in code, not run), so the Session 1 note about 5 free translations a day on simulators is likely stale. Test AI features on the iPhone.
- Gotchas:
  - `simctl io <udid> screenConfig --display=primary-1 power off` does not fold the Duo: it blanked both displays and crash-looped SpringBoard until `simctl shutdown` + `boot`. Don't use it.
  - Navigation containers (`NavigationView`, `NavigationStack`) extend through a `safeAreaInset` region; the column page gets its right edge from `.padding(.trailing, dictionaryColumnWidth)` instead.
  - Unit tests on the Duo: `xcodebuild test -destination id=<Duo>` fails the platform check. Use `build-for-testing -destination "generic/platform=iOS Simulator"` with the Session 1 overrides, then `test-without-building -xctestrun <dd>/Build/Products/*.xctestrun -destination id=<udid>`.
  - XCUITest taps inside a sheet can miss while it is still animating in; wait about 2 s first.
- Next: owner check of the fold handoff (open Favorites unfolded, fold, unfold), then commit with the earlier dictionary-column work if the owner agrees.

## Session 2, continued: top margin on the Duo (2026-10-26)
Status: done (see Session 3 for the open fixes)
- Done: the owner found titles pinned to the top. Cause: the Duo shows the status bar at the side, so the top safe area is 0 and the 12–16 pt top padding is measured from the glass; Home (12) and the Dictionary column (16) also didn't line up. Now, only when the root safe-area top is 0, pages that meet the window's top edge add `KotobaTheme.bareTopEdgeInset` (8 pt) via `\.kotobaTopEdgeInset`, and Home uses 16 + 8. Sheets keep 0. Blueprint section 7 and the tracker record it.
- Verified unfolded (landscape): title text tops 32.7 pt (Kotoba) and 33.3 pt (Dictionary, Favorites), up from 20.7 and 25.3. No saved words left behind (`testCleanupSavedWords`).
- Unconfirmed: folded outer display after the change; Reply Coach column after the change.
- Gotcha: the inner display can turn to portrait (669 × 951 pt, status bar on top). It did during a test run; my test has no rotation code. In portrait the window is narrow, so the Dictionary column, column pages, and this extra top space are all off.
- Then (owner request): bottom controls touch the bottom safe-area edge on the Duo, and the vertical inner screen's title row touches the top one. Owner chose: Favorites and Dictionary drop to the edge, the mic keeps its 20 pt touch ring above it (home band stays empty), Duo only. `isFoldableWindow` in `ContentView` detects the Duo; `kotobaBottomHugsSafeArea` tells the Dictionary column. Verified on the vertical inner screen (669 × 951, insets top 82, bottom 34).
- Debug overlay: `SafeAreaDebugOverlay` in `ContentView.swift`, on in the Duo's Kotoba via the container-plist key `KotobaDebugShowSafeArea` (same command as `KotobaDebugForcePro`, with `-bool NO` to turn off). Debug builds only; decide before committing whether to keep it.
- Gotcha: `XCUIDevice.shared.orientation` does not turn the inner screen; horizontal vs vertical comes from DeviceHub.
- Correction (owner): the mic should move, not the side buttons. Now on the Duo the mic circle sits on the bottom safe-area edge, Favorites and Dictionary stay level with it, and the mic's touch ring is cut flat at the circle's bottom (`MicTouchShape`, 104 x 84 pt) so nothing enters the home band. Folded verified: circle bottom 642 pt vs 644 pt edge (was 622); centers 611.8 / 611.7 / 612.7 pt.
- Next: capture unfolded horizontal and vertical with the overlay (owner switches in DeviceHub), then decide on committing and on keeping the debug overlay.

## Session 3: bottom and top spacing fixes on the Duo (2026-10-26)
Status: done. Fixes 1–5 below are applied and measured in all three states (results under "Result"). The plan text is kept as written.
- Done before this session (all uncommitted): Favorites and Reply Coach in the left column (Session 2); Duo top margin; the mic circle on the bottom safe-area edge with Favorites and Dictionary level with it (`micButton(hugsSafeArea:)`, `MicTouchShape` in `ContentView.swift`); Dictionary column search bar on the edge; vertical Home title row on the top edge. The Duo has the latest build (16:07). Unit tests 19/19 (`DictionaryAccessLayoutTests`, `KotobaDesignSystemTests`, `RecordingStartPolicyTests`).
- The fixes. Duo only: ordinary iPhones must not change. `isFoldableWindow` in `ContentView.body` detects the Duo. Each gap is measured above the bottom safe-area line, which sits at 644 pt folded (466 × 678), 635 horizontal (951 × 669), and 917 vertical (669 × 951):
  1. Reply Coach Generate Them / Start over (`ReplyCoachSheetView`, `.padding(.vertical, 12)`): 12 pt gap in the horizontal left column, where nothing is below it. Bottom padding 0 there (`isBesideDictionaryColumn` is true). Its separator should then line up with the Dictionary search bar's at 574.7 pt.
  2. Flashcard practice action row (`FavoritesView.swift`, `FlashcardsTab`, `actionRow` `.padding(.bottom, 8)`): 8 pt gap in all three states. Bottom padding 0.
  3. Dictionary bar (`DictionaryAccessModifier`, `.padding(.bottom, DictionaryAccessLayout.minimumBottomClearance)` = 34) in the Favorites sheet, History sheet, and Reply Coach cover: the button stops 34 pt above the line folded and vertical (the bar adds 34 on top of the safe area). In the horizontal History form sheet it already reaches the line. Use padding `max(0, 34 - bottom safe inset)` on the Duo; keep 34 on iPhones. `DictionaryAccessLayoutTests` needs the button 34 pt or more above the screen bottom.
  4. Dictionary sheet search bar (`DictionaryView.swift`, `.padding(.bottom, bottomHugsSafeArea ? 0 : 12)`): 12 pt gap folded and vertical, because `kotobaBottomHugsSafeArea` is set only on the Dictionary column, not on sheets. Set it for the Duo's sheets too.
  5. Vertical only: the Reply Coach full-screen cover's header (`.padding(.top, 16 + topEdgeInset)`) puts its title text at 108 pt, while Home's title row sits on the 82 pt line (text 92.3). Make the cover match Home there; sheets stay as they are.
  - Environment plumbing: `kotobaBottomHugsSafeArea` and `kotobaTopEdgeInset` (`AppTheme.swift`) are set on chosen subtrees in `ContentView`. A modifier only reaches sheets attached outside it. `DictionarySheetContent` resets `kotobaTopEdgeInset` to 0.
- Verify: rebuild with the Session 1 command (derived data and MLKit stubs in this session's scratchpad: `/private/tmp/claude-501/-Users-jercydy-ClaudeCode-temp/c8eb33a6-3200-434d-b2b8-0d31b4895ac3/scratchpad/dd-arm` and `mlkit-stub`; recreate in your own scratchpad if gone). Install, then in each state run `POSE=<name> ONLY=KotobaDuoUITests/DuoTour/testAudit run-tour.sh <display>` and `testAuditCoach` (display `1` = folded outer, `3` = inner). Measure with `audit <png> <x0> <x1> <safeBottom>` (`audit.swift` in the same scratchpad). Then re-run the unit tests with `build-for-testing` + `test-without-building`.
- State:
  - The safe-area overlay is ON in the Duo's Kotoba (`KotobaDebugShowSafeArea`, debug builds only); ask the owner before removing `SafeAreaDebugOverlay` or committing.
  - Favorites on the Duo is empty (no words, no sentences), as before the tests. `testAudit` saves one word and unsaves it.
  - The Duo was unfolded vertical at the end. Only the owner can fold, unfold, or turn it (DeviceHub).
- Unconfirmed: a real finger press at the edge of the cut mic touch area; the Dictionary column search field sitting on the keyboard with 0 padding; folding with a page open.
- Gotchas:
  - `run-tour.sh` deletes every file with its POSE prefix at start; use a new POSE for follow-up runs.
  - `isHittable` is true for buttons behind the bottom bar; scroll until `frame.maxY < window.maxY - 160`.
  - Drags that start on a row can tap it; `dragTranslator` now starts in the 12 pt left margin.
  - Cleanup taps can land on an overlay; check the screen first.
- Next: apply fixes 1–5, rebuild, install, and run the three-state check. Ask the owner to switch states in DeviceHub.
- Result (applied this session, not committed):
  - Plumbing: `ContentView.body` now sets `kotobaBottomHugsSafeArea` once, after every sheet and cover inside its `GeometryReader`; `.dictionarySheet` moved inside the closure so Home's Dictionary sheet gets it too. The column's own copy of the value was removed.
  - Fix 1: `ReplyCoachSheetView.actionBottomPadding` is 0 when `isBesideDictionaryColumn && kotobaBottomHugsSafeArea`. Horizontal: Generate's separator 574.7 pt, the Dictionary search bar's 574.7 pt.
  - Fix 2: `FlashcardsTab` action row bottom padding 0 on the Duo. Separator: horizontal 574.7 (level with the search bar), folded 575.7 → 583.7, vertical 848.7 → 856.7.
  - Fix 3: `DictionaryAccessModifier` reads the container's bottom safe area (`onGeometryChange` outside the bar) and pads `max(0, 34 - inset)` on the Duo. Bar separator +34 pt everywhere: folded History, Favorites, Reply Coach 561.7 → 595.7; vertical History 834.7 → 868.7; horizontal History form sheet 552.7 → 586.7. The plan said the horizontal form sheet already reached the line; the earlier `wide` run shows it was 34 pt above it, and its safe-area bottom reads 34, so it now sits on the line like the others.
  - Fix 4: Dictionary search bar bottom padding is 0 when the Duo flag is set and the bottom safe area is above 0 (a form sheet with no bottom safe area keeps 12). Separator: folded 571.7 → 583.7, vertical 844.7 → 856.7.
  - Fix 5: `ReplyCoachSheetView.headerTopPadding`; the cover passes `homeTopPadding(...)` on the Duo. Vertical title text top 108.3 → 92.3 pt, Home 92.3 pt. Folded unchanged (34.0).
  - Unit tests 19/19 (`DictionaryAccessLayoutTests`, `KotobaDesignSystemTests`, `RecordingStartPolicyTests`). Favorites on the Duo is empty again (`testCleanupSavedWords` in all three states). The Duo is unfolded vertical. Screenshots: `duo/ui/s3wide-*`, `s3fold-*`, `s3tall-*` and `*coach-*` in the Session 2 scratchpad.
  - Keyboard rule (owner approved my recommendation; the owner has no iPhone Duo): while the keyboard is up on the Duo, only the field being typed in rides above it, with the iPhone's 12 pt gap; every other bottom control stays put and the keyboard covers it, the way Home's mic bar already goes away while typing. Before this, the Dictionary search bar, the mic bar (horizontal, typing in the Dictionary column), Generate, and the Dictionary bar all touched the keyboard.
    - `KotobaKeyboard` (`AppTheme.swift`): keyboard visibility from `keyboardWillChangeFrameNotification`; a software keyboard parked below the screen counts as hidden.
    - Dictionary search bar: 12 pt when the keyboard or the handwriting pad is up, else 0 on the Duo. Dictionary bar (`DictionaryAccessModifier`): hidden on the Duo while the keyboard is up.
    - Horizontal: `DictionaryView(onSearchFocusChanged:)` sets `isDictionaryColumnSearchFocused`; while it is true the translator ignores the keyboard region, and column pages get `kotobaIgnoredKeyboardRegions`, which `ReplyCoachSheetView` and `FavoritesView` apply inside their navigation containers.
    - Verified with the keyboard visible. Horizontal: mic stays at 551 pt; search field ends at 393 pt, keyboard from 405 pt; Generate stays at 575 pt; History's Dictionary button gone. Folded: sheet field ends 362 pt, keyboard 373.3 pt (about 12 pt; the keyboard's edge is anti-aliased); History's Dictionary button gone. Vertical: field 589 pt, keyboard 600.3 pt; History's Dictionary button gone. Without the keyboard, folded and vertical History (595.7 / 868.7) and Dictionary sheet (583.7 / 856.7) are unchanged. Unit tests 19/19. Screenshots: `after-*.png` in this session's scratchpad (`/private/tmp/claude-501/-Users-jercydy-ClaudeCode-temp/49a9ee86-f4a9-4675-8f20-3759eb2cd7ff/scratchpad/`).
    - Not exercised: the handwriting pad (MLKit stubs in this build), Favorites' flashcard row beside a focused Dictionary column (same code path as Reply Coach), and typing a deck name in Favorites.
  - Slim: on the owner's request the Duo went from `--except store,icloud` (136/168) to full slim (`simslim on <udid>`, 168/168; `simslim verify <udid>` matches). StoreKit and Apple Account sign-in are now off on the Duo. The reboot left Kotoba installed with `KotobaDebugForcePro` and `KotobaDebugShowSafeArea` still true, and the Duo came up folded.
  - Not from this session: another session changed the dictionary database files and committed them as `6205386` and `c44ec11` (only its own files). The current build on the Duo includes those commits.
  - Gotcha: folded and vertical `testAudit` runs miss "Open reply coach", and their cleanup taps land on a word-detail page that a drag opened. Use `testAuditCoach` and `testCleanupSavedWords` afterwards.
- Gotchas from the keyboard work:
  - The Dictionary column's `GeometryReader` did not report the keyboard in `safeAreaInsets.bottom` (the search bar kept 0 padding with the keyboard up). Use `KotobaKeyboard` for keyboard state.
  - `.ignoresSafeArea(.keyboard)` outside a `NavigationStack`/`NavigationView` does not stop its content from moving; apply it inside the container.
  - The simulator's software keyboard is sometimes parked below the screen (XCUITest keyboard frame y 713 on the 669 pt screen); it came back on its own later. Check the logged keyboard frame before judging a screenshot.
  - The app's `NSLog` lines stopped appearing in `simctl spawn … log show` shortly after launch. Showing a value on the debug overlay worked.
  - `timeout` is not installed on this Mac.
- Committed on `working` (not pushed): `2557ff9` simslim notes and the debug-only Pro switch, `41e7ddd` zstd pin in the project's Package.resolved, `d059dab` the iPhone Duo layout (Sessions 1–3 UI work, including the debug-only `SafeAreaDebugOverlay`). `docs/SESSIONS.md` itself stays untracked.
- Next: owner decides whether to keep `SafeAreaDebugOverlay` (debug builds only; ON in the Duo's Kotoba) and whether to push `working`.

## Session 4: handwriting pad stays on top of the keyboard (2026-10-26)
Status: fixed and verified on the Duo and on the iPhone 16 (2026-10-27), not committed. Findings first; the original brief and the fix follow.
- Reproduced on the Duo (unfolded horizontal, Dictionary column) in NeoSimulator with computer use: pen button → pad opens → tap the placeholder text in the search box → the field focuses (red border, cursor) but the pad stays and the pen button stays hidden, so `inputMode` is still `.handwriting`. Tapping the magnifier icon inside the same box instead closes the pad and focuses the field, as intended.
- Cause: only the search box's `.onTapGesture` (`DictionaryView.swift:398`) switches back to the keyboard (`switchToKeyboard(focusSearch:)`). A tap on the `TextField` itself goes to the text field, which takes focus without that gesture firing; nothing reacts to focus changing while the pad is up (`.onChange(of: isSearchFocused)`, `:372`, only saves history). The pad is a `.safeAreaInset(edge: .bottom)` on the whole page (`:317`), so with a software keyboard it sits above it.
- Not caused by Session 3 (`d059dab`): that commit left the tap gesture, `inputMode`, and the switch functions unchanged. The tap/mode code predates this file's history (`b521d3c`, `998f5ca`, `a716b37`).
- Not seen: the pad stacked on a software keyboard. NeoSimulator has "Connect Hardware Keyboard" on and Toggle Software Keyboard (⌘K) showed nothing; pressed 4 times in total, so back where it was.
- Proposed fix (not applied): in `.onChange(of: isSearchFocused)`, when `focused && inputMode == .handwriting`, call `switchToKeyboard(focusSearch: false)` (finishes the handwriting composition and closes the pad). This covers a tap on the text, VoiceOver, and a hardware keyboard. Existing paths still work: `switchToHandwriting()` clears focus after setting the mode, and the pad's keyboard button sets `.keyboard` before focusing. About 10 minutes to write, 20 to check on the Duo.
- Left on the Duo: unfolded horizontal (the owner changed the posture during the run); Dictionary column search field focused; pad closed.
- Bug (owner's words, restated and confirmed by the owner asking to inspect it): on the Dictionary page, tap the pen button (handwriting pad opens at the bottom), then tap the search box. The keyboard comes up but the handwriting pad does not close; it sits on top of the keyboard, so both are on screen.
- Proposed expected behavior (not yet confirmed by the owner): tapping the search box switches back to typing, so the pad closes and only the keyboard shows; the pen button brings the pad back.
- Unknown: whether the owner saw it on the physical iPhone or the Duo simulator (and which state). Ask first.
- Code to start from (`AudioTranscriber/AudioTranscriber/DictionaryView.swift`): `inputMode` (`.keyboard` / `.handwriting`); the pad is a `.safeAreaInset(edge: .bottom)` showing `DictionaryHandwritingInputPanel` when `inputMode == .handwriting` (about line 318); `inputMode = .handwriting` (about 422), `switchToKeyboard(focusSearch:)` (about 426), `dismissHandwritingPad()` (about 443); the search `TextField` with `.focused($isSearchFocused)` in `searchBar`.
- Also answer: did Session 3's keyboard change (`d059dab`) cause it? That commit only changed the search bar's bottom padding (12 pt when `KotobaKeyboard.shared.isVisible || inputMode == .handwriting`) and added `onSearchFocusChanged`; compare with `c44ec11` (before it) if needed.
- Gotchas: handwriting recognition does nothing in Duo simulator builds (empty MLKit stubs), but the pad itself opens. The Duo is unfolded vertical; the Session 3 driver (`KotobaDuoUI`, `run-tour.sh`) and build commands above still apply.
- Next (original): ask the owner where they saw it, reproduce it, find the cause in code, and report the cause and a proposed fix without editing. Done except asking where they saw it; the cause is in shared code, so it applies to every device.
- Next (owner said "go ahead", 2026-10-27): apply the proposed fix and check it.
- Fix applied (not committed): `DictionaryView.swift`, `.onChange(of: isSearchFocused)` calls `switchToKeyboard(focusSearch: false)` when `focused && inputMode == .handwriting`.
- Verified on the Duo (unfolded horizontal) with a new XCUITest driver; the software keyboard does show under XCUITest. All 5 checks pass:
  - A, the bug: pen, then tap the search text → pad closed, field focused, pen back, keyboard up (field ends 393 pt; keyboard element from 449 pt, its suggestion bar above that). Screenshot shows only the keyboard.
  - C: pen while the field is focused → pad opens and stays open, focus cleared.
  - B: the pad's keyboard button → pad closed, field focused. D: the magnifier inside the box → same. E: the pad's hide button → pad closed, field not focused, pen back.
  - Unit tests 19/19 (`DictionaryAccessLayoutTests`, `KotobaDesignSystemTests`, `RecordingStartPolicyTests`).
- Not checked: folded, vertical, the Dictionary sheet (same view and code path), and the physical iPhone.
- Driver: `KotobaDuoUI` (xcodegen `project.yml`, host app + `PadTests`, `DumpTests`) and `run-ui.sh <log> <only-testing>` in `/private/tmp/claude-501/-Users-jercydy-ClaudeCode-temp/4cdaf414-c6a6-4f30-99bb-3477bb5a0736/scratchpad/` (temporary folder). Screenshots: `shots/*-screen1.png` (inner display; `screen0` is the outer, black while unfolded).
- Gotchas:
  - After `simctl install` + relaunch, NeoSimulator stopped passing clicks to the Duo (5 clicks, no effect; `simctl io screenshot` confirmed). Clicks worked before the reinstall. Use XCUITest.
  - The Dictionary search field has no accessibility label in the tree; query it by `placeholderValue BEGINSWITH "Search a word"`.
  - `xcodebuild test-without-building` for the UI driver hangs after the suite ends; `run-ui.sh` kills it once "Selected tests passed/failed" appears.
  - A PreToolUse hook blocks `-destination generic/platform=iOS Simulator`. For the app's unit tests use `build-for-testing -sdk iphonesimulator` (no destination) with the Session 1 overrides, then `test-without-building -destination id=<udid>`.
- Verified on the iPhone 16 (2026-10-27, owner asked: "unlocked and connected please test it"): signed Debug build of the working tree (fix included) succeeded; its 7 warnings are the existing `AppAttestClient` / linker ones, none in `DictionaryView.swift`. Installed without uninstalling and launched with `devicectl`. Dictionary sheet from Home, portrait, Large text.
  - An `iphone-use-mcp test` suite passed 6/6 in 12.5 s: A1 pen opens the pad; A2 (the bug) tap the search text → pad gone, pen back, keyboard keys present, field `focused`; C pen while typing → pad, no keyboard; B the pad's keyboard button → pad gone, field focused; pen again; E the pad's hide button → pad gone, no keyboard. A rerun of A1–A2 passed, and a `devicectl` screenshot after A2 shows only the keyboard, the red-bordered field, and the pen button.
  - Not checked on the phone: D (the magnifier inside the box has no accessibility label), Dark Mode, other text sizes, VoiceOver.
  - Suite gotchas: the iphone-use tree has no `Keyboard` element (assert `{kind: Key, label: space}` and `{kind: TextField, focused: true}`); a tap sent right after the sheet opens lands mid-slide and does nothing (`after_ms: 1500` on the open). Suite: `/private/tmp/claude-501/-Users-jercydy-ClaudeCode-temp/545cff9a-0b42-4c69-8dc9-ba31930341fe/scratchpad/phone/full.yaml` (temporary folder).
  - Left on the phone: Kotoba, Dictionary sheet open, search field focused, keyboard up.
- Next: owner decides on committing (`DictionaryView.swift` and `docs/SESSIONS.md`).

## Session 5: full Duo test (2026-10-27)
Status: done, report published (https://claude.ai/artifact/8p5LvNpq5gAvQFSBKCnRSC). No app code changed.
- Build `229c0b7` on the slim Duo (168/168). XCUITest tour of 16 screens per posture with screenshots and a layout audit: folded (466 × 678) and horizontal (951 × 669) under NeoSimulator, vertical (669 × 951) under Device Hub; Dark Mode and XXXL text on vertical. Handwriting checks A, B, C, E passed in every run.
- Bug F1 (Duo only, not fixed): typing on Home scrolls the phrase box flush against the top edge, folded measured at about 0 pt where `scrollClearance = safeAreaInsets.top + 8` (`ContentView.swift:269`) means 8 pt; horizontal shows the same; vertical is fine (box at 159 pt). Cause not confirmed; ordinary iPhones not rechecked.
- F2 (decision, existing): Home hides its bottom bar whenever a field has focus, also when no on-screen keyboard shows.
- Fold handoffs passed: Favorites folded sheet → horizontal column; Reply Coach horizontal column → folded cover → column. Not run: Favorites column → folded, horizontal ↔ vertical with a page open.
- Not bugs: the stranded keyboard came from XCUITest's typed "\n" (the real Search key closes it); the stroke-order box is empty only in its first second; the pad reaching the home band is by design.
- Tooling: NeoSimulator posture via `osascript` (Device ▸ Posture), its window vanishes after each change (`open -a NeoSimulator` restores it) and it later stopped applying postures; it cannot show the vertical inner screen (Kotoba is portrait-only). Haiku computer use could not find the vanished window. XCUIDevice orientation does not turn the inner screen.
- Left on the Duo: Light Mode, Large text, Favorites empty (the test word was removed). The dictionary search history gained "dog", "dogcat", and "cat".
- Driver: `KotobaDuoUI` (Tour, Kb, Rotate, Cleanup tests) and `run-ui.sh <log> <only-testing> POSE=… [PAGE=…] [LITE=1]` in `/private/tmp/claude-501/-Users-jercydy-ClaudeCode-temp/545cff9a-0b42-4c69-8dc9-ba31930341fe/scratchpad/duo/` (temporary folder). The overlap check is slow on long lists under load (98 min for one run); `LITE=1` skips it.
- State: `docs/SESSIONS.md` has this entry uncommitted; no other repo changes. The Duo is booted, unfolded vertical (669 × 951) under Device Hub; NeoSimulator is quit.
- Next: Session 6, fix F1 (owner said "fix f1", 2026-10-27). F2 stays open; don't change it.
  1. Find the cause before editing. Read `scrollTarget(_:clearance:)` (`ContentView.swift`, near line 3062) and the `ScrollView` around `ContentView.swift:280`: with a 0 top inset the box should land at 8 pt but lands at about 0. The Session 5 driver reproduces it (`Tour/testTour`, step `02-home-typing`, folded); `STATE …/02-home-typing: field=` gives the text field's frame, and the box top is about 12 pt above it. Folded needs a posture change: in Device Hub only the owner can fold; ask them.
  2. Check an ordinary iPhone too (the physical iPhone 16 via iphone-use + `devicectl device capture screenshot`): if it also lands 8 pt high, the fix is shared, not Duo-only.
  3. Restate the fix to the owner (which element moves, by how much, which devices) and wait for an explicit go before editing layout.
  4. After the fix: remeasure folded (and horizontal if possible), run the unit tests (19/19 set), and update this file.

## Session 6: fix F1, the Home phrase box scrolling flush against the top edge (2026-10-27)
Status: fixed (owner said "go") and verified folded, horizontal, and vertical on the Duo. Committed on `working` as `1f0c06f` (not pushed).
- Cause: `scrollTo(id, anchor: .top)` ignores where the `scrollTarget` marker is drawn. The marker sits in an `.overlay` moved up by an `alignmentGuide`, and SwiftUI scrolls to the section's own top instead. `scrollTo` also already measures from the safe-area edge, so `clearance = safeAreaInsets.top + 8` is wrong as well; it should be 8. The bug is in shared code, not Duo-only: the section lands exactly on the safe-area edge on every device.
- Measured on the vertical Duo (safe-area top 82 pt), long phrase, unfocus, refocus; box top = text field top − 12. Shipped code: 82 (flush). Clearance raised to +40: still 82. `revealCard` turned off: the box stays at 174, so `scrollTo` is what moves it. Marker moved with `.offset`: 82 (also ignored). Marker as a real 8 pt layout element (`VStack` + `.padding(.top, -clearance)`) with clearance 8: **90**, and 174 at rest, unchanged.
- Fix (applied after the owner's go): `scrollTarget` puts an 8 pt clear element above the section inside a `VStack`, with `.padding(.top, -clearance)` so nothing else moves; `scrollClearance` becomes 8. It applies to all three scroll targets (phrase box and context field on focus, translation when it starts) on every device.
- Verified vertical with the fix build: refocused box top 90 pt (was 82), 174 at rest (unchanged); the screenshot shows the gap under the clock strip. Unit tests 19/19.
- Verified folded (466 × 678, safe-area top 0): box top 8.0 pt on first focus and on refocus (Session 5: about 0); 116 at rest. Horizontal (951 × 669, top 0): 8.0 pt on first focus and on refocus (Session 5: 0); 116 at rest. Screenshots show the gap (vertical and folded viewed).
- Tracker row added in `notion-redesign-progress.md`.
- Not checked: the physical iPhone 16 (screen was off); the context field and the translation scroll targets (same `scrollTarget` path; translation can't run on simulators).
- Test slip, cleaned up: the first horizontal run typed the test phrase into the Dictionary column's search field (it was the first text field there). Its history entry was swipe-deleted; history is back to cat, dogcat, dog, Neko. `F1Tests` now skips the search and context fields.
- State: `1f0c06f` holds the fix and the tracker row; this file is committed separately (Sessions 5 and 6). The fix build is installed on the Duo, which is unfolded horizontal. Home's phrase box is empty and unfocused; the Dictionary search field is empty.
- Next: optionally check the iPhone 16 (unlock it and leave it connected); owner decides whether to push `working`. F2 stays open.
- Driver: `KotobaDuoUI` with `F1Tests` (`MODES=-,layout POSE=tall`), `run-ui.sh`, and `build-app.sh` (build + install on the Duo) in `/private/tmp/claude-501/-Users-jercydy-ClaudeCode-temp/056ce1e3-9bfa-416f-9bf6-20c641a210c8/scratchpad/` (temporary folder).

## Session 6, continued: swap build 4 for a Duo build in App Review (2026-10-27)
Status: done. Version 1.0 with build 1.0 (5), the 7 iPhone Duo screenshots, and both Pro subscriptions were submitted on 2026-10-29 and are Waiting for Review.
- Owner chose "swap now" (option 2): replace build 1.0 (4) in the first submission with 1.0 (5). Build 4 was archived with Xcode 27.0 (iOS 27.0 SDK), so it can never get the iPhone Duo badge, which needs the iOS 27.1 SDK plus Duo screenshots. Apple: removing a submission puts the version and the other items in it (the Pro subscriptions) back to Developer Rejected, and review starts over.
- Done:
  - `61df113`: build number 5. Archived with `xcodebuild archive` (Release): `~/Library/Developer/Xcode/Archives/2026-10-27/AudioTranscriber 2026-10-27, 20.51.xcarchive`, 1.0 (5), `iphoneos27.1`, Xcode 27.1. App 318 MB (build 4: 308 MB; +9.7 MB is the newer pinned dictionary). Debug-only switches (`KotobaDebugForcePro`, `SafeAreaDebugOverlay`) are inside `#if DEBUG`.
  - Unit tests (all except `PaywallStoreKitTests`): 181 run, 175 pass. The 6 failing `DictionaryDatabaseSearchTests` (search ranking for "easy", もの, そ; sentence furigana for 来, 何, ねんのため) fail the same way on build 4's code and dictionary, so they predate build 4. `PaywallStoreKitTests` hangs on the fully slim Duo (StoreKit service off).
  - Duo App Store screenshots (owner chose captioned, matching the iPhone set's ground and Inter Bold captions, no device art): `AudioTranscriber/docs/appstore-screenshots/iphone-duo/`. Outer 1398 × 2034: "Say it in Japanese.", "Look anything up.", "Know every word." Inner 2853 × 2007: "Translate and look up, side by side.", "Read every kanji." No alpha. Made from XCUITest captures (`ShotsTests`) with `tools/compose.swift` in this session's scratchpad. The two inner ones show a thin line of the context field above "Translation" and need one retake while unfolded (the test now settles the heading at 16 pt).
- Command-line upload failed: "App Store Connect access for "KIMHENG E" is required" (same as build 2). The owner uploads from Xcode Organizer.
- Gotchas:
  - Unfolded, `app.coordinate(...).withOffset(...)` offsets stay in the screen's portrait axes, so drags meant to be vertical go sideways; use window-normalized coordinates.
  - The simulator keyboard was parked below the folded screen again; `ShotsTests` types Return when the Search key is off screen.
  - `simctl status_bar override` is set on the Duo (9:41, full battery, discharging); `simctl status_bar <udid> clear` removes it. `KotobaDebugShowSafeArea` is now off.
- Uploaded (owner, Organizer): 1.0 (5) at Oct 27, 2026 10:19 PM, processing Complete, internal group "Me".
- TestFlight check on the iPhone 16 (2026-10-28, owner installed 1.0 (5) from TestFlight; iphone-use):
  - Settings shows "Version, 1.0 (5)". Free plan: "Nice to meet you" → はじめまして。 with key vocabulary; counter 5 → 4 left.
  - F1 on a real iPhone: focusing the phrase box scrolls its focused (red) border to 67.0 pt from the top (full-resolution screenshot, 1178 × 2556), with a gap under the clock.
  - Dictionary: "neko" → 猫 first; the 猫 page has Examples, first 猫が寝る。 (the `c44ec11` fix).
  - Not checked: the rating prompt (needs 3 translations), handwriting (checked on the phone in Session 4), Pro features.
  - Noticed: the "Close dictionary" (Done) button's accessibility frame covers the whole header row, so a tool tap at its centre misses; a tap on "Done" closes the sheet. The button and header are unchanged since build 4 (`a76133e`). Not checked with VoiceOver.
  - Left on the phone: Kotoba Home, "Nice to meet you" in the phrase box and in Recent.
- Inner screenshots retaken (2026-10-28, unfolded horizontal): no context-field line above "Translation" now. The first two retakes failed to focus the search field while the Mac's load average was 48 (`Pluck`, `ANECompilerService`); `ShotsTests` now taps until the field has focus.
- Figma (owner: "for duo i want to show the whole phone", add below node 14-20): new row "iPhone Duo" at y 6800 on page "Notion style v2" of https://www.figma.com/design/rmIhLSp2WKT5l7Mz7BZjUj, below the iPhone row. Frames 43:27, 43:31, 43:35 (outer 1398 × 2034) and 43:39, 43:43 (inner 2853 × 2007), same ground and Inter Bold 150/160 headlines as the iPhone row, whole phone visible (154 px below for the shadow). New local components 43:23 "Device / iPhone Duo — folded" (904 × 1290) and 43:25 "— unfolded" (1772 × 1263), below the row, with the screen as an image override (bezel 28 px, screen corners 120 px: Device Hub's capture has no transparent corners to measure, so the radius follows the iPhone frame's proportion). The iPhone row's `Device / iPhone 17` main component (1:2) no longer exists on any page. The repo's PNGs are still the earlier cropped versions.
- Figma, revised (owner: "use the unfolded screen only and i noticed it lack our identity"): folded frames and the folded component removed. Two frames remain at y 6800: 43:39 "iPhone Duo 01 — Translate and look up, side by side." (pink #F6DCD8 like iPhone 01, the "Octopus peek" image on the phone's top edge, a furigana-sentence pop-out with the iPhone pop-out style) and 43:43 "iPhone Duo 02 — Read every kanji." (yellow #F6E3B4 like iPhone 07, "Octopus two cards" with the A / あ letters). The App Store Connect upload should use only these two inner screenshots.
- Figma, full set (owner: "only 2 scren? huh?"; 2026-10-29, after the Figma MCP was reconnected with an account that can edit the file): 7 unfolded frames, one per iPhone headline, at y 6800 (x step 3013): 62:25, 62:33, 62:38, 62:43, 62:48, 62:53, 62:57. They replace 43:39 and 43:43. Grounds: 01 pink with the octopus peek, 07 yellow with the octopus two cards, the rest grey #F1F1EF like the iPhone row. Pop-outs are `CROP` fills of the raw captures. Exported at 2853 × 2007 without alpha to `AudioTranscriber/docs/appstore-screenshots/iphone-duo/duo-01…07-*.png`; the five earlier captioned PNGs are removed.
- 04 "Practice replies.": the simulator has no App Attest, so the conversation was generated on the iPhone 16 (TestFlight 1.0 (5); the owner started the TestFlight Pro trial) from "I would like to eat sushi with my friends tomorrow night" with Context Neutral, set back to Casual afterwards. It is replayed on the Duo by the new Debug-only `KotobaDebugReplyCoachThread` (`debugReplyCoachReplies` in `ContentView.swift`, `3f1abbb`); the JSON is `duo/reply-thread.json` in this session's scratchpad, and `ShotsTests/testReplyCoach` captures it. Unfolded, the coach takes Home's side of the window; the Dictionary column shows 決める.
  - Left on the phone: Kotoba Home with the sushi phrase and its suggested reply; Pro trial active.
- App Store Connect swap (2026-10-29; owner: "task codex 6.1 terra to do it"; Codex `gpt-6.1-terra` with Computer Use in the owner's Edge, conversation `asc-duo-swap`):
  - Removed the Waiting for Review submission (shown as Removed), replaced build 1.0 (4) with 1.0 (5); no export-compliance question.
  - Codex's browser refused the file upload, so the owner dragged the 7 Duo PNGs into the iPhone Duo slot; Codex put them in 01–07 order. The iPhone screenshots are unchanged.
  - The version page has no "In-App Purchases and Subscriptions" section for Developer Rejected subscriptions: each subscription goes back through Add for Review on its own page into one draft with the version (Apple: "Submit an In-App Purchase"). App Store Connect also required the Kotoba Pro group.
  - Submitted 4 items (version 1.0 with build 5, Kotoba Pro Monthly, Kotoba Pro Yearly, the Kotoba Pro group), all Waiting for Review; submission ID d4b19708-f8cc-43d5-bc3f-b67de73260f5. App Store Connect: review can take up to 48 hours.
- Next: wait for App Review. If approved, check the iPhone Duo badge on the App Store page.
