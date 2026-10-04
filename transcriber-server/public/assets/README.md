# Landing page assets

The landing page uses the spacious editorial direction requested on October 4, 2026.
Newsreader headings, IBM Plex Sans supporting text, wide margins, neutral colors,
and restrained Kotoba red replace the October 3 illustrated split hero. The app
samples keep Inter and Lucide. The iOS app design is unchanged.

## Design references

Inspected visually in the browser:

- [Todor Dimov on Pinterest](https://www.pinterest.com/pin/211174977938996/):
  strong type hierarchy, generous margins, and flat lists separated by rules.
- [Lapalma by LAIN on Dribbble](https://dribbble.com/shots/25912970-Lapalma-Interior-Design-Furniture-Minimalist-Website-Main-Page):
  asymmetric spacing, quiet supporting copy, and deliberate gaps between sections.

The implementation adapts those composition principles to Kotoba. No reference
artwork, photography, logos, or page code was copied. The image mentioned in the
request arrived as a text placeholder; the live references and the user's stated
negative-space preference informed this version.

## Mascot

`mascot/kotoba-poses.png` is the six-pose PNG the user approved (1254 × 1254, alpha
channel, continuous gripping tentacles). On October 3, 2026 its body red was recolored
from the supplied neon `#f83020` to the iOS mascot's `#c03028`, which sits beside the app
icon (`#b83830`) and the page's brand red (`#b33a36`). Only red-hue, high-saturation
pixels were remapped (hue, saturation and value scaled together), so outlines, anti-aliasing,
cheeks, props and every pose shape are unchanged. No image generation was used.

- Approved original SHA-256: `692c6dfdcca9b4c366d81f93e93093673810e6bef6ad92decdc0bc1bcb138ff1`
- Current SHA-256: `2ab80157350ad137bcb0e076721c88ebde87e55017d475ce9c5694866b851fb1`

The landing page displays only the waving pose, as a small closing sign-off. CSS
selects it from the unchanged sheet. The decorative pose is hidden from assistive
technology; the other approved poses remain available in the source asset.

The six previous website mascot PNGs and superseded generated design drafts in
`output/landing-redesign-v1/` were removed at the user's request. iOS mascot resources
and the app icon are unaffected.

## Product captures

These PNGs remain unchanged copies of the current App Store marketing captures:

- `screenshots/say-it-in-japanese.png` from
  `AudioTranscriber/docs/appstore-screenshots/02-say-it-in-japanese.png`.
- `screenshots/read-every-kanji.png` from
  `AudioTranscriber/docs/appstore-screenshots/03-read-every-kanji.png`.

The October 4 layout replaces the phone collage with a typography-led hero and
working translation/flashcard examples. These source captures remain on disk and
are not displayed by the current landing page.

## Fonts, icons, and behavior

- `kotoba-app-icon.png` is an unchanged copy of the current iOS app icon. It remains
  the favicon and social preview. The older website icon is still used by the privacy page.
- `fonts/newsreader-*.woff2` and `fonts/ibm-plex-sans-latin.woff2` are locally hosted
  website fonts. See `fonts/WEBSITE-FONTS.md` and the accompanying OFL licenses.
- `fonts/inter-*.woff2` are four local Inter 4.1 faces, repackaged from the app's TTF
  files. The interactive samples use Regular, Medium, and SemiBold. See
  `fonts/INTER-SOURCE.txt` and `fonts/Inter-OFL.txt`.
- `lucide.svg` contains 24 symbols from the app's pinned Lucide 1.48.0 assets, using
  the original 24-unit viewBox and 1.5-unit stroke. See `LUCIDE-LICENSE.txt`.
- Translation and flashcard demos are fixed interactive examples, not live services.
  They do not call the API or use the microphone. Preview saves last only for the visit.
- The site is light only: there is no dark palette, appearance picker, or stored theme
  choice (removed October 3, 2026). Navigation and FAQ remain usable without JavaScript.
- Launch updates and support retain the configured email destinations. The page does
  not invent an App Store URL, reviews, user counts, pricing, or trial offers.
