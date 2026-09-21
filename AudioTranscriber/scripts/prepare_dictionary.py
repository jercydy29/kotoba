#!/usr/bin/env python3
"""Install or verify the exact dictionary artifact required by this checkout."""
import argparse
import hashlib
import json
from pathlib import Path
import shutil
import tempfile

DIRECTORY = Path(__file__).resolve().parent
DESTINATION = DIRECTORY.parent / "AudioTranscriber/Resources/dictionary.db"


def verify(path, manifest):
    if not path.is_file():
        raise ValueError(f"Missing dictionary: {path}. Pass --source /path/to/the/release/dictionary.db")
    if path.stat().st_size != manifest["bytes"]:
        raise ValueError("Dictionary size does not match the pinned release")
    digest = hashlib.sha256()
    with path.open("rb") as source:
        for chunk in iter(lambda: source.read(1024 * 1024), b""):
            digest.update(chunk)
    checksum = digest.hexdigest()
    if checksum != manifest["sha256"]:
        raise ValueError("Dictionary SHA-256 does not match the pinned release")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--source", type=Path, help="An existing copy of the pinned release artifact")
    args = parser.parse_args()
    manifest = json.loads((DIRECTORY / "dictionary-release.json").read_text())
    try:
        if args.source and args.source.resolve() != DESTINATION.resolve():
            verify(args.source, manifest)
            DESTINATION.parent.mkdir(parents=True, exist_ok=True)
            temporary = None
            try:
                with tempfile.NamedTemporaryFile(dir=DESTINATION.parent, delete=False) as target:
                    temporary = Path(target.name)
                    with args.source.open("rb") as source:
                        shutil.copyfileobj(source, target)
                verify(temporary, manifest)
                temporary.replace(DESTINATION)
            finally:
                if temporary:
                    temporary.unlink(missing_ok=True)
        verify(DESTINATION, manifest)
    except (ValueError, OSError) as error:
        parser.exit(1, f"{error}\n")
    print(f"Verified dictionary.db: {manifest['sha256']}")


if __name__ == "__main__":
    main()
