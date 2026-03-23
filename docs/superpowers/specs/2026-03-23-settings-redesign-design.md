# Settings Screen Redesign — Design Spec

## Overview

Redesign the SettingsView to include meaningful sections beyond the current minimal layout. The app serves both language learners and travelers, so settings should be functional without being bloated.

## Current State

- App branding header (Kotoba)
- "Corrected English" toggle (Display section)
- "Vocabulary" toggle (Subscription section, dev placeholder)
- App is hardcoded to `.preferredColorScheme(.dark)`

## Design

### Layout (top to bottom)

**1. App Header**
- Kotoba branding with icon, name, and tagline
- No changes from current implementation

**2. Appearance Section**
- Header: "Appearance" with `paintbrush.fill` icon
- Three-way segmented picker using `.pickerStyle(.segmented)`: System | Light | Dark
- Stored in `@AppStorage("appTheme")` with default value `"system"`
- Mapping: `"system"` -> `nil`, `"light"` -> `.light`, `"dark"` -> `.dark`
- Replaces the current hardcoded `.preferredColorScheme(.dark)` in `AudioTranscriberApp.swift`

**3. Subscription Section (dev/testing)**
- Header: "Subscription" with `star.fill` icon
- Toggle: "Corrected English" — uses `@AppStorage("showCorrectedEnglish")`
- Toggle: "Vocabulary" — uses `@AppStorage("isSubscribed")`
- Footer: "Toggle premium features for testing."
- Note: This section is for dev/testing purposes. Both toggles let the developer simulate subscription state. `isSubscribed` gates paywall checks, vocabulary in API requests, and free translation limits. In a production release, this section should be hidden or removed.

**4. Support Section**
- Header: "Support" with `questionmark.circle` icon
- Row: "Contact Us" — opens `mailto:support@kotoba-app.com` (placeholder)
- Row: "Rate on App Store" — placeholder; shows a "Coming soon" alert until a real App Store ID is configured
- Both rows show a chevron disclosure indicator (standard Form navigation style)

**5. About Section**
- Header: "About" with `info.circle` icon
- Row: "Version" — displays app version from `Bundle.main.infoDictionary` in `.secondary` color, right-aligned
- Row: "Privacy Policy" — opens `https://kotoba-app.com/privacy` (placeholder) in Safari
- Row: "Terms of Service" — opens `https://kotoba-app.com/terms` (placeholder) in Safari

### Behavior

- Theme picker applies immediately via `@AppStorage` binding
- Theme is applied at the `App` level: replace hardcoded `.preferredColorScheme(.dark)` with dynamic value based on `@AppStorage("appTheme")`
- Support/About links open via `UIApplication.shared.open(url)`
- Existing navigation title ("Settings"), `.navigationBarTitleDisplayMode(.inline)`, "Done" toolbar button, and `.tint(.vermillion)` are all preserved
- Preview blocks in all files remain hardcoded to `.preferredColorScheme(.dark)` — no change needed there

### Files Changed

- `SettingsView.swift` — full rewrite of the body to include all 5 sections
- `AudioTranscriberApp.swift` — replace `.preferredColorScheme(.dark)` with dynamic `@AppStorage("appTheme")` binding and computed `ColorScheme?`

### Not Included

- Data management (clear history/favorites) — already available in main view
- Auto-translate toggle — current behavior is fine
- Default language setting — already persists via `@AppStorage`
- Subscription management — handled by paywall
