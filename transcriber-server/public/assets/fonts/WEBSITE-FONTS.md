# Website typography

Added October 4, 2026 for the user's requested editorial landing page. These fonts
apply to the website; the iOS app and the website's product samples continue to use
Inter.

| File | Family | Role |
| --- | --- | --- |
| `newsreader-normal.woff2` | Newsreader, regular | Headings and wordmark |
| `newsreader-italic.woff2` | Newsreader, italic | Display emphasis |
| `ibm-plex-sans-latin.woff2` | IBM Plex Sans, weights 400–500 | Body copy, navigation, controls |

Acquired from the official [Google Fonts CSS API](https://fonts.googleapis.com/css2?family=IBM+Plex+Sans:wght@400;500&family=Newsreader:ital,opsz,wght@0,6..72,400;1,6..72,400&display=swap).
The WOFF2 files are the Latin subsets returned by fonts.gstatic.com, copied without
conversion or modification. IBM Plex Sans 400 and 500 resolve to the same variable
font; one shared local file avoids downloading it twice. Japanese uses the platform
font cascade. Font files are served locally with `font-display: swap`; the page does
not contact Google Fonts at runtime.

Licenses copied from the official Google Fonts repository:

- [Newsreader OFL](https://github.com/google/fonts/blob/main/ofl/newsreader/OFL.txt),
  included as `Newsreader-OFL.txt`.
- [IBM Plex Sans OFL](https://github.com/google/fonts/blob/main/ofl/ibmplexsans/OFL.txt),
  included as `IBM-Plex-Sans-OFL.txt`.

Both use the SIL Open Font License 1.1. The existing Inter source record and license
remain in `INTER-SOURCE.txt` and `Inter-OFL.txt`.
