#!/usr/bin/env python3
"""
Build an offline Japanese dictionary SQLite database from:
  - JMdict (words + senses)
  - KANJIDIC2 (kanji)
  - Tatoeba (example sentences)

Outputs: AudioTranscriber/Resources/dictionary.db
"""

import gzip
import io
import json
import os
import re
import sqlite3
import sys
import tarfile
import time
import unicodedata
import urllib.request
import xml.etree.ElementTree as ET
import zipfile
from typing import Optional

# ---------------------------------------------------------------------------
# Paths
# ---------------------------------------------------------------------------
SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
PROJECT_DIR = os.path.dirname(SCRIPT_DIR)
CACHE_DIR = os.path.join(SCRIPT_DIR, ".cache")
OUTPUT_DIR = os.path.join(PROJECT_DIR, "AudioTranscriber", "Resources")
DB_PATH = os.path.join(OUTPUT_DIR, "dictionary.db")

# ---------------------------------------------------------------------------
# Data source URLs
# ---------------------------------------------------------------------------
JMDICT_URL = "http://ftp.edrdg.org/pub/Nihongo/JMdict_e.gz"
KANJIDIC2_URL = "http://www.edrdg.org/kanjidic/kanjidic2.xml.gz"
KANJIVG_URL = "https://github.com/KanjiVG/kanjivg/releases/download/r20250816/kanjivg-20250816-main.zip"
TATOEBA_SENTENCES_URL = "https://downloads.tatoeba.org/exports/sentences.tar.bz2"
TATOEBA_LINKS_URL = "https://downloads.tatoeba.org/exports/links.tar.bz2"

# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------

def download(url: str, dest: str) -> None:
    """Download *url* to *dest*, skipping if file already exists."""
    if os.path.exists(dest):
        print(f"  [cached] {os.path.basename(dest)}")
        return
    print(f"  Downloading {url} ...")
    urllib.request.urlretrieve(url, dest)
    size_mb = os.path.getsize(dest) / (1024 * 1024)
    print(f"  Saved {os.path.basename(dest)} ({size_mb:.1f} MB)")


def strip_doctype(xml_bytes: bytes, resolve_entities: bool = False) -> bytes:
    """Remove the DOCTYPE declaration (with internal entity defs) so that
    ElementTree can parse the XML without choking on unresolved entities.

    If *resolve_entities* is True, entity references like ``&foo;`` are
    replaced with their defined values before the DOCTYPE is removed.
    """
    text = xml_bytes.decode("utf-8")

    if resolve_entities:
        # Extract entity definitions: <!ENTITY name "value">
        # Entity names can contain hyphens, dots, underscores, etc.
        entity_map: dict[str, str] = {}
        for m in re.finditer(r'<!ENTITY\s+([\w.-]+)\s+"([^"]*)"\s*>', text):
            entity_map[m.group(1)] = m.group(2)
        # Replace &name; with value in the document body
        if entity_map:
            def _replace(m: re.Match) -> str:
                name = m.group(1)
                return entity_map.get(name, m.group(0))
            text = re.sub(r"&([\w.-]+);", _replace, text)

    text = re.sub(r"<!DOCTYPE[^>]*\[.*?\]>", "", text, flags=re.DOTALL)
    text = re.sub(r"<!DOCTYPE[^>]*>", "", text)
    return text.encode("utf-8")


# ---------------------------------------------------------------------------
# Schema
# ---------------------------------------------------------------------------

SCHEMA_SQL = """
CREATE TABLE IF NOT EXISTS words (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    word TEXT,
    reading TEXT,
    is_common INTEGER DEFAULT 0,
    jlpt_level TEXT
);

CREATE TABLE IF NOT EXISTS senses (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    word_id INTEGER REFERENCES words(id),
    parts_of_speech TEXT,
    definitions TEXT,
    info TEXT
);

CREATE TABLE IF NOT EXISTS other_forms (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    word_id INTEGER REFERENCES words(id),
    word TEXT,
    reading TEXT DEFAULT ''
);

CREATE TABLE IF NOT EXISTS related_words (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    word_id INTEGER REFERENCES words(id),
    related TEXT
);

CREATE TABLE IF NOT EXISTS kanji (
    character TEXT PRIMARY KEY,
    meanings TEXT,
    kun_readings TEXT,
    on_readings TEXT,
    nanori_readings TEXT,
    stroke_count INTEGER,
    jlpt_level TEXT,
    grade INTEGER,
    frequency INTEGER,
    radical_number INTEGER
);

CREATE TABLE IF NOT EXISTS kanji_svg (
    character TEXT PRIMARY KEY,
    svg TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS sentences (
    id INTEGER PRIMARY KEY,
    japanese TEXT,
    english TEXT,
    furigana TEXT
);

CREATE TABLE IF NOT EXISTS sentence_words (
    sentence_id INTEGER REFERENCES sentences(id),
    word TEXT
);

CREATE VIRTUAL TABLE IF NOT EXISTS words_fts USING fts5(
    word, reading, definitions, content='', contentless_delete=1
);
"""


def create_db() -> sqlite3.Connection:
    """Create (or recreate) the database and return a connection."""
    os.makedirs(OUTPUT_DIR, exist_ok=True)
    if os.path.exists(DB_PATH):
        os.remove(DB_PATH)
    conn = sqlite3.connect(DB_PATH)
    conn.execute("PRAGMA journal_mode=WAL")
    conn.execute("PRAGMA synchronous=OFF")
    conn.executescript(SCHEMA_SQL)
    return conn


# ---------------------------------------------------------------------------
# JMdict parser
# ---------------------------------------------------------------------------

COMMON_TAGS = {"ichi1", "ichi2", "news1", "news2", "spec1", "spec2"}


def _is_common(pri_elements: list[ET.Element]) -> bool:
    for el in pri_elements:
        text = (el.text or "").strip()
        for tag in COMMON_TAGS:
            if tag.startswith(("ichi", "news", "spec")) and text.startswith(tag[:4]):
                return True
    return False


def parse_jmdict(conn: sqlite3.Connection) -> int:
    """Parse JMdict and populate words, senses, other_forms, related_words."""
    print("\n--- Parsing JMdict ---")
    gz_path = os.path.join(CACHE_DIR, "JMdict_e.gz")
    download(JMDICT_URL, gz_path)

    with gzip.open(gz_path, "rb") as f:
        raw = f.read()
    xml_bytes = strip_doctype(raw, resolve_entities=True)

    print("  Parsing XML ...")
    root = ET.fromstring(xml_bytes)

    word_rows = []
    sense_rows = []
    other_form_rows = []
    related_rows = []
    fts_rows = []

    word_id = 0
    for entry in root.iter("entry"):
        # --- kanji elements ---
        k_eles = entry.findall("k_ele")
        r_eles = entry.findall("r_ele")

        if k_eles:
            primary_word = (k_eles[0].findtext("keb") or "").strip()
        else:
            primary_word = (r_eles[0].findtext("reb") or "").strip() if r_eles else ""

        primary_reading = (r_eles[0].findtext("reb") or "").strip() if r_eles else ""

        if not primary_word:
            continue

        # is_common
        pri_elems = []
        for ke in k_eles:
            pri_elems.extend(ke.findall("ke_pri"))
        for re_ in r_eles:
            pri_elems.extend(re_.findall("re_pri"))
        common = 1 if _is_common(pri_elems) else 0

        word_id += 1

        word_rows.append((word_id, primary_word, primary_reading, common, None))

        # --- senses ---
        all_defs = []
        collected_xrefs: list[str] = []

        for sense in entry.findall("sense"):
            pos_parts = []
            for pos in sense.findall("pos"):
                if pos.text:
                    pos_parts.append(pos.text.strip())
            pos_str = "|".join(pos_parts)

            # Skip Wikipedia senses
            if "Wikipedia" in pos_str:
                continue

            glosses = []
            for gloss in sense.findall("gloss"):
                lang = gloss.get("{http://www.w3.org/XML/1998/namespace}lang", "eng")
                if lang == "eng" and gloss.text:
                    glosses.append(gloss.text.strip())

            if not glosses:
                continue

            defs_str = "|".join(glosses)
            all_defs.append(defs_str)

            info_parts = []
            for misc in sense.findall("misc"):
                if misc.text:
                    info_parts.append(misc.text.strip())
            for s_inf in sense.findall("s_inf"):
                if s_inf.text:
                    info_parts.append(s_inf.text.strip())
            info_str = "|".join(info_parts) if info_parts else None

            sense_rows.append((word_id, pos_str, defs_str, info_str))

            # xrefs (related words)
            for xref in sense.findall("xref"):
                if xref.text and len(collected_xrefs) < 4:
                    # Split on ・, take first part
                    parts = xref.text.strip().split("・")
                    collected_xrefs.append(parts[0])

        if collected_xrefs:
            related_str = "|".join(collected_xrefs[:4])
            related_rows.append((word_id, related_str))

        # FTS: combine all definitions
        combined_defs = "|".join(all_defs)
        fts_rows.append((word_id, primary_word, primary_reading, combined_defs))

        # --- other forms (additional k_ele beyond the first) ---
        for k_ele in k_eles[1:]:
            form_word = (k_ele.findtext("keb") or "").strip()
            if form_word:
                # Try to find a matching reading
                form_reading = ""
                for re_ in r_eles:
                    # Check if this reading applies to this kanji
                    restr = [r.text for r in re_.findall("re_restr")]
                    if not restr or form_word in restr:
                        form_reading = (re_.findtext("reb") or "").strip()
                        break
                other_form_rows.append((word_id, form_word, form_reading))

    # Bulk insert
    print(f"  Inserting {len(word_rows)} words ...")
    conn.executemany("INSERT INTO words (id, word, reading, is_common, jlpt_level) VALUES (?, ?, ?, ?, ?)", word_rows)
    conn.executemany("INSERT INTO senses (word_id, parts_of_speech, definitions, info) VALUES (?, ?, ?, ?)", sense_rows)
    conn.executemany("INSERT INTO other_forms (word_id, word, reading) VALUES (?, ?, ?)", other_form_rows)
    conn.executemany("INSERT INTO related_words (word_id, related) VALUES (?, ?)", related_rows)
    conn.executemany("INSERT INTO words_fts (rowid, word, reading, definitions) VALUES (?, ?, ?, ?)", fts_rows)
    conn.commit()

    print(f"  Words: {len(word_rows)}, Senses: {len(sense_rows)}, Other forms: {len(other_form_rows)}, Related: {len(related_rows)}")
    return len(word_rows)


# ---------------------------------------------------------------------------
# KANJIDIC2 parser
# ---------------------------------------------------------------------------

def parse_kanjidic2(conn: sqlite3.Connection) -> int:
    """Parse KANJIDIC2 and populate kanji table."""
    print("\n--- Parsing KANJIDIC2 ---")
    gz_path = os.path.join(CACHE_DIR, "kanjidic2.xml.gz")
    download(KANJIDIC2_URL, gz_path)

    with gzip.open(gz_path, "rb") as f:
        raw = f.read()
    xml_bytes = strip_doctype(raw)

    print("  Parsing XML ...")
    root = ET.fromstring(xml_bytes)

    rows = []
    for char_el in root.iter("character"):
        literal = (char_el.findtext("literal") or "").strip()
        if not literal:
            continue

        # Meanings (English only = no m_lang attribute)
        meanings = []
        for rmg in char_el.iter("rmgroup"):
            for m in rmg.findall("meaning"):
                if m.get("m_lang") is None and m.text:
                    meanings.append(m.text.strip())

        # Readings
        kun_readings = []
        on_readings = []
        for rmg in char_el.iter("rmgroup"):
            for r in rmg.findall("reading"):
                rtype = r.get("r_type", "")
                if rtype == "ja_kun" and r.text:
                    kun_readings.append(r.text.strip())
                elif rtype == "ja_on" and r.text:
                    on_readings.append(r.text.strip())

        nanori_readings = [
            (nanori_el.text or "").strip()
            for nanori_el in char_el.findall("nanori")
            if (nanori_el.text or "").strip()
        ]

        # Stroke count
        stroke_count = None
        sc_el = char_el.find(".//stroke_count")
        if sc_el is not None and sc_el.text:
            try:
                stroke_count = int(sc_el.text.strip())
            except ValueError:
                pass

        # JLPT level
        jlpt_level = None
        jlpt_el = char_el.find(".//jlpt")
        if jlpt_el is not None and jlpt_el.text:
            jlpt_level = f"N{jlpt_el.text.strip()}"

        # Grade
        grade = None
        grade_el = char_el.find(".//grade")
        if grade_el is not None and grade_el.text:
            try:
                grade = int(grade_el.text.strip())
            except ValueError:
                pass

        # Frequency rank
        frequency = None
        freq_el = char_el.find(".//freq")
        if freq_el is not None and freq_el.text:
            try:
                frequency = int(freq_el.text.strip())
            except ValueError:
                pass

        # Kangxi radical number
        radical_number = None
        for rad_el in char_el.findall(".//rad_value"):
            if rad_el.get("rad_type") == "classical" and rad_el.text:
                try:
                    radical_number = int(rad_el.text.strip())
                    break
                except ValueError:
                    continue

        rows.append((
            literal,
            "|".join(meanings) if meanings else None,
            "|".join(kun_readings) if kun_readings else None,
            "|".join(on_readings) if on_readings else None,
            "|".join(nanori_readings) if nanori_readings else None,
            stroke_count,
            jlpt_level,
            grade,
            frequency,
            radical_number,
        ))

    print(f"  Inserting {len(rows)} kanji ...")
    conn.executemany(
        """
        INSERT OR IGNORE INTO kanji (
            character, meanings, kun_readings, on_readings, nanori_readings,
            stroke_count, jlpt_level, grade, frequency, radical_number
        ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
        """,
        rows,
    )
    conn.commit()
    return len(rows)


def normalize_kanjivg_svg(svg_text: str) -> Optional[str]:
    """Keep only the <svg>...</svg> payload for runtime embedding."""
    match = re.search(r"(<svg\b.*?</svg>)", svg_text, flags=re.DOTALL)
    if not match:
        return None

    svg = match.group(1).strip()
    svg = re.sub(r">\s+<", "><", svg)
    return svg


def parse_kanjivg(conn: sqlite3.Connection) -> int:
    """Parse KanjiVG zip and populate kanji_svg table."""
    print("\n--- Parsing KanjiVG ---")
    zip_path = os.path.join(CACHE_DIR, "kanjivg-20250816-main.zip")
    download(KANJIVG_URL, zip_path)

    rows = []
    with zipfile.ZipFile(zip_path) as archive:
        for info in archive.infolist():
            if not info.filename.startswith("kanji/") or not info.filename.endswith(".svg"):
                continue

            hex_code = os.path.splitext(os.path.basename(info.filename))[0]
            try:
                character = chr(int(hex_code, 16))
            except ValueError:
                continue

            svg_text = archive.read(info.filename).decode("utf-8")
            normalized_svg = normalize_kanjivg_svg(svg_text)
            if not normalized_svg:
                continue

            rows.append((character, normalized_svg))

    print(f"  Inserting {len(rows)} KanjiVG diagrams ...")
    conn.executemany(
        "INSERT OR REPLACE INTO kanji_svg (character, svg) VALUES (?, ?)",
        rows,
    )
    conn.commit()
    return len(rows)


# ---------------------------------------------------------------------------
# Tatoeba parser
# ---------------------------------------------------------------------------

def parse_tatoeba(conn: sqlite3.Connection) -> int:
    """Parse Tatoeba sentences + links, populate sentences table."""
    print("\n--- Parsing Tatoeba ---")
    sent_path = os.path.join(CACHE_DIR, "sentences.tar.bz2")
    links_path = os.path.join(CACHE_DIR, "links.tar.bz2")
    download(TATOEBA_SENTENCES_URL, sent_path)
    download(TATOEBA_LINKS_URL, links_path)

    # --- Parse sentences ---
    print("  Reading sentences ...")
    jpn_sentences: dict[int, str] = {}
    eng_sentences: dict[int, str] = {}

    with tarfile.open(sent_path, "r:bz2") as tar:
        for member in tar.getmembers():
            if member.name.endswith(".csv") or member.name == "sentences.csv":
                f = tar.extractfile(member)
                if f is None:
                    continue
                for line in io.TextIOWrapper(f, encoding="utf-8"):
                    parts = line.rstrip("\n").split("\t")
                    if len(parts) < 3:
                        continue
                    try:
                        sid = int(parts[0])
                    except ValueError:
                        continue
                    lang = parts[1]
                    text = parts[2]
                    if lang == "jpn":
                        jpn_sentences[sid] = text
                    elif lang == "eng":
                        eng_sentences[sid] = text

    print(f"  Japanese sentences: {len(jpn_sentences)}, English sentences: {len(eng_sentences)}")

    # --- Parse links ---
    print("  Reading links ...")
    # Map jpn_id -> eng_id (keep first match to deduplicate by JP id)
    jpn_to_eng: dict[int, int] = {}

    with tarfile.open(links_path, "r:bz2") as tar:
        for member in tar.getmembers():
            if member.name.endswith(".csv") or member.name == "links.csv":
                f = tar.extractfile(member)
                if f is None:
                    continue
                for line in io.TextIOWrapper(f, encoding="utf-8"):
                    parts = line.rstrip("\n").split("\t")
                    if len(parts) < 2:
                        continue
                    try:
                        src_id = int(parts[0])
                        tgt_id = int(parts[1])
                    except ValueError:
                        continue
                    # Only if source is jpn and target is eng
                    if src_id in jpn_sentences and tgt_id in eng_sentences:
                        if src_id not in jpn_to_eng:
                            jpn_to_eng[src_id] = tgt_id

    print(f"  JP-EN pairs: {len(jpn_to_eng)}")

    # --- Insert sentences ---
    rows = []
    for jpn_id, eng_id in jpn_to_eng.items():
        rows.append((jpn_id, jpn_sentences[jpn_id], eng_sentences[eng_id]))

    print(f"  Inserting {len(rows)} sentence pairs ...")
    conn.executemany("INSERT OR IGNORE INTO sentences (id, japanese, english) VALUES (?, ?, ?)", rows)
    conn.commit()
    return len(rows)


# ---------------------------------------------------------------------------
# Furigana annotation (proper morphological analysis, done once at build time)
# ---------------------------------------------------------------------------

# CJK ideograph ranges (kanji). Used to decide which tokens get a reading.
_KANJI_RE = re.compile(r"[一-鿿㐀-䶿豈-﫿]")


def _katakana_to_hiragana(text: str) -> str:
    """Convert a katakana reading (as UniDic emits) to hiragana for furigana display."""
    out = []
    for ch in text:
        code = ord(ch)
        # Katakana block 0x30A1..0x30F6 maps to hiragana by subtracting 0x60.
        if 0x30A1 <= code <= 0x30F6:
            out.append(chr(code - 0x60))
        else:
            out.append(ch)
    return "".join(out)


def annotate_furigana(conn: sqlite3.Connection) -> int:
    """Tokenize each sentence with MeCab/UniDic (via fugashi) and store per-token
    readings in `sentences.furigana` as JSON: [{"s": surface, "r": hiragana|null}].
    A reading is recorded only for tokens that contain kanji; pure kana/punctuation
    get a null reading. The app peels okurigana off each kanji at load time."""
    print("\n--- Annotating furigana (fugashi/UniDic) ---")
    try:
        from fugashi import Tagger  # type: ignore
    except ImportError:
        print("  fugashi not installed — skipping furigana. Run: pip install fugashi unidic-lite")
        return 0

    tagger = Tagger()
    sentences = conn.execute("SELECT id, japanese FROM sentences").fetchall()
    print(f"  Sentences to annotate: {len(sentences)}")

    batch: list[tuple[str, int]] = []
    count = 0
    for sid, jpn in sentences:
        if not jpn:
            continue

        tokens = []
        for morpheme in tagger(jpn):
            surface = morpheme.surface
            if not surface:
                continue
            reading = None
            if _KANJI_RE.search(surface):
                kana = getattr(morpheme.feature, "kana", None)
                if kana and kana != "*":
                    reading = _katakana_to_hiragana(kana)
            tokens.append({"s": surface, "r": reading})

        batch.append((json.dumps(tokens, ensure_ascii=False), sid))
        count += 1

        if len(batch) >= 20000:
            conn.executemany("UPDATE sentences SET furigana = ? WHERE id = ?", batch)
            batch.clear()
        if count % 50000 == 0:
            print(f"  Annotated {count}/{len(sentences)} sentences")

    if batch:
        conn.executemany("UPDATE sentences SET furigana = ? WHERE id = ?", batch)
    conn.commit()
    print(f"  Furigana annotated: {count} sentences")
    return count


# ---------------------------------------------------------------------------
# Sentence-word linking
# ---------------------------------------------------------------------------

def link_sentence_words(conn: sqlite3.Connection) -> int:
    """For each sentence, find dictionary words that appear as substrings."""
    print("\n--- Linking sentences to words ---")

    # Build a set of dictionary words (length >= 2) for O(1) lookup
    word_set = set(row[0] for row in conn.execute(
        "SELECT DISTINCT word FROM words WHERE LENGTH(word) >= 2"
    ))
    print(f"  Dictionary words to match: {len(word_set)}")

    sentences = conn.execute("SELECT id, japanese FROM sentences").fetchall()
    print(f"  Sentences to search: {len(sentences)}")

    batch: list[tuple[int, str]] = []
    total_links = 0

    for i, (sid, jpn) in enumerate(sentences):
        found: set[str] = set()
        jpn_len = len(jpn)
        # Check all substrings of length 2..10 against the word set
        for start in range(jpn_len):
            for end in range(start + 2, min(start + 11, jpn_len + 1)):
                substr = jpn[start:end]
                if substr in word_set and substr not in found:
                    found.add(substr)
                    batch.append((sid, substr))

        if len(batch) >= 50000:
            conn.executemany("INSERT INTO sentence_words (sentence_id, word) VALUES (?, ?)", batch)
            total_links += len(batch)
            batch.clear()

        if (i + 1) % 50000 == 0:
            print(f"  Processed {i + 1}/{len(sentences)} sentences ({total_links + len(batch)} links)")

    if batch:
        conn.executemany("INSERT INTO sentence_words (sentence_id, word) VALUES (?, ?)", batch)
        total_links += len(batch)

    conn.commit()
    print(f"  Total sentence-word links: {total_links}")
    return total_links


def is_single_kanji(word: str) -> bool:
    """True for a one-character word written with a kanji (猫, 本, 𩸽)."""
    if len(word) != 1:
        return False
    name = unicodedata.name(word, "")
    return name.startswith("CJK UNIFIED IDEOGRAPH") or name.startswith("CJK COMPATIBILITY IDEOGRAPH")


def link_single_kanji_words(conn: sqlite3.Connection) -> int:
    """Link one-character kanji words to the sentences whose furigana tokens contain
    them as a whole token. Substring matching would also link 日 to every 日本 and
    毎日, so link_sentence_words skips one-character words. One-character kana words
    are not linked: they are mostly particles and inflection endings (は, た, し).
    Replaces any earlier one-character links, so it can be run again."""
    print("\n--- Linking one-character kanji words ---")

    kanji_words = {
        word for (word,) in conn.execute("SELECT DISTINCT word FROM words WHERE LENGTH(word) = 1")
        if is_single_kanji(word)
    }
    print(f"  One-character kanji words to match: {len(kanji_words)}")

    conn.execute("DELETE FROM sentence_words WHERE LENGTH(word) = 1")
    sentences = conn.execute(
        "SELECT id, furigana FROM sentences WHERE furigana IS NOT NULL ORDER BY id"
    ).fetchall()
    if not sentences:
        print("  No furigana tokens — skipping. Run annotate_furigana first.")

    batch: list[tuple[int, str]] = []
    for sid, furigana in sentences:
        tokens = {token["s"] for token in json.loads(furigana)}
        batch.extend((sid, word) for word in sorted(tokens & kanji_words))

    conn.executemany("INSERT INTO sentence_words (sentence_id, word) VALUES (?, ?)", batch)
    conn.commit()
    print(f"  One-character kanji links: {len(batch)}")
    return len(batch)


# ---------------------------------------------------------------------------
# Main
# ---------------------------------------------------------------------------

def main() -> None:
    start = time.time()
    print("=== Building dictionary.db ===")
    print(f"Cache directory: {CACHE_DIR}")
    print(f"Output: {DB_PATH}")

    os.makedirs(CACHE_DIR, exist_ok=True)
    os.makedirs(OUTPUT_DIR, exist_ok=True)

    conn = create_db()

    word_count = parse_jmdict(conn)
    kanji_count = parse_kanjidic2(conn)
    kanjivg_count = parse_kanjivg(conn)
    sentence_count = parse_tatoeba(conn)
    furigana_count = annotate_furigana(conn)
    link_count = link_sentence_words(conn)
    link_count += link_single_kanji_words(conn)

    # Create indexes for common queries
    print("\n--- Creating indexes ---")
    conn.execute("CREATE INDEX IF NOT EXISTS idx_senses_word_id ON senses(word_id)")
    conn.execute("CREATE INDEX IF NOT EXISTS idx_other_forms_word_id ON other_forms(word_id)")
    conn.execute("CREATE INDEX IF NOT EXISTS idx_other_forms_word ON other_forms(word)")
    conn.execute("CREATE INDEX IF NOT EXISTS idx_other_forms_reading ON other_forms(reading)")
    conn.execute("CREATE INDEX IF NOT EXISTS idx_other_forms_word_reading ON other_forms(word, reading)")
    conn.execute("CREATE INDEX IF NOT EXISTS idx_related_words_word_id ON related_words(word_id)")
    conn.execute("CREATE INDEX IF NOT EXISTS idx_sentence_words_word ON sentence_words(word)")
    conn.execute("CREATE INDEX IF NOT EXISTS idx_sentence_words_sentence ON sentence_words(sentence_id)")
    conn.execute("CREATE INDEX IF NOT EXISTS idx_words_word ON words(word)")
    conn.execute("CREATE INDEX IF NOT EXISTS idx_words_reading ON words(reading)")
    conn.commit()

    # Optimize
    print("  Optimizing ...")
    conn.execute("PRAGMA optimize")
    conn.execute("VACUUM")
    # Switch from WAL to DELETE mode so the db can be opened read-only from iOS app bundle
    conn.execute("PRAGMA journal_mode=DELETE")
    conn.close()

    # English-search ranking: words.priority and the glosses meaning index.
    print("\n--- Adding search ranking data ---")
    from add_search_ranking_data import add_ranking_data
    add_ranking_data(DB_PATH, os.path.join(CACHE_DIR, "JMdict_e.gz"))

    elapsed = time.time() - start
    size_mb = os.path.getsize(DB_PATH) / (1024 * 1024)

    print("\n=== Done ===")
    print(f"  Words:     {word_count:,}")
    print(f"  Kanji:     {kanji_count:,}")
    print(f"  KanjiVG:   {kanjivg_count:,}")
    print(f"  Sentences: {sentence_count:,}")
    print(f"  Furigana:  {furigana_count:,}")
    print(f"  Sent-word links: {link_count:,}")
    print(f"  File size: {size_mb:.1f} MB")
    print(f"  Time:      {elapsed:.0f}s")


if __name__ == "__main__":
    main()
