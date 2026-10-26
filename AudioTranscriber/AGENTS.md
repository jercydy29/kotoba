# iOS Workspace Instructions

Follow the shared Git and project-routing instructions in `../AGENTS.md`.

## Visual redesign

Read `docs/plans/notion-app-redesign-prompt.md` before visual work and update `docs/plans/notion-redesign-progress.md` during implementation. The user selected the design already implemented in iPhone Inbox: neutral semantic colors, Inter, Lucide outline icons, flat content layouts, and restrained motion.

Build the redesign through shared components in the Kotoba design layer. The existing `AudioTranscriber/AppTheme.swift` still contains the previous implementation until a task requests its migration; it does not override the new blueprint. App-drawn icons should migrate to a shared Lucide wrapper modeled on `InboxSymbol`, rather than adding new `Image(systemName:)` content. Native system-owned controls may retain platform symbols.

Preserve iOS 16 support, Japanese/furigana and IME behavior, recording gestures, dictionary/learning data, and StoreKit/product rules. Use `docs/BUILD_SETUP.md` for the CocoaPods workspace and pinned dictionary process. Documentation-only preparation does not require building or deploying the app.

## Simulators

Simulators run fully slim by default through [simslim](https://github.com/MobAI-App/simslim) (`simslim on <udid>`), which disables all of its managed background services, including Siri & speech, StoreKit, and push. Test speech recognition, Listen, StoreKit purchases, and the rating prompt on the physical iPhone through the iphone-use skill, not in a simulator. Erasing or recreating a simulator, or installing a new runtime, brings it back stock: check with `simslim verify <udid>` and repair with `simslim on <udid>`. Before debugging a feature that fails only in a simulator, run `simslim doctor <udid> --requires <feature>`.
