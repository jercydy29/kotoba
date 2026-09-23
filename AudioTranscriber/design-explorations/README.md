# Kotoba pre-release design exploration

Open [the visual board](index.html) in a browser. It contains five original directions, each with a start screen and a translation result. These are static concepts for choosing a direction before SwiftUI work begins.

## Selected typography

The current iOS font pairing is Manrope for brand text, Inter for English UI, and Noto Sans JP for Japanese. See the [font pairing preview](font-pairing-manrope-inter-noto.png) and its [HTML source](font-pairing-manrope-inter-noto.html). This decision supersedes the Myriad Pro font proposal below; the older concepts remain as design history.

The [Gallery Quiet × current UX image](gallery-quiet-current-ux.png) combines the chosen visual direction with the current app's actual single-page flow. It shows idle home and a translated, scrolled state. The image is a generated design mockup; inspectable SwiftUI behavior and exact font rendering still require implementation.

## Recommendation

Based on the user's new reference, refine **Gallery Quiet** first. It uses the requested clean editorial style and makes input and Japanese output easy to scan. Keep the current voice gesture and translation features; the mockups describe visual hierarchy. Confirm a native app license for Myriad Pro before committing to that font for release.

**Clear Studio** strengthens the app's current blue identity without a broad brand reset. It remains a useful fallback if release timing or font licensing rules out Gallery Quiet.

**Paper Study** makes saved phrases and vocabulary feel central. Choose it if Kotoba should move toward a study notebook identity across the app, App Store assets, and website.

**Night Signal** makes voice recording most distinctive. Choose it if that voice-led identity matters more than a light, calm default. It needs a companion light mode and careful contrast review.

**Gallery Quiet** follows the user's [Basic Apple Guy](https://basicappleguy.com/) reference: white canvas, light typography, narrow uppercase labels, minimal borders, and open spacing. It is a separate direction, not a replacement for the original three.

**Workspace Calm** adapts the user's pasted Notion design analysis. It combines a navy introduction, purple primary action, white workspace, small 8–12 px corner radii, and pastel learning tiles. It keeps translation content first on the result screen. Compared with Gallery Quiet, it gives saved phrases and flashcards more personality, but adds more visual elements to the start screen.

### Exact font identification

The reference site's live CSS declares `myriad-pro` for its heading and body fonts (weights 400 and 300), `Roboto Condensed` for navigation and blog titles, and `Barlow Condensed` for grid metadata. The Gallery Quiet CSS uses these exact family names and weights. Japanese text uses the iOS Japanese system font because the Latin families do not cover Japanese adequately.

Myriad Pro is not installed in this workspace, so the local HTML preview uses `Helvetica Neue` until a licensed copy is available. Adobe's [font licensing guidance](https://helpx.adobe.com/fonts/web/font-licensing/webfont-licensing.html) says an Adobe Fonts web license does not permit embedding the font in a native mobile app. Before shipping Gallery Quiet in SwiftUI with the exact font, obtain an appropriate mobile app license and add the licensed font files to the iOS target. Do not copy Basic Apple Guy's web font files or Adobe kit.

## Decisions common to all directions

- Input is the first task on the start screen.
- Japanese is the first and largest result. English source and study detail remain accessible.
- Tone selection is short by default. Advanced context stays discoverable and clearly marked when it requires Pro.
- Recording, typing, saving, copying, listening, dictionary lookup, and settings remain available.
- Bottom controls occupy their own space. They never overlap translation content.
- Quota wording states translations remaining today; Pro wording must retain its existing unlimited daily translations promise.
- Use native SwiftUI controls and Dynamic Type for implementation. Mockup glyphs are placeholders, not final SF Symbols.

## Inspiration and use

- [Pinterest Japanese language learning app search](https://www.pinterest.com/search/pins/?q=japanese%20language%20learning%20app%20ui): compared quiet kana cards, colorful language lessons, and compact flashcards. Took hierarchy and study cues, not layouts or assets.
- [Kana learning pin](https://www.pinterest.com/pin/624030092105327920/): spacious Japanese character presentation informed Paper Study.
- [Language app pin](https://www.pinterest.com/pin/535013630805233893/): helped compare dense lesson UI against Kotoba's simpler voice task.
- [DESIGN.md for SwiftUI](https://github.com/wei18/designmd-swift/blob/main/docs/DESIGN-apple-swiftui.md): useful model for expressing native design tokens with points, adaptive colors, and Dynamic Type when a direction is selected.
- [Apple typography guidance](https://developer.apple.com/design/human-interface-guidelines/typography): supports scalable text and layouts that remain readable at larger accessibility sizes.
- [Basic Apple Guy](https://basicappleguy.com/): typography, whitespace, restrained framing, and editorial hierarchy informed Gallery Quiet.
- User-provided `Notion-design-analysis`: color tokens, typography, card geometry, and section hierarchy informed Workspace Calm. The pasted analysis describes Notion's marketing site; Workspace Calm translates those cues to Kotoba's native voice flow.

The current [Kotoba design guide](../design.md) and [visual UI review](../../PROJECT_UI_REVIEW.md) supplied product constraints and before-state evidence. No production app UI was changed in this exploration.
