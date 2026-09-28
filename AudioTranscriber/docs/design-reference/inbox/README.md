# Implemented iPhone Inbox reference

These references were copied on September 28, 2026 from the user's implemented iPhone Inbox project. They establish the shared visual foundation for [Kotoba's new blueprint](../../plans/notion-app-redesign-prompt.md). They are not alternative design concepts, Kotoba screenshots, or proof of Kotoba implementation.

| Reference | Purpose |
| --- | --- |
| [Inbox, light](inbox-light.png) | Inter hierarchy, Lucide controls, flat rows, readable corrected search placeholder, spacing and status tags. |
| [Inbox, dark](inbox-dark.png) | Designed dark surfaces, readable quiet text and search placeholder, restrained state color. |
| [Sessions, light](sessions-light.png) | Plain task sections, neutral primary/secondary actions, compact selection, warning callout, outline icons. |
| [Shared design source snapshot](InboxDesign.swift.txt) | Exact implemented semantic tokens, fonts, components, corrected motion/placeholder helpers, and Lucide wrapper. |

The PNG files are runtime simulator captures with synthetic demo content. The Inbox captures follow its placeholder correction; the Sessions capture follows the Lucide migration. They were visually inspected before copying. Native system-owned glass appears in the tab bar; this is not a direction to add glass to Kotoba content or copy Inbox's tab structure.

The source is intentionally stored as `.swift.txt` outside the app target. It is a reference, not compiled Kotoba code. Adapt names, availability, resources, and product-specific responsibilities. Kotoba targets iOS 16, so do not assume every API used by the donor can be pasted unchanged.

[manifest.json](manifest.json) records the donor commit, original paths, copy date, and SHA-256 for each file. Source project: `/Users/jercydy/ClaudeCode/iPhone Inbox`.

Font and icon integration during implementation should reuse a consistent licensed resource set. Inbox's Inter files and provenance/license are in `ios/Inbox/Resources/Fonts/Inter/`; its Lucide assets and notice are in `ios/Inbox/Assets.xcassets/Lucide/` and `ios/Inbox/Resources/LUCIDE-LICENSE.txt`. Those binary/vector resources have not been added to Kotoba's app target by this documentation task.
