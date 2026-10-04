# Website typography

Updated October 4, 2026 for the Chromatic Journal landing page (branch
`chromatic-journal`). The user asked for the reference site's exact fonts. These apply
to the website only; the iOS app and the website's interactive product samples continue
to use Inter.

| File | Family | Role |
| --- | --- | --- |
| `myriad-pro-light.woff2` | Myriad Pro Light (300) | Body copy, excerpts, ribbon |
| `myriad-pro-regular.woff2` | Myriad Pro Regular (400) | Uppercase reading-section headings, FAQ questions, links |
| `myriad-pro-semibold.woff2` | Myriad Pro Semibold (600) | Declared for emphasis; not currently used |
| `roboto-condensed-latin.woff2` | Roboto Condensed, variable 100–900 | Entry titles, hero, navigation, buttons |
| `barlow-condensed-400.woff2`, `barlow-condensed-500.woff2` | Barlow Condensed | Uppercase metadata labels |

## Myriad Pro — license not verified

Myriad Pro is a commercial Adobe typeface. The user supplied desktop OpenType files
(`~/Downloads/myriad-pro`, no license file included). They were subset to Latin
(U+0000–00FF plus common punctuation) and converted to WOFF2 with fontTools 4.x;
glyph outlines were not modified. The fonts' OS/2 `fsType` is 8 (editable embedding),
which concerns document embedding and does not grant web-hosting rights. Before this
page is deployed publicly, confirm a Myriad Pro web-font license (for example from
Adobe/Monotype) or switch to Adobe Fonts' hosted kit. Until then, treat these files as
local-preview only.

## Open fonts

Roboto Condensed and Barlow Condensed were acquired from the official
[Google Fonts CSS API](https://fonts.googleapis.com/css2?family=Roboto+Condensed:wght@400;500&family=Barlow+Condensed:wght@400;500&display=swap).
The WOFF2 files are the Latin subsets returned by fonts.gstatic.com, copied without
modification. Roboto Condensed 400 and 500 resolve to one variable file. Licenses
copied from the official Google Fonts repository: `Roboto-Condensed-OFL.txt` and
`Barlow-Condensed-OFL.txt` (SIL Open Font License 1.1).

Japanese uses the platform font cascade. All fonts are served locally with
`font-display: swap`; the page does not contact Google Fonts or Adobe at runtime.

The previous editorial fonts (Newsreader, IBM Plex Sans) remain in this folder with
their OFL licenses but are no longer referenced by `styles.css` on this branch. The
existing Inter source record and license remain in `INTER-SOURCE.txt` and `Inter-OFL.txt`.
