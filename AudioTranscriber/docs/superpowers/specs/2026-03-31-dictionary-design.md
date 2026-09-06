# Dictionary Feature

## Overview
A full-screen dictionary view that slides in from the right edge, powered by the Jisho API. Users can search any word and see multiple matches with full definitions, readings, JLPT levels, and related words.

## Navigation
- **Trigger**: Swipe left from the right edge of the main screen
- **Dismiss**: Swipe right to slide back to main screen
- **Presentation**: Full-screen slide-over (custom transition, not a sheet)

## JishoService Changes
- Add a new method `search(_ query: String) -> Result<[JishoWord], JishoError>` that returns all matches from the API (not just the first)
- Keep existing `lookup()` method unchanged for vocabulary tap feature

## DictionaryView Layout
- **Search bar**: TextField at top with cardMaterial background, 16pt corner radius, magnifying glass icon. Searches on submit (return key).
- **Results list**: ScrollView of cards, one per JishoEntry
- **Empty state**: Hidden until first search (no placeholder card). While searching, show a ProgressView.

## Result Card Design
Each card uses cardMaterial background with 16pt corner radius, matching translation cards:
- **Header row**: Word in bold (FiraCode, 18pt) + reading in secondary text. Trailing: JLPT badge (if available) and "Common" capsule badge (vermillion) if isCommon.
- **Definitions**: Grouped by part of speech. Part of speech as small uppercase label, definitions as numbered list below.
- **Related words**: If present, shown as small tappable pills at the bottom (tapping searches that word).

## Files
- `DictionaryView.swift` — new file, the full dictionary UI
- `JishoService.swift` — add `search()` method returning multiple results
- `ContentView.swift` — add swipe gesture and slide-over presentation
