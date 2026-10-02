# Landing page assets

The landing page follows `AudioTranscriber/docs/plans/notion-app-redesign-prompt.md`.
Assets are local; the page does not depend on a font or icon CDN.

- `kotoba-app-icon.png` is an unchanged copy of the current iOS app icon from
  `AudioTranscriber/AudioTranscriber/Assets.xcassets/AppIcon.appiconset/AppIcon.png`.
  The older website icon remains available at its original path.
- `fonts/inter-*.woff2` are the four Inter 4.1 faces already bundled with the app,
  losslessly repackaged from TTF. See `fonts/INTER-SOURCE.txt` and
  `fonts/Inter-OFL.txt` for provenance and the SIL Open Font License.
- `lucide.svg` contains 22 symbols from the app's pinned Lucide 1.48.0 assets.
  Paths and the 24-unit viewBox are preserved, with `currentColor` replacing
  the template color and a 1.5-unit stroke. The saved heart uses the existing
  filled-heart path. See `LUCIDE-LICENSE.txt` for the ISC and applicable MIT notices.

The interactive examples are illustrative landing page content, not app
screenshots or a live translation service. They do not call the API or use
the microphone. Preview saves last only for the current page visit.
