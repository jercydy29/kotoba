# Historical offline dictionary architecture

> Preserved technical history from April 2, 2026, not a current visual blueprint or an executable migration plan. Kotoba already uses its offline dictionary. Current source, the pinned artifact, and [BUILD_SETUP.md](../BUILD_SETUP.md) govern operation. Historical download/commit instructions and dataset counts must not override that build setup. Current appearance is governed by [the Notion-inspired blueprint](../plans/notion-app-redesign-prompt.md).

## Overview

Replace all online dictionary API calls (Jisho, KanjiAPI, Tatoeba) with a bundled SQLite database containing the full JMdict, KANJIDIC2, and Tatoeba datasets. The app becomes fully offline for dictionary functionality.

## Data Sources

| Source | Format | Content | License |
|--------|--------|---------|---------|
| JMdict | XML | ~200k entries: words, readings, definitions, POS, JLPT, common flags | CC BY-SA 4.0 |
| KANJIDIC2 | XML | ~13k kanji: meanings, on/kun readings, stroke count, JLPT, grade | CC BY-SA 4.0 |
| Tatoeba | TSV export | ~200k+ JP-EN sentence pairs | CC BY 2.0 |

## SQLite Schema

```sql
-- Core dictionary
words(id INTEGER PRIMARY KEY, word TEXT, reading TEXT, is_common INTEGER, jlpt_level TEXT)
senses(id INTEGER PRIMARY KEY, word_id INTEGER REFERENCES words(id), parts_of_speech TEXT, definitions TEXT, info TEXT)
other_forms(id INTEGER PRIMARY KEY, word_id INTEGER REFERENCES words(id), word TEXT, reading TEXT)

-- Kanji
kanji(character TEXT PRIMARY KEY, meanings TEXT, kun_readings TEXT, on_readings TEXT, stroke_count INTEGER, jlpt_level TEXT, grade INTEGER)

-- Sentences
sentences(id INTEGER PRIMARY KEY, japanese TEXT, english TEXT)
sentence_words(sentence_id INTEGER REFERENCES sentences(id), word TEXT)

-- FTS5 indexes
words_fts(word, reading, definitions)  -- search by JP or EN
sentences_fts(japanese, english)       -- sentence search
```

## Build Pipeline

A Python script (`scripts/build_dictionary_db.py`) that:

1. Downloads JMdict, KANJIDIC2, and Tatoeba exports from their official sources
2. Parses the XML/TSV files
3. Populates the SQLite tables with FTS5 indexes
4. Links sentences to words by matching JMdict entries against Japanese text
5. Outputs `dictionary.db` into `AudioTranscriber/Resources/`

The resulting `.db` file gets committed to the repo so the app builds without needing Python.

## Swift Data Layer

Replace `JishoService` and `KanjiAndSentenceService` with a single `DictionaryDatabase` actor.

**Dependency:** GRDB.swift via SPM — lightweight SQLite wrapper with FTS5 support.

**API surface:**

```swift
actor DictionaryDatabase {
    static let shared: DictionaryDatabase

    // Replaces JishoService.search()
    func search(_ query: String) -> [JishoWord]

    // Replaces JishoService.lookup()
    func lookup(_ word: String) -> JishoWord?

    // Replaces KanjiService.fetchKanji()
    func kanjiDetails(for word: String) -> [KanjiDetail]

    // Replaces SentenceService.fetchSentences()
    func exampleSentences(for word: String, limit: Int = 5) -> [ExampleSentence]
}
```

Key points:
- Returns the same model types (`JishoWord`, `KanjiDetail`, `ExampleSentence`) so views don't change
- Opens the bundled `.db` as read-only
- Search uses FTS5 `MATCH` queries with ranking
- No caching layer needed — SQLite is the cache

## Files Deleted

- `JishoService.swift` — the actor, API calls, all caching code, and API response models (`JishoResponse`, `JishoMeta`, `JishoEntry`, `JishoJapanese`, `JishoSense`). `SearchHistoryStore` and `SearchHistoryEntry` move into `DictionaryDatabase.swift` alongside the new data layer.
- `KanjiAndSentenceService.swift` — both `KanjiService` and `SentenceService` actors and their API response types.
- All UserDefaults caches: `jishoCacheV1`, `jishoCacheOrderV1`, `jishoSearchCacheV1`, `jishoSearchCacheOrderV1`, `kanjiCacheV1`, `kanjiCacheOrderV1`, `sentenceCacheV1`, `sentenceCacheOrderV1`.

## Files Unchanged

- `ConjugationEngine.swift` — already offline
- `FavoritesStore.swift` — local persistence
- `SearchHistoryStore` — local persistence (relocated if needed)

## View Changes

Minimal — views swap which service they call.

**DictionaryView.swift:**
- `performSearch()` calls `DictionaryDatabase.shared.search()` instead of `JishoService.shared.search()`
- Remove `Result` unwrapping — direct `[JishoWord]` return (empty = no results)

**WordDetailView.swift:**
- `fetchWord()` → `DictionaryDatabase.shared.lookup()`
- `loadKanji()` → `DictionaryDatabase.shared.kanjiDetails(for:)`
- `loadSentences()` → `DictionaryDatabase.shared.exampleSentences(for:)`
- Keep `async` pattern even though SQLite is fast, to preserve UI structure

**ContentView.swift:**
- No changes — vocabulary tap-to-detail goes through `WordDetailView`

**Error handling:**
- Remove network-related error states
- `JishoError` simplifies to `.emptyQuery` and `.notFound`

## Files Created

- `scripts/build_dictionary_db.py` — build script
- `AudioTranscriber/Resources/dictionary.db` — bundled database
- `AudioTranscriber/DictionaryDatabase.swift` — new data layer
