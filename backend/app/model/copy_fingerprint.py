"""The fingerprint of the copy a Keton analysis is written with (#551).

Keton predicts a dish's verdict, facts and flags but writes no text. Every
word of a Keton analysis comes from two files the server packages:

* ``app/keto/vocabulary.json``: its ``keton`` section holds the reasons,
  waiter lines and kitchen questions (:mod:`app.model.templates`) and the
  line that names a dish's keto option (:mod:`app.model.keto_choice`); the
  rest is the rule vocabulary, which gives the whole verdict of each dish
  whose input did not validate (``classify_heuristic``, inside the Keton
  analysis);
* ``app/model/word_bank.json``: the word a reason names
  (:mod:`app.model.word_bank`).

The bundle version says nothing about either, so the analysis cache key
names them too: ``app.services.keton_classify.cache_model`` appends
:func:`copy_fingerprint`. When the owner approves or changes the wording, or
the word bank grows, every cached Keton analysis misses rather than keep the
old text for the cache's 7 days. The whole vocabulary is hashed on purpose:
a rule vocabulary change can change a verdict inside a Keton analysis, and
a change to ``reasonLanguages`` (the languages every reason is written in,
D41) changes the analysis's shape. Adding that key is what retired every
analysis cached before #601, which has no ``whyByLanguage``.

The files are hashed as bytes, as packaged: an edit that changes no word (a
reformatted file) still makes a new fingerprint, which costs one fresh
analysis per menu and is never wrong. Nothing else is in it, so the
fingerprint changes only when one of the two files does.

:func:`fingerprint_of` is pure. The packaged files are read once, when this
module is imported, as the vocabulary and the bank are themselves.
"""

import hashlib
from typing import Final

from app.keto.vocabulary import VOCABULARY_PATH
from app.model.word_bank import BANK_PATH

FINGERPRINT_LENGTH: Final = 12
"""Hex characters kept of the sha256: 48 bits, plenty to tell one copy from
the next."""


def fingerprint_of(vocabulary: bytes, word_bank: bytes) -> str:
    """The first :data:`FINGERPRINT_LENGTH` hex characters of a sha256 over
    ``vocabulary`` followed by ``word_bank``."""
    digest = hashlib.sha256(vocabulary + word_bank).hexdigest()
    return digest[:FINGERPRINT_LENGTH]


COPY_FINGERPRINT: Final = fingerprint_of(
    VOCABULARY_PATH.read_bytes(), BANK_PATH.read_bytes()
)
"""The packaged copy's fingerprint, computed once at import."""


def copy_fingerprint() -> str:
    """The fingerprint of the packaged ``vocabulary.json`` and
    ``word_bank.json``: :data:`COPY_FINGERPRINT`. The same on every call."""
    return COPY_FINGERPRINT
