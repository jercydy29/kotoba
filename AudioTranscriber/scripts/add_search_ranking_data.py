#!/usr/bin/env python3
"""
Add English-search ranking data to an existing dictionary.db, in place.

  - words.priority: JMdict frequency priority (ke_pri/re_pri tags), 0 when none.
  - glosses: one row per English gloss with a normalized lookup key, so an exact
    meaning ("lottery", "to run") is an indexed lookup instead of a full scan.

Word IDs and every existing table stay untouched. Priorities are matched to
existing words by headword, reading and first-sense glosses, so a JMdict file
newer than the one the database was built from still lines up.

Usage:
  python3 scripts/add_search_ranking_data.py path/to/dictionary.db [--jmdict path/to/JMdict_e.gz]
"""

import argparse
import gzip
import os
import re
import sqlite3
import sys
import unicodedata
import xml.etree.ElementTree as ET

from build_dictionary_db import strip_doctype

SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
DEFAULT_JMDICT = os.path.join(SCRIPT_DIR, ".cache", "JMdict_e.gz")

# JMdict priority tags: nfXX is the newspaper frequency band (nf01 = the 500 most
# frequent words, nf48 = the least frequent band); news1/2, ichi1/2, spec1/2 and
# gai1/2 mark membership in the source word lists.
UNMATCHED_COMMON_PRIORITY = 40


def tag_priority(tags):
    """0-150ish. News frequency (nfXX) is the fine-grained signal, but JMdict leaves
    many core words without it (本 and 家 carry only ichi1), so ichi1 - the
    Ichimango core vocabulary - sets a high floor of its own."""
    tags = set(tags)
    nf = [int(t[2:]) for t in tags if re.fullmatch(r"nf\d\d", t)]
    if nf:
        score = (49 - min(nf)) * 2
    elif "news1" in tags:
        score = 40
    elif "news2" in tags:
        score = 10
    else:
        score = 0
    if "ichi1" in tags:
        score = max(score, 90) + 40
    elif "ichi2" in tags:
        score += 10
    if "spec1" in tags:
        score = max(score, 60) + 10
    elif "spec2" in tags:
        score = max(score, 30)
    if "gai1" in tags:
        score = max(score, 50)
    return score


def normalize_latin(text):
    """Mirror of DictionaryDatabase.normalizeLatinQuery: fold case and diacritics,
    keep letters and digits, collapse everything else to single spaces."""
    folded = "".join(
        ch for ch in unicodedata.normalize("NFKD", text.casefold())
        if not unicodedata.combining(ch)
    )
    out = []
    previous_space = False
    for ch in folded:
        if ch.isalnum():
            out.append(ch)
            previous_space = False
        elif not previous_space:
            out.append(" ")
            previous_space = True
    return "".join(out).strip()


PARENTHETICAL = re.compile(r"\([^()]*\)")


def gloss_key(gloss):
    """Lookup key for a gloss: notes in parentheses removed, a leading "to "
    (verb marker) removed, then normalized. Returns (key, has_note)."""
    stripped = gloss
    while True:  # nested notes: "dog (Canis (lupus) familiaris)"
        reduced = PARENTHETICAL.sub(" ", stripped)
        if reduced == stripped:
            break
        stripped = reduced
    has_note = stripped != gloss
    key = normalize_latin(stripped)
    if key.startswith("to "):
        key = key[3:]
    return key, has_note


def parse_jmdict_priorities(path):
    """Return {(word, reading, first_sense_defs): priority} and a
    {(word, reading): [priority, ...]} fallback, using the same headword rules
    as build_dictionary_db.py."""
    with gzip.open(path, "rb") as f:
        root = ET.fromstring(strip_doctype(f.read(), resolve_entities=True))

    by_full_key = {}
    by_headword = {}
    for entry in root.iter("entry"):
        k_eles = entry.findall("k_ele")
        r_eles = entry.findall("r_ele")
        if k_eles:
            word = (k_eles[0].findtext("keb") or "").strip()
        else:
            word = (r_eles[0].findtext("reb") or "").strip() if r_eles else ""
        reading = (r_eles[0].findtext("reb") or "").strip() if r_eles else ""
        if not word:
            continue

        # Best single form: a word is as frequent as its most frequent spelling.
        form_tags = [[el.text.strip() for el in ke.findall("ke_pri") if el.text] for ke in k_eles]
        form_tags += [[el.text.strip() for el in re_.findall("re_pri") if el.text] for re_ in r_eles]
        priority = max((tag_priority(t) for t in form_tags), default=0)

        first_defs = ""
        for sense in entry.findall("sense"):
            pos = "|".join(p.text.strip() for p in sense.findall("pos") if p.text)
            if "Wikipedia" in pos:
                continue
            glosses = [
                g.text.strip() for g in sense.findall("gloss")
                if g.text and g.get("{http://www.w3.org/XML/1998/namespace}lang", "eng") == "eng"
            ]
            if glosses:
                first_defs = "|".join(glosses)
                break

        by_full_key[(word, reading, first_defs)] = max(priority, by_full_key.get((word, reading, first_defs), 0))
        by_headword.setdefault((word, reading), []).append(priority)
    return by_full_key, by_headword


def add_ranking_data(database, jmdict=DEFAULT_JMDICT):
    print("Parsing JMdict priorities ...")
    by_full_key, by_headword = parse_jmdict_priorities(jmdict)

    conn = sqlite3.connect(database)
    columns = [row[1] for row in conn.execute("PRAGMA table_info(words)")]
    if "priority" not in columns:
        conn.execute("ALTER TABLE words ADD COLUMN priority INTEGER NOT NULL DEFAULT 0")

    first_defs = {}
    for word_id, definitions in conn.execute("SELECT word_id, definitions FROM senses ORDER BY word_id, id"):
        first_defs.setdefault(word_id, definitions)

    updates = []
    exact = fallback = unmatched = 0
    for word_id, word, reading, is_common in conn.execute("SELECT id, word, reading, is_common FROM words"):
        key = (word, reading, first_defs.get(word_id, ""))
        if key in by_full_key:
            priority = by_full_key[key]
            exact += 1
        elif (word, reading) in by_headword:
            priority = max(by_headword[(word, reading)])
            fallback += 1
        else:
            # Entry no longer in JMdict under this headword: keep its common flag meaningful.
            priority = UNMATCHED_COMMON_PRIORITY if is_common else 0
            unmatched += 1
        updates.append((priority, word_id))
    conn.executemany("UPDATE words SET priority = ? WHERE id = ?", updates)

    conn.execute("DROP TABLE IF EXISTS glosses")
    conn.execute("""
        CREATE TABLE glosses (
            word_id INTEGER NOT NULL REFERENCES words(id),
            sense_index INTEGER NOT NULL,
            gloss_index INTEGER NOT NULL,
            gloss_key TEXT NOT NULL,
            has_note INTEGER NOT NULL
        )
    """)
    gloss_rows = []
    sense_index = {}
    for word_id, definitions in conn.execute("SELECT word_id, definitions FROM senses ORDER BY word_id, id"):
        index = sense_index.get(word_id, 0)
        sense_index[word_id] = index + 1
        for gloss_index, gloss in enumerate(definitions.split("|")):
            key, has_note = gloss_key(gloss)
            if key:
                gloss_rows.append((word_id, index, gloss_index, key, int(has_note)))
    conn.executemany("INSERT INTO glosses VALUES (?, ?, ?, ?, ?)", gloss_rows)
    conn.execute("CREATE INDEX idx_glosses_key ON glosses(gloss_key)")
    conn.commit()
    conn.execute("VACUUM")
    conn.close()

    total = exact + fallback + unmatched
    print(f"Priorities: {exact} exact, {fallback} by headword, {unmatched} unmatched (of {total})")
    print(f"Glosses: {len(gloss_rows)} rows")


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("database")
    parser.add_argument("--jmdict", default=DEFAULT_JMDICT)
    args = parser.parse_args()

    if not os.path.isfile(args.jmdict):
        sys.exit(f"Missing {args.jmdict}. Download http://ftp.edrdg.org/pub/Nihongo/JMdict_e.gz there first.")
    add_ranking_data(args.database, args.jmdict)


if __name__ == "__main__":
    main()
