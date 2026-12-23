"""The nickname rules (D50, #663)."""

import pytest

from app.accounts.nickname import NicknameProblem, clean_nickname


@pytest.mark.parametrize(
    ("raw", "stored"),
    [
        ("Noa", "Noa"),
        ("  noa_keto  ", "noa_keto"),
        ("נועה קטו", "נועה קטו"),
        ("Keto-Fan.2", "Keto-Fan.2"),
        ("7up lover", "7up lover"),
        ("a" * 24, "a" * 24),
        # NFC: a decomposed é is stored composed.
        ("Renée", "Renée"),
    ],
)
def test_accepted(raw: str, stored: str) -> None:
    assert clean_nickname(raw) == stored


@pytest.mark.parametrize(
    ("raw", "problem"),
    [
        ("", NicknameProblem.TOO_SHORT),
        ("  ab  ", NicknameProblem.TOO_SHORT),
        ("a" * 25, NicknameProblem.TOO_LONG),
        ("noa!", NicknameProblem.CHARACTERS),
        ("noa@mail", NicknameProblem.CHARACTERS),
        ("_noa", NicknameProblem.CHARACTERS),
        ("12345", NicknameProblem.CHARACTERS),
        ("noa  keto", NicknameProblem.CHARACTERS),
        ("noa\nketo", NicknameProblem.CHARACTERS),
        ("noa😀", NicknameProblem.CHARACTERS),
        ("KetoClub", NicknameProblem.RESERVED),
        ("keto_club", NicknameProblem.RESERVED),
        ("Anonymous", NicknameProblem.RESERVED),
        ("אנונימי", NicknameProblem.RESERVED),
    ],
)
def test_refused(raw: str, problem: NicknameProblem) -> None:
    assert clean_nickname(raw) is problem
