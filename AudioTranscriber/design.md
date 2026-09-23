# Kotoba Design Guide

This document describes the current product design for the Kotoba iOS app. Use it as the design source of truth for future app screens, paywall updates, website work, App Store assets, and support pages.

## Product Identity

Kotoba is a voice-first Japanese learning and translation app. It helps people move from a real thought or message to usable Japanese, then turn useful phrases into repeatable study material.

The app should feel:

- Calm, focused, and helpful.
- Native to iOS, not like a web app inside a phone.
- Lightly premium, but not luxury or decorative.
- Practical for repeated daily use.
- Friendly to learners who need context, reassurance, and quick recovery from mistakes.

The core product promise is:

> Speak, translate, learn.

The current in-app header expands this into:

> SPEAK  *  TRANSLATE  *  LEARN

## Design Principles

1. Keep the main task close.
   The home screen prioritizes speech, translation, context, and saved learning loops. Avoid adding extra navigation before the user can record or translate.

2. Make language feel inspectable.
   Translations should not appear as anonymous text blobs. Use sections, furigana, vocabulary cards, dictionary details, copy controls, and playback actions to make language understandable.

3. Use soft depth instead of heavy chrome.
   The app uses gradients, glass surfaces, subtle borders, and soft shadows. Avoid hard black outlines, flat gray panels, or heavy boxed dashboards.

4. Respect iOS interaction patterns.
   Sheets, full-screen covers, forms, segmented pickers, menus, swipe gestures, and native symbols are preferred over custom web-like controls.

5. Keep Pro visible but not hostile.
   Free users should understand limits and Pro value, but the app should not interrupt every learning action. Pro messaging should feel like unlocking deeper study, not punishing exploration.

## Visual Language

The current visual system is soft blue glass. It uses a cool, airy canvas with rounded cards and gradients. The overall impression should be "clear sky, study desk, native utility."

Do use:

- Blue gradients.
- White translucent cards.
- Rounded continuous corners.
- iOS symbols.
- Light blur/glass where available.
- Compact, useful labels.
- Generous tap targets.

Avoid:

- Warm beige craft palettes.
- Generic AI purple gradients.
- Marketing-style hero cards inside the app.
- Dense SaaS dashboard layouts.
- Overly decorative Japanese motifs.
- Emoji as primary UI.

## Color System

The canonical theme tokens live in `AudioTranscriber/AppTheme.swift`.

Primary palette:

- Primary: `#355872`
- Secondary: `#7AAACE`
- Highlight: `#9CD5FF`
- Success: `#60B39A`
- Miss/error tint: `#CC6B5A`

Light mode canvas:

- Top: `#F7FBFE`
- Bottom: `#DCECF8`

Dark mode canvas:

- Top: `#0C1520`
- Bottom: `#152A3C`

Alias colors currently used in code:

- `brandPrimary` -> primary
- `brandSecondary` -> secondary
- `brandHighlight` -> highlight
- `vermillion` -> primary
- `deepVermillion` -> `#274864`
- `jade` -> secondary
- `sakura` -> highlight
- `amber` -> `#D7ECFB`

Note: Some legacy names, such as `vermillion`, now map to the blue palette. New design work should follow the actual color values, not the old color names.

## Surfaces

The app uses layered surfaces rather than flat panels.

### App Background

Use `AppThemeBackground()` for major app surfaces. It combines:

- A diagonal light or dark canvas gradient.
- A blurred highlight circle near the upper right.
- A blurred secondary circle near the lower left.

### Cards

Use `AppTheme.cardFill(for:)` for primary cards. In light mode, cards should feel white, airy, and lightly blue-tinted. In dark mode, cards should feel translucent and glassy with blue depth.

Common card radii:

- 14px for compact rows and smaller cards.
- 16px for settings/paywall grouped content.
- 20px to 24px for major home, translation, dictionary, and flashcard panels.
- Capsules for chips, counters, and compact action buttons.
- Circles for icon-only controls.

### Borders And Shadows

Use subtle borders:

- Light mode: primary at about 10 percent opacity.
- Dark mode: highlight at about 18 to 24 percent opacity.

Use soft shadows:

- Light mode: primary at about 10 percent opacity.
- Dark mode: black at about 30 percent opacity.

Avoid high-contrast shadow stacks.

### iOS 26 Glass

Where available, the app uses SwiftUI `glassEffect` through:

- `textInputSurface(colorScheme:cornerRadius:)`
- `iconSurface(colorScheme:shape:tint:interactive:)`

Fallbacks should keep the same visual hierarchy using theme fills and borders.

## Typography

The app pairs Manrope for brand text, Inter for English interface text, and bundled Noto Sans JP for Japanese text. Use the same pairing in future app screens and marketing assets.

Use:

- Manrope 700–800 for the Kotoba name and major brand headings; Manrope 500–600 for slogans and marketing copy.
- Inter 400–600 for English body text, settings, summaries, timestamps, and controls. Use Inter 600 for buttons, tabs, compact labels, and heavier English UI emphasis.
- Noto Sans JP 400–600 for Japanese body text and 700 for Japanese headings.
- `AppTypography.brand`, `.ui`, and `.content` in SwiftUI. `.content` selects Noto Sans JP when text contains Japanese.
- Dynamic Type scaling through the `relativeTo:` font helpers when replacing semantic text styles.
- Small uppercase tracking for the app motto only.

Typical sizes:

- App title: 28pt Manrope bold.
- Modal title: 17pt semibold.
- Paywall title: 22pt Manrope bold.
- Body labels: 13pt to 16pt.
- Helper text: 11pt to 13pt.
- Icon labels and small metadata: 10pt to 12pt.

Keep SF Symbols on system fonts so symbol size and weight remain predictable. The unused Fira Code assets have been removed from the app bundle.

## Icons

Use SF Symbols. They are part of the product language and match the native iOS feel.

Current recurring symbols:

- `waveform.circle.fill` for the app/pro identity.
- `mic.fill` for voice input.
- `translate` for translation.
- `gearshape.fill` for settings.
- `heart.fill` for favorites/saved items.
- `book.closed` for dictionary.
- `rectangle.stack.fill` for flashcards.
- `slider.horizontal.3` for custom context.
- `bubble.left.and.bubble.right.fill` for reply coach.
- `sparkles` for Pro.
- `xmark`, `chevron.left`, and `chevron.right` for navigation.

Icon-only controls need clear accessibility labels and at least a 44pt tap target.

## Layout System

The app is optimized for a one-handed iPhone workflow.

Use:

- 20pt horizontal padding for most major screens.
- 12pt to 16pt vertical rhythm between compact groups.
- 20pt to 24pt radii for major task cards.
- Scroll views for content-heavy flows.
- Fixed bottom controls for the main record/navigation cluster.
- Sheets for supporting screens.
- Full-screen covers for immersive modes such as paywall and reply coach.

Avoid nested card stacks that make the app feel heavy. A card can contain rows, but do not put framed cards inside framed cards unless the inner card is a meaningful interactive object, such as a flashcard.

## Main App Structure

### Home

The home screen is the main workspace. It includes:

- Brand header: "Kotoba" plus the motto.
- Free-use counter for unsubscribed users.
- Recent phrase chips.
- Context/tone selection.
- Transcription input.
- Translation output.
- Suggested replies and reply coach entry points.
- Bottom floating controls for settings, favorites, dictionary, and recording.

The design goal is to make the next action obvious without hiding advanced tools.

### Context And Tone

Context is a core differentiator. Chips and custom context input should feel lightweight and editable, not like a settings page.

Use capsule chips for preset context tags. Use a rounded text input surface for custom context. Preserve selected/unselected contrast with `selectedFill` and `chipFill`.

### Translation Output

Translation should be structured and inspectable. Favor:

- Section headers with SF Symbols.
- Copy buttons near copyable content.
- Saved-state feedback.
- Vocabulary extraction.
- Furigana when enabled.
- Dictionary detail links.

Do not reduce the output to a single plain text block unless in a compact preview.

### Dictionary

Dictionary appears as a slide-over style surface and supports swipe dismissal/opening patterns. It should feel like a companion tool that can be pulled in without leaving the translation flow.

Dictionary rows should be rounded, readable, and action-oriented. Handwriting and keyboard input controls should remain compact and familiar.

### Word Detail

Word detail screens should emphasize:

- Japanese word and reading.
- Meaning.
- Speech playback.
- Favorite/save action.
- Related words, kanji details, and example content.

Generated phrase details may differ from exact dictionary matches, but the UI should state that clearly.

### Favorites And Flashcards

Favorites are the long-term learning layer. They include saved translations, saved words, and flashcard decks. Favorited words are added automatically to the protected "Saved Words" deck. Users can also import UTF-8 CSV or TSV vocabulary into an existing deck or create a named deck during import.

Flashcards should feel tactile:

- Deck list with card counts and explicit deck selection before practice.
- Import preview with destination and duplicate-handling choices.
- Large rounded card.
- Tap to reveal/hide.
- Clear front/back labels.
- Capsule action buttons.
- Positive/miss grading states.

Empty states should teach the user what to save next without sounding like onboarding copy.

### Settings

Settings use native `Form` structure with themed row backgrounds. Keep sections purposeful:

- App header.
- Voice input language.
- Appearance.
- Translation display.
- Translate button style.
- Flashcards.
- Kotoba Pro.
- Support.
- About.

Settings should not become a junk drawer. Add a setting only if it changes a repeated workflow or supports account/support trust.

### Paywall

The current paywall is full-screen, blue-glass, and consistent with the active app theme. It presents:

- Kotoba Pro title.
- Feature list.
- Yearly and monthly options.
- Primary purchase CTA.
- Restore Purchases.
- Subscription disclaimer.

Use Pro language around unlocking a full learning experience:

- Unlimited translations.
- Save favorites and words.
- Flashcards.
- Custom context.
- Reply coach.

If the paywall is redesigned again, preserve the current app's blue glass system unless there is an explicit broader brand redesign.

## Interaction And Motion

Use native SwiftUI motion:

- Spring animations for card reveals, dictionary slide-over, and button response.
- Ease-in-out for small style changes.
- Pulse/scale/opacity for recording states.
- Haptics for recording and destructive/important actions where appropriate.

Gestures currently matter:

- Swipe to open dictionary.
- Swipe to dismiss dictionary/detail surfaces.
- Tap flashcards to reveal answers.
- Tap chips to retranslate with context.

Avoid ornamental animation. Motion should explain state, direction, or completion.

## Accessibility

The app should preserve:

- Minimum 44pt tap targets via `minimumTapTarget`.
- Accessibility labels for icon-only controls.
- Sufficient contrast in both light and dark mode.
- Clear text hierarchy for learners scanning unfamiliar Japanese.
- Multiline support for long translations and Japanese examples.
- Reduced friction for users who need furigana.

Do not use color alone to communicate locked, selected, saved, success, or error states.

## Content Voice

The app voice should be plain, direct, and supportive.

Good:

- "Unlock the full experience"
- "Guide tone, setting, and phrasing"
- "Generate and practice natural replies"
- "Save translations and vocabulary words"

Avoid:

- Overpromising fluency.
- Generic AI claims.
- Shaming free users.
- Decorative Japanese cliches.
- Long explanations inside primary workflows.

## Website And Marketing Alignment

The website should borrow the app's product structure and trust language, but it does not need to copy the app UI literally.

Use the current app design as the anchor:

- Blue primary palette.
- App icon as a first-viewport brand signal.
- Native iPhone product preview.
- Speak, translate, learn messaging.
- Pro features that match the paywall.
- Privacy and server trust claims that match implementation.

Do not make the website a warm red/beige SaaS page unless the app brand is intentionally redesigned too. The current app is blue, glassy, native, and utility-focused.

## Implementation References

Primary files:

- `AudioTranscriber/AppTheme.swift`
- `AudioTranscriber/ContentView.swift`
- `AudioTranscriber/SettingsView.swift`
- `AudioTranscriber/PaywallView.swift`
- `AudioTranscriber/FavoritesView.swift`
- `AudioTranscriber/DictionaryView.swift`
- `AudioTranscriber/WordDetailView.swift`
- `AudioTranscriber/LanguagePickerView.swift`

Older feature specs exist under `docs/superpowers/specs/`. They are useful historical context, but this file describes the current implemented app design.

## Design Checklist For New Work

Before shipping a new app screen or website surface:

- Does it use the blue Kotoba palette from `AppTheme`?
- Does it preserve the native iOS feel?
- Are cards softly rounded with subtle borders and shadows?
- Are icon-only buttons accessible and at least 44pt?
- Does the copy help the user's immediate task?
- Does Pro messaging match the current paywall feature set?
- Does the design work in both light and dark mode?
- Does it avoid adding navigation before the primary translation workflow?
