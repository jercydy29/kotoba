# Dictionary Data Sources Reference

## Purpose

Keep a reusable reference list of external dictionary datasets and related projects that are relevant to our offline Japanese dictionary work.

This note was created after reviewing Shirabe Jisho's credits screenshots on 2026-04-11 and cross-checking the cited projects with their official pages.

## Reference App

- Shirabe Jisho App Store listing: https://apps.apple.com/il/app/shirabe-jisho/id1005203380

Observed from the screenshots:
- Shirabe cites multiple external dictionary and language-data projects in its credits.
- Shirabe also displays furigana above example sentences, which strongly suggests it has either sentence-level reading data or a preprocessing pipeline that generates ruby text.

## Source List

| Source | Official Link | Likely Use | Notes |
| --- | --- | --- | --- |
| EDRDG / JMdict / EDICT | https://www.edrdg.org/ | Core Japanese-English dictionary entries | Main lexicon source for headwords, readings, senses, POS, and related lexical metadata. |
| JMdict/EDICT project page | https://www.edrdg.org/wiki/JMdict-EDICT_Dictionary_Project.html | Download/docs for JMdict variants | Includes notes about `JMdict_e`, `JMdict_b`, and example-enhanced exports. |
| ENAMDICT / JMnedict | https://www.edrdg.org/enamdict/enamdict_doc.html | Proper names, places, organizations | Relevant if we want the larger names/place-name coverage Shirabe advertises. |
| KANJIDIC / KANJIDIC2 | https://www.edrdg.org/wiki/KANJIDIC_Project.html | Kanji meanings, readings, grades, stroke count | Strong candidate for richer kanji detail beyond our current subset. |
| KRADFILE / RADKFILE | https://www.edrdg.org/wiki/Main_Page.html | Radical/component lookup | Useful if we want better radical/component-based kanji search. |
| KanjiVG | https://kanjivg.tagaini.net/index.html | Stroke order diagrams and kanji vector data | Good source for stroke order display and kanji writing visuals. |
| KanjiVG GitHub | https://github.com/KanjiVG/kanjivg | Source repo and licensing | Useful when integrating or updating KanjiVG data directly. |
| Tanos JLPT resources | https://www.tanos.co.uk/jlpt/ | JLPT vocabulary/kanji metadata | Useful for JLPT labels and learner-focused filtering. |
| Tatoeba downloads | https://tatoeba.org/eng/downloads | Example sentences and translations | Current sentence source category; official exports do not themselves provide furigana markup. |
| Kanjium | https://github.com/mifunetoshiro/kanjium | Pitch accent and other Japanese lexical enrichments | Relevant if we later add pitch accent or richer phonetic metadata. |

## Why This Matters For Our App

### What we already have

Our current offline dictionary stack is built around:
- JMdict-style word/sense data
- kanji metadata
- Tatoeba-like example sentences

Related local files:
- `AudioTranscriber/DictionaryDatabase.swift`
- `AudioTranscriber/Resources/dictionary.db`

### What we do not currently have

For example sentences, our local schema currently stores only:
- Japanese sentence text
- English translation

It does not store:
- per-token readings
- ruby/furigana markup
- sentence tokenization aligned to readings

That is why we cannot currently render proper furigana above kanji in examples from local data alone.

## Furigana Note

Shirabe's example-screen screenshot shows furigana above sentence text. That implies a stronger sentence-reading layer than our current schema.

To reach similar functionality, we will need one of these:

1. A dataset that already includes sentence-level readings or ruby markup.
2. An offline preprocessing pipeline that tokenizes Japanese sentences and generates readings before bundling the database.
3. A network-backed reading service with local caching.

For our product, option 2 is the best fit:
- offline
- deterministic
- fast at runtime
- compatible with our bundled `dictionary.db` architecture

## Practical Next-Step Candidates

If we want to close the gap with Shirabe in future work, these are the most relevant follow-up directions:

1. Add JMnedict/ENAMDICT if we want broader names coverage.
2. Add KRADFILE/RADKFILE if we want stronger radical search.
3. Add KanjiVG if we want stroke-order visuals.
4. Add a sentence-reading generation pipeline if we want furigana in examples.
5. Add Kanjium if we want pitch accent or richer phonetic metadata.

## Current Limitation To Remember

Our example sentence schema today:
- `sentences(id, japanese, english)`
- `sentence_words(sentence_id, word)`

That schema is enough for example lookup, but not enough for sentence furigana rendering.
