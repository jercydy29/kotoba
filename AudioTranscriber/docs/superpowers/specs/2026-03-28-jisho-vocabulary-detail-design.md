# Jisho Vocabulary Detail Popup

## Summary

Integrate the Jisho dictionary API so tapping a vocabulary word opens a rich detail popup with definitions, JLPT level, related words, and a link to Jisho.

## Data Flow

1. User taps a vocabulary word in the translation output
2. Check on-device LRU cache (keyed by word string, max 200 entries)
3. If cached, show popup immediately; otherwise call Jisho API
4. API: `GET https://jisho.org/api/v1/search/words?keyword={word}`
5. Parse response, cache on-device, display in sheet
6. Cancel any in-flight request if the user taps a different word

## View States

- **Loading** — spinner while fetching from Jisho
- **Not Found** — Jisho returned `200` with empty `data` array; show "Word not found in Jisho" message
- **Error** — network/decode failure; show error message with retry button
- **Loaded** — full detail content

## Popup Layout

### Header
- Word (large bold) + reading (lighter, beside it)
- Tag row: JLPT badge, part of speech badge, "Common" badge if applicable
- Heart button to favorite (reuses existing FavoritesStore)

### Definitions
- Numbered list of English meanings
- Each with its specific part of speech if it differs per sense

### Related Words
- Up to 3-4 related words from Jisho "see_also" data (per-sense, deduplicated)
- Tappable chips that reload the sheet with that word's details

### Footer
- "Open in Jisho" button → `https://jisho.org/word/{slug}` (uses slug from API response, URL-encoded)

### Future Enhancements (out of scope for now)
- Kanji Breakdown (per-kanji meaning, stroke count) — requires a separate kanji data source
- Example Sentences — requires Tatoeba API or HTML scraping

## API Response Shape (relevant fields)

```json
{
  "meta": { "status": 200 },
  "data": [{
    "slug": "食べる",
    "is_common": true,
    "tags": ["wanikani5"],
    "jlpt": ["jlpt-n5"],
    "japanese": [
      { "word": "食べる", "reading": "たべる" },
      { "word": null, "reading": "たべる" }
    ],
    "senses": [{
      "english_definitions": ["to eat"],
      "parts_of_speech": ["Ichidan verb", "Transitive verb"],
      "see_also": ["食う"],
      "info": [],
      "restrictions": [],
      "links": [],
      "antonyms": [],
      "source": []
    }]
  }]
}
```

Notes:
- `japanese[0]` is used for the header; `word` may be null for kana-only words
- `see_also` is per-sense; collect and deduplicate across all senses
- `meta.status` used for error detection

## New Files

### JishoService.swift
- `JishoWord` model: slug, word (optional), reading, isCommon, jlptLevel, senses (definitions + parts of speech + see_also)
- `JishoService` actor: async fetch, JSON decoding, LRU cache (max 200 entries, stored in UserDefaults as encoded JSON)
- Handles kana-only words (null `word` field)

### WordDetailView.swift
- SwiftUI sheet with `.presentationDetents([.medium, .large])`
- Four states: loading, not-found, error (with retry), loaded
- Sections: header, definitions, related words, footer
- Related word chips reload the view with a new word
- Heart button reuses FavoritesStore logic; uses first Jisho definition as meaning

## Modified Files

### ContentView.swift
- Add `@State` for selected word and sheet presentation
- Add tap gesture on vocabulary rows using `contentShape(Rectangle())` — excludes heart button via `.highPriorityGesture` or button style
- Present `WordDetailView` as a sheet

## No Backend Changes

Direct device-to-Jisho calls. No auth required. On-device caching for repeat lookups.
