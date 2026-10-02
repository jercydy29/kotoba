# Landing page assets

The landing page follows notion.com's marketing layout and type scale, with Kotoba red in
Notion's blue role (user decision, October 2, 2026). Product demos inside the page keep the
app's own look from `AudioTranscriber/docs/plans/notion-app-redesign-prompt.md`.
Assets are local; the page does not depend on a font or icon CDN. No Notion fonts,
logos, or illustrations are used.

- `kotoba-app-icon.png` is an unchanged copy of the current iOS app icon from
  `AudioTranscriber/AudioTranscriber/Assets.xcassets/AppIcon.appiconset/AppIcon.png`.
  The older website icon remains available at its original path.
- `fonts/inter-*.woff2` are the four Inter 4.1 faces already bundled with the app,
  losslessly repackaged from TTF. See `fonts/INTER-SOURCE.txt` and
  `fonts/Inter-OFL.txt` for provenance and the SIL Open Font License. They stand in
  for notion.com's NotionInter at the same sizes, weights, and tracking.
- `lucide.svg` contains 24 symbols from the app's pinned Lucide 1.48.0 assets.
  Paths and the 24-unit viewBox are preserved, with `currentColor` replacing
  the template color and a 1.5-unit stroke. The saved heart uses the existing
  filled-heart path. See `LUCIDE-LICENSE.txt` for the ISC and applicable MIT notices.
- `mascot/` holds Kotoba's octopus poses from
  `AudioTranscriber/AudioTranscriber/Assets.xcassets/Mascot/`, unchanged except for size:
  `octopus-peek.png` is the original 480 px file; `octopus-cheer.png` was scaled to 360 px and
  `octopus-wave`, `-translate`, `-puzzled`, and `-two-cards` to 192 px with `sips -Z`.

The interactive examples are illustrative landing page content, not app
screenshots or a live translation service. They do not call the API or use
the microphone. Preview saves last only for the current page visit.
