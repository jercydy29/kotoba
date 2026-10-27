# Kotoba Notion-inspired redesign progress

Updated October 2, 2026.

**Current status: implemented and verified on a simulator fixture; signed build installed and launched on the iPhone; see remaining gaps below.**

Visual authority: [complete blueprint](notion-app-redesign-prompt.md). Reference: the implemented iPhone Inbox design, including the Lucide migration and readable-placeholder, Reduce Motion, and minimum-target corrections.

## Preparation completed

- Inspected the actual Kotoba app structure, typography, recording/translation flow, dictionary/kanji, Favorites/flashcards, Reply Coach, Settings, StoreKit, and build setup.
- Replaced the old design guide with a single canonical blueprint and linked it from root/iOS agent instructions, the root README, and `CLAUDE.md`.
- Removed 32 obsolete concept/blueprint files; see [the exact cleanup inventory](notion-design-cleanup.md).
- Preserved the prior UI review and offline dictionary architecture as explicitly historical engineering records. Current product, build, readiness, security, and dictionary-data references remain available.
- Added three inspected runtime Inbox captures and a source-code text snapshot with provenance, rather than generated Kotoba mockups.
- Application implementation, running app appearance, font resources, backend/website behavior, and device deployment were not changed by preparation.

## Implementation — September 28, 2026

**Status: implemented across the app, verified on an arm64 simulator fixture, signed build installed and launched on the iPhone 16. Open items are listed below.**

### Source changes
- `AppTheme.swift` is the single design layer: semantic light/dark/Increase Contrast colors, Inter roles with Dynamic Type and Bold Text, a Hiragino Sans cascade for Japanese (system cascade for Chinese/Korean source text), `KotobaIcon`/`KotobaSymbol` Lucide wrapper, buttons, choices, fields with readable `kotobaPrompt` placeholders, callouts, tags, separators, empty/loading states, Reduce Motion–gated motion, and furigana that reserves real ruby height and lets Japanese wrap between characters.
- Migrated: home, typing/recording, context, translation and vocabulary, history, Reply Coach, dictionary and handwriting, word/phrase/kanji detail, favorites, decks and import, flashcards (opacity reveal, no 3D flip), Settings, language picker, paywall, shared dictionary bar. Hero art, glass helpers, gradients, the old theme API, Manrope, and Noto Sans JP were removed. Gesture state machines, services, storage keys, and StoreKit logic are unchanged.
- Resources: Inter 4.1 Regular/Medium/SemiBold/Bold (`Fonts/INTER-SOURCE.txt`, `Fonts/Inter-OFL.txt`); 59 Lucide 1.48.0 icons (`Resources/LUCIDE-LICENSE.txt`, `Resources/LUCIDE-SOURCE.txt`, same transform as Inbox).
- Tests added: `KotobaDesignSystemTests` (font registration, role faces, Bold Text, Dynamic Type, Hiragino fallback, other scripts, every icon loads and draws, Reduce Motion, measured contrast in light/dark × normal/Increase Contrast) and `PaywallStoreKitTests` (SKTestSession with `Kotoba.storekit`: products/prices/trial eligibility, completed purchase, Ask to Buy pending, failed transaction).

### Evidence
- CocoaPods workspace, generic iOS device, unsigned `build-for-testing`: succeeded. Signed Debug build for `00008140-001115240C40801C` (`com.jercydy.kotoba`, team profile): succeeded, no app-source warnings.
- The product workspace cannot run on the installed simulator (Pods exclude arm64 simulators; only an arm64 iOS 27 runtime exists). Tests and screenshots used an isolated scratch copy with CocoaPods stripped (ML Kit excluded by the existing `#if canImport`) and labeled synthetic fixture data. Handwriting therefore used the Vision fallback there.
- Unit tests on that copy: 134 run; all pass except 6 `DictionaryDatabaseSearchTests` (12 assertions). The same 6 fail on the untouched HEAD source built the same way, so they predate the redesign.
- Screenshots inspected (iPhone 17e simulator): light and dark home, typing with keyboard, loading/cancel, connection error with retry, permission-denied recovery, context disclosure, translation with furigana, history (Latin, Chinese, Korean, Arabic), favorites, flashcard front/answer/finish, dictionary history/results/no-match/handwriting, word, verb and kanji detail, Reply Coach, Settings, language picker, paywall with StoreKit test products.
- Real simulator settings, confirmed by the app's own log: Accessibility XXXL text, Increase Contrast, Bold Text, Reduce Motion. Large-text defects found and fixed: words breaking in headers and rows, the page widening from unbreakable furigana, oversized bottom controls (now tab-bar sized with the large-content viewer), flashcard card squeezed to zero height (practice now scrolls as one unit), icons overflowing fixed columns.
- Device: `devicectl device install app` succeeded without uninstalling; `devicectl device info apps` lists Kotoba 1.0 (1). The first `devicectl device process launch` failed because the phone was locked; a retry after unlock reported “Launched application with com.jercydy.kotoba bundle identifier.”

### Remaining gaps
- On the iPhone: real recording, microphone/speech permission flows, ML Kit handwriting, and App Attest on the device.
- Not performed: VoiceOver walkthrough, iPad and landscape layouts (iPhone is portrait-only by existing configuration), iOS 16 runtime (compile-time only), a live sandbox purchase.
- Recording visual states (arming, recording, cancel) are implemented from the real state machine but were not exercised on a simulator.
- Settings privacy/terms URLs (`kotoba-app.com/privacy`, `/terms`) have no pages on the current website; unchanged.

### Review — September 28, 2026 (Claude + Codex)
- Verified unchanged against HEAD: mic hold/arming/cancel functions and gesture wiring, source/context editor bindings (500-character limit, newline submit), dictionary search field, flashcard grading/progress, StoreKit purchase/restore flow, and every `@AppStorage` key. No iOS 16 availability issues found.
- Fixed: unselected choices, paywall plan rows, and handwriting candidates drew `controlBorder` at 55–60% opacity (about 2:1 against the canvas). They now use the full role (3.9:1 light, 4.5:1 dark), as Inbox does.
- Open decisions:
  - Home hides the whole bottom bar (microphone, Dictionary, Favorites, Settings) while an editor has focus. HEAD kept it visible.
  - Paywall legal links: added. The paywall now has Manage subscription (`AppStore.showManageSubscriptions`, falling back to the App Store subscriptions page), Terms of Use (Apple's standard EULA), and Privacy Policy. Settings uses the same `SubscriptionLinks` constants and shows Manage subscription to subscribers. The privacy link now points to `https://transcriber-gamma.vercel.app/privacy`, which is live.
  - Saved sentence rows lead with the source text rather than Japanese, as in HEAD.
- Known limit (also in HEAD): a single word with furigana that is wider than the page at the largest text sizes cannot wrap inside its ruby group.

### Reply actions — September 28, 2026

- Moved the short-response action into the Japanese action row beside Listen, Copy, and Save. Shortened its visible label to “Reply” to fit the row; VoiceOver retains “Suggest reply” for clarity.
- Moved the full conversation entry to the lower area as “Reply Coach,” with the Lucide conversation icon.
- Removed the suggested-reply Pro badge and introductory description. The suggested-reply section appears when loading, showing a result, or reporting an error.
- Retained the subscription gate, dictionary interaction guard, generated reply content, copy/retry controls, and conversation sheet.
- Label follow-up: signed Debug build passed without warnings (`/tmp/kotoba-reply-label-build.log`); installed and launched the updated app on the same iPhone 16.
- Result placement fix: the suggested-reply result (loading, reply, error/retry) was still drawn below the English translation and Key vocabulary, away from the Reply action that requests it. It now appears directly under the Japanese action row; Reply Coach remains at the bottom. Signed Debug build succeeded; installed and launched on the iPhone 16. Not yet exercised against the live reply API.
- Validation: signed Debug build through the CocoaPods workspace succeeded without warnings; `git diff --check` passed for the edited files. Installed without uninstalling and launched `com.jercydy.kotoba` on the paired iPhone 16 (`00008140-001115240C40801C`). Build log: `/tmp/kotoba-reply-layout-build.log`. This small layout change was not separately screenshot-tested or exercised against the live reply API.

### App icon and brand red — September 28, 2026

- Replaced the retired neon-blue `AppIcon.png` with a Notion-illustration-style brick-red octopus holding an あ flashcard (1024×1024, opaque RGB). The user chose it from two Codex-generated concept sheets; Codex then refined it (larger figure and card, bolder あ). It was checked by eye at 1024 px and 60 px.
- The `link` role, which is also the app-wide `.tint`, changed from blue to the icon red: light `#B33A36`, dark `#F0AAA5`, Increase Contrast `#8E2A27` / `#F7C4C0`. The user explicitly accepted it being the same hue as `dangerText`, so links, focus rings, and the text cursor now match error and destructive red. The blueprint color tables were updated.
- Contrast was calculated rather than run through `KotobaDesignSystemTests`. It is at least 5.48:1 on canvas and surfaceSubtle in every mode.
- The signed Debug build through the CocoaPods workspace succeeded. The app was installed without uninstalling and launched `com.jercydy.kotoba` on the iPhone 16. The home-screen icon and red tint were not screenshot-verified.

### Octopus mascot moments and dark-mode red — September 29, 2026

- Dark mode now uses the icon's red hue instead of pink. `link` and `dangerText`, which are now one color, are `#B33A36` light and `#E45D58` dark, with Increase Contrast `#8E2A27` / `#E87673`. `dangerSurface` dark became `#2A1C1B` so error text keeps 4.5:1.
- Added `KotobaMascot` and six Codex-drawn poses (`Assets.xcassets/Mascot`, 480 px, transparent with a sticker edge; checked on light and dark canvases). They appear in:
  - Empty Favorites and History: asleep.
  - History search and dictionary with no match: puzzled.
  - Dictionary search for たこ, タコ, 蛸, 章魚, octopus, or tako: waving, with one line of text.
  - A perfect flashcard deck: hanamaru, with a VoiceOver label.
  - Eight quick taps on Settings → Version: ink.
  - A long press on the Home title: peeking over the bottom bar.
- The blueprint gained a "Mascot moments" section as a deliberate exception to its no-illustration rule.
- Validation:
  - The signed `build-for-testing` for the iPhone 16 succeeded without warnings.
  - `KotobaDesignSystemTests` ran on the device: 15/15 passed, including contrast in all four modes, the new mascot-asset test, and the octopus-query test.
  - The app was installed and launched on the iPhone 16.
  - The six moments were not exercised on screen.

### Onboarding pages hold still — September 30, 2026

- Every onboarding page now gives its art the same fixed slot, so the art, the title, and the Continue/Start button start at the same height on all four pages. Before, page 3's word chips pushed its art and title down by about 133 pt. On the last page, the agreement line pushed the button up by about 51 pt and shrank the art.
- The agreement line keeps its space invisibly on the first three pages, and Skip keeps its place while hidden on the last page. At accessibility text sizes the line is too tall to hold empty space for it. At those sizes the pages keep that room, and only the last page shifts, as it did before.
- On page 3 the octopus takes the space the word chips leave in the slot. The chips stop growing at XXXL, so they no longer switch to a stacked layout. The last page's octopus is drawn 7.5% larger so its size and height match the first page's octopus.
- Validation on the iPhone 16:
  - A temporary launch flag auto-advanced the pages. It was removed before the installed build. `devicectl device capture screenshot` took the screenshots, and they were measured in pixels. Screen recording is not supported on this phone, so the slide itself was not captured.
  - Title top at default text size: 417.7 / 417.3 / 550.3 / 408.7 pt before, 408.7 / 408.3 / 408.7 / 408.7 pt after. The 0.4 pt is the overshoot of the "S".
  - Button top: 754.0 on the first three pages and 703.3 on the last before, 703.3 on all four after.
  - At XXXL, titles and buttons also aligned. At AX5, pages 1–3 aligned, nothing overlapped, and the last page scrolled.
  - The phone was returned to Large text with Larger Accessibility Sizes off. VoiceOver was not tested.

### Cheering octopus on "You're ready" — October 1, 2026

- At the user's request, the last page's octopus now cheers with both arms up, closed happy eyes, an open smile, and pink cheeks. The paper plane and its flight loop are gone, and the `octopus-send` and `paper-plane` assets were removed. The user picked this pose from six Codex drafts (gpt-6-astra, high effort).
- `octopus-cheer` is 960 × 960 px. Its red was flattened to the existing mascot red, and it is framed at the same size and position as `octopus-wave`, so the page no longer needs the 7.5% enlargement. While the page is on screen it does two quick hops about every two seconds. With Reduce Motion it stays still.
- The agreement footnote now breaks after "our", and non-breaking spaces keep "Privacy Policy" and "Terms of Use" whole. Before, "of Use." could wrap onto a line by itself.
- Validation: the signed Debug build for the iPhone 16 succeeded. It was installed and launched, and a `devicectl` screenshot of the last page at Large text showed the new pose, no plane, and the footnote on two lines. A temporary start-page launch flag was used for the screenshot and removed before the final build. Other text sizes and VoiceOver were not rechecked.

### Flashcard octopus on "Learn as you go" — October 1, 2026

- At the user's request, page 3 now shows the whole octopus holding up a flashcard in each of two raised tentacles. Before, it was reading a book above three word chips. The left card is the front and the right card is the back. The user rejected a first version where only the head peeked over two large cards, because it looked cut in half. They then picked this pose from three whole-body Codex drafts (gpt-6.1-sol, high effort). `octopus-two-cards` is 960 × 960 px with blank cards. Its red was flattened to the mascot red of `octopus-cheer` (#B83830), it was made fully opaque (the generated art was about 95% opaque), and stray specks were removed. `octopus-study` and `OnboardingWordChip` were removed because nothing else used them.
- The app draws the words on the cards, as page 2 does with its speech bubble. Their ink is fixed because the cards stay light in Dark Mode, and the text stops growing at XXXL. At the user's request the words are everyday favorites: 寿司 (sushi), 美味しい (tasty), and ありがとう (thank you). Longer words shrink to fit the card. While the page is on screen, each word shows its front, then its reading and meaning fade in on the back card, and then the next word appears. This is an opacity change, not a 3D flip, following the flashcard rule in the blueprint. With Reduce Motion, the first word shows both sides and stays still.
- Validation: the signed Debug build for the iPhone 16 succeeded and was installed and launched. `devicectl` screenshots at Large text in Light Mode showed all three words inside the cards, and a screenshot at XXXL in Dark Mode showed the first word. After that screenshot the text box was made slightly shorter and moved up, because "sushi" sat close to the tentacle; this final position was built and installed but not screenshot again. A temporary start-page launch flag was used for the screenshots and removed before the final build, and the phone was returned to Light Mode and Large text. Reduce Motion, accessibility sizes, and VoiceOver were not checked.

### Translating octopus on "Say it naturally" — October 1, 2026

- At the user's request, page 2 no longer shows the octopus lifting a giant speech bubble over its head. The user said that art looked "like AI slop". Now the whole octopus sits at lower left. Beside it, a gray English bubble leads through a red arrow to an off-white Japanese bubble whose tail points at its mouth. The user picked this layout from three Codex drafts (gpt-6.1-sol, high effort): talking, translating, and phone. `octopus-translate` is 960 × 960 px with empty bubbles. It was cleaned the same way as `octopus-two-cards`: mascot red #B83830, a fully opaque figure, and no specks. `octopus-chat` was removed because nothing else used it.
- The app writes the sentences. At the user's request they are travel phrases: "Where is the station?" → 駅はどこですか？, "One coffee, please." → コーヒーを一つください。, and "Can I pay by card?" → カードで払えますか？. The Japanese breaks between phrases (駅は / どこですか？), because the bubble is too narrow for one line and automatic wrapping split words. The Japanese still types itself out. The whole sentence is laid out once with its untyped characters clear, so it doesn't move or change size while typing. With Reduce Motion, the first pair shows in full and stays still. Page 3's fixed card ink is now a shared `OnboardingInk`.
- Validation: the signed Debug build for the iPhone 16 succeeded and was installed and launched. A series of `devicectl` screenshots at Large text in Light Mode showed all three pairs, the typing in progress, and the finished two-line Japanese inside the bubbles. A temporary start-page launch flag was used and removed before the final build. Dark Mode, other text sizes, Reduce Motion, and VoiceOver were not checked for this page.

### Sticker-sheet octopus on every onboarding page — October 2, 2026

- At the user's request, all four onboarding pages use the octopuses from the user's "Kawaii Red Octopus Sticker Sheet" as drawn, cut out of the sheet's dark glow background by `scripts/mascot/sticker_sheet.js`. Welcome: open eyes with cheeks; its blink frame is the same octopus with only the eyes swapped for the sheet's closed eyes, so the body doesn't jump. "Say it naturally": the winking, talking octopus with the same bubbles and arrow. "Learn as you go": the plain smiling octopus, its raised arms holding the two cards' lower edges (cards slightly taller; text spots unchanged). "You're ready": closed eyes and open smile. No Swift changes; `octopus-wave` also changes the Home header and dictionary easter egg.
- Sharper art (same day): the user found the sheet cut-outs blurry, so each octopus was cropped from the sheet and Codex image generation (gpt-6.1-sol) redrew it at 1254 × 1254 px with a transparent background. It drew one master body and changed only the faces, so all five share one body. The frames are in `docs/design-reference/octopus-sticker/`, and `sticker_sheet.js` now builds the pages from them. The blink no longer needs an eye swap. On the cards page the octopus is slightly smaller, so its head clears the card text. A `devicectl` screenshot of "Say it naturally" on the iPhone 16 showed crisp art.
- The sheet art has no off-white sticker edge; its dark outline sits directly on the canvas in Dark Mode.
- Validation: mock overlays confirmed every text spot stays clear of the octopus. The signed Debug build for the iPhone 16 succeeded, was installed and launched, and a `devicectl` screenshot of "Say it naturally" in Light Mode showed the text inside the bubbles. Other pages, Dark Mode, and other text sizes were not screenshot on device.

### Longer onboarding messages — October 2, 2026

- The user found the Welcome and "You're ready" messages too short next to pages 2 and 3, and picked new wording from two choices each. Welcome: "Your pocket helper for real-life Japanese. Say what you mean the way people really talk, and pick up new words along the way." "You're ready": "Type or speak your first sentence to try it. Words you save will wait for you in your flashcards."
- Validation: the signed Debug build for the iPhone 16 succeeded and was installed and launched. The new text was not screenshot on device.

### Layout review fixes — October 1, 2026

- The user reviewed a whole-app layout review (simulator screenshots of every screen) and approved its fixes and recommendations, with the switches kept red. Changes:
  - **Furigana:** a reading may now hang over the empty reading space above neighboring kana (about one reading character, or half a kana when another reading competes for it) instead of pushing words apart, so 教える no longer shows as 教 える. Neighboring kanji words that both carry readings share one reading (美術館前) unless the second is followed by its kana ending (近い). A sentence's first word starts on the left rail.
  - **Home:** a solid strip sits behind the clock and battery, and scroll targets stop below it. Settings moved to the header (from the right: Settings, History, then "5 left"); the bottom bar is Favorites, microphone, Dictionary. The Recent row scrolls to the screen edge. The custom-context hint reads "e.g. talking to my manager".
  - **Permissions:** launch no longer requests microphone or speech access; `prepareForRecording()` only prepares the audio session when both were already granted, and the first hold asks. Home error callouts have a dismiss button.
  - **Shared:** saved words and sentences show `lucide-heart-fill`. History and Reply Coach use the shared page heading with Done on the right and a Kotoba search field in History. Empty states with the octopus drop the small icon. Kanji readings and details align in one value column (`KotobaPropertyList`).
  - **Dictionary and words:** parts of speech display as short labels (`PartOfSpeechLabel`; conjugation and search still use the JMdict text). Result previews list one sense, the best match for the query or else the first, so 駅弁 no longer previews its crude second sense. Word pages, other forms, and dictionary matches lead with the written form except words usually written in kana. English search for "station" puts 駅 first through the learner preference table, and the common-word ranking test now covers it.
- Not done here: the onboarding word chips that repeated kana readings were replaced in the parallel onboarding work.
- Validation:
  - The signed Debug build for the iPhone 16 succeeded. It was installed and launched, and a `devicectl` screenshot showed the Pro header (History, then Settings), the edge-to-edge Recent row, and the Favorites, microphone, Dictionary bar.
  - On the isolated simulator fixture, `DictionaryDatabaseSearchTests` and `KotobaDesignSystemTests` ran 75 tests with 12 assertion failures, all in the same 6 search and furigana-tokenizer tests that already failed before this work. The new "station" expectation, the icon test with `lucide-heart-fill`, and the furigana renderer tests passed.
  - Fixture screenshots checked the Home header and bottom bar (Pro and free), the strip while typing and after a translation, the dismissible error callout, the vocabulary hearts, translation furigana, word and verb pages, dictionary results for 駅 and "station", kanji details, History, Reply Coach, the empty saved-words page, and the flashcard answer.
  - Not checked: dark mode, accessibility text sizes, VoiceOver, and the permission prompts on a fresh install.
- Found, not changed: the furigana tokenizer reads 三時 as みっじ.

## Landing page — October 2, 2026

- Rebuilt `transcriber-server/public/index.html`, `styles.css`, and `script.js`
  with the blueprint's neutral light/dark roles, Inter 400–700, local Lucide
  outlines, red link/focus accents, flat sections, and small control radii.
- Added a translation example with Casual/Formal tones, plain-Japanese copy,
  preview-only save state, a dictionary dialog, and three revealable flashcards.
  Example content is labeled; the page does not call the translation API.
- Updated feature and plan copy against current source: five free translations
  daily, offline dictionary, and the existing Pro learning tools. Kept the
  launch-update/support email destinations and linked the existing privacy page
  and configured Apple EULA. Reused the current app icon without changing it.
- Added keyboard/mobile navigation, native FAQ disclosures, visible focus,
  reduced-motion and increased-contrast treatments, and usable content with
  JavaScript disabled. All four local WOFF2 faces load; font/icon notices ship.
- Validation: Chromium interaction checks passed for tone changes, per-example
  saves, copy without furigana, dictionary Escape dismissal and focus return,
  flashcard reveal/next/restart, FAQ, and mobile menu. Widths 320, 375, 390, 580,
  768, 820, 1024, and 1440 px have no horizontal overflow or visible standalone
  controls below 44 × 44 px. Light/dark desktop and mobile screenshots inspected.
  Axe WCAG 2 A/AA, 2.1 AA, and 2.2 AA reported zero violations at 1440 and 390 px
  in light and dark. Reduced motion, increased contrast, and no-JS fallback pass.
  Enlarged text at 200% also fits at 320, 375, 390, 768, and 1440 px. Clipboard
  permission failure shows a usable fallback; local section and privacy links resolve.
- Evidence: `/tmp/kotoba-landing-qa/` contains local browser checks and screenshots.
  `node --check public/script.js` and `git diff --check` pass. This is local website
  implementation only; production publishing, iOS builds, and backend tests were
  not performed. Manual screen-reader and Safari coverage remain unverified.

## Landing page — notion.com match, October 2, 2026

- User request: match https://www.notion.com/ 1:1, including appearance mode and
  font. User decisions: appearance follows the device plus a System/Light/Dark
  footer switcher; Kotoba red `#B33A36` takes Notion blue's role; the octopus
  plays the role of Notion's doodles (hero peek, How it works cards, Pro card).
- notion.com is light-only, so dark mode uses Notion's own dark token layer
  (`#191918` canvas, `#31302E` surfaces, white-alpha text and borders) with
  `#E45D58` red. Its NotionInter font is replaced by the already-bundled Inter 4.1
  (text widths within 0.3% at hero sizes); Lyon Text, Notion's logo, illustrations,
  and copy are not used. No logo wall, testimonials, or statistics were invented;
  existing Kotoba content fills those slots.
- Rebuilt `transcriber-server/public/` with Notion's section structure: sticky 64 px
  header, centered hero with a pill word (yours. → stick. → count. → yours., once,
  under 5 s, static with Reduce Motion), demo panel, bento cards (Understand,
  Remember, Reply Coach), How it works cards, pricing-style plans, privacy banner,
  Q&A list, gray CTA band, and link-column footer. Product demos keep the app's own
  tokens under `.app-ui`. Removed copy: hero and section eyebrows, step numbers,
  button arrows, and the closing app icon. Added copy: the two pill words, FAQ and
  Contact links, footer column labels, and a Get in touch button.
- Intentional differences from Notion: every target has at least a 44 px hit area
  (invisible extensions keep Notion's 30/36/38 px visuals); footer rows are 44 px;
  no auto-scrolling marquees; the light "Free" badge text uses `#00000096` because
  Notion's `#0000008A` on `#F6F5F4` measures 4.48:1.
- Validation (Chromium, local server): computed h1, section and CTA headings, hero
  deck, card titles, captions, footer type, header height, and button radius/height
  match notion.com's measured values at 390, 768, 1024, 1280, and 1440 px with 0
  differences. Interaction checks pass for tones, per-example save, copy, dialog
  Escape and focus return, flashcards, FAQ, mobile menu, header hairline, the
  appearance switcher with reload persistence and theme-color, the one-pass pill,
  clipboard fallback, anchors, privacy route, and no-JS fallback. No horizontal
  overflow and no targets under 44 px at 320–1440 px; 200% text fits at 320–1440 px.
  Axe WCAG 2 A/AA, 2.1 AA, and 2.2 AA: 0 violations in 16 runs (system light/dark,
  forced light/dark, increased contrast, menu, FAQ, and dialog states at 1440/390).
- Evidence: `/tmp/kotoba-landing-qa/notion-match/` (scripts, Notion metrics,
  side-by-side captures). Not performed: production deploy, Safari, and manual
  screen-reader passes.

## Landing page — approved illustrated layout, October 3, 2026

- User approved the supplied split-hero reference and a replacement six-pose mascot
  sheet, asked to remove other versions, and authorized website implementation.
  This supersedes the October 2 Notion marketing layout. The app design is unchanged.
- Rebuilt `transcriber-server/public/index.html` and `styles.css` with a split hero,
  four illustrated benefits, alternating Translate / Understand / Practice / Everyday
  sections, Free and Pro summaries, a compact FAQ, and the illustrated closing CTA.
  Uses local Inter 400–700, Lucide, neutral colors, red actions, and pale art panels.
- The approved `assets/mascot/kotoba-poses.png` matches the uploaded file byte-for-byte
  (SHA-256 `692c6dfdcca9b4c366d81f93e93093673810e6bef6ad92decdc0bc1bcb138ff1`).
  CSS selects each pose without modifying its pixels or alpha. Removed the six older
  website mascot copies and superseded generated design drafts; iOS assets remain.
- Reused unchanged App Store screenshots 02 and 03, with CSS windows for the phone
  and vocabulary, plus HTML hero callouts from the screenshot's Japanese example.
  Existing tone, copy, per-example save, dictionary dialog, and flashcard demos remain
  functional. The old animated headline pill and its script were removed.
- Preserved system/light/dark appearance with local persistence, native FAQ disclosures,
  no-JS content, mobile navigation, support/launch-update email links, privacy and terms.
  Product captures and example cards stay light in both website themes. No release URL,
  testimonials, ratings, user totals, hard-coded prices, or trial claims were added.
- Validation: Chromium passes 20 layout checks at 320, 375, 390, 599, 600, 768, 839,
  840, 1024, and 1440 px in light and dark, with no horizontal overflow or standalone
  interactive targets below 44 × 44 px. At 200% text, 320, 390, 768, and 1440 px fit.
  All four Inter faces load. Axe WCAG 2 A/AA, 2.1 AA, and 2.2 AA reports no violations
  in four runs (390/1440 px × light/dark). Interaction checks cover tones, copying
  Japanese without furigana, per-tone saving, dialog Escape/focus return, flashcard
  reveal/next/restart, FAQ, local links, theme persistence, menu/Escape, reduced motion,
  increased contrast, and no-JS fallback. No page errors or failed asset requests.
- WebKit 26.5 passes 390/1440 px in both themes, including sprite display, tone changes,
  dialog dismissal, flashcards, and mobile menu. This is automated WebKit coverage,
  not a physical iPhone Safari or manual screen-reader pass.
- Evidence: `output/landing-page/` contains final desktop, mobile, dark, and hero images.
  `/tmp/kotoba-landing-v2-qa/` contains verification scripts and JSON results.
  `node --check public/script.js` and `git diff --check` pass. No backend or iOS behavior
  changed; no deployment or commit was performed.

## Landing page — editorial spacing and typography, October 4, 2026

- User requested a less generic landing page, different typography, generous negative
  space, and browser research on Dribbble and Pinterest. The supplied image appeared
  only as a text placeholder. Inspected the Todor Dimov Pinterest reference and LAIN's
  Lapalma Dribbble design; links and observations are in `public/assets/README.md`.
- Rebuilt the landing page around an oversized Newsreader heading, a small dictionary
  definition on the opposite edge, restrained IBM Plex Sans copy, open section spacing,
  flat learning notes, and ruled Free/Pro comparisons. Removed the floating phone
  collage, pastel illustration panels, and repeated mascot decorations. One small
  approved mascot remains in the closing section. Source images are unchanged.
- Website fonts are local WOFF2 assets with SIL OFL licenses and source metadata.
  Interactive translation, dictionary, and flashcard samples keep Inter and Lucide.
  Existing product claims, privacy/terms destinations, email links, and FAQ answers
  remain. The website is light only. No iOS or backend behavior changed.
- Versioned stylesheet/script URLs resolve the old cached script observed in the
  user's browser. The navigation's JavaScript class is now set by the external script,
  so the navigation stays usable if that script fails to load.
- Verified in the user's Edge browser at 320, 390, 640, 768, 1024, and 1440 px: no
  horizontal overflow or standalone interactive targets below 44 × 44 px. Fixed
  enlarged-heading/grid overflow; 200% text fits at 320, 390, 768, and 1440 px.
- Verified tone selection, per-tone preview saving, copying Japanese without ruby
  readings, dictionary dismissal and focus return, flashcard reveal/next, mobile
  menu/Escape/focus return, FAQ expansion, internal anchors, reduced motion, and
  no-JavaScript navigation/readable examples. Newsreader Roman/Italic, IBM Plex Sans,
  and all three used Inter weights load successfully.
- Axe WCAG 2 A/AA, 2.1 AA, and 2.2 AA reports zero violations at 390 and 1440 px,
  plus zero violations with increased contrast at 390 px. This is automated browser
  coverage; Safari and manual screen-reader coverage were not performed this turn.
- Evidence: `output/landing-editorial/` contains desktop/mobile full pages and hero
  screenshots, plus layout/text-size/axe results. `node --check public/script.js` and
  `git diff --check` pass. Local implementation only; no deployment or commit.

## Landing page — Chromatic Journal, October 4, 2026

- User asked for a `chromatic-journal` branch applying the saved Chromatic Journal
  design study to the landing page, with the reference's exact fonts. The previous
  editorial work was committed first on `landing-notion-match` (`10de0b7`).
- Rebuilt the page as a journal: translucent fixed header with app-icon mark and
  uppercase Roboto Condensed navigation; a narrow Kotoba-red ribbon; a short
  two-column opening; six peer entries in a 3:2 framed grid (two App Store captures,
  the live translation and flashcard samples, two mascot poses), each with Barlow
  Condensed metadata, Roboto Condensed title, Myriad Pro Light excerpt, and an
  underlined link; plans and FAQ in a 640 px reading column with uppercase Myriad
  headings; quiet closing row and footer. Phones get one column and a full-screen menu.
- Fonts: Myriad Pro Light/Regular/Semibold from user-supplied desktop files (subset,
  WOFF2; web license unverified, see `public/assets/fonts/WEBSITE-FONTS.md`); Roboto
  Condensed and Barlow Condensed from Google Fonts (OFL). Interactive samples keep Inter.
- All existing copy, product claims, email/privacy/terms links, FAQ answers, and
  sample behavior are unchanged. Added: "What works offline" opens its FAQ item; the
  open mobile menu makes the page inert and focuses its first link. Entries ease in
  on scroll where supported, starting at 40% opacity, skipped with reduced motion.
- Verified with Playwright in Edge and WebKit 26.6 at 1440, 1100, 820, 390, and
  320 px: no horizontal overflow, no console errors, measured type matches the study
  (27.37/22.08 px titles, 18.73/17.01 px excerpts, 15.27 px nav). Tone switch,
  dictionary dialog, flashcard reveal, FAQ deep link, and menu open/Escape/focus
  return work. Axe (WCAG 2 A/AA + best practice) reports zero violations at 1440 px.
  The only sub-44 px targets are inline links in FAQ answers. Not tested: 200% text,
  increased contrast, VoiceOver, physical iPhone.
- Follow-up (user request): removed all gradients. The ribbon is flat #b33a36 and
  each artwork frame uses one flat tint from its former gradient. Re-verified in Edge
  at 1440 and 390 px: no overflow, no console errors, zero axe violations.
- Evidence: `output/landing-chromatic-journal/`. Local only; not deployed.

## App typography and onboarding — landing page style, October 5, 2026

- User asked to redesign onboarding in the landing page's style and to change the whole
  app's fonts to the landing page's. Myriad Pro cannot be embedded in an App Store app
  under a desktop license, so the user chose Source Sans 3 as its stand-in. Work is on
  branch `onboarding-redesign`, started from `chromatic-journal` (`2b51a3b`).
- Fonts: bundled Roboto Condensed (Regular, Medium, SemiBold, Bold), Source Sans 3
  (Light, Regular, Medium, SemiBold, Bold), and Barlow Condensed (Medium, SemiBold, Bold)
  as static TTFs from Google Fonts with their OFL licenses (`Fonts/FONT-SOURCES.txt`);
  removed Inter. `KotobaTextStyle` gained a family: titles and buttons use Roboto
  Condensed, text roles Source Sans 3 (1 pt larger than the Inter sizes; body Light 18),
  tags and the new `label` role Barlow Condensed in capitals. Bold Text still raises each
  face one step; families map missing weights to their closest face; the Hiragino Sans
  cascade is unchanged. All call sites pick this up through the shared roles.
- Onboarding: same four pages, copy, animations, Skip/Continue/Start flow, and AI
  agreement. New look: #FAFAFA page (dark canvas in Dark Mode), each pose in a framed
  flat tint with a soft shadow, "01 | Welcome" label, Roboto Condensed title, Source Sans
  3 Light message, "01 / 04" counter, uppercase Skip link, Kotoba-red uppercase button
  (white on #B33A36, 5.9:1 in both appearances).
- Verified on the isolated Pods-free simulator copy (Kotoba UI QA, iOS 27; ML Kit
  excluded as before): `KotobaDesignSystemTests` 16/16 pass, including face
  registration, role families, Bold Text steps, Dynamic Type scaling, Hiragino fallback,
  other-script cascade, and contrast. Screenshots: all four pages in light, three in
  dark, the Learn page at Accessibility XXXL (scrolls, divider scales), and Home with the
  new fonts. A scratch-only environment switch picked the start page; it is not in the
  product code. Not yet checked: every other screen at large text after the font change,
  VoiceOver, physical iPhone.

- Follow-up, same day (user request): reverted the app's fonts to Inter and kept the
  onboarding layout. Inter faces, `Info.plist`, project file, and font tests are back to
  `2b51a3b`; the three landing-page families are removed from the bundle. `AppTheme`
  differs from `2b51a3b` only by an Inter `label` role (12 pt Medium, uppercase) used by
  onboarding's step label, counter, and Skip link. Onboarding uses the root title, body,
  and control roles; its frames, tints, counter, and red uppercase button stay. Tags
  elsewhere are back to sentence case. The font attempt remains in history (`d2e9870`).

## Kotoba Pro after onboarding — October 7, 2026

- User agreed to offer Pro once, right after onboarding. Tapping Start records the AI
  agreement, then the same cover fades to `PaywallView(offersFreePlan: true)` for anyone
  not subscribed. `hasSeenIntroPaywall` keeps it to once.
- This paywall adds "Continue with Free" with the daily free limit under the plans, and
  starts on whichever plan has a free trial this Apple ID can use. Close, Continue with
  Free, or subscribing all close the cover and complete onboarding. The limit, Pro-feature,
  and Settings paywalls are unchanged.
- Simulator build passed. Not yet checked: the flow on screen, large text, VoiceOver.

## TestFlight feedback fixes — October 20, 2026

Testers of the first TestFlight build found three things confusing. The user chose these fixes:

- **Translation direction.** Testers read "English · Change" as choosing the output language.
  The header now reads "English ▾ → Japanese": the source language name, in link color with
  a chevron, opens the language menu; the arrow and "Japanese" are fixed text.
- **Scenarios removed.** A scenario stayed on for every later phrase (and after relaunch),
  so "Flirting" or "Venting" shaped unrelated phrases such as "I am sorry". Tone is the only
  preset; the Context menu lists the tones directly. Requests send the tone and custom
  context as they did before October 7. Tags saved with a scenario ("Casual · Flirting")
  restore their tone alone (`TranslationContextTag.tone(from:)`). The Context row keeps its
  name because its summary also shows applied custom context.
- **Pro tag.** Subscribers no longer see a "Pro" tag on Custom context. Free users see one
  row (label, lock "Pro" tag, chevron) that opens Kotoba Pro, instead of the callout box.
- Evidence: the CocoaPods workspace builds for a generic iPhone (unsigned Debug, no errors).
  The suite ran on the Kotoba UI QA simulator from a scratch copy with CocoaPods stripped:
  166 tests, 159 passed. The 7 failures are the known ones in `APP_READINESS_TODO.md` (six
  `DictionaryDatabaseSearchTests`, and the StoreKit trial test that fails only in a full run).
  `testStoredContextTagRestoresOnlyItsTone` replaces the two scenario tests. Screenshots, with
  the plan and language set by launch arguments: free plan in light mode, Pro plan in dark
  mode (Portuguese), and free plan at Accessibility XXXL, where the header stacks as
  "Vietnamese ▾" over "→ Japanese".
- Device: signed Debug build installed over the existing app (no uninstall) on the iPhone 16
  (`00008140-001115240C40801C`) and launched ("Launched application with com.jercydy.kotoba").
- Not checked: the Context menu opened (no tap automation here), the free Custom context row
  at XXXL (below the fold), VoiceOver, and a TestFlight build.

## English only — October 20, 2026

- After the TestFlight fixes, the user chose English as the only input language. Open data has
  no Japanese dictionary for most of the other 13 (measured with the multilingual JMdict:
  German, Russian, Spanish, and French cover 57–96% of common words; the rest have none).
- Removed the language menu from Home (the header is fixed text, "English → Japanese"), the
  Settings "Voice input" section, and `LanguagePickerView.swift`. Speech recognition stays
  `en-US`; restoring a Recent or Favorite no longer switches it, so phrases saved earlier in
  other languages open without changing the mic. A stored `selectedLanguage` value is ignored.
- `SupportedLanguage` stays for the names and script fallbacks of those saved phrases.
- Copy: the intro's "Type or speak in your language" and the App Store promotional text draft now
  say English; the Kotoba Pro footer no longer lists language selection.
- Evidence: generic iPhone build passed; 166 tests, 159 passed (the same 7 known failures);
  a simulator screenshot launched with a stored `selectedLanguage` of `ko-KR` shows
  "English → Japanese". Not checked on screen: Settings without the Voice input section.
- Device: signed Debug build installed over the existing app on the iPhone 16 and launched
  (October 21, 2026).
- October 21: at the user's request, the "English → Japanese" line is gone too; nothing sits
  above the phrase field. The Recording / Release to cancel / Transcribing… tag moved from
  that row into the hint line under the field, replacing the hint or character count while
  it shows, so the field stays put when recording starts. Signed Debug build succeeded and was
  installed over the existing app on the iPhone 16; launch failed because the phone was locked.
- October 21: the hint "Type above, or hold the microphone to speak." was removed at the user's
  request. Translate is now always shown, disabled while the field is empty (or only spaces) or
  while recording/transcribing, because appearing with the first character grew the row from
  one line of meta text to 44 pt and pushed everything below it down.
  Signed Debug build succeeded; installed over the existing app and launched on the iPhone 16.
- Pre-release check, October 21:
  - Release build for a generic iPhone (unsigned) succeeded with no app-source warnings.
  - Tests from the CocoaPods-free copy on the Kotoba UI QA simulator, skipping the 60
    `DictionaryDatabaseSearchTests` (dictionary code is unchanged; a full run was too slow on the
    loaded host): 106 run, 105 passed. The failure is the known StoreKit trial test that fails
    only in a full run.
  - Simulator screenshots of Home on the free plan with an empty field: light and dark at Large
    text, and light at AX5. They show no header or hint, a disabled Translate, and the Custom
    context row. At AX5 the Context row breaks "Context" and "Neutral" mid-word. That row is
    unchanged since `6f2abad`, so the break predates this change.
  - Not checked: the field with text, recording, and VoiceOver.
  - Build 1 was uploaded on October 8. At the user's request the project is now at build 2
    (`CURRENT_PROJECT_VERSION`), so the next upload is 1.0 (2).
  - Uploaded 1.0 (2) to App Store Connect at 13:09 on October 21, from Xcode Organizer after
    the Apple account was signed in again. The archive records `uploadedBuildNumber` 2 with no
    errors or warnings. Processing, test notes, and tester groups are in App Store Connect.
  - Favorites saved by build 1 with a scenario tag ("Casual · Venting") no longer matched Home,
    so Save showed them as unsaved and added a duplicate. At the user's request, matching now
    compares tones only. `TranslationIdentity` and `RecentPhrase.containsTranslation` both drop
    a retired scenario, so clearing or deleting such a Recent behaves as before.
    `testPhrasesSavedWithRetiredScenarioMatchTheirTone` covers this. With it, the same run
    without the dictionary tests is 107 tests, 106 passed (the same known StoreKit failure),
    and the new test passes. Phrases saved in another
    language still don't match, because Home is English only. That case is left as is; it only
    affects build 1 testers who switched language.
  - On the iPhone 16, with iPhone Mirroring connected, the committed code passed 99 tests in
    47 seconds, including the new test, skipping `DictionaryDatabaseSearchTests` and
    `PaywallStoreKitTests`. A second phone run: 55 dictionary tests (all but the five that
    clear the real search history) had the same six known failures, and the 8
    `PaywallStoreKitTests` can't run on a phone (`Kotoba.storekit` is a Mac path), so they
    stay simulator-only. The app's subscription flag and search history were the same before
    and after (see `APP_READINESS_TODO.md`).

## Implementation checklist

| Area | Status | Evidence / remaining work |
| --- | --- | --- |
| Colors and shared components | Done | `AppTheme.swift`; contrast test in light/dark × Increase Contrast. |
| Fonts and Japanese layout | Done | Inter 400–700 registered (test); Hiragino cascade (test); ruby height reserved; Japanese wraps per character. |
| Lucide | Done | 59 licensed icons; every mapped asset loads as a template and draws (test). |
| Home and navigation controls | Done | Screenshots light/dark/AX-XXXL; opaque bottom area below the scroll view. |
| Source input and voice | Done, partly verified | Keyboard state captured; recording/arming/cancel states not exercised on a simulator or device. |
| Context and translation | Done | Context disclosure, loading/cancel, error/retry, Japanese-first result captured. |
| History | Done | Grouped flat list with script fallbacks captured. |
| Dictionary and handwriting | Done, partly verified | Results, no-match, history, handwriting pad captured; ML Kit path not run. |
| Word and kanji detail | Done | Word, verb, kanji stroke-order screens captured. |
| Favorites | Done | Sentences expanded captured. |
| Decks and import | Done, partly verified | Deck list and protected deck marking implemented; import sheet not captured. |
| Flashcard practice | Done | Front, answer, finish, AX-XXXL captured. |
| Reply Coach | Done | Captured with practice-only note. |
| Settings and language picker | Done | Captured light/dark/AX-XXXL. |
| StoreKit/paywall | Done | SKTestSession tests 4/4; paywall with test products captured; no live sandbox purchase. |
| Accessibility and compatibility | Partial | Real AX-XXXL, Bold Text, Increase Contrast, Reduce Motion applied; VoiceOver, iPad, iOS 16 runtime pending. |
| Physical-device delivery | Done | Signed, installed without uninstalling, launched on the iPhone 16. |
| Home header: History button and octopus | Done, device build only | Waving octopus (30 pt, scales with Dynamic Type) beside the title; Lucide History button (44 pt) opens History from the header; quota button unchanged for free users; Recent keeps its chips but drops the duplicate View all link; narrow widths stack the quota button under the title row. Built, installed, launched on the iPhone 16; not screenshot-verified. |
| Translation: remove copy-all | Done, not built | Removed the Translation heading's copy-all button; it copied the raw model JSON (vocabulary, furigana tokens). Japanese Copy and per-section copy buttons remain. Not built or run in this environment (Linux). |
| Settings: remove "View intro again" | Done, not built | The intro shows once, on first launch. Removed the About row that replayed it; the Pro offer was already once only. Not built or run in this environment (Linux). |
| Home: scrolled-to sections stop 8 pt below the safe-area edge | Done, Duo simulator verified folded, horizontal, and vertical; physical iPhone not checked | All devices. `scrollTo` ignored the `scrollTarget` marker (an overlay placed by an alignment guide; an `.offset` marker is ignored too), so the phrase box, the context field, and the translation landed on the safe-area edge. The marker is now an 8 pt clear layout element above the section (negative top padding keeps the section's frame), and the clearance is 8 pt because `scrollTo` already measures from the safe-area edge. Phrase box top after focus: folded and horizontal 0 → 8 pt, vertical 82 → 90 pt; resting positions unchanged. Unit tests 19/19. |
| iPhone Duo: sheet, cover, and column bottom controls on the safe-area edge | Done, Duo simulator verified in all three states | Duo only (`kotobaBottomHugsSafeArea`, now set for the whole Home tree including its sheets and covers). The Dictionary bar counts the safe area toward its 34 pt clearance, so its button sits on the edge (separator +34 pt); the Dictionary sheet search bar (+12), flashcard grading row (+8), and Reply Coach's Generate in the unfolded left column (separator 574.7 pt, level with the Dictionary column) drop to the edge. Vertical: the Reply Coach cover's title text matches Home's (92.3 pt, was 108.3). With the keyboard up (Duo only): only the field being typed in rides above it, 12 pt clear (Dictionary search bar, also above the handwriting pad); other bottom controls stay put under the keyboard (Dictionary bar hidden; horizontally the translator and column pages ignore the keyboard while the Dictionary column's search field has focus). Verified with the keyboard visible in all three states. Unit tests 19/19. |
| iPhone Duo: bottom controls and vertical top on the safe-area edge | Done, Duo simulator verified folded, horizontal, and vertical | Duo only (`isFoldableWindow`: phone idiom and a 0 pt top inset or a window at least 600 pt wide). Home bottom bar: the mic circle sits on the safe-area edge (folded: bottom 642 pt against a 644 pt edge, was 622) in an 84 pt frame whose `MicTouchShape` is the 104 pt touch circle cut flat at the circle's bottom; Favorites and Dictionary stay level with its center (611.8 / 611.7 / 612.7 pt). Dictionary column search bar: bottom padding 0. Vertical: Home title row on the 82 pt safe-area edge, text top 90.7 pt. Debug overlay `SafeAreaDebugOverlay` (`KotobaDebugShowSafeArea`, debug builds only) shows the insets. |
| iPhone Duo: top margin without a top status bar | Done, Duo simulator verified folded, horizontal, and vertical | `KotobaTheme.bareTopEdgeInset` (8 pt) through `kotobaTopEdgeInset`, applied only when the root safe-area top is 0: Home, the Dictionary column, column pages, word/kanji detail, and the Reply Coach cover. Unfolded, title text tops moved from 20.7 pt (Kotoba) and 25.3 pt (Dictionary) to 32.7 and 33.3 pt. Portrait inner display and ordinary iPhones keep their status-bar spacing; sheets reset it to 0. |
| Unfolded iPhone Duo: Favorites and Reply Coach in the left column | Done, Duo simulator verified | On windows at least 700 pt wide (unfolded Duo: 951 × 669 pt), Favorites and Reply Coach replace the translator in the left column and the Dictionary column stays on the right (user decision, October 26, 2026). Done returns to the translator at its scroll position; their own Dictionary bar is hidden; a saved word opens in the Dictionary column. Folded: still a sheet and a full-screen cover. XCUITest screenshots both ways; `DictionaryAccessLayoutTests` and `KotobaDesignSystemTests` pass (16/16). Moving between column and sheet/cover by folding mid-page not exercised. Builds on the dictionary-column work. |
| TestFlight feedback: direction, scenarios, Pro tag | Done, simulator verified, installed on iPhone | "English ▾ → Japanese" header, scenarios removed (old tags keep their tone), Pro tag only on the free plan's single row. Built; 159/166 tests pass (7 known failures); screenshots in light, dark, and XXXL. Context menu and VoiceOver not exercised. |

## Validation boundary

This preparation is a documentation and concept-cleanup change. No app/backend tests or physical deployment were required or performed. Document-link, reference-hash, deletion-scope, and source-preservation checks belong to this preparation; application behavior and visual acceptance require fresh validation after implementation.

Preparation checks passed: `git diff --check`; 27 local links in the active documentation resolve; all four copied reference hashes match their manifest; all 32 retired paths belong to the inspected concept/specification/plan set. SHA-256 comparison against the pre-edit inventory confirms all tracked non-documentation files outside the retired concept gallery are unchanged, including app/backend source, build configuration, fonts, icons, and website assets. The donor Inbox repository remains unchanged.

Old Inbox or Kotoba screenshots, earlier build results, and prior test counts do not validate this redesign. Existing `PROJECT_REVIEW.md`, `PROJECT_FIXES.md`, `APP_READINESS_TODO.md`, and build setup describe historical engineering work and unresolved prerequisites; check current source/environment before carrying their status forward.

## Next authorized implementation

Use the implementation handoff at the end of the [blueprint](notion-app-redesign-prompt.md). Preserve current functionality and unrelated changes, complete the screen inventory, and replace each Pending entry above with an honest outcome and evidence location. Keep the target bundle `com.jercydy.kotoba` distinct from Inbox's bundle.
