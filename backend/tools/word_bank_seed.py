"""Print the vocabulary words Keton's word bank does not hold yet (#548).

The rule engine's vocabulary (``app/keto/vocabulary.json``, from
``lib/utils/constants.dart``) is where the bank started: every key of
``carbModifiersEn/He``, ``nonKetoBasesEn/He`` and ``doughBasesEn/He`` must be
in ``app/model/word_bank.json`` with the facts it can explain, written by
hand. After a vocabulary change, run this and add each printed word.

    cd backend
    uv run python tools/word_bank_seed.py

Words are compared after :func:`app.keto.normaliser.normalise`, so a spelling
the normaliser folds onto a bank word (``פוקצ'ה`` and ``פוקצה``) counts as
present. Exit status 1 when something is missing, 0 otherwise.
"""

import sys
from typing import TextIO

from app.keto.normaliser import normalise
from app.keto.vocabulary import vocabulary
from app.model.word_bank import BANK


def seed_words() -> list[tuple[str, str]]:
    """``(lang, word)`` of every key of the six seed lists, in their order."""
    vocab = vocabulary()
    return [
        *(("en", key) for key, _ in vocab.carb_modifiers_en),
        *(("he", key) for key, _ in vocab.carb_modifiers_he),
        *(("en", key) for key in vocab.non_keto_bases_en),
        *(("he", key) for key in vocab.non_keto_bases_he),
        *(("en", key) for key in vocab.dough_bases_en),
        *(("he", key) for key in vocab.dough_bases_he),
    ]


def missing_words() -> list[tuple[str, str]]:
    """The seed words the bank lacks, once each, in seed order."""
    held = {(entry.lang, entry.normalised) for entry in BANK}
    missing: list[tuple[str, str]] = []
    for lang, word in seed_words():
        key = (lang, normalise(word))
        if key not in held:
            held.add(key)
            missing.append((lang, word))
    return missing


def main(out: TextIO = sys.stdout) -> int:
    """Print each missing word as ``lang<TAB>word``."""
    missing = missing_words()
    for lang, word in missing:
        out.write(f"{lang}\t{word}\n")
    return 1 if missing else 0


if __name__ == "__main__":
    raise SystemExit(main())
