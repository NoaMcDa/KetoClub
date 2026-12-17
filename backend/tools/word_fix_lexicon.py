"""Write the food lexicon the scan's word fix reads (#570).

A person-run tool. It counts the Hebrew words of the labelled dishes that
Keton's word bank was mined from (#548: ``ml/tags/items.jsonl``, the same
file ``tools/word_bank_mine.py`` reads) and of the rule vocabulary
(``app/keto/vocabulary.json``, already in git), and writes
``app/reading/word_fix_lexicon.json``: **single words and their counts
only**, never a dish name, a phrase or a venue. A dish word must appear at
at least ``--min-venues`` venues (two by default), so a venue's own name or
a dish name one kitchen invented does not get in.

With ``--general`` (Tesseract's own Hebrew word list), it also keeps the
general words that the fix would otherwise consider rewriting: those the
food words do not know and that have a food word near them. The fix lets
such a word change only by one look-alike swap.

    cd backend
    uv run python tools/word_fix_lexicon.py \\
        --items ../ml/tags/items.jsonl \\
        --general <dir>/heb.words.txt

``heb.words.txt`` comes from the ``heb.traineddata`` the reader serves with
(``TESSDATA_DIR``), unpacked with Tesseract's own tools::

    combine_tessdata -u heb.traineddata <dir>/heb.
    dawg2wordlist <dir>/heb.lstm-unicharset <dir>/heb.lstm-word-dawg \\
        <dir>/heb.words.txt

It reads local files only and sends nothing anywhere. ``ml/`` is not in
git, so no test runs the whole tool; the tests cover its counting.
"""

import argparse
import json
import sys
from collections import Counter, defaultdict
from collections.abc import Iterable, Iterator
from pathlib import Path
from typing import Final

from app.reading.lexicon_fix import LEXICON_PATH, Lexicon, hebrew_words

VOCABULARY_PATH: Final = (
    Path(__file__).resolve().parents[1] / "app" / "keto" / "vocabulary.json"
)

ABOUT: Final = (
    "Hebrew food words and their counts for the scan's word fix (#570), "
    "written by tools/word_fix_lexicon.py. Single words only."
)


def _jsonl(path: Path) -> Iterator[dict[str, object]]:
    with path.open(encoding="utf-8") as handle:
        for line in handle:
            if line.strip():
                yield json.loads(line)


def strings(node: object) -> Iterator[str]:
    """Every string in a JSON document, keys of objects excluded."""
    if isinstance(node, str):
        yield node
    elif isinstance(node, list):
        for item in node:
            yield from strings(item)
    elif isinstance(node, dict):
        for item in node.values():
            yield from strings(item)


def count_dishes(rows: Iterable[dict[str, object]], min_venues: int) -> dict[str, int]:
    """Word counts over the dishes in ``rows`` (``items.jsonl`` records).

    A dish is counted once per venue, name and description; its category,
    name and description count every word they hold, and its option text
    counts each word once per venue (option lists repeat on every dish of a
    venue). A word found at fewer than ``min_venues`` venues is dropped."""
    counts: Counter[str] = Counter()
    venues: dict[str, set[str]] = defaultdict(set)
    seen: set[tuple[str, str, str]] = set()
    option_words: dict[str, set[str]] = defaultdict(set)
    for row in rows:
        if row.get("synthetic"):
            continue
        venue = str(row.get("venue") or "")
        name = str(row.get("name") or "")
        description = str(row.get("description") or "")
        key = (venue, " ".join(hebrew_words(name)), " ".join(hebrew_words(description)))
        if key in seen:
            continue
        seen.add(key)
        for text in (str(row.get("category") or ""), name, description):
            for word in hebrew_words(text):
                counts[word] += 1
                venues[word].add(venue)
        options = str(row.get("options_flat") or row.get("options") or "")
        for word in set(hebrew_words(options)) - option_words[venue]:
            option_words[venue].add(word)
            counts[word] += 1
            venues[word].add(venue)
    return {w: n for w, n in counts.items() if len(venues[w]) >= min_venues}


def vocabulary_words(document: object) -> set[str]:
    """The Hebrew words of every string in the rule vocabulary."""
    return {word for text in strings(document) for word in hebrew_words(text)}


def general_words(lines: Iterable[str], lexicon: Lexicon) -> list[str]:
    """The words of a general word list the fix would consider rewriting:
    single Hebrew words of three letters or more that ``lexicon`` does not
    know and that have a candidate near them."""
    out: set[str] = set()
    for line in lines:
        words = hebrew_words(line.strip())
        if len(words) != 1 or words[0] != line.strip():
            continue
        word = words[0]
        if len(word) >= 3 and not lexicon.knows(word) and lexicon.candidates(word):
            out.add(word)
    return sorted(out)


def build(
    items: Iterable[dict[str, object]],
    vocabulary: object,
    general: Iterable[str],
    min_venues: int,
) -> dict[str, object]:
    """The lexicon document: ``{"about", "he": {word: count}, "general"}``,
    the counts most frequent first."""
    counts = Counter(count_dishes(items, min_venues))
    for word in vocabulary_words(vocabulary):
        counts[word] += 1
    lexicon = Lexicon.of(dict(counts))
    return {
        "about": ABOUT,
        "he": dict(sorted(counts.items(), key=lambda kv: (-kv[1], kv[0]))),
        "general": general_words(general, lexicon),
    }


def main(argv: list[str] | None = None) -> int:
    """Write the lexicon; print its size."""
    parser = argparse.ArgumentParser(description=(__doc__ or "").split("\n", 1)[0])
    parser.add_argument("--items", type=Path, required=True)
    parser.add_argument("--general", type=Path, help="heb.words.txt (dawg2wordlist)")
    parser.add_argument("--min-venues", type=int, default=2)
    parser.add_argument("--out", type=Path, default=LEXICON_PATH)
    a = parser.parse_args(argv)
    vocabulary = json.loads(VOCABULARY_PATH.read_text(encoding="utf-8"))
    general: list[str] = []
    if a.general is not None:
        general = a.general.read_text(encoding="utf-8").splitlines()
    document = build(_jsonl(a.items), vocabulary, general, a.min_venues)
    text = json.dumps(document, ensure_ascii=False, indent=0)
    a.out.write_text(text + "\n", encoding="utf-8")
    he, near = document["he"], document["general"]
    assert isinstance(he, dict) and isinstance(near, list)
    print(f"wrote {a.out}: {len(he)} food words, {len(near)} general")
    return 0


if __name__ == "__main__":
    sys.exit(main())
