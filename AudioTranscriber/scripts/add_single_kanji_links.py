#!/usr/bin/env python3
"""
Add example-sentence links for one-character kanji words to an existing
dictionary.db, in place.

Older releases link only words of two or more characters, so 猫, 犬 and 本 have no
examples. The links come from the furigana tokens already stored in
sentences.furigana: no morphological analyzer or upstream data is needed. Every
other table and link stays untouched. Running it again replaces the one-character
links with the same set; only a single run on the previous release reproduces the
pinned file byte for byte.

Usage:
  python3 scripts/add_single_kanji_links.py path/to/dictionary.db
"""

import argparse
import os
import sqlite3
import sys

from build_dictionary_db import link_single_kanji_words


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("database")
    args = parser.parse_args()

    if not os.path.isfile(args.database):
        sys.exit(f"Missing {args.database}")
    conn = sqlite3.connect(args.database)
    link_single_kanji_words(conn)
    conn.execute("VACUUM")
    conn.close()


if __name__ == "__main__":
    main()
