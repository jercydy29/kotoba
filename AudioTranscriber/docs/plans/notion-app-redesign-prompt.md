# Kotoba — complete Notion-inspired redesign blueprint

Prepared September 28, 2026. **Status: blueprint prepared; this redesign has not been implemented in Kotoba.**

This is Kotoba's only current visual specification. It adapts the design already implemented in the user's iPhone Inbox app, including its subsequent Lucide icon migration and accessibility corrections. It replaces all previous Kotoba visual directions, exploration boards, typography proposals, and paywall/settings redesign blueprints.

The document is an implementation brief for a future coding session. Creating or reading it does not by itself authorize application implementation. When the user asks to implement the redesign, complete the applicable screens and states below and record progress in [notion-redesign-progress.md](notion-redesign-progress.md).

Quick links: [Authority](#1-authority-and-scope) · [Colors](#4-semantic-color-system) · [Typography](#5-typography-and-japanese-reading) · [Icons](#6-lucide-icons) · [Components](#8-shared-components) · [Screens](#9-screen-by-screen-blueprint) · [Motion](#10-motion-gestures-and-feedback) · [Validation](#13-validation-and-acceptance).

## 1. Authority and scope

Read the repository-root `AGENTS.md`, `AudioTranscriber/AGENTS.md`, this document, and the progress tracker first. Read `transcriber-server/PRODUCT.md` for existing product/usage rules and `AudioTranscriber/docs/BUILD_SETUP.md` for the actual build workflow. Existing source and tests determine implemented behavior. Historical feature documents explain provenance, not current visual requirements or permission to revive obsolete network services.

This specification governs appearance, hierarchy, typography, interaction feedback, and adaptive layout. Preserve Kotoba's name, purpose, current entry points, stored learning data, user preferences, subscriptions, and functional contracts. Adapt the reference system to Kotoba's content; do not copy Inbox's five tabs, message providers, scheduling, timers, or send workflow into this product.

The requested preparation changes documentation and retired concept assets. Application code, fonts currently used by the app, its icon, dictionary data, backend, live website, signing, and deployed builds are outside that preparation. Future implementation must preserve unrelated work and use the shared Git root at `/Users/jercydy/ClaudeCode/temp`. The active server is `transcriber-server/`; `AudioTranscriber/server/` is retained legacy code and must not be edited without a separate request.

The donor app's original prompt predates its final icon decisions. Where that older prompt names SF Symbols for app content or says implementation has not started, use the **implemented September 27 system** instead. The captured `InboxDesign.swift.txt` and source manifest in [the reference directory](../design-reference/inbox/README.md) make the implemented foundation inspectable without relying on an older mockup.

Previous concepts are retired: blue glass, Wabi-Sabi serif, Clear Studio, Paper Study, Night Signal, Gallery Quiet, Workspace Calm, the Myriad Pro proposal, Manrope brand hierarchy, and the assorted UI-skill image studies. Do not blend their colors, gradients, decorative art, display typography, capsule-heavy geometry, or spring motion into this design. Historical reviews retain engineering observations and validation limitations; they do not establish the new appearance.

## 2. Product character

Kotoba is a practical Japanese translation and learning workspace. People bring a thought, spoken phrase, or message; inspect useful Japanese; look up unfamiliar words; and save material for later practice. The interface should feel like a carefully typeset working page: quiet, readable, direct, and dependable.

Use warm charcoal text on a clean canvas, a strong left edge, small outline icons, restrained separators, and compact rectangular controls. Typography and spacing provide hierarchy. Group information through proximity before adding a surface. A translation is readable content, a dictionary is a reference, and a flashcard is a purposeful study object.

The Notion influence is an interpretation shared with Inbox. These tokens, Inter, and motion timings are this project's design choices, not claims about Notion's proprietary implementation. Keep Kotoba branding and do not use Notion's logo or imply affiliation.

Remove decorative hero artwork from the future home presentation. Do not replace it with an illustration, paper texture, kanji decoration, oversized logo, gradient orb, motivational banner, glowing microphone, or decorative AI panel. Keep the app's useful personality in its language content and considerate behavior. Marketing pages are not a reason to turn the working app into a landing page.

## 3. Existing capabilities that must survive

This inventory is based on the checkout inspected on September 28. Confirm source before implementation if the app has changed.

| Area | Preserve |
| --- | --- |
| Home | Existing single translation workspace; Settings, Favorites, Dictionary, history, and language entry points; reserved space for bottom controls. |
| Source input | Manual editing, the current 500-character limit, keyboard submission, clear/cancel behavior, and focus handling. Input is English only (user decision, October 20, 2026). |
| Voice | Current hold/arming/record/release/cancel gesture semantics, recording start policy, permission/error recovery, transcription, and App Intent entry points. |
| Translation | Current request tiers, cancellation, quota rules, result parsing, stale-response protection, Japanese-first result order, optional reference/corrected English, and vocabulary. |
| Context | Existing free tone presets, custom-context entitlement, set/edit/reset behavior, retranslation triggers, and restoration of context with recent phrases. |
| History | Recent phrases, the full history view, restore/delete behavior, associated source language/context, and current persistence. |
| Dictionary | Bundled offline lookup, keyboard and handwriting inputs, model readiness/retry states, result matching, history, clear behavior, and existing navigation/gesture arbitration. |
| Word and kanji details | Readings, senses, part of speech, source metadata, variants, conjugations where available, examples, related words, kanji breakdown, stroke-order controls, playback, and saving. |
| Favorites | Saved sentences and words, restoration, removal, empty states, and durable collection identity. |
| Flashcards | Deck selection and management, protected Saved Words deck, imports, duplicate policy, reveal/hide, grading, progress restoration, and completion. |
| Reply Coach | Existing generated Me/Them conversation turns, loading/error/retry behavior, clear/close lifecycle, dictionary access, and cancellation. It is practice content, not messaging to a real recipient. |
| Settings | System/Light/Dark, display preferences, translate-button preference, flashcard preferences, Pro, support, about, and properly guarded developer tools. |
| StoreKit | Actual products and localized prices, yearly/monthly selection, eligibility-aware copy, purchase/restore states, cancellation/pending/error, and verified entitlement behavior. |

Do not change API endpoints, providers, authentication, App Attest, quotas, subscription product identifiers, databases, file formats, history identity, or request semantics just to obtain a cleaner screen. Do not reintroduce direct Jisho/Tatoeba requests from an old plan. Do not implement new cloud sync, chat sending, a spaced-repetition algorithm, a new quota tier, or a tab-navigation rewrite as part of styling.

## 4. Semantic color system

Centralize the following values. Match the donor roles rather than retaining old blue/vermillion aliases as design vocabulary.

| Role | Light | Dark | Purpose |
| --- | --- | --- | --- |
| canvas | `#FFFFFF` | `#191919` | Main page and reading background. |
| surfaceSubtle | `#F7F7F5` | `#222222` | Quiet callouts, selected study surfaces, supporting areas. |
| surfaceRaised | `#FFFFFF` | `#272727` | App-owned modal panels where elevation is necessary. |
| surfaceSelected | `#EFEFEB` | `#30302E` | Selected tone, plan, filter, or mode. |
| surfacePressed | `#E8E8E4` | `#373734` | Brief control press feedback. |
| textPrimary | `#37352F` | `#E8E7E4` | Titles, body, main values. |
| textSecondary | `#64635E` | `#B5B3AD` | Descriptions, readings, dates, supporting values. |
| textQuiet | `#69675F` | `#AAA79F` | Readable placeholders and tertiary metadata. |
| separator | `#E8E7E3` | `#383835` | Decorative rules between distinguishable rows. |
| controlBorder | `#84817A` | `#85817A` | Essential boundaries around editable/selectable controls. |
| actionFill | `#37352F` | `#E8E7E4` | Main filled action. |
| onAction | `#FFFFFF` | `#191919` | Content on the main action. |
| link | `#B33A36` | `#E45D58` | Links, focus, and app tint. Brand red from the octopus app icon, kept at the same hue in dark mode and lightened only for 4.5:1 contrast. It is intentionally identical to `dangerText` (user decisions, September 28–29, 2026). |
| successText | `#34694B` | `#A1C4AE` | Confirmed save/success or correct grade, with text. |
| successSurface | `#EDF3EE` | `#25382B` | Small success context. |
| warningText | `#865F20` | `#E3C18A` | Attention or recoverable limitation. |
| warningSurface | `#F7F0DC` | `#3B3021` | Small warning callout. |
| dangerText | `#B33A36` | `#E45D58` | Errors, destructive actions, recording status where appropriate. |
| dangerSurface | `#F9EEEE` | `#2A1C1B` | Error or cancellation context. |
| highlight | `#F6E3B4` | `#5A4520` | Briefly identify relevant text without obscuring it. |

Carry over the donor's Increase Contrast overrides:

| Role | Light increased contrast | Dark increased contrast |
| --- | --- | --- |
| surfaceSubtle | `#F0F0EC` | `#262626` |
| surfaceSelected | `#E4E4DE` | `#3A3A37` |
| textPrimary | `#201F1B` | `#F7F6F3` |
| textSecondary | `#4A4944` | `#CFCDC7` |
| textQuiet | `#4F4D47` | `#C6C3BB` |
| separator | `#84817A` | `#85817A` |
| controlBorder | `#5B5953` | `#AEAAA2` |
| link and dangerText | `#8E2A27` | `#E87673` |

Most screens should contain very little chromatic color. Japanese words are not all blue. Pro does not get a purple brand, vocabulary does not get rainbow tiles, and recording does not recolor the whole page. Color accompanies a label, shape, or state trait. Standard native switches may keep their native enabled treatment if tint customization harms clarity; Kotoba's switches keep the brand red tint (user decision, October 1, 2026).

Measure text on the actual rendered backgrounds: normal text at least 4.5:1, large text and meaningful graphical controls at least 3:1. Use essential outlines where a decorative separator is insufficient. Avoid multiplying text opacity for hierarchy. An explicit `prompt:` using `textQuiet` is required for app-owned fields; setting the field's foreground does not reliably style its placeholder. This carries forward an actual correction from Inbox.

## 5. Typography and Japanese reading

### Shared family and acquisition

> **Typography (October 5, 2026):** the app briefly used the landing page's fonts (Roboto Condensed, Source Sans 3, Barlow Condensed); the user reverted that the same day. Inter, as specified below, is the app's typography. That attempt remains in Git history (`d2e9870`).

Use **Inter Regular 400, Medium 500, SemiBold 600, and Bold 700** for app-owned Latin typography, including the Kotoba title. Use the platform cascade for Japanese and other scripts absent from Inter, matching Inbox's implemented approach. Native OS-owned alerts, system sheets, keyboard, purchase confirmation, and navigation chrome retain native typography.

Kotoba already bundles `Inter-Regular.ttf`, `Inter-Medium.ttf`, and `Inter-SemiBold.ttf` in `AudioTranscriber/AudioTranscriber/Fonts/`. Audit their version and PostScript names; reuse a consistent licensed set rather than registering duplicate families. Inbox has all four static faces and source/license metadata at `/Users/jercydy/ClaudeCode/iPhone Inbox/ios/Inbox/Resources/Fonts/Inter/`. Its recorded distribution is Inter 4.1. Copy the missing face or the consistent set with its license when implementation is requested, and record provenance. The user does not need to install a desktop font for an iOS app to bundle it.

The old Manrope and Noto Sans JP pairing is not the target appearance. Migrate shared typography helpers and the Japanese/furigana renderer deliberately; do not delete in-use font resources during documentation preparation. During implementation, remove old font resources and registrations only after all references are migrated and mixed-script layout is verified. Do not substitute a serif wordmark or leave `.bold` mapped to Inter SemiBold: the 32 pt root title needs the actual Bold face.

### Type roles

These are base point sizes at the default text setting. Line-height ranges are targets, not fixed-height frames.

| Role | Size / weight | Line-height target | Application |
| --- | --- | --- | --- |
| Root title | 32 / 700 | 38–40 | Kotoba and top-level full-page headings. |
| Detail title | 24 / 600 | 30–33 | Word title, deck name, substantial detail heading. |
| Japanese learning text | 22 / 500 equivalent | At least 30 plus ruby space | Primary translated sentence or front of a study card. |
| Body / editor | 17 / 400 | 25–28 | Source input, definitions, examples, practice messages. |
| Section heading | 16 / 600 | 22–24 | Translation, Vocabulary, Readings, Accounts-equivalent groups. |
| List title | 16 / 500 | 22–24 | Saved items, decks, result headers; 600 for emphasis. |
| Control | 15 / 500 | 21–23 | Buttons, search, modes, selectors. |
| Property value | 15 / 400 | 21–23 | Language, selected tone, settings value. |
| List preview | 14 / 400 | 20–22 | Meaning or phrase preview. |
| Metadata / helper | 13 / 400 | 18–20 | Dates, quota explanation, attribution, hint. |
| Short tag | 12 / 500 | 16–18 | JLPT, Common, Pro, selected state labels. |
| Ruby reading | 12–13 / 400 equivalent | Natural scaled metrics | Furigana above associated Japanese text. |
| Large study character | 44 / 500 equivalent | Content-dependent | Single kanji specimen; not ordinary body text. |

Use Dynamic Type with an explicit relative semantic style for every role. Use `UIFontMetrics` in UIKit-backed editors and ruby layouts. Carry Bold Text support through helpers and custom renderers, with at least the donor's one-weight increase where practical. Use tabular digits for counters and study progress, not for entire paragraphs. Use natural tracking for content. Limit any root-title tracking adjustment to about -0.4 pt for Latin; do not apply it to Japanese or Arabic.

### Japanese, furigana, and multilingual requirements

Japanese readability is a core product behavior. Preserve kana/kanji strings, punctuation, word boundaries, line breaks where supported, selectable/copyable content, and the relationship between a reading and its word. Do not copy furigana into the user's copied translation unless the existing feature explicitly does so. Do not insert fake readings to complete a visual example.

Reserve real scaled vertical space for ruby rather than drawing it over a neighboring line. Test dense kanji, long readings, kana-only entries, mixed Latin/numerals, and multiline examples. Avoid fixed cell heights and fixed reading offsets that clip after a font change. Preserve IME marked text and composition; view refreshes must not reset cursor selection or convert an unfinished Japanese syllable into a submitted request.

Kotoba takes English input only (user decision, October 20, 2026): translations, vocabulary, and the dictionary are English, and open data has no Japanese dictionary for most other source languages. `SupportedLanguage` remains so that phrases saved earlier in other languages keep readable names and script fallbacks, including right-to-left text. A flag is not a language identifier; a visible language name must carry the meaning. Do not force unsupported glyphs through Inter or redistribute Apple fonts.

## 6. Lucide icons

App-drawn icons use **Lucide**, following Inbox's template SVG assets and **1.5-unit stroke on the original 24-unit viewBox**. The donor records `lucide-static` 1.48.0 with an ISC notice. Verify the copied asset set and retain its actual notice. Prefer pinned local assets over a runtime network dependency.

Create a shared Kotoba icon component following `InboxSymbol`, with template rendering, aspect-fit sizing, Dynamic Type scaling, and baseline alignment. Use approximately 16–18 pt icons beside text, 18–20 pt header controls, and 24–28 pt for the microphone when justified. A small glyph still needs a minimum 44 × 44 pt interactive target.

Choose semantic equivalents from the pinned Lucide set for microphone, stop, cancel, translation/languages, book, search, history, saved heart/bookmark, card stack, volume/playback, handwriting pen, sliders, settings, trash, copy, chevrons, information, and warning. Verify each chosen asset exists; fail a resource test for missing mappings rather than silently displaying the same fallback warning icon everywhere.

Use outline icons consistently. Indicate selected/saved state with accessible state, weight/fill around the control, or a clear label. A saved word or sentence shows the filled heart (`lucide-heart-fill`, Lucide's heart path filled in) rather than a gray box behind the outline (user decision, October 1, 2026). Do not depend on swapping to a large filled SF Symbol. Native OS-owned Back, alerts, StoreKit confirmation, system file picker, and App Shortcut metadata may retain their native symbols. Do not introduce new `Image(systemName:)` in app-drawn content during migration.

### Mascot moments

The octopus from the app icon is Kotoba's mascot. It appears only as an easter egg, in a specific state or after a specific action, and never as page decoration. This is a deliberate exception to the no-illustration rule in section 2 (user decision, September 29, 2026). Use `KotobaMascot` with poses from `Assets.xcassets/Mascot`: flat art with an off-white sticker edge that reads on both canvases.

| Where | Trigger | Pose |
| --- | --- | --- |
| Favorites (sentences, words) and History | Nothing saved yet | Asleep |
| History search, dictionary | No match | Puzzled |
| Dictionary results | Query is たこ, タコ, 蛸, 章魚, octopus, or tako | Waving, with one line of text |
| Flashcard finish | Every card graded "Knew it" | Holding a hanamaru (labeled for VoiceOver) |
| Settings → About | Eight quick taps on Version | Squirting ink, for 2.5 s |
| Home | Long press on the Kotoba title | Peeking over the bottom controls, for 1.8 s, without hit testing |
| Onboarding (`OnboardingView`) | First launch only, four pages | Waving with a blink, saying the natural Japanese for an English travel phrase (an English bubble, an arrow, then typed Japanese), holding up a flashcard's front and back in two raised tentacles with everyday words (寿司, 美味しい, ありがとう), and cheering with both arms up (closed happy eyes, open smile, no paper plane) on the final "You're ready" page, whose footnote links the Privacy Policy and Terms of Use. Motion loops run only on the visible page and stop with Reduce Motion (user decisions, September 30 and October 1, 2026). Laid out like the landing page (user decision, October 5, 2026), in Inter: an off-white page, each pose in a 10 pt rounded frame with a soft shadow on a flat tint (peach, blue, mint, yellow), an uppercase "01 \| Welcome" label, the root title and body roles, a "01 / 04" counter in place of dots, an uppercase Skip link, and a Kotoba-red uppercase Continue/Start button. These frames and their shadow are an onboarding-only exception to the flat, shadowless geometry. |

The mascot must not cover content or controls, block touches, or stay on screen during ordinary work. It enters with a short rise and fade, and uses opacity only under Reduce Motion. Decorative poses are hidden from VoiceOver. Do not add further moments without a similar specific trigger.

## 7. Layout and geometry

| Property | Target |
| --- | --- |
| Spacing scale | 4, 8, 12, 16, 20, 24, 32, 40 pt. |
| Horizontal page inset | 24 pt; 16 pt below approximately 375 pt available width. |
| Root top spacing | 12–16 pt after the safe-area/navigation region. Where a window has no status bar on top (iPhone Duo shows it at the side), pages that start at the window edge add 8 pt and Home takes the headers' 16 pt, so titles start 24 pt down and line up across columns; on the unfolded Duo held vertically, Home's title row and the Reply Coach cover's header sit on the safe-area edge. Sheets and other iPhones are unchanged (user decisions, October 26, 2026). |
| Title to first content | 20–24 pt. |
| Major section separation | 28–32 pt. |
| Section heading to first row | 10–12 pt. |
| Row vertical padding | 12–14 pt, expanding with content. |
| Callout / editor padding | 12–16 pt. |
| Comfortable reading width | About 680 pt, centered on wider screens. |
| Tag radius | 4 pt. |
| Button / filter radius | 6 pt. |
| Field / callout / study-card radius | 8 pt. |
| Practice-message radius | 10 pt, no tail. |
| Main action height | Usually 48 pt; all interactive targets at least 44 × 44 pt. |
| Bottom controls on iPhone Duo | The microphone's circle sits on the bottom safe-area edge, with Favorites and Dictionary level with its center; its touch ring is cut flat at the circle's bottom so the home-indicator band stays empty. The Dictionary column's search bar also sits on that edge, and so do the bottom controls of sheets, covers, and column pages: the Dictionary bar's button (its 34 pt clearance counts the safe area), the Dictionary search bar, the flashcard grading row, and Reply Coach's Generate in the left column. While the keyboard is up, only the field being typed in rides above it, 12 pt clear as on iPhone; other bottom controls stay put and the keyboard covers them, as it does Home's mic bar (user decisions, October 26, 2026). |
| Decorative separator | One device pixel. |
| Ordinary content shadow | None. |

Use shared left rails for titles, section headings, fields, and rows. Indent text consistently where a leading icon exists. Do not center long Japanese passages. Short study prompts may center inside their single purposeful card, while surrounding headings and controls remain aligned to the page.

Reserve actual layout space for persistent bottom actions. Do not overlay the microphone/navigation cluster over translation content or simulate clearance with one hard-coded 180 pt spacer. Long content must scroll above the bar in portrait, landscape, and accessibility sizes. When a keyboard leaves little height, let editing and actions become part of a reachable scrolling layout; keep the focused editor's identity stable.

Keep native sheets, navigation gestures, safe areas, keyboard management, and dismissal behavior. System-owned glass may remain where iOS controls it. App-owned fields, buttons, and pages are opaque and neutral; do not use the old glass helpers to imitate system chrome. Do not add a sidebar or five-tab navigation merely to resemble Inbox.

## 8. Shared components

Implement these once in a Kotoba-owned design layer, preferably by evolving `AppTheme.swift` and shared helpers. Existing call sites can migrate through temporary adapters, but the completed app must not contain two competing theme systems.

- **Page heading:** one left-aligned title, optional trailing 44 pt controls, optional useful subtitle. No decorative art and no duplicate large/title-bar heading on the same plane. Sheets (History, Reply Coach, Favorites, Dictionary, Settings, language list) share this heading with a plain Done at the trailing end; the Kotoba Pro page keeps its close icon.
- **Section heading:** 16 pt semibold text and optional compact action. Default to sentence case. Avoid narrow uppercase typography for routine reading.
- **Primary button:** `actionFill`/`onAction`, 6 pt radius, 48 pt usual height, stable spinner/label layout. One strongest next step per local task. Keep unavailable reasons readable nearby.
- **Secondary / tertiary button:** primary text, clear or subtle background, a readable border when needed. Text actions have a genuine 44 pt hit area. Destructive labels use `dangerText` and preserve confirmations.
- **Icon button:** 44 pt minimum target, shared 18–20 pt glyph, meaningful accessible label, state/value when relevant, no decorative colored circle. The recording control is the bounded ergonomic exception described below.
- **Field and editor:** persistent visible label, explicit readable placeholder, 8 pt radius, `controlBorder`, `link` focus ring, clear error text. Preserve secure input, keyboard types, autofill, selection, submit behavior, and IME state.
- **Choice/filter:** 6 pt rectangle, neutral selected fill, stronger label and accessible selected trait. Wrap or scroll intentionally; do not shrink labels to force every choice onto one line.
- **List row:** content on the canvas, a hairline between peers, separate trailing actions with independent accessibility. Support multiple lines and long Japanese. Do not make tapping a save icon also open the row.
- **Tag:** small 4 pt rectangle for short factual metadata; 12 pt label, 6–8 pt horizontal padding. Never use a tag to hide long explanations or an unlabeled entitlement gate.
- **Callout:** 8 pt subtle surface, optional leading Lucide glyph, useful text and local recovery action. Error/warning tints cover only the callout. Avoid cards inside cards.
- **Property row:** secondary label and primary value, stacking at narrow widths or large text. Preserve full values where inspection matters.
- **Empty/error state:** small semantic icon, concise heading, truthful explanation, useful action where available. Keep distinction between no results, no saved items, offline capability, download pending, and a failed request.
- **Study surface:** one bounded card where reveal has a real meaning. Flat neutral treatment, no 3D shadow stack. Front/answer state remains explicit and accessible.

## 9. Screen-by-screen blueprint

### 9.1 Home and idle translation workspace

Keep the current single-page work sequence. Show `Kotoba` in the root-title role; if the existing “Speak · Translate · Learn” line is retained, use quiet sentence-case helper typography without wide tracking. Place actual remaining free usage as a compact readable control, allowing it to wrap below the title at large sizes. Do not show fabricated quota or imply a Pro daily cap.

The source input is the first substantial task. Recent phrases, when present, are a compact supporting group, not a hero carousel; the header History button is the single route to full history, so the group has no View all link. Context follows as a compact optional group. There should be no empty translation card before a result exists and no introductory marketing artwork occupying recording space.

The header holds, from the trailing edge, Settings, History, and the free-uses button ("5 left"; VoiceOver reads the full sentence). The bottom area holds Favorites and Dictionary centered on either side of the microphone (user decision, October 1, 2026). Restyle this as an opaque, separated control area. Navigation controls use icons and short labels without individual glass bubbles. Keep the current routes and gesture arbitration, especially where dictionary interaction suppresses home actions.

### 9.2 Typed source, language choice, and keyboard

Use a white/dark canvas field, one clear boundary, and a readable “Type a phrase to translate…” placeholder. The field has no visible label above it: input is English only, and the user removed the “English → Japanese” line as well (user decisions, October 20–21, 2026), an exception to the shared field label rule. Its accessible name stays “Phrase to translate”. The row below it has no hint text (user decision, October 21, 2026): it shows the recording status while recording and the character count once there is text, so the field does not move. Keep the existing 500-character behavior and counter; do not silently raise limits or redesign submission semantics.

Place Translate at the logical end of the input task. Respect the existing icon/text preference while applying shared geometry; both forms must have at least 44 pt targets and the accessible name Translate. Translate is always shown and is disabled while the field is empty or recording/transcribing, so the row keeps its height as text comes and goes (user decision, October 21, 2026). Clear and cancellation controls remain distinct in meaning. Keep the recording instruction out of the placeholder; the microphone's own label and the no-speech recovery message carry it.

When editing, the last line, cursor, clear control, Translate, and keyboard dismissal must remain reachable. Do not relocate the focused view between branches every time the keyboard appears. Preserve source text through errors, navigation, and entitlement prompts.

### 9.3 Voice recording and cancellation

Preserve the actual hold/arming/release/cancel state machine and thresholds. Ask for microphone and speech permission the first time someone holds the microphone, not at launch, and show a permission error only after a microphone attempt, with a way to dismiss it. Use a stable rounded recording control with a familiar touch area, preferably 56–64 pt if compatible with the existing gesture geometry. Keep its center stable; the interaction can track a user's actual cancellation drag, but should not add spring bounce or scale theatrics.

Show explicit Listening/Recording or cancellation guidance from the real state. During recording, use a small localized red/danger accent and a bounded level indicator only if it reflects available activity. No expanding rings, glowing shadow, or full-page red wash. With Reduce Motion, use a static recording icon plus text and retain essential cancellation feedback.

Permission denied, interruption, recognizer unavailable, empty recognition, and network-dependent transcription failure need accurate local guidance. Keep retry/manual typing available where the current feature supports them. Do not begin microphone capture simply because a preview or screenshot fixture opens Home.

### 9.4 Context, tones, and custom guidance

Present the chosen context as a compact property/choice near input, with existing preset choices available through the current disclosure. Retain their real effect on translation and restoration. Selected tones use a neutral fill and a selected trait, not colored capsules. Use explicit context names without shortening them into cryptic icons. Tone is the only preset. Translation scenarios (About someone, Asking a favor, Apologizing, Venting, Flirting) were removed because one left on applied to every later, unrelated phrase; a saved tag that includes one restores its tone alone (user decision, October 20, 2026).

Custom context retains its label and Pro indication before interaction. On the free plan it is one row: the label, a lock “Pro” tag, and a chevron that opens Kotoba Pro, which explains the feature. Subscribers see the label and field without a Pro tag (user decision, October 20, 2026). An unavailable field must not look like an ordinary editable field that unexpectedly redirects. Preserve current gating and entered text. When editable, use the shared multiline field, readable example placeholder, and current Set/edit/reset actions. Opening a control, switching appearance, or returning from a sheet must not accidentally retranslate.

### 9.5 Translation loading, result, and recovery

Show a small local spinner and useful status while the request is active. Keep source input visible, preserve any valid prior content according to the existing lifecycle, and expose the actual cancel/retry action. Do not use fake percentages or a sweeping shimmer.

Place the **Japanese translation first** in the result section. Use the Japanese learning-text role with sufficient furigana room. Place Copy, Play/Stop, Save, and supported learning actions near their content in a wrapping action row. Optional corrected/reference English follows at body scale. Vocabulary is a flat list after the translation, not another full-screen dashboard.

Keep parsed section boundaries and actual data. Do not relabel generated material as dictionary authority or collapse all output into an uninspectable paragraph. Automatic reveal of completed output may occur only under current focus guards; never yank the page while the user edits source or context. With Reduce Motion, any required scroll repositioning is immediate.

For a failed translation, show the real recoverable error without discarding editable text. Distinguish quota exhaustion, protective throttling, authentication failure, cancellation, unavailable service, and malformed output. Reuse verified product copy rather than inventing a daily Pro limit or a misleading “try again” for a purchase issue.

### 9.6 Recent phrases and full history

Keep recent items small and readable, with truncation only in previews. The full history is a flat, grouped reading list showing the phrase, useful secondary information, and real date metadata. Preserve restore behavior, original language/context association, and deletion semantics. Selection must not fire at the end of a horizontal swipe.

An empty history says where saved recent items will appear and offers a return to translation. Do not populate synthetic examples in the real user's history. Destructive history actions retain their confirmations and scope.

### 9.7 Dictionary search, history, and handwriting

Keep dictionary access available from its current supported surfaces and preserve the established slide-over/back behavior. Restyle the page with a clear Dictionary heading, a reachable close/back control, and the shared search field. Search names, readings, and meanings should be distinguishable through type hierarchy rather than different card colors.

Use flat result rows: Japanese word and reading, first useful definition, then factual JLPT/Common/part-of-speech metadata if available. Preserve search matching, ranking, pagination/limits, variants, and the difference between word and kanji results. Use full-width rows with separate save/play controls. A selected word opens the existing detail flow.

Keep keyboard and handwriting modes explicit, neutral, and comfortably tappable. Handwriting needs one well-defined drawing canvas with visible strokes, clear/undo controls where supported, and reachable candidate choices. Treat that canvas as an input tool rather than a decorative card. Preserve its recognizer/model-download lifecycle; show downloading, unavailable, failure/retry, and ready states truthfully. Do not make the offline dictionary appear to require a new network lookup.

Initial search history, searching, cleared query, no match, unavailable data, and successful results each need a distinct state. Clearing must preserve existing stale-result protections. Avoid wrapping the entire dictionary in a transparent overlay that intercepts unrelated typing, scrolling, or voice gestures.

### 9.8 Word detail and vocabulary from translations

Use a document-like heading: word, reading, factual tags, then a compact action row. The written form leads, with the reading below it, as in dictionary results; words usually written in kana lead with the kana (user decision, October 1, 2026). Definitions form numbered senses with their part of speech and restrictions beside the relevant sense. Show parts of speech as short learner labels (Noun, Suru verb, Na-adjective) instead of JMdict descriptions such as "noun (common) (futsuumeishi)". Related entries are quiet text rows or small controls; they must preserve the existing back path.

Vocabulary generated from a translation may carry useful context without an exact dictionary match. Label that distinction accurately. Do not invent senses, JLPT values, readings, etymology, or examples for visual completeness. Preserve loading, unavailable, and empty sections without showing meaningless empty boxes.

Examples, conjugations, and kanji breakdown are separate headed sections, with local expansion only where it helps long content. Each example preserves Japanese, furigana when enabled, translation, and playback meaning. Keep save actions tied to the correct word/reading identity. Long readings wrap without colliding with trailing buttons.

### 9.9 Kanji detail and stroke-order study

A single character may use the large-study role in a bounded area. Put meanings, on/kun readings, stroke count, grade/JLPT metadata, and compounds in simple sections. Use labels, not a grid of colored statistic cards.

Retain actual stroke-order data and transport controls where implemented. The drawing/stroke board may need square geometry and guide lines because they support learning. It is an intentional functional exception to ordinary flat prose. Do not fabricate stroke paths or convert an educational sequence into a decorative looping animation. Keep play, pause/replay, and any available static fallback inspectable under Reduce Motion.

### 9.10 Favorites, sentences, and words

Keep current sentence/word/flashcard destinations and persisted selection. Use a compact neutral selector that can wrap or scroll at large text, with clear selection traits. Saved sentence rows prioritize Japanese and then a readable meaning preview; saved word rows show word, reading, and useful meaning. Use hairlines and spacing rather than a stack of large cards.

Restore, playback, details, and removal retain their current behavior. Independently tappable controls must not trigger the whole row. Empty states explain how to save a translation or word and retain Back to translation when available. Preserve actual Pro restrictions and saved data even if entitlement temporarily changes.

### 9.11 Decks, imports, and deck management

Show deck names, accurate card counts, and current progress as ordinary list content. Require the established explicit deck selection before practice. The protected Saved Words deck keeps its identity and special management rules; its styling should not imply it is an ordinary deletable custom deck.

Deck creation/rename uses labeled fields and validation. Import retains the native file picker and UTF-8 CSV/TSV parser. Present a readable preview, real destination deck or new name, accepted/excluded counts, and the explicit skip/update-duplicates choice. Explain that updating duplicates can replace meanings/examples. Commit only through the existing Import action; opening the preview must not mutate the collection.

Keep added, updated, skipped, and excluded results truthful. Long filenames, deck names, Japanese rows, and empty/error imports must remain readable. Do not rebuild storage formats or clear a deck to make a demo easier.

### 9.12 Flashcard practice, reveal, grading, and finish

Keep one purposeful neutral study card with an 8 pt radius and enough height for its content. Show deck/progress context above it and current reveal/grading controls below it. The Japanese prompt may center within the card; long examples and definitions use readable alignment. Preserve all front/back reading and example preferences.

Replace the old 3D flip with an immediate reveal or brief opacity change. The revealed side must never be mirrored, clipped, or announced simultaneously with the hidden side. Show the existing front/answer state and keep tap-to-reveal available with a labeled accessible action. At large text, let long content scroll and keep grading reachable without shrinking the learning material.

Grade choices use text and a small success/danger cue, never color alone. Preserve existing scoring, next/previous behavior, current index, grade storage, and resume behavior. A finish state reports the actual session result and real available next actions, with no confetti or invented streak.

### 9.13 Reply Coach and suggested replies

Keep the current practice conversation, turn labels, and Generate Me/Generate Them semantics. Use a restrained history layout: one side on the canvas and the other on `surfaceSubtle`, compact speaker labels, readable Japanese/English content, and 10 pt bubbles only where conversational grouping helps.

Keep the generated nature of turns understandable. This app does not acquire Inbox's Send/Review Reply controls; there is no real recipient to send to. Preserve copy, playback, dictionary entry points, and supported suggestion actions without implying a message has been delivered.

Use one neutral primary generation action in its reserved area. Loading, disabled, error/retry, clear, close, and cancellation states retain behavior. Long conversations scroll to the relevant turn without fighting deliberate reading. Large text and the dictionary overlay must leave Close and the relevant generation action reachable.

### 9.14 Settings

Keep current settings and persistence keys. Group appearance, translation display, Translate button preference, flashcards, Pro, support, and about into clear sections. Preserve Form/navigation semantics where useful, while adopting shared text roles and flat neutral surfaces. The Settings page should not repeat the home hero or host a floating dictionary button over preference rows.

System/Light/Dark stays an actual preference that applies consistently to every custom surface. Native switches retain real values and accessibility. Show current values next to navigation rows. Long toggle descriptions wrap, and controls remain separately operable. Do not replace persisted values or silently reset preferences during the typography migration.

Settings has no language choice; the voice input section and `LanguagePickerView` were removed with the English-only decision (October 20, 2026).

Support, privacy, terms, version/build, and attribution information must come from the actual configured destinations/data. Do not resurrect placeholder domains from old Settings plans. Keep development-only subscription overrides properly guarded; styling must not expose them in release.

### 9.15 Kotoba Pro, plans, restore, and purchase states

Use a quiet full-screen task with a reachable 44 pt close control, Kotoba Pro heading, concise explanation, and a plain feature list. Match the actual feature set: unlimited translations, favorites/words, flashcards, custom context, and reply coach as currently implemented. Preserve “No daily translation limit” and existing protective abuse safeguards; do not promise unlimited request throughput.

Use clearly selectable yearly/monthly rows, with a neutral selected fill, outline, and selected trait. Show the actual StoreKit localized price and period. Calculate any equivalent monthly amount from the loaded product using correct locale/rounding. Never copy the retired hard-coded USD prices, show fake savings, or advertise a trial without verified eligibility.

Use one explicit purchase CTA for the selected available product. Preserve restore, cancellation, pending approval, failure, already subscribed, partial product availability, and unavailable-product recovery. If plans cannot load, Retry loading plans becomes useful and prominent; Restore Purchases and dismissal remain available. Do not make selecting a monthly row secretly initiate purchase.

Keep subscription terms, auto-renewal context, privacy/terms links, and management actions readable and reachable at maximum text size. A design task does not authorize a live purchase or changing production StoreKit configuration. Use appropriate test/sandbox evidence during implementation.

### 9.16 Shared alerts, errors, and permission surfaces

Use native alerts/confirmations where established. Destructive labels explain what is removed; generic clear actions must not expand to deleting all learning data. App-owned warning panels use the shared callout with a local action. Keep unsupported, unavailable, cancelled, denied, empty, loading, and successful states distinct.

System microphone/speech permissions, file pickers, purchase sheets, and system Settings remain system-owned. Restyle their surrounding explanation, not the OS prompt. Accessibility and privacy feedback must remain available even where the visual treatment is minimal.

## 10. Motion, gestures, and feedback

| Event | Normal setting | Reduce Motion |
| --- | --- | --- |
| Button/row press | Neutral background fade, about 90 ms in / 140 ms out; stable geometry. | Immediate or opacity at most 100 ms. |
| Tone/filter/plan selection | Immediate value change; fill/label transition about 120 ms. | Immediate value/layout; optional short opacity only. |
| Local disclosure | About 180 ms ease-in-out, anchored to its heading. | No layout animation. |
| New translation or coach content | Immediate or about 150 ms opacity. | Immediate or opacity at most 100 ms. |
| Flashcard reveal | Immediate or 120–160 ms opacity; no 3D rotation. | Immediate. |
| Required scroll reveal | Small existing focus-aware movement. | Immediate position change. |
| Recording indicator | Bounded actual activity feedback. | Static active icon/text; no pulse. |
| Native navigation/sheets | Supported platform transition and gestures. | Follow platform accessibility behavior. |

Avoid a broad `.animation` on the root stack. It can make unrelated text, keyboard adjustments, quota updates, or incoming content move. Gate explicit `withAnimation`, binding animations, transitions, repeat-forever effects, and scrolling independently. Returning a faster height animation is not a Reduce Motion implementation.

Preserve gestures that are part of the task, including voice cancellation, dictionary navigation, recent-phrase swipe, handwriting, text selection, and flashcard reveal. Provide existing or appropriate accessible alternatives to gesture-only actions. Do not let a decorative horizontal gesture steal vertical scrolling or activate a sibling button.

Use haptics only for meaningful explicit actions where appropriate: recording start/stop/cancel, a confirmed save, or a grade. Avoid feedback on every timer/counter update, model download event, automatic refresh, keystroke, or ordinary navigation. Preserve useful speech/audio behavior and cancellation; add no decorative sounds.

## 11. Implementation map and compatibility

Paths below are relative to the repository root.

| File/area | Redesign responsibility |
| --- | --- |
| `AudioTranscriber/AudioTranscriber/AppTheme.swift` | Central semantic colors, typography, Japanese/furigana integration, geometry, fields, buttons, icon wrapper, and motion. |
| `AudioTranscriber/AudioTranscriber/ContentView.swift` | Home, input, context, translation, vocabulary, recent/history UI, record control, and Reply Coach. Remove the decorative hero during implementation. |
| `AudioTranscriber/AudioTranscriber/DictionaryView.swift` | Search, results/history, handwriting UI, navigation/access controls. Preserve input/gesture mechanics. |
| `AudioTranscriber/AudioTranscriber/WordDetailView.swift` | Word, examples, conjugations, kanji details, stroke-order presentation. |
| `AudioTranscriber/AudioTranscriber/FavoritesView.swift` | Saved content, decks, import, practice, grading, completion, shared learning rows. |
| `AudioTranscriber/AudioTranscriber/SettingsView.swift` | Preferences and subscription/support/about entry points. |
| `AudioTranscriber/AudioTranscriber/PaywallView.swift` | Presentation only; preserve StoreKit state and actions. |
| `AudioTranscriber/AudioTranscriber/Fonts/`, `Info.plist`, asset catalog, Xcode project | Consistent Inter registration, licensed Lucide assets, target membership. |
| `AudioTranscriber/AudioTranscriberTests/` | Existing functional regression tests plus focused shared-resource/behavior validation when needed. |

The app currently targets **iOS 16**. Inbox's code is a reference, not a drop-in compatibility promise. Check the availability of every copied SwiftUI API, including geometry observation, scroll APIs, and newer observation/navigation conveniences. Use supported iOS 16 alternatives or availability gates. Do not raise the deployment target to make theme code compile.

Use the CocoaPods workspace for builds. Preserve the locked dependencies, pinned offline dictionary artifact, and current bootstrap process. Historical reports mention ML Kit simulator limitations; inspect the current environment before claiming the same blocker still exists. Never remove handwriting support or substitute a different database simply to obtain screenshots. A synthetic fixture is useful, but must be labeled as such and cannot stand in for production behavior validation.

Keep theme migration separate from service/model rewrites. Rename/reuse shared helpers carefully so existing behaviors remain testable. Add resource checks for actual font face registration and every used Lucide asset. Verify the existing app fonts' licenses before pruning resources. Do not copy Inbox's messaging models or unrelated app-specific components.

## 12. Suggested implementation sequence

1. Record Git status, current functional baseline, build constraints, and representative states. Keep unrelated untracked work intact.
2. Implement semantic tokens, the shared type roles including Bold Text and CJK metrics, Lucide rendering, fields/prompts, and controls. Establish reusable geometry and Reduce Motion behavior.
3. Migrate Home, typing/recording, context, translation states, and the reserved bottom controls. Verify focus and gesture behavior before continuing.
4. Migrate history, dictionary, handwriting, word/kanji details, examples, and playback actions.
5. Migrate Favorites, deck management/import, flashcards, and Reply Coach.
6. Migrate Settings, language selection, the paywall and all purchase/recovery states, then finish secondary sheets/alerts.
7. Audit all app-owned content for old gradients, large card radii, serif/Manrope headings, decorative artwork, raw local colors/fonts, default faint placeholders, SF Symbol content, and unguarded movement.
8. Complete focused regression and accessibility validation; capture truthful current evidence; install a signed Kotoba build on the intended physical device when app implementation is requested and delivery is available.

This is not a requirement to stop after every screen for approval. Continue within the authorized implementation scope. Ask only for a real unresolved product decision or external prerequisite; report blockers precisely without inventing an acceptance result.

## 13. Validation and acceptance

Use synthetic phrases and test data for UI evidence. Avoid private recordings/messages and real purchases merely to validate styling. A screenshot proves a displayed state, not microphone permissions, input composition, subscription safety, backend correctness, or screen-reader usability.

| Area | Required evidence for implementation |
| --- | --- |
| Foundation | All Inter faces load in the built target; all used icons render; correct light/dark and increased-contrast roles; actual placeholder and text contrast. |
| Home/input | Empty/populated, long source at limit, all source-script fallbacks, keyboard visible in portrait/landscape, recording/cancel/retry states. |
| Context/history | Free/custom entitlement states, preset changes, recent restore with language/context, full history and destructive-action scope. |
| Translation | Japanese-first content, long ruby text, copy/play/save, optional sections, loading/cancel/failure/retry, no bottom-control obstruction. |
| Dictionary | Keyboard query, clear during search, no match, history, result/variant selection, handwriting ready/download/error and candidates. |
| Details | Word/phrase distinction, long senses/readings, examples, conjugations, kanji/stroke controls, back path and saved state. |
| Learning | Populated/empty favorites, protected deck, create/rename/import, duplicate policy, reveal/grade/resume/finish at large text. |
| Coach | Generated turn identity, long conversation, loading/error, clear/close/cancel, dictionary access. |
| Settings/Pro | Persisted choices, theme changes across sheets, actual product loading/partial/unavailable, purchase/restore/cancel/pending using test facilities. |
| Accessibility | Small supported width, landscape, largest text, Bold Text, VoiceOver order/actions, Increase Contrast, Reduce Motion and Reduce Transparency independently. |
| Compatibility/delivery | iOS 16 support retained; relevant build/test outcomes; signed physical Kotoba install/launch outcome or exact blocker. |

Run existing focused tests for recording start policy, dictionary search/access layout, free quota, and App Attest where changed shared UI or integration makes them relevant. Add meaningful resource/layout/behavior regression coverage where needed; do not add tests that only repeat hard-coded design constants. Run backend tests only if backend work is actually authorized and changed.

Inspect fresh light/dark images side by side for margins, title hierarchy, CJK reading, icon stroke, button shape, text contrast, and surface consistency. Use actual system accessibility settings for final checks, and identify any injected environment/fixture limitations. Test real typing and gestures in addition to programmatic focus. Do not shorten sample content to hide clipping.

Inbox's three corrected mistakes are explicit acceptance criteria here: readable prompts on actual fields, no layout movement under Reduce Motion, and all interactive targets at least 44 pt. Inbox's old passing tests and screenshots do not count as Kotoba validation.

The target bundle is **`com.jercydy.kotoba`**, with scheme **`AudioTranscriber`**. Do not install `private.inbox.personal` or run Inbox's project command for this app. If using the paired iPhone from the user's workspace, verify the current destination and signing against Kotoba. Use a separate derived-data directory; retain user data and report build, install, and launch separately. Documentation-only preparation does not require a build or device deployment.

The redesign is complete only when the full applicable surface inventory follows this system, behavior remains intact, evidence is current, and implementation limitations are explicitly recorded. Final handoff should state screens completed, Inter/icon verification, tests and actual device results, plus any remaining manual coverage.

## 14. Website and assets

The active website is `transcriber-server/public/index.html`. Its eventual visual alignment should use the same neutral roles, Inter hierarchy, and current Kotoba feature language. This blueprint does not authorize editing or publishing that site during an iOS implementation unless the user includes it in scope. Preserve working links, legal content, and actual product claims. Website exception (user request, October 4, 2026): the user requested a landing page with generous negative space and different typography. Its current editorial layout uses Newsreader headings, IBM Plex Sans supporting text, neutral page colors, restrained Kotoba red, flat feature lists and plan comparisons, and one small mascot sign-off. This supersedes the October 2 Notion marketing layout and October 3 illustrated split hero. Interactive product samples retain Inter, Lucide, and the app's neutral geometry. The approved mascot sheet and App Store captures remain unmodified; the phone collage is no longer displayed. See the progress log and `transcriber-server/public/assets/README.md` for inspected design references and font provenance. These website choices do not change the iOS visual system. On branch `chromatic-journal` (user request, October 4, 2026), the website instead applies the saved Chromatic Journal study: Roboto Condensed titles, Myriad Pro body, Barlow Condensed metadata, and a framed two-column entry grid; see the progress log.

Keep current app/website icons until a separate icon change is requested or clearly included in implementation. Do not treat an app icon, font, offline dictionary, handwriting model, or shipped website asset as a disposable old concept image. Future App Store/screenshots must depict the actual redesigned Kotoba build; Inbox reference captures are not Kotoba marketing assets.

## 15. Handoff to an implementing agent

When the user authorizes implementation, use this task:

> Implement `AudioTranscriber/docs/plans/notion-app-redesign-prompt.md` across Kotoba. Follow both AGENTS.md files and update `AudioTranscriber/docs/plans/notion-redesign-progress.md`. Use the implemented Inbox reference for tokens, Inter, Lucide, and shared components, adapting the layouts to Kotoba's current features. Preserve existing data, gesture/recording behavior, dictionary capabilities, product/StoreKit rules, and backend semantics. Complete the relevant screens and accessibility states, run focused verification, and report the actual physical Kotoba build/install/launch result. Do not restore retired design blueprints or confuse this specification with evidence that implementation has already happened.
