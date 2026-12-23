"""The nickname a contributor picks (D50, #663).

A nickname is shown beside a contribution instead of a real name, which is
never shown (the owner's decision, #649). :func:`clean_nickname` returns the
stored form of a nickname or the reason it is refused; the app checks the
same rules before it sends one (``utils/nickname_rules.dart``), and this is
the check that counts.

The rules: Unicode NFC, spaces at either end dropped; 3 to 24 characters;
letters of any script (Hebrew and Latin alike), combining marks, digits, a
space, ``_``, ``-`` and ``.``; at least one letter; starting with a letter or
a digit; never two spaces in a row; and none of the names Komeet keeps
for itself or for "no name".

Not checked yet: abuse words (TODO, #663: a word list in both languages,
reviewed by the owner) and uniqueness (#663 asks for it; it needs a
nickname index beside the Firestore store, so it waits for that layer).
"""

import unicodedata
from enum import StrEnum
from typing import Final

import regex

from app.accounts.users import NICKNAME_MAX_LENGTH

NICKNAME_MIN_LENGTH: Final = 3

_ALLOWED: Final = regex.compile(r"^[\p{L}\p{M}\p{Nd} _.\-]+$")
_STARTS_WELL: Final = regex.compile(r"^[\p{L}\p{Nd}]")
_HAS_LETTER: Final = regex.compile(r"\p{L}")

RESERVED: Final = frozenset(
    {
        "komeet",
        "komeetteam",
        "ketoclub",
        "ketoclubteam",
        "keton",
        "admin",
        "administrator",
        "moderator",
        "support",
        "anonymous",
        "anon",
        "קומיט",
        "קטוקלאב",
        "קטוקלוב",
        "אנונימי",
        "אנונימית",
        "מנהל",
        "מנהלת",
    }
)
"""Names Komeet keeps, compared with spaces, ``_``, ``-`` and ``.`` taken
out and case folded: a contributor must not look like the team, or like no
one."""


class NicknameProblem(StrEnum):
    """Why a nickname is refused; the value is the 422 body's reason."""

    TOO_SHORT = "nicknameTooShort"
    TOO_LONG = "nicknameTooLong"
    CHARACTERS = "nicknameCharacters"
    RESERVED = "nicknameReserved"


def clean_nickname(raw: str) -> str | NicknameProblem:
    """The nickname to store for ``raw``, or why it is refused."""
    nickname = unicodedata.normalize("NFC", raw).strip()
    if len(nickname) < NICKNAME_MIN_LENGTH:
        return NicknameProblem.TOO_SHORT
    if len(nickname) > NICKNAME_MAX_LENGTH:
        return NicknameProblem.TOO_LONG
    if (
        not _ALLOWED.match(nickname)
        or not _STARTS_WELL.match(nickname)
        or not _HAS_LETTER.search(nickname)
        or "  " in nickname
    ):
        return NicknameProblem.CHARACTERS
    folded = regex.sub(r"[ _.\-]", "", nickname).casefold()
    if folded in RESERVED:
        return NicknameProblem.RESERVED
    # TODO(#663): refuse abuse words, once the owner has reviewed a list.
    return nickname
