"""Score OCR text of real menus: the dishes it gives, and Keton's verdicts (#505).

A person-run tool. ``tools/ocr_read.py`` turns menu pages into text, one
file per reader and menu; this tool reads each file as the server reads a
pasted menu (``app.keto.text_menu.parse``, the parser behind
``/v1/text-menu``), matches the dishes it gives to a hand-made transcription
of the menu, and runs both through Keton the way the server serves it
(``app.model.sources.text`` → ``dish_text`` → the runtime → ``decide`` →
``compose_menu``). It makes no network call and calls no model but the
local bundle; ``ml/`` is not in git, so CI never runs it (the tests cover
the pure helpers)::

    cd backend
    uv run python tools/ocr_eval.py --truth ../ml/eval_505/truth \\
        --texts ../ml/eval_505/out/text --bundle bundle/keton-0.4 \\
        --out ../ml/eval_505/out/scores.json

**Truth** is one JSON file per menu: ``{"menu", "language", "kind",
"categories": [{"name", "alt_name"?, "dishes": [{"name", "description",
"alt_name"?, "alt_description"?}]}]}``, or ``{"menu", "same_as": "<other
menu>", ...}`` for a variant of another menu's page (a synthetic photo).
``alt_*`` hold the second language of a bilingual menu; either language
matches. A dish above any heading sits in ``"Pasted menu"``, the name the
parser gives such dishes.

**Matching.** Names and descriptions are compared after :func:`normalise`
(NFKC, no bidi marks, no niqqud, lower case, letters and digits only) with
:func:`similarity`, the larger of a character ratio and a token-sorted one
(``difflib``). Each truth dish is paired with at most one parsed dish:

1. *named*: the parsed name has a similarity of at least ``0.8`` to the
   dish's name (or its other-language name, or both together);
2. *contained*: otherwise, the name is found inside the parsed name
   (:func:`partial_similarity` at least ``0.8``), as when a description
   or a price stayed on the name's line.

Both count as recovered. *Exact* is a normalised name equal to the truth.
A description is *attached* when the truth description is found in the
matched dish's description or name. A parsed dish matched to nothing is
*junk*, sorted into a truth description cut off as a dish, a heading, a
line with no word in it, or other text. A parsed dish holding the names of
two truth dishes is a *merged* line (two columns read across), and a match
that reads better with its Hebrew words reversed is *reversed* (visual
order).

**Keton.** The truth menu is classified as it stands (name, description,
category; the second language is not sent), and so is each parsed menu.
Agreement is counted over every truth dish: the same verdict
(``orderAsIs``, ``modifiable``, ``nonKeto``, ``notADish``) for its match,
a missing match counting as a disagreement.

``truth-lines`` is a reader made here from the truth itself: each heading
as ``name:``, each dish as ``name 50`` and its description on the next
line. It is what a perfect reader with ideal line breaks would give, so it
bounds what the parser can do. ``truth-names`` is the same without the
descriptions: every name right and no description, what Keton says when a
reader loses only the descriptions. Before parsing, every reader's text is
cleaned by :func:`clean_ocr` (``--raw`` turns that off); ``--reflow``
(:func:`reflow_prices`) and ``--join`` (:func:`join_descriptions`) measure
two candidate repairs, and name the reader ``<reader>+reflow+join``.

**Served** (#506): ``--served --units ../ml/eval_505/units.json`` reads
each unit's own page (an image, or the listed pages of a PDF) the way
``/v1/scan`` does, through ``app.reading`` (the PDF text layer, or
Tesseract when ``--tesseract`` names it, and the structurer), instead of a
text file; the reader is named ``served``. ``--long-edge 1280`` first
shrinks a picture as the app's downscaler would (its long side, in grey),
to measure what a phone's upload leaves (``served-1280``). ``--word-fix``
turns ``SCAN_WORD_FIX`` on (#570) and adds ``+wordfix`` to the name.
``--dump DIR`` writes each menu's dishes as read, one text file per menu.
"""

import argparse
import difflib
import functools
import json
import re
import sys
import time
import unicodedata
from collections import Counter
from collections.abc import Callable, Iterable, Sequence
from dataclasses import dataclass, field
from pathlib import Path
from typing import Any, Final

PASTED_CATEGORY: Final = "Pasted menu"
"""The parser's name for dishes above any heading."""

MATCH_THRESHOLD: Final = 0.8
"""The similarity a name (or a description) needs to count as found."""

MERGE_THRESHOLD: Final = 0.9
"""The containment two truth names need, in one parsed name, for a merge."""

TRUTH_LINES: Final = "truth-lines"
"""The reader built from the truth itself."""

TRUTH_NAMES: Final = "truth-names"
"""The truth's headings and names, no description: every name read right."""

NOW: Final = "2026-12-02T00:00:00.000Z"

_BIDI: Final = re.compile("[\u200e\u200f\u202a-\u202e\u2066-\u2069\u061c]")
_NIQQUD: Final = re.compile("[\u0591-\u05bd\u05bf\u05c1\u05c2\u05c4\u05c5\u05c7]")
_HEBREW: Final = re.compile("[א-ת]")
_ENDS_PRICED: Final = re.compile(
    r"(?:^|\s)(?:₪\s*)?\d{1,4}(?:[.,]\d{1,2})?(?:\s*/\s*\d{1,4})?"
    r"\s*(?:₪|ש\"ח|nis|ils)?\s*$",
    re.IGNORECASE,
)
_STARTS_PRICED: Final = re.compile(r"^\s*₪\s*\d{1,4}(?:[.,]\d{1,2})?\s")
_LONE_PRICE: Final = re.compile(
    r"^\s*(?:₪\s*)?\d{1,4}(?:[.,]\d{1,2})?(?:\s*/\s*\d{1,4})?"
    r"\s*(?:₪|ש\"ח|nis|ils)?\s*$",
    re.IGNORECASE,
)
_SPACES: Final = re.compile(r"[ \t\u00a0\u2000-\u200b\u202f\u3000]+")


@dataclass(frozen=True)
class TruthDish:
    """One dish of a hand-made transcription."""

    category: str
    name: str
    description: str
    alt_name: str = ""
    alt_description: str = ""

    def names(self) -> list[str]:
        """Every form the name may take: each language, and both together."""
        forms = [self.name]
        if self.alt_name:
            forms += [self.alt_name, f"{self.name} {self.alt_name}"]
        return forms

    def descriptions(self) -> list[str]:
        """Every non-empty description, each language and both together."""
        forms = [d for d in (self.description, self.alt_description) if d.strip()]
        if len(forms) == 2:
            forms.append(f"{self.description} {self.alt_description}")
        return forms


@dataclass(frozen=True)
class TruthMenu:
    """A menu's transcription."""

    id: str
    language: str
    kind: str
    dishes: tuple[TruthDish, ...]
    categories: tuple[str, ...]


@dataclass(frozen=True)
class ParsedDish:
    """One dish the parser gave: its heading, name and description."""

    category: str
    name: str
    description: str


@dataclass(frozen=True)
class Match:
    """A truth dish paired with a parsed one."""

    truth: int
    parsed: int
    how: str
    """``named`` or ``contained``."""
    score: float


@dataclass
class UnitScore:
    """The counts for one reader on one menu."""

    truth: int = 0
    parsed: int = 0
    named: int = 0
    contained: int = 0
    exact: int = 0
    with_description: int = 0
    description_attached: int = 0
    junk: Counter[str] = field(default_factory=Counter)
    merged: int = 0
    reversed: int = 0
    keton_same: int = 0
    keton_red_to_green: int = 0
    keton_lost_green: int = 0
    junk_shown: int = 0
    """Junk Keton gives a verdict to: a line the app would list as a dish."""

    @property
    def recovered(self) -> int:
        """Truth dishes with a match of either kind."""
        return self.named + self.contained

    def add(self, other: "UnitScore") -> None:
        """Add ``other``'s counts to these."""
        for name in (
            "truth parsed named contained exact with_description "
            "description_attached merged reversed keton_same "
            "keton_red_to_green keton_lost_green junk_shown"
        ).split():
            setattr(self, name, getattr(self, name) + getattr(other, name))
        self.junk.update(other.junk)

    def as_dict(self) -> dict[str, Any]:
        """The counts and rates, for the JSON report."""
        return {
            "truth": self.truth,
            "parsed": self.parsed,
            "recovered": self.recovered,
            "named": self.named,
            "contained": self.contained,
            "exact": self.exact,
            "with_description": self.with_description,
            "description_attached": self.description_attached,
            "junk": sum(self.junk.values()),
            "junk_kinds": dict(self.junk),
            "merged": self.merged,
            "reversed": self.reversed,
            "keton_same": self.keton_same,
            "keton_red_to_green": self.keton_red_to_green,
            "keton_lost_green": self.keton_lost_green,
            "junk_shown": self.junk_shown,
        }


# --- text -------------------------------------------------------------------


def clean_ocr(text: str) -> str:
    """``text`` with bidi control marks removed and runs of spaces made one.

    Tesseract starts many right-to-left lines with U+200F; the paste parser
    reads a leading mark as a bullet, which stops a description from
    attaching to its dish, so the reader's text is cleaned before parsing.
    """
    lines = [
        _SPACES.sub(" ", _BIDI.sub("", line)).strip() for line in text.splitlines()
    ]
    return "\n".join(lines)


def reflow_prices(text: str) -> str:
    """``text`` with each line that is only a price moved to the end of the
    first line of the block above it (the lines since the last blank line or
    the last price).

    A PDF's text layer and a model that reads a menu as a table put a dish's
    price on a line of its own after its description. The paste parser drops
    such a line, and with no priced lines it cannot tell a Hebrew
    description from a dish, so each description becomes a dish. Moving the
    price back onto the dish's name line is the cheapest repair; ``--reflow``
    measures it. A price with nothing above it in its block stays put."""
    out: list[str] = []
    start = 0
    for line in text.splitlines():
        if not line.strip():
            out.append(line)
            start = len(out)
        elif _LONE_PRICE.match(line) and len(out) > start:
            out[start] = f"{out[start]} {line.strip()}"
            start = len(out)
        else:
            out.append(line)
    return "\n".join(out)


def _is_priced(line: str) -> bool:
    return bool(_ENDS_PRICED.search(line) or _STARTS_PRICED.search(line))


def join_descriptions(text: str) -> str:
    """``text`` with the unpriced lines after each priced line joined into one
    line, its description, up to the next blank or priced line; a short
    last line just before a priced line stays apart, as a heading.

    A PDF's text layer and an OCR engine keep a menu's line wrapping, so a
    Hebrew description spans two or three lines. The paste parser treats a
    paste as priced only if priced lines are at least half the unpriced ones,
    and only a priced paste attaches a Hebrew description; wrapped lines tip
    that balance. ``--join`` measures this repair (after ``--reflow``, if
    given)."""
    lines = text.splitlines()
    out: list[str] = []
    index = 0
    while index < len(lines):
        line = lines[index]
        out.append(line)
        index += 1
        if not line.strip() or not _is_priced(line):
            continue
        run: list[str] = []
        while index < len(lines) and lines[index].strip():
            current = lines[index]
            if _is_priced(current):
                break
            following = lines[index + 1] if index + 1 < len(lines) else ""
            if run and len(current.split()) <= 3 and _is_priced(following):
                break
            run.append(current.strip())
            index += 1
        if run:
            out.append(" ".join(run))
    return "\n".join(out)


@functools.lru_cache(maxsize=200_000)
def normalise(text: str) -> str:
    """``text`` reduced for comparison: NFKC, no bidi marks or niqqud, lower
    case, every run of characters that are not letters or digits one
    space."""
    text = _NIQQUD.sub("", _BIDI.sub("", unicodedata.normalize("NFKC", text)))
    out = [char if char.isalnum() else " " for char in text.lower()]
    return " ".join("".join(out).split())


@functools.lru_cache(maxsize=200_000)
def _bigrams(normalised: str) -> frozenset[str]:
    squeezed = normalised.replace(" ", "")
    return frozenset(squeezed[i : i + 2] for i in range(len(squeezed) - 1))


def _ratio(a: str, b: str) -> float:
    if not a and not b:
        return 1.0
    return difflib.SequenceMatcher(None, a, b, autojunk=False).ratio()


@functools.lru_cache(maxsize=500_000)
def similarity(a: str, b: str) -> float:
    """How alike two texts are, 0 to 1: the larger of the character ratio of
    their normalised forms and that of their sorted words."""
    na, nb = normalise(a), normalise(b)
    if not na or not nb:
        return 1.0 if na == nb else 0.0
    plain = _ratio(na, nb)
    sorted_words = _ratio(" ".join(sorted(na.split())), " ".join(sorted(nb.split())))
    return max(plain, sorted_words)


@functools.lru_cache(maxsize=500_000)
def partial_similarity(needle: str, haystack: str) -> float:
    """How well ``needle`` is found inside ``haystack``: the best
    :func:`similarity` of ``needle`` against a run of ``haystack``'s words
    about as long as it (one word shorter to one longer).

    A haystack holding under half of the needle's letter pairs cannot reach
    the match threshold and scores 0 without the word-by-word search."""
    nn, nh = normalise(needle), normalise(haystack)
    words = nh.split()
    size = len(nn.split())
    if size == 0 or not words:
        return 0.0
    pairs = _bigrams(nn)
    if pairs and len(pairs & _bigrams(nh)) < len(pairs) / 2:
        return 0.0
    best = 0.0
    for length in range(max(1, size - 1), size + 2):
        for start in range(0, max(1, len(words) - length + 1)):
            window = " ".join(words[start : start + length])
            best = max(best, similarity(nn, window))
    return best


def reverse_hebrew_words(text: str) -> str:
    """``text`` with the letters of each Hebrew word reversed and the word
    order reversed: what visual-order output looks like read logically."""
    words = text.split()
    return " ".join(w[::-1] if _HEBREW.search(w) else w for w in reversed(words))


# --- truth ------------------------------------------------------------------


def truth_from_json(document: dict[str, Any], dishes_of: dict[str, Any]) -> TruthMenu:
    """A :class:`TruthMenu` from its JSON; ``same_as`` reads the dishes of
    the menu it names from ``dishes_of`` (menu id to JSON document)."""
    source = dishes_of[document["same_as"]] if "same_as" in document else document
    dishes: list[TruthDish] = []
    categories: list[str] = []
    for category in source["categories"]:
        name = str(category["name"])
        for heading in (name, str(category.get("alt_name", ""))):
            if heading and heading != PASTED_CATEGORY and heading not in categories:
                categories.append(heading)
        for dish in category["dishes"]:
            dishes.append(
                TruthDish(
                    category=name,
                    name=str(dish["name"]),
                    description=str(dish.get("description", "")),
                    alt_name=str(dish.get("alt_name", "")),
                    alt_description=str(dish.get("alt_description", "")),
                )
            )
    return TruthMenu(
        id=str(document["menu"]),
        language=str(document.get("language", source.get("language", "he"))),
        kind=str(document.get("kind", source.get("kind", ""))),
        dishes=tuple(dishes),
        categories=tuple(categories),
    )


def load_truths(folder: Path) -> list[TruthMenu]:
    """Every ``*.json`` transcription in ``folder``, sorted by menu id."""
    documents = {
        path.stem: json.loads(path.read_text(encoding="utf-8"))
        for path in sorted(folder.glob("*.json"))
    }
    by_menu = {str(doc["menu"]): doc for doc in documents.values()}
    return sorted(
        (truth_from_json(doc, by_menu) for doc in documents.values()),
        key=lambda menu: menu.id,
    )


def truth_lines(menu: TruthMenu, *, descriptions: bool = True) -> str:
    """The text a perfect reader with ideal line breaks would give (without
    the descriptions if not ``descriptions``)."""
    lines: list[str] = []
    current: str | None = None
    for dish in menu.dishes:
        if dish.category != current:
            current = dish.category
            if dish.category != PASTED_CATEGORY:
                lines += ["", f"{dish.category}:"]
        lines.append(f"{dish.name} 50")
        if dish.description and descriptions:
            lines.append(dish.description)
    return "\n".join(lines).strip()


# --- matching ---------------------------------------------------------------


def _greedy(
    scored: Iterable[tuple[float, int, int]],
    taken_truth: set[int],
    taken_parsed: set[int],
    how: str,
) -> list[Match]:
    matches: list[Match] = []
    for score, t, p in sorted(scored, key=lambda item: (-item[0], item[1], item[2])):
        if t in taken_truth or p in taken_parsed:
            continue
        taken_truth.add(t)
        taken_parsed.add(p)
        matches.append(Match(truth=t, parsed=p, how=how, score=score))
    return matches


def match_dishes(
    truth: Sequence[TruthDish], parsed: Sequence[ParsedDish]
) -> list[Match]:
    """Pair truth dishes with parsed ones, one to one: first every pair whose
    names are alike, best first, then names found inside a parsed name."""
    named = [
        (max(similarity(p.name, n) for n in t.names()), ti, pi)
        for ti, t in enumerate(truth)
        for pi, p in enumerate(parsed)
    ]
    taken_truth: set[int] = set()
    taken_parsed: set[int] = set()
    matches = _greedy(
        (item for item in named if item[0] >= MATCH_THRESHOLD),
        taken_truth,
        taken_parsed,
        "named",
    )
    contained = [
        (max(partial_similarity(n, p.name) for n in t.names()), ti, pi)
        for ti, t in enumerate(truth)
        if ti not in taken_truth
        for pi, p in enumerate(parsed)
        if pi not in taken_parsed
    ]
    matches += _greedy(
        (item for item in contained if item[0] >= MATCH_THRESHOLD),
        taken_truth,
        taken_parsed,
        "contained",
    )
    return sorted(matches, key=lambda m: m.truth)


def junk_kind(dish: ParsedDish, truth: TruthMenu) -> str:
    """Why an unmatched parsed dish is there: ``description`` (a cut-off
    truth description), ``heading``, ``no_words`` or ``other``."""
    words = [w for w in normalise(dish.name).split() if not w.isdigit()]
    if not words or all(len(w) == 1 for w in words):
        return "no_words"
    if any(similarity(dish.name, c) >= MATCH_THRESHOLD for c in truth.categories):
        return "heading"
    for t in truth.dishes:
        for d in t.descriptions():
            if partial_similarity(dish.name, d) >= MATCH_THRESHOLD:
                return "description"
    return "other"


def is_merged(dish: ParsedDish, truth: TruthMenu) -> bool:
    """Whether ``dish``'s name holds the names of two different truth
    dishes (each of at least two words or eight letters)."""
    found: set[str] = set()
    for t in truth.dishes:
        name = normalise(t.name)
        if len(name.split()) < 2 and len(name) < 8:
            continue
        if partial_similarity(t.name, dish.name) >= MERGE_THRESHOLD:
            found.add(name)
    return len(found) >= 2


def is_reversed(dish: ParsedDish, truth: TruthMenu) -> bool:
    """Whether ``dish``'s name is a truth name in visual order: read with its
    Hebrew words reversed it matches a truth name, and much better than as
    it stands."""
    if not _HEBREW.search(dish.name):
        return False
    backwards = reverse_hebrew_words(dish.name)
    for t in truth.dishes:
        for name in t.names():
            turned = similarity(backwards, name)
            if (
                turned >= MATCH_THRESHOLD
                and turned > similarity(dish.name, name) + 0.15
            ):
                return True
    return False


def score_unit(
    truth: TruthMenu,
    parsed: Sequence[ParsedDish],
    truth_verdicts: Sequence[str],
    parsed_verdicts: Sequence[str],
) -> tuple[UnitScore, list[Match]]:
    """Every count for one reader on one menu, and the matches."""
    score = UnitScore(truth=len(truth.dishes), parsed=len(parsed))
    matches = match_dishes(truth.dishes, parsed)
    matched_parsed = {m.parsed for m in matches}
    for m in matches:
        t, p = truth.dishes[m.truth], parsed[m.parsed]
        if m.how == "named":
            score.named += 1
        else:
            score.contained += 1
        if any(normalise(p.name) == normalise(n) for n in t.names()):
            score.exact += 1
        if t.descriptions():
            carried = f"{p.name} {p.description}"
            if any(
                similarity(p.description, d) >= MATCH_THRESHOLD
                or partial_similarity(d, carried) >= MATCH_THRESHOLD
                for d in t.descriptions()
            ):
                score.description_attached += 1
        tv, pv = truth_verdicts[m.truth], parsed_verdicts[m.parsed]
        if tv == pv:
            score.keton_same += 1
        if tv == "nonKeto" and pv == "orderAsIs":
            score.keton_red_to_green += 1
        if tv == "orderAsIs" and pv != "orderAsIs":
            score.keton_lost_green += 1
    score.with_description = sum(1 for t in truth.dishes if t.descriptions())
    for index, dish in enumerate(parsed):
        if is_merged(dish, truth):
            score.merged += 1
        if is_reversed(dish, truth):
            score.reversed += 1
        if index not in matched_parsed:
            score.junk[junk_kind(dish, truth)] += 1
            if parsed_verdicts[index] not in ("notADish", "invalid"):
                score.junk_shown += 1
    return score, matches


# --- parsing and Keton --------------------------------------------------------


def parse_text(text: str) -> list[ParsedDish]:
    """The dishes ``app.keto.text_menu.parse`` reads in ``text``."""
    from app.keto import text_menu

    menu = text_menu.parse(text, now=NOW)
    if menu is None:
        return []
    return [
        ParsedDish(category=c.name, name=d.name, description=d.description)
        for c in menu.categories
        for d in c.dishes
    ]


Classifier = Callable[[Sequence[ParsedDish]], list[str]]


def keton_classifier(bundle: Path) -> Classifier:
    """A function giving Keton's verdict for each dish, as the server serves
    a ``scan`` menu: ``invalid`` for a dish whose input does not validate
    (the server answers those with the rule engine), ``notADish`` for one
    the composer leaves out. Verdicts are cached by dish."""
    from app.keto.models import Dish, Menu, MenuCategory, VenueRef
    from app.model.compose import compose_menu, keton_engine
    from app.model.decision import Decision, decide
    from app.model.dish_input import KetonDishInput
    from app.model.dish_text import dish_text
    from app.model.runtime import load_bundle
    from app.model.sources.text import dish_inputs

    runtime = load_bundle(bundle, batch_size=32, threads=0)
    card = json.loads((bundle / "model_card.json").read_text(encoding="utf-8"))
    engine = keton_engine(card)
    cache: dict[ParsedDish, str] = {}

    def classify(dishes: Sequence[ParsedDish]) -> list[str]:
        todo = list(dict.fromkeys(d for d in dishes if d not in cache))
        if todo:
            menu = Menu(
                venue_ref=VenueRef(source="scan", platform_id="ocr-eval"),
                currency="ILS",
                fetched_at=NOW,
                categories=[
                    MenuCategory(
                        id=f"c{i}",
                        name=d.category,
                        dishes=[
                            Dish(
                                id=f"d{i}",
                                name=d.name,
                                description=d.description,
                                price=0.0,
                                options=[],
                            )
                        ],
                    )
                    for i, d in enumerate(todo)
                ],
            )
            inputs = dish_inputs(menu)
            valid = [
                (i, x)
                for i, (_, x) in enumerate(inputs)
                if isinstance(x, KetonDishInput)
            ]
            decisions: list[Decision | None] = [None] * len(todo)
            if valid:
                logits = runtime.infer([dish_text(x) for _, x in valid])
                for (i, _), decision in zip(
                    valid, decide(logits, runtime.card_settings), strict=True
                ):
                    decisions[i] = decision
            analysis = compose_menu(
                menu, decisions, engine=engine, options=None, analysed_at=NOW
            )
            verdicts = {a.dish_id: a.verdict for a in analysis.dishes}
            for i, d in enumerate(todo):
                cache[d] = (
                    "invalid"
                    if decisions[i] is None
                    else verdicts.get(f"d{i}", "notADish")
                )
        return [cache[d] for d in dishes]

    return classify


def truth_as_parsed(menu: TruthMenu) -> list[ParsedDish]:
    """The truth dishes as Keton reads them (first language only)."""
    return [ParsedDish(d.category, d.name, d.description) for d in menu.dishes]


# --- the served reader (#506) ---------------------------------------------------


def grey_png(width: int, height: int, pixels: bytes) -> bytes:
    """``pixels`` (8-bit grey, rows top to bottom) as a PNG."""
    import struct
    import zlib

    def chunk(kind: bytes, body: bytes) -> bytes:
        crc = zlib.crc32(kind + body) & 0xFFFFFFFF
        return struct.pack(">I", len(body)) + kind + body + struct.pack(">I", crc)

    rows = b"".join(
        b"\x00" + pixels[row * width : (row + 1) * width] for row in range(height)
    )
    header = struct.pack(">IIBBBBB", width, height, 8, 0, 0, 0, 0)
    return (
        b"\x89PNG\r\n\x1a\n"
        + chunk(b"IHDR", header)
        + chunk(b"IDAT", zlib.compress(rows, 6))
        + chunk(b"IEND", b"")
    )


def shrink_picture(data: bytes, long_edge: int) -> bytes:
    """A picture shrunk, as the app's downscaler would, so its long side is
    at most ``long_edge`` pixels, in grey (a PNG); a PDF or a picture that
    cannot be wrapped is returned as it is."""
    from app.reading import images, pdf

    wrapped = images.image_pdf(data)
    if wrapped is None:
        return data
    scale = min(1.0, long_edge / max(wrapped.width, wrapped.height))
    with pdf.open_pdf(wrapped.pdf) as document:
        grey = None if document is None else pdf.render_grey(document, 0, scale)
    if grey is None:
        return data
    header_end = grey.pgm.index(b"255\n") + 4
    return grey_png(grey.width, grey.height, grey.pgm[header_end:])


def unit_bytes(root: Path, unit: dict[str, Any]) -> bytes:
    """A unit's page as the app would send it: the picture's bytes, or a PDF
    of only the unit's ``pages`` (1-based)."""
    data = (root / str(unit["path"])).read_bytes()
    pages = unit.get("pages")
    if not pages:
        return data
    import io

    import pypdfium2 as pdfium

    from app.reading.pdf import PDFIUM_LOCK

    with PDFIUM_LOCK:
        source = pdfium.PdfDocument(data)
        target = pdfium.PdfDocument.new()
        target.import_pages(source, [int(page) - 1 for page in pages])
        buffer = io.BytesIO()
        target.save(buffer)
        target.close()
        source.close()
    return buffer.getvalue()


def served_dishes(data: bytes, reader: Any) -> list[ParsedDish]:
    """The dishes ``/v1/scan`` reads in one page: ``reader`` (an
    ``app.reading.reader.PageReader``) then the structurer."""
    from app.reading.structure import structure

    menu = structure(reader.read([data]).pages, now=NOW)
    if menu is None:
        return []
    return [
        ParsedDish(category=c.name, name=d.name, description=d.description)
        for c in menu.categories
        for d in c.dishes
    ]


# --- the run ------------------------------------------------------------------


def _readers(texts: Path, wanted: str | None) -> list[str]:
    folders = sorted(p.name for p in texts.iterdir() if p.is_dir())
    names = [TRUTH_LINES, TRUTH_NAMES, *folders]
    if not wanted:
        return names
    keys = [k for k in wanted.split(",") if k]
    return [n for n in names if any(n.startswith(k) for k in keys)]


def _rate(hits: int, total: int) -> str:
    return "  -  " if total == 0 else f"{hits / total:5.1%}"


def _seconds(texts: Path, reader: str, menus: Sequence[str]) -> float | None:
    path = texts / reader / "_timing.json"
    if not path.is_file():
        return None
    timing = json.loads(path.read_text(encoding="utf-8"))
    pages = [s for m in menus for s in timing.get(m, [])]
    return sum(pages) / len(pages) if pages else None


def _is_picture(menu: TruthMenu) -> bool:
    return menu.kind in ("photo", "image", "synthetic-photo")


GROUPS: Final[dict[str, Callable[[TruthMenu], bool]]] = {
    "all": lambda m: True,
    "hebrew": lambda m: m.language == "he",
    "english": lambda m: m.language == "en",
    "pictures": _is_picture,
    "pdf pages": lambda m: m.kind == "pdf-page",
    "hebrew pictures": lambda m: m.language == "he" and _is_picture(m),
    "hebrew pdf pages": lambda m: m.language == "he" and m.kind == "pdf-page",
}
"""The menus each total in the report covers (a picture is an image, a
photo or a synthetic photo)."""


def _served_readers(
    a: argparse.Namespace,
) -> list[tuple[str, Callable[[TruthMenu], list[ParsedDish] | None]]]:
    """``served`` (and ``served-<long edge>``): each unit's page read by
    ``app.reading``, timed into ``timings``."""
    from app.reading.reader import PageReader
    from app.reading.tesseract import configured

    units = {str(u["id"]): u for u in json.loads(a.units.read_text(encoding="utf-8"))}
    root = a.units.parent
    reader = PageReader(
        tesseract=configured(a.tesseract or "", a.tessdata or "", 120.0),
        word_fix=a.word_fix,
    )
    name = "served" if a.long_edge is None else f"served-{a.long_edge}"
    if a.word_fix:
        name += "+wordfix"

    def read(menu: TruthMenu) -> list[ParsedDish] | None:
        unit = units.get(menu.id)
        if unit is None:
            return None
        data = unit_bytes(root, unit)
        if a.long_edge is not None:
            data = shrink_picture(data, a.long_edge)
        started = time.perf_counter()
        dishes = served_dishes(data, reader)
        TIMINGS.setdefault(name, {})[menu.id] = time.perf_counter() - started
        return dishes

    return [(name, read)]


TIMINGS: dict[str, dict[str, float]] = {}
"""Seconds per menu of each served reader, filled as it reads."""


def _text_readers(
    a: argparse.Namespace,
) -> list[tuple[str, Callable[[TruthMenu], list[ParsedDish] | None]]]:
    """Every reader folder of ``--texts`` (and the two truth readers), each
    file cleaned and repaired as the flags ask, then parsed."""

    def reader_of(reader: str) -> Callable[[TruthMenu], list[ParsedDish] | None]:
        def read(m: TruthMenu) -> list[ParsedDish] | None:
            if reader in (TRUTH_LINES, TRUTH_NAMES):
                text = truth_lines(m, descriptions=reader == TRUTH_LINES)
            else:
                path = a.texts / reader / f"{m.id}.txt"
                if not path.is_file():
                    return None
                text = path.read_text(encoding="utf-8")
            if not a.raw:
                text = clean_ocr(text)
            if a.reflow:
                text = reflow_prices(text)
            if a.join:
                text = join_descriptions(text)
            return parse_text(text)

        return read

    return [(reader, reader_of(reader)) for reader in _readers(a.texts, a.readers)]


def _dump(folder: Path, menu: TruthMenu, parsed: Sequence[ParsedDish]) -> None:
    folder.mkdir(parents=True, exist_ok=True)
    lines: list[str] = []
    category: str | None = None
    for dish in parsed:
        if dish.category != category:
            category = dish.category
            lines += ["", f"## {category}"]
        lines.append(f"- {dish.name}")
        if dish.description:
            lines.append(f"    {dish.description}")
    (folder / f"{menu.id}.txt").write_text("\n".join(lines).strip() + "\n", "utf-8")


def main(argv: Sequence[str] | None = None) -> int:
    """Score every reader; 0 on success, 2 on a usage error."""
    parser = argparse.ArgumentParser(description=(__doc__ or "").split("\n", 1)[0])
    parser.add_argument("--truth", type=Path, required=True)
    parser.add_argument("--texts", type=Path)
    parser.add_argument("--bundle", type=Path, required=True)
    parser.add_argument("--readers", help="comma list of reader names or prefixes")
    parser.add_argument("--out", type=Path)
    parser.add_argument("--raw", action="store_true", help="do not clean the text")
    parser.add_argument(
        "--reflow", action="store_true", help="move lone prices (reflow_prices)"
    )
    parser.add_argument("--join", action="store_true", help="join wrapped descriptions")
    parser.add_argument("--show", help="menu id: print its matches per reader")
    parser.add_argument(
        "--served", action="store_true", help="read the units through app.reading"
    )
    parser.add_argument("--units", type=Path, help="units.json (with --served)")
    parser.add_argument("--tesseract", help="Tesseract's executable (with --served)")
    parser.add_argument(
        "--tessdata",
        help="Tesseract's models (with --served); default: the server's, "
        "tessdata_best from backend/tessdata_best (#571)",
    )
    parser.add_argument(
        "--long-edge", type=int, help="shrink pictures first, as the app does"
    )
    parser.add_argument("--dump", type=Path, help="write each menu's dishes here")
    parser.add_argument(
        "--word-fix", action="store_true", help="SCAN_WORD_FIX on (with --served)"
    )
    a = parser.parse_args(argv)
    if a.served and a.units is None:
        print("--served needs --units", file=sys.stderr)
        return 2
    if not a.served and a.texts is None:
        print("--texts is required without --served", file=sys.stderr)
        return 2
    suffix = ("+reflow" if a.reflow else "") + ("+join" if a.join else "")
    if a.served:
        suffix = ""

    truths = load_truths(a.truth)
    if not truths:
        print(f"no truth files in {a.truth}", file=sys.stderr)
        return 2
    classify = keton_classifier(a.bundle)
    truth_verdicts = {m.id: classify(truth_as_parsed(m)) for m in truths}
    report: dict[str, Any] = {"menus": {}, "readers": {}}
    for m in truths:
        report["menus"][m.id] = {
            "language": m.language,
            "kind": m.kind,
            "dishes": len(m.dishes),
            "verdicts": dict(Counter(truth_verdicts[m.id])),
        }

    readers = _served_readers(a) if a.served else _text_readers(a)
    for reader, read in readers:
        per_menu: dict[str, Any] = {}
        totals = {name: UnitScore() for name in GROUPS}
        seen: list[TruthMenu] = []
        for m in truths:
            maybe_parsed = read(m)
            if maybe_parsed is None:
                continue
            parsed = maybe_parsed
            if a.dump is not None:
                _dump(a.dump / reader, m, parsed)
            score, matches = score_unit(
                m, parsed, truth_verdicts[m.id], classify(parsed)
            )
            seen.append(m)
            per_menu[m.id] = score.as_dict()
            for name, belongs in GROUPS.items():
                if belongs(m):
                    totals[name].add(score)
            if a.show == m.id:
                print(f"--- {reader} / {m.id}")
                for match in matches:
                    print(
                        f"  {match.how:9} {match.score:.2f} "
                        f"{m.dishes[match.truth].name!r} <- "
                        f"{parsed[match.parsed].name!r}"
                    )
        if not seen:
            continue

        def seconds_of(ids: Sequence[str], name: str = reader) -> float | None:
            if name in TIMINGS:
                spent = [TIMINGS[name][i] for i in ids if i in TIMINGS[name]]
                return sum(spent) / len(spent) if spent else None
            return None if a.texts is None else _seconds(a.texts, name, ids)

        seconds = seconds_of([m.id for m in seen])
        groups: dict[str, Any] = {}
        for name, s in totals.items():
            if s.truth:
                ids = [m.id for m in seen if GROUPS[name](m)]
                groups[name] = {
                    **s.as_dict(),
                    "menus": len(ids),
                    "seconds_per_page": seconds_of(ids),
                }
        report["readers"][reader + suffix] = {
            "menus": per_menu,
            "groups": groups,
            "seconds_per_page": seconds,
        }
        t = totals["all"]
        print(
            f"{reader + suffix:34} menus {len(seen):2}"
            f"  rec {_rate(t.recovered, t.truth)}"
            f"  named {_rate(t.named, t.truth)}  exact {_rate(t.exact, t.truth)}"
            f"  desc {_rate(t.description_attached, t.with_description)}"
            f"  junk {sum(t.junk.values()):4}/{t.parsed:<4}"
            f"  keton {_rate(t.keton_same, t.truth)}"
            f"  s/page {seconds if seconds is None else round(seconds, 2)}",
            flush=True,
        )
        if a.served:
            rows = [(m.id, per_menu[m.id]) for m in seen]
            rows += [(f"[{name}]", g) for name, g in groups.items()]
            for label, s in rows:
                print(
                    f"    {label:26} rec {s['recovered']:3}/{s['truth']:<3}"
                    f"  desc {s['description_attached']:3}/{s['with_description']:<3}"
                    f"  junk {s['junk']:3} (shown {s['junk_shown']:3})"
                    f"  keton {s['keton_same']:3}/{s['truth']:<3}",
                    flush=True,
                )
    if a.out is not None:
        a.out.write_text(json.dumps(report, ensure_ascii=False, indent=1), "utf-8")
    return 0


if __name__ == "__main__":
    sys.exit(main())
