# Jisho Vocabulary Detail Popup

## Summary

Integrate the Jisho dictionary API so tapping a vocabulary word opens a rich detail popup with definitions, JLPT level, kanji breakdown, example sentences, and related words.

## Data Flow

1. User taps a vocabulary word in the translation output
2. Check on-device cache (UserDefaults, keyed by word string)
3. If cached, show popup immediately; otherwise call Jisho API
4. API: `GET https://jisho.org/api/v1/search/words?keyword={word}`
5. Parse response, cache on-device, display in sheet

## Popup Layout

### Header
- Word (large bold) + reading (lighter, beside it)
- Tag row: JLPT badge, part of speech badge, "Common" badge if applicable
- Heart button to favorite (reuses existing FavoritesStore)

### Definitions
- Numbered list of English meanings
- Each with its specific part of speech if it differs per sense

### Kanji Breakdown
- Each kanji character with: meaning, stroke count, JLPT level
- Okurigana labeled separately
- Data from Jisho response's japanese[0].word characters

### Example Sentence
- One example sentence if available (Japanese + English)

### Related Words
- Up to 3-4 related words from Jisho "see also" data
- Tappable chips that reload the sheet with that word's details

### Footer
- "Open in Jisho" button → `https://jisho.org/word/{word}`

## API Response Shape (relevant fields)

```json
{
  "data": [{
    "slug": "食べる",
    "is_common": true,
    "tags": ["wanikani5"],
    "jlpt": ["jlpt-n5"],
    "japanese": [{ "word": "食べる", "reading": "たべる" }],
    "senses": [{
      "english_definitions": ["to eat"],
      "parts_of_speech": ["Ichidan verb", "Transitive verb"],
      "see_also": ["食う"],
      "info": [],
      "restrictions": []
    }]
  }]
}
```

## New Files

### JishoService.swift
- `JishoWord` model: word, reading, isCommon, jlptLevel, senses (definitions + parts of speech + see_also), kanji details
- `JishoService` actor: async fetch, JSON decoding, UserDefaults cache
- Cache keyed by word string, stored as encoded JSON

### WordDetailView.swift
- SwiftUI sheet with `.presentationDetents([.medium, .large])`
- Loading state with spinner while fetching
- Error state with retry button
- Sections: header, definitions, kanji breakdown, example, related words, footer
- Related word chips reload the view with a new word

## Modified Files

### ContentView.swift
- Add `@State` for selected word and sheet presentation
- Add tap gesture on vocabulary rows (the word/reading/meaning area, not the heart button)
- Present `WordDetailView` as a sheet

## No Backend Changes

Direct device-to-Jisho calls. No auth required. On-device caching for repeat lookups.
