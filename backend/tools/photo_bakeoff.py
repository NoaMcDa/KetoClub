"""Measure which model copies a menu photo best and cheapest (#836, #850).

The second half of the model check: ``fact_bakeoff.py`` asks a model what is
in a dish, this asks it only to copy the dishes off a photograph. A model is
sent each request's photos with ``app/facts_bakeoff/photo_prompt.md``, and
its copy is compared with a hand transcription, word by word::

    cd backend
    uv run python tools/photo_bakeoff.py --photos photos.jsonl \\
        --models gemini-3.1-flash-lite,gemini-3.5-flash-lite --dry-run
    uv run python tools/photo_bakeoff.py --photos photos.jsonl \\
        --reply claude-haiku-5-5=haiku.json

``photos.jsonl`` holds one photograph a line; photos with the same
``request`` go out together, in the file's order::

    {"request": "a", "photo": "one.jpg", "kind": "phone",
     "dishes": [{"name": "...", "description": "...", "price": "48"}]}

``--reply NAME=FILE`` scores answers somebody already has (a model run by
hand, or the free reader): a JSON object from each request to its reply.

It spends real money and shares ``fact_bakeoff.py``'s two locks:
``--max-usd`` stops before the request that could pass it, and
``--max-requests`` counts together with the dish check, over every run,
retries included. Keys come from the environment only. The photographs, the
transcriptions and the reports are the owner's: they stay in the git-ignored
``bakeoff_work/`` and are never committed. The server never runs this, and
the tests mock every request.
"""

import argparse
import base64
import json
import os
import re
import sys
from collections.abc import Callable, Iterable, Mapping, Sequence
from dataclasses import dataclass, field
from pathlib import Path
from typing import Any, Final, TextIO

import httpx

from app.facts_bakeoff.cost import Budget
from app.facts_bakeoff.request_cap import (
    DEFAULT_MAX_REQUESTS,
    SLOTS_DIR,
    RequestCap,
    RequestCapReached,
)
from app.facts_model.cost import estimate_tokens, request_usd
from app.facts_model.prices import (
    PRICES_PATH,
    ModelEntry,
    PriceTableError,
    load_prices,
    pick,
)
from app.facts_model.providers import MissingSecret, destination, send

sys.path.insert(0, str(Path(__file__).resolve().parent))
from ocr_eval import (  # noqa: E402
    ParsedDish,
    TruthDish,
    match_dishes,
    normalise,
    similarity,
)

PROMPT: Final = Path(__file__).parents[1] / "app/facts_bakeoff/photo_prompt.md"
TOKENS_PER_PHOTO: Final = 1_120
"""What Gemini 3 counts for one image at its default resolution."""

GUARD_TOKENS_PER_PHOTO: Final = 5_000
"""The spending guard's high guess, above Claude's largest image (4,784)."""

TOKENS_PER_DISH: Final = 90
WORD_MATCH: Final = 0.8
"""How alike two words must be to count as the same word misread."""

DANGER_WORDS: Final = (
    "חלב חמאה שמנת גבינה גבינת גבינות פרמזן מוצרלה פטה יוגורט לאבנה ריקוטה "
    "מסקרפונה בשמל קמח לחם לחמניה פיתה פסטה פנקו קוסקוס בורגול סולת סויה "
    "שרימפס קלמרי סרטן סרטנים צדפות לובסטר מולים דג דגים סלמון טונה אנשובי "
    "בשר בקר עוף הודו כבש טלה חזיר בייקון נקניק פרוסציוטו שוק ביצה ביצים דבש "
    "butter cream cheese milk flour bread pasta shrimp calamari crab fish "
    "bacon ham beef chicken lamb egg honey"
)
"""Words whose loss could turn "doesn't fit" into "fits"."""

_DANGER: Final = frozenset(normalise(DANGER_WORDS).split())
_PREFIXES: Final = "והבלמכש"
_TYPES: Final = {".jpg": "image/jpeg", ".jpeg": "image/jpeg", ".png": "image/png"}


class InputError(Exception):
    """A file or a setting the run cannot start with."""


@dataclass(frozen=True)
class Photo:
    """One photograph and its hand transcription."""

    path: Path
    kind: str
    dishes: tuple[TruthDish, ...]
    prices: tuple[str, ...]


@dataclass(frozen=True)
class PhotoRequest:
    """The photographs that go out in one request, as pages 1, 2, ..."""

    id: str
    photos: tuple[Photo, ...]


def read_photos(path: Path) -> list[PhotoRequest]:
    """The requests of ``path``, checked before anything is sent."""
    grouped: dict[str, list[Photo]] = {}
    lines = path.read_text(encoding="utf-8").splitlines()
    for number, line in enumerate(lines, start=1):
        if not line.strip():
            continue
        try:
            row = json.loads(line)
            image = path.parent / row["photo"]
            dishes = row["dishes"]
            photo = Photo(
                path=image,
                kind=str(row.get("kind", "")),
                dishes=tuple(
                    TruthDish("", d["name"], d.get("description", "")) for d in dishes
                ),
                prices=tuple(str(d.get("price", "")) for d in dishes),
            )
            request = str(row["request"])
        except (KeyError, TypeError, ValueError, AttributeError) as error:
            raise InputError(
                f"{path.name} line {number}: {type(error).__name__}"
            ) from error
        if image.suffix.lower() not in _TYPES or not image.is_file():
            raise InputError(f"{path.name} line {number}: no JPEG or PNG there")
        if not photo.dishes:
            raise InputError(f"{path.name} line {number}: no dishes to compare with")
        grouped.setdefault(request, []).append(photo)
    if not grouped:
        raise InputError(f"{path.name} names no photograph")
    return [PhotoRequest(key, tuple(photos)) for key, photos in grouped.items()]


# --- the request ----------------------------------------------------------------


def photo_body(
    entry: ModelEntry, system: str, request: PhotoRequest, max_output_tokens: int
) -> dict[str, Any]:
    """The JSON body that asks ``entry`` to copy ``request``'s photos.

    Image parts follow https://ai.google.dev/gemini-api/docs/image-understanding
    (``inlineData``) and https://platform.claude.com/docs/en/build-with-claude/vision
    (a base64 ``image`` block).
    """
    images = [
        (
            _TYPES[photo.path.suffix.lower()],
            base64.b64encode(photo.path.read_bytes()).decode("ascii"),
        )
        for photo in request.photos
    ]
    ask = f"Copy the dishes from these {len(images)} photographs."
    if entry.provider == "gemini":
        config: dict[str, Any] = {
            "maxOutputTokens": max_output_tokens,
            "responseMimeType": "application/json",
        }
        if entry.effort is not None:
            config["thinkingConfig"] = {"thinkingLevel": entry.effort}
        parts: list[dict[str, Any]] = [
            {"inlineData": {"mimeType": kind, "data": data}} for kind, data in images
        ]
        return {
            "systemInstruction": {"parts": [{"text": system}]},
            "contents": [{"role": "user", "parts": [*parts, {"text": ask}]}],
            "generationConfig": config,
        }
    if entry.provider == "anthropic":
        blocks: list[dict[str, Any]] = [
            {
                "type": "image",
                "source": {"type": "base64", "media_type": kind, "data": data},
            }
            for kind, data in images
        ]
        body: dict[str, Any] = {
            "model": entry.model,
            "max_tokens": max_output_tokens,
            "system": system,
            "messages": [
                {"role": "user", "content": [*blocks, {"type": "text", "text": ask}]}
            ],
        }
        if entry.effort is not None:
            body["output_config"] = {"effort": entry.effort}
        return body
    raise InputError(f"{entry.name}: photographs are not built for {entry.provider}")


def estimated_usd(entry: ModelEntry, system: str, request: PhotoRequest) -> float:
    """A guess at one request, for the dry run."""
    dishes = sum(len(photo.dishes) for photo in request.photos)
    tokens = estimate_tokens(system) + TOKENS_PER_PHOTO * len(request.photos)
    return request_usd(entry, tokens, dishes * TOKENS_PER_DISH)


def guard_usd(
    entry: ModelEntry, system: str, request: PhotoRequest, max_output_tokens: int
) -> float:
    """The high guess the spending guard asks with."""
    tokens = 2 * estimate_tokens(system) + GUARD_TOKENS_PER_PHOTO * len(request.photos)
    return request_usd(entry, tokens, max_output_tokens)


# --- the reply ------------------------------------------------------------------


@dataclass(frozen=True)
class ReadDish:
    """One dish a model copied."""

    page: int
    dish: ParsedDish
    price: str


def read_copy(text: str | None) -> list[ReadDish] | None:
    """A reply's dishes; ``None`` when it is not the JSON that was asked
    for. Never raises: a dish that is not an object, or has no name, is
    left out."""
    match = re.search(r"\{.*\}", text or "", re.DOTALL)
    if match is None:
        return None
    try:
        rows = json.loads(match[0]).get("dishes")
    except ValueError:
        return None
    if not isinstance(rows, list):
        return None
    dishes: list[ReadDish] = []
    for row in rows:
        if not isinstance(row, dict) or not isinstance(row.get("name"), str):
            continue
        options = row.get("options")
        extra = options if isinstance(options, list) else []
        text_parts = [row.get("description"), *extra]
        page = row.get("page")
        dishes.append(
            ReadDish(
                page=page if isinstance(page, int) else 1,
                dish=ParsedDish(
                    "",
                    row["name"],
                    " ".join(p for p in text_parts if isinstance(p, str)),
                ),
                price=str(row.get("price") or ""),
            )
        )
    return dishes


# --- the score ------------------------------------------------------------------


def _words(*texts: str) -> list[str]:
    return [w for w in normalise(" ".join(texts)).split() if not w.isdigit()]


def _is_danger(word: str) -> bool:
    return word in _DANGER or (word[:1] in _PREFIXES and word[1:] in _DANGER)


@dataclass
class Score:
    """What a model got right over the photographs it was asked about."""

    dishes: int = 0
    found: int = 0
    exact_names: int = 0
    invented_dishes: int = 0
    """Copied dishes that match nothing on the page."""

    words: int = 0
    lost_words: int = 0
    """Words on the page the copy does not have, misread ones included."""

    invented_words: int = 0
    """Words of a found dish that are not on the page in any spelling."""

    danger_words: int = 0
    lost_danger: list[str] = field(default_factory=list)
    prices: int = 0
    right_prices: int = 0
    unread_requests: int = 0
    usd: float = 0.0
    seconds: list[float] = field(default_factory=list)

    def add(self, photo: Photo, read: Sequence[ReadDish]) -> None:
        """Counts one photograph's copy against its transcription."""
        parsed = [item.dish for item in read]
        matches = {m.truth: m.parsed for m in match_dishes(photo.dishes, parsed)}
        self.dishes += len(photo.dishes)
        self.found += len(matches)
        self.invented_dishes += len(parsed) - len(matches)
        for index, truth in enumerate(photo.dishes):
            wanted = _words(truth.name, truth.description)
            copy = read[matches[index]] if index in matches else None
            got = _words(copy.dish.name, copy.dish.description) if copy else []
            self.words += len(wanted)
            missing = [word for word in wanted if word not in got]
            self.lost_words += len(missing)
            self.danger_words += sum(map(_is_danger, wanted))
            self.lost_danger += [word for word in missing if _is_danger(word)]
            self.invented_words += sum(
                1
                for word in got
                if all(similarity(word, w) < WORD_MATCH for w in wanted)
            )
            if copy and normalise(copy.dish.name) == normalise(truth.name):
                self.exact_names += 1
            price = _number(photo.prices[index])
            if price is not None:
                self.prices += 1
                self.right_prices += copy is not None and _number(copy.price) == price

    def as_json(self) -> dict[str, Any]:
        """The numbers, with no word of any menu but the lost danger words'
        count."""
        return {
            "dishes": self.dishes,
            "found": self.found,
            "exact_names": self.exact_names,
            "invented_dishes": self.invented_dishes,
            "words": self.words,
            "lost_words": self.lost_words,
            "invented_words": self.invented_words,
            "danger_words": self.danger_words,
            "lost_danger_words": len(self.lost_danger),
            "prices": self.prices,
            "right_prices": self.right_prices,
            "unread_requests": self.unread_requests,
            "usd": round(self.usd, 6),
            "seconds": [round(s, 2) for s in self.seconds],
        }


def _number(price: str) -> float | None:
    match = re.search(r"\d+(?:[.,]\d+)?", price)
    return float(match[0].replace(",", ".")) if match else None


def add_reply(score: Score, request: PhotoRequest, text: str | None) -> None:
    """Counts one reply; one that cannot be read loses every dish."""
    copied = read_copy(text)
    if copied is None:
        score.unread_requests += 1
    for page, photo in enumerate(request.photos, start=1):
        score.add(photo, [d for d in copied or [] if d.page == page])


# --- the run --------------------------------------------------------------------


def run_model(
    entry: ModelEntry,
    requests: Iterable[PhotoRequest],
    system: str,
    *,
    client: httpx.Client,
    env: Mapping[str, str],
    budget: Budget,
    max_output_tokens: int,
    timeout: float,
    say: Callable[[str], None],
    replies: dict[str, str | None],
) -> Score | None:
    """Sends every request to ``entry``. ``None`` when it stopped before the
    last one, because half a run is not a result to compare."""
    score = Score()
    try:
        destination(entry, env)
        for request in requests:
            guard = guard_usd(entry, system, request, max_output_tokens)
            if not budget.allows(guard):
                say(f"{entry.name}: stopped by the ${budget.max_usd:.2f} limit")
                return None
            body = photo_body(entry, system, request, max_output_tokens)
            outcome = send(client, entry, body, env, timeout=timeout)
            if outcome.reply is None:
                error = outcome.error or "failed"
                if error.startswith("network"):
                    budget.spend(guard)
                say(f"{entry.name}: {request.id} failed, {error}")
                return None
            reply = outcome.reply
            cost = request_usd(entry, reply.input_tokens, reply.output_tokens)
            budget.spend(cost if reply.usage_reported else guard)
            score.usd += cost
            score.seconds.append(outcome.seconds)
            replies[request.id] = reply.text
            add_reply(score, request, reply.text)
            say(f"{entry.name}: {request.id} answered, ${budget.spent:.4f} so far")
    except (MissingSecret, RequestCapReached) as stopped:
        say(f"{entry.name}: {stopped}")
        return None
    return score


def table(scores: Mapping[str, Score]) -> str:
    """The comparison, as Markdown."""
    lines = [
        "| Model | Dishes found | Exact names | Invented dishes | Words lost "
        "| Words invented | Danger words lost | Right prices | Cost |",
        "|---|---|---|---|---|---|---|---|---|",
    ]
    for name, s in scores.items():
        lines.append(
            f"| {name} | {s.found}/{s.dishes} | {s.exact_names}/{s.dishes} "
            f"| {s.invented_dishes} | {s.lost_words}/{s.words} | {s.invented_words} "
            f"| {len(s.lost_danger)}/{s.danger_words} "
            f"| {s.right_prices}/{s.prices} | ${s.usd:.4f} |"
        )
    return "\n".join(lines)


def parser() -> argparse.ArgumentParser:
    """The command line."""
    p = argparse.ArgumentParser(prog="photo_bakeoff.py", description="See the module.")
    p.add_argument("--photos", type=Path, required=True, help="photos.jsonl")
    p.add_argument("--models", default="", help="names from the price table")
    p.add_argument("--reply", action="append", default=[], metavar="NAME=FILE")
    p.add_argument("--prices", type=Path, default=PRICES_PATH)
    p.add_argument("--out", type=Path, default=Path("bakeoff_work/photos"))
    p.add_argument("--max-usd", type=float, default=0.20)
    p.add_argument("--max-requests", type=int, default=DEFAULT_MAX_REQUESTS)
    p.add_argument("--max-output-tokens", type=int, default=8000)
    p.add_argument("--timeout", type=float, default=300.0)
    p.add_argument("--dry-run", action="store_true", help="send nothing; estimate")
    return p


def main(
    argv: list[str] | None = None,
    *,
    env: Mapping[str, str] | None = None,
    out: TextIO | None = None,
    slots_dir: Path = SLOTS_DIR,
) -> int:
    """Runs the photo check. 0 when it finished, 1 when a model stopped
    early, 2 on a usage error."""
    env = os.environ if env is None else env
    stream = sys.stdout if out is None else out
    args = parser().parse_args(argv)

    def say(line: str) -> None:
        print(line, file=stream)

    scores: dict[str, Score] = {}
    stopped = False
    try:
        requests = read_photos(args.photos)
        system = PROMPT.read_text(encoding="utf-8")
        names = [name.strip() for name in args.models.split(",") if name.strip()]
        entries = pick(load_prices(args.prices), names) if names else []
        for entry in entries:
            photo_body(entry, system, requests[0], args.max_output_tokens)
        if args.max_usd < 0 or args.max_requests < 0:
            raise InputError("a limit must not be negative")
        for pair in args.reply:
            name, sep, file = pair.partition("=")
            if not sep:
                raise InputError("--reply takes NAME=FILE")
            saved = json.loads(Path(file).read_text(encoding="utf-8"))
            scores[name] = Score()
            for request in requests:
                answer = saved.get(request.id)
                text = answer if isinstance(answer, str) else json.dumps(answer)
                add_reply(scores[name], request, text)
    except (InputError, PriceTableError, OSError, ValueError, AttributeError) as error:
        say(f"error: {error}")
        return 2
    cap = RequestCap(slots_dir, args.max_requests)
    if args.dry_run:
        say("DRY RUN: nothing is sent. Dollars are estimates.")
        for entry in entries:
            total = sum(estimated_usd(entry, system, r) for r in requests)
            host = httpx.URL(entry.base_url).host
            say(
                f"{entry.name}: {len(requests)} requests, about ${total:.4f}; "
                f"{cap.used(host)} of {args.max_requests} already sent to {host}"
            )
        return 0
    args.out.mkdir(parents=True, exist_ok=True)
    with httpx.Client(event_hooks={"request": [cap.claim]}) as http:
        budget = Budget(args.max_usd)
        for entry in entries:
            replies: dict[str, str | None] = {}
            score = run_model(
                entry,
                requests,
                system,
                client=http,
                env=env,
                budget=budget,
                max_output_tokens=args.max_output_tokens,
                timeout=args.timeout,
                say=say,
                replies=replies,
            )
            (args.out / f"replies_{entry.name}.json").write_text(
                json.dumps(replies, ensure_ascii=False, indent=1), encoding="utf-8"
            )
            if score is None:
                stopped = True
            else:
                scores[entry.name] = score
    report = {name: score.as_json() for name, score in scores.items()}
    (args.out / "report.json").write_text(
        json.dumps(report, ensure_ascii=False, indent=2), encoding="utf-8"
    )
    say(table(scores))
    return 1 if stopped else 0


if __name__ == "__main__":
    sys.exit(main())
