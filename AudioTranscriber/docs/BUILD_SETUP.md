# Reproducing the iOS build

From `AudioTranscriber/`, install the locked Pods and prepare the pinned dictionary:

```sh
pod install --deployment --no-repo-update
python3 scripts/prepare_dictionary.py --source /path/to/release/dictionary.db
xcodebuild build-for-testing -workspace AudioTranscriber.xcworkspace \
  -scheme AudioTranscriber -destination 'generic/platform=iOS Simulator' \
  CODE_SIGNING_ALLOWED=NO
```

The Podfile raises obsolete dependency targets to the app's minimum iOS 16. The committed lockfile pins dependency versions. Xcode 27 currently links its XCTest framework built for iOS 17, producing a test-bundle linker warning; the app minimum remains iOS 16.

`dictionary-release.json` pins the exact 300,204,032-byte dictionary used by this project. `prepare_dictionary.py` verifies its size and SHA-256 before installing it atomically. Without `--source`, it verifies the local copy. A missing or mismatched artifact is an error; it does not download mutable datasets or silently build a different dictionary.

That artifact is the previous 290,279,424-byte release (SHA-256 `a53f8726…f104`) plus one-character kanji example links from `scripts/add_single_kanji_links.py`: 250,919 `sentence_words` rows that link words such as 猫 and 本 to the sentences whose stored furigana tokens contain them. The earlier release linked only words of two or more characters, so those words had no examples. To reproduce it, run the script once on a copy of the previous release; it needs no downloads.

The 290,279,424-byte release is the 267,022,336-byte release (SHA-256 `ae7c4c04…d97a`) plus English-search ranking data from `scripts/add_search_ranking_data.py`: a `words.priority` column from JMdict frequency tags and a `glosses` meaning index. To reproduce it, run the script once on a copy of the 267,022,336-byte release with `JMdict_e.gz` in `scripts/.cache/`. Without that data the app still works, but English results fall back to the flat "common" bonus and full-text candidates.

The large dictionary remains outside Git. A clean checkout needs this release artifact. No distribution location has been published: the monorepo does not yet have a publishing remote. Retain the current verified database until a release/object-storage destination is chosen. The data-generation script remains a maintenance tool, not a reproducible bootstrap source: its upstream word and sentence datasets are mutable.

On this host, generic simulator compilation is available but no simulator device is installed. Compilation does not execute XCTest. Run the test bundle on an installed simulator before release, and validate App Attest on a supported physical device using the backend's matching environment.
