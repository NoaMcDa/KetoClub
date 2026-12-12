"""Surya 2.5, the second reader for photographed pages (#561, #564).

Off by default (``SCAN_PHOTO_READER=tesseract``): nothing here runs unless
``SCAN_PHOTO_READER=surya``. The photo bake-off chose Surya 2.5 with small
pictures scaled up first: 64% of the owner's photos' dishes judged as a
hand transcription is (45% as given), against 41% for the served Tesseract
reading. It takes minutes a page on a CPU, so ``POST /v1/scan`` never waits
for it: the background job (#567) calls :meth:`SuryaReader.read` from a
worker thread, one page at a time.

How one picture is read:

1. **Scaled up.** The picture is decoded through PDFium in colour
   (:mod:`app.reading.images` wraps it as a one-page PDF), scaled up until
   its short side reaches 2400 px, at most 3x (#505's ``surya-up``), then
   fitted to the size Surya's own client sends: at most 3072 x 2048 pixels
   in area, each side a multiple of 28 (:func:`fit_size`). It is sent as a
   PNG.
2. **One request** to a ``llama-server`` serving Surya at
   ``SURYA_SERVER_URL``: an OpenAI-style chat completion with the picture
   and Surya's full-page prompt, the request Surya's own client makes in
   full-page mode. The backend never starts that server, and imports no
   part of ``surya-ocr``: the request and its reply format are copied here.
   The HTTP itself is done by the server object the reader is given
   (:class:`app.services.surya_server.HttpSuryaServer`), so nothing under
   ``app.reading`` touches the network.
3. **Its blocks.** Surya answers each block of the page with a label and a
   box (``<|Text|><|71|><|33|><|143|><|45|>`` then the block's HTML, or the
   older ``<div data-label data-bbox>``), in reading order. Each block's HTML
   becomes plain lines (:func:`html_lines`) and its box pixels of the
   picture sent (:mod:`app.reading.surya_blocks`). Figures and images are
   dropped.
4. **A rejected request is retried once** (the bake-off lost 12 of Surya's
   blocks to llama-server's HTTP 500 "does not match the expected
   peg-native format", each a silent hole). The retry asks the server to
   stop at Surya's end marker, which is what that server failed to parse.
   Rejected twice, or past ``SURYA_PAGE_TIMEOUT_SECONDS``, the page is read
   by Tesseract instead, one block a line, each ``from_tesseract``, and the
   page is marked ``partly_read``: never dropped silently. A reply cut off
   by the token limit keeps what it read and is marked partly read too.
5. **The loop guard** (:mod:`app.reading.loop_guard`, #566) runs on every
   page before it is returned.

:func:`surya_menu` turns the pages into dishes through the paste parser
(``app.keto.text_menu``, unchanged): the bake-off's baseline, which the
served path does not call. The served path (``app.services.surya_improver``) uses
#569's structurer by position instead.

Synchronous, and :meth:`SuryaReader.read` never raises. No picture or line
read is logged: the log carries counts and outcomes only.
"""

import base64
import html
import logging
import re
import struct
import subprocess
import threading
import time
import zlib
from collections.abc import Callable, Sequence
from dataclasses import dataclass
from datetime import datetime
from typing import Any, Final, Literal, Protocol

import numpy as np

from app.keto import text_menu
from app.keto.models import Menu
from app.reading import images, pdf
from app.reading.images import _lanczos_taps
from app.reading.loop_guard import guard_page
from app.reading.reader import PageReader
from app.reading.structure import reading_order
from app.reading.surya_blocks import SuryaBlock, SuryaPage
from app.reading.tesseract import Runner, Tesseract
from app.reading.words import Word, has_hebrew

logger = logging.getLogger("ketoclub.reading")

# --- the request Surya's own client makes (surya-ocr 0.24.0) --------------------

MODEL: Final = "datalab-to/surya-ocr-2.5"
"""The model name Surya's client sends; llama-server answers with whatever
it serves (the bake-off started it with ``--alias`` this name)."""

FULL_PAGE_PROMPT: Final = (
    "OCR this image to HTML. Each block is a div with data-label and data-bbox "
    "(x0 y0 x1 y1, normalized 0-1000)."
)
"""Surya's ``HIGH_ACCURACY_BBOX_PROMPT``, word for word: the model's
training-time contract."""

MAX_TOKENS: Final = 12288
"""Surya's ``SURYA_MAX_TOKENS_FULL_PAGE``."""

TEMPERATURE: Final = 0.0
TOP_P: Final = 0.1
"""Surya's client's defaults: greedy."""

END_MARKERS: Final = ("<|im_end!>", "<|im_end|>", "<|endoftext|>")
"""What a ``llama-server --special`` leaves at the end of Surya's reply."""

RETRY_STOP: Final = ["<|im_end!>"]
"""Sent on the retry only: the bake-off's HTTP 500s were llama-server
failing to parse this marker at the end of Surya's reply."""

BOX_SCALE: Final = 1000.0
"""Surya's boxes are 0-1000 of the picture's width and height."""

MAX_PIXELS: Final = 3072 * 2048
MIN_PIXELS: Final = 1792 * 28
GRID: Final = 28
"""Surya's client's ``scale_to_fit``: the area bounds and the grid each
side is rounded to."""

BLOCK_LABELS: Final = (
    "Caption",
    "Footnote",
    "Equation-Block",
    "List-Group",
    "Page-Header",
    "Page-Footer",
    "Image",
    "Section-Header",
    "Table",
    "Text",
    "Complex-Block",
    "Code-Block",
    "Form",
    "Table-Of-Contents",
    "Figure",
    "Chemical-Block",
    "Diagram",
    "Bibliography",
    "Blank-Page",
    "Picture",
)
"""Every label that can head one of Surya 2.5's blocks."""

SKIPPED_LABELS: Final = frozenset(
    {"figure", "image", "picture", "diagram", "blank-page"}
)
"""Blocks Surya does not read as text (its ``SKIP_OCR_LABELS``)."""


# --- the server's replies ---------------------------------------------------------


@dataclass(frozen=True, slots=True)
class Completion:
    """The server answered: Surya's reply text and why it stopped
    (``stop``, or ``length`` when the token limit cut it)."""

    content: str
    finish_reason: str | None = None


@dataclass(frozen=True, slots=True)
class Rejected:
    """The server refused or could not be reached: its HTTP status, or
    ``None`` when no answer came (connection refused, a body that is not a
    completion)."""

    status: int | None = None


@dataclass(frozen=True, slots=True)
class TimedOut:
    """No answer within the time the request was given."""


ServerReply = Completion | Rejected | TimedOut
"""What one request to the Surya server gave."""


class SuryaServer(Protocol):
    """Sends one chat-completion request to a Surya server. Never raises."""

    def complete(self, payload: dict[str, Any], timeout: float) -> ServerReply:
        """``payload`` posted as JSON to the server's
        ``/v1/chat/completions``, waiting at most ``timeout`` seconds."""
        ...


# --- the result -------------------------------------------------------------------

Outcome = Literal["surya", "truncated", "tesseract", "unread"]
"""How a page was read: by Surya; by Surya, cut off at the token limit; by
Tesseract in Surya's place; or not at all."""

OUTCOMES: Final[tuple[Outcome, ...]] = ("surya", "truncated", "tesseract", "unread")


@dataclass(frozen=True, slots=True)
class SuryaRead:
    """One page as :meth:`SuryaReader.read` gives it.

    ``page`` is after the loop guard; ``lines_removed`` and
    ``lines_shortened`` are what the guard did to it. ``outcome`` says how
    it was read and ``attempts`` how many requests Surya was sent (0 to 2).
    ``page.partly_read`` is true unless ``outcome`` is ``surya``."""

    page: SuryaPage
    outcome: Outcome
    attempts: int
    lines_removed: int = 0
    lines_shortened: int = 0


class SuryaCounters:
    """Counts over every page read since the process started (#566's
    "the metrics count removed lines"): pages by outcome, requests,
    retries, lines the loop guard removed or shortened, and pages the
    readability gate kept from the reader (#565, counted by the improver). Thread-safe:
    the reader runs in worker threads. Numbers only, never text."""

    def __init__(self) -> None:
        self._lock = threading.Lock()
        self._pages: dict[str, int] = dict.fromkeys(OUTCOMES, 0)
        self._requests = 0
        self._retries = 0
        self._removed = 0
        self._shortened = 0
        self._skipped: dict[str, int] = {"too_small": 0, "no_text": 0}

    def count(self, read: SuryaRead) -> None:
        """One page read."""
        with self._lock:
            self._pages[read.outcome] += 1
            self._requests += read.attempts
            self._retries += max(read.attempts - 1, 0)
            self._removed += read.lines_removed
            self._shortened += read.lines_shortened

    def count_skipped(self, readability: str) -> None:
        """One page the readability gate (#565) kept from the reader:
        ``too_small`` or ``no_text`` (any other answer is not counted)."""
        with self._lock:
            if readability in self._skipped:
                self._skipped[readability] += 1

    def snapshot(self) -> dict[str, Any]:
        """``{"pages": {outcome: n}, "requests", "retries",
        "loop_guard_lines_removed", "loop_guard_lines_shortened",
        "skipped_too_small", "skipped_no_text"}``."""
        with self._lock:
            return {
                "pages": dict(self._pages),
                "requests": self._requests,
                "retries": self._retries,
                "loop_guard_lines_removed": self._removed,
                "loop_guard_lines_shortened": self._shortened,
                "skipped_too_small": self._skipped["too_small"],
                "skipped_no_text": self._skipped["no_text"],
            }


# --- the reader ------------------------------------------------------------------


@dataclass(frozen=True, slots=True)
class Picture:
    """A picture ready for Surya: a PNG of ``width`` x ``height`` pixels."""

    png: bytes
    width: int
    height: int


class SuryaReader:
    """Reads one picture at a time with Surya; see the module docstring.

    ``server`` sends the requests; ``timeout_seconds`` bounds both attempts
    at one page together; ``tesseract`` (``None`` when none is configured)
    and ``runner`` read a page Surya could not; ``clock`` is
    :func:`time.monotonic` (a fake in tests). Building one starts nothing.
    """

    def __init__(
        self,
        server: SuryaServer,
        *,
        timeout_seconds: float,
        tesseract: Tesseract | None,
        runner: Runner = subprocess.run,
        clock: Callable[[], float] = time.monotonic,
    ) -> None:
        self.server = server
        self.timeout_seconds = timeout_seconds
        self.tesseract = tesseract
        self.runner = runner
        self.clock = clock
        self.counters = SuryaCounters()

    def read(self, page_number: int, image: bytes) -> SuryaRead:
        """The picture ``image`` (a JPEG or PNG's bytes; anything else goes
        to Tesseract) read as scan page ``page_number``, loop-guarded.
        Never raises."""
        try:
            picture = prepare(image)
        except Exception:  # A picture PDFium or numpy chokes on.
            logger.warning("surya outcome=pictureFailed")
            picture = None
        attempts = 0
        page: SuryaPage | None = None
        outcome: Outcome = "surya"
        if picture is not None:
            try:
                reply, attempts = self._ask(picture)
                if isinstance(reply, Completion):
                    truncated = reply.finish_reason == "length"
                    page = SuryaPage(
                        page_number,
                        float(picture.width),
                        float(picture.height),
                        tuple(blocks_of(reply.content, picture.width, picture.height)),
                        partly_read=truncated,
                    )
                    outcome = "truncated" if truncated else "surya"
            except Exception:  # A reply this module failed to read.
                logger.warning("surya outcome=replyFailed")
                page = None
        if page is None:
            page = self._tesseract_page(page_number, image, picture)
            outcome = "tesseract" if page.blocks else "unread"
        guarded, result = guard_page(page)
        read = SuryaRead(guarded, outcome, attempts, result.removed, result.shortened)
        self.counters.count(read)
        logger.info(
            "surya outcome=%s attempts=%d blocks=%d lines=%d guardRemoved=%d",
            outcome,
            attempts,
            len(guarded.blocks),
            len(result.lines),
            result.removed,
        )
        return read

    def _ask(self, picture: Picture) -> tuple[ServerReply, int]:
        """Surya's reply to ``picture``: one request, and one retry when the
        first is rejected, within :attr:`timeout_seconds`."""
        deadline = self.clock() + self.timeout_seconds
        reply = self.server.complete(request_payload(picture), self.timeout_seconds)
        if not isinstance(reply, Rejected):
            return reply, 1
        logger.warning("surya outcome=rejected status=%s retry=1", reply.status)
        remaining = deadline - self.clock()
        if remaining <= 0:
            return TimedOut(), 1
        return self.server.complete(request_payload(picture, retry=True), remaining), 2

    def _tesseract_page(
        self, page_number: int, image: bytes, picture: Picture | None
    ) -> SuryaPage:
        """``image`` read by Tesseract in Surya's place: one block a line,
        boxes in the picture Surya was sent (or Tesseract's own pixels when
        none was), marked partly read; no block at all when no Tesseract is
        configured or it read nothing."""
        width = float(picture.width) if picture else 0.0
        height = float(picture.height) if picture else 0.0
        blocks: list[SuryaBlock] = []
        if self.tesseract is not None:
            reading = PageReader(
                self.tesseract, max_ocr_pages=1, runner=self.runner
            ).read([image])
            for words in reading.pages:
                if picture is None:
                    width, height = words.width, words.height
                sx = width / words.width if words.width else 1.0
                sy = height / words.height if words.height else 1.0
                blocks += tesseract_blocks(words.words, sx, sy)
        return SuryaPage(page_number, width, height, tuple(blocks), partly_read=True)


# --- the request -----------------------------------------------------------------


def request_payload(picture: Picture, *, retry: bool = False) -> dict[str, Any]:
    """The chat-completion request Surya's client sends for a full page;
    the retry also asks the server to stop at Surya's end marker."""
    encoded = base64.b64encode(picture.png).decode("ascii")
    payload: dict[str, Any] = {
        "model": MODEL,
        "messages": [
            {
                "role": "user",
                "content": [
                    {
                        "type": "image_url",
                        "image_url": {"url": f"data:image/png;base64,{encoded}"},
                    },
                    {"type": "text", "text": FULL_PAGE_PROMPT},
                ],
            }
        ],
        "max_tokens": MAX_TOKENS,
        "temperature": TEMPERATURE,
        "top_p": TOP_P,
    }
    if retry:
        payload["stop"] = list(RETRY_STOP)
    return payload


def fit_size(width: int, height: int) -> tuple[int, int]:
    """The size Surya's client resizes a ``width`` x ``height`` picture to
    (its ``scale_to_fit``): its area brought inside :data:`MIN_PIXELS` to
    :data:`MAX_PIXELS`, then each side rounded to :data:`GRID`, trimming a
    side at a time while the area is still too large."""
    if width <= 0 or height <= 0:
        return width, height
    ratio = width / height
    pixels = width * height
    scale = 1.0
    if pixels > MAX_PIXELS:
        scale = (MAX_PIXELS / pixels) ** 0.5
    elif pixels < MIN_PIXELS:
        scale = (MIN_PIXELS / pixels) ** 0.5
    w_blocks = max(1, round(width * scale / GRID))
    h_blocks = max(1, round(height * scale / GRID))
    while w_blocks * h_blocks * GRID * GRID > MAX_PIXELS:
        if w_blocks == 1 and h_blocks == 1:
            break
        if w_blocks == 1:
            h_blocks -= 1
        elif h_blocks == 1:
            w_blocks -= 1
        elif abs((w_blocks - 1) / h_blocks - ratio) < abs(
            w_blocks / (h_blocks - 1) - ratio
        ):
            w_blocks -= 1
        else:
            h_blocks -= 1
    return w_blocks * GRID, h_blocks * GRID


def target_size(width: int, height: int) -> tuple[int, int]:
    """The size a ``width`` x ``height`` picture is sent to Surya at:
    scaled up by :func:`app.reading.images.upscale_factor` (#505's
    ``surya-up``), then :func:`fit_size`."""
    factor = images.upscale_factor(width, height)
    return fit_size(round(width * factor), round(height * factor))


def prepare(image: bytes) -> Picture | None:
    """``image`` (a JPEG or PNG) upright, in colour, at :func:`target_size`,
    as a PNG; ``None`` when it is neither or PDFium cannot draw it. A PNG
    with transparency comes out grey (:mod:`app.reading.images` lays it on
    white in grey)."""
    wrapped = images.image_pdf(image)
    if wrapped is None:
        return None
    width, height = target_size(wrapped.width, wrapped.height)
    # PDFium smooths a picture it draws smaller; a larger one is drawn one
    # pixel to a point and scaled up with Lanczos, as the Tesseract path is.
    scale = min(1.0, width / wrapped.width, height / wrapped.height)
    with pdf.open_pdf(wrapped.pdf) as document:
        if document is None:
            return None
        pixels = _render_colour(document, scale, exact=scale >= 1.0)
    if pixels is None:
        return None
    return Picture(png_bytes(resize(pixels, width, height)), width, height)


def _render_colour(document: Any, scale: float, *, exact: bool) -> np.ndarray | None:
    """The first page of ``document`` in RGB, ``height`` x ``width`` x 3;
    ``None`` when PDFium cannot draw it. The caller holds the PDFium
    lock."""
    page = document[0]
    try:
        try:
            bitmap = page.render(
                scale=scale,
                rev_byteorder=True,
                may_draw_forms=False,
                no_smoothimage=exact,
            )
        except Exception:  # PDFium reports a page it cannot draw as an error.
            return None
        try:
            width, height, stride = bitmap.width, bitmap.height, bitmap.stride
            channels = bitmap.n_channels
            if width <= 0 or height <= 0:
                return None
            raw = np.frombuffer(bitmap.buffer, dtype=np.uint8, count=stride * height)
            rows = raw.reshape(height, stride)[:, : width * channels]
            pixels = rows.reshape(height, width, channels)
            if channels == 1:
                pixels = np.repeat(pixels, 3, axis=2)
            return np.ascontiguousarray(pixels[:, :, :3]).copy()
        finally:
            bitmap.close()
    finally:
        page.close()


def resize(pixels: np.ndarray, width: int, height: int) -> np.ndarray:
    """``pixels`` (``h`` x ``w`` x channels, 8-bit) resized to exactly
    ``width`` x ``height`` with a Lanczos-3 filter, rows then columns. The
    filter does not widen when shrinking, so it is meant for scaling up and
    for the last few pixels of a fit; :func:`prepare` lets PDFium shrink."""
    in_height, in_width = pixels.shape[:2]
    if (in_width, in_height) == (width, height):
        return pixels
    image = pixels.astype(np.float32)
    rows_index, rows_weight = _lanczos_taps(in_height, height)
    tall = np.zeros((height, in_width, image.shape[2]), dtype=np.float32)
    for tap in range(rows_index.shape[1]):
        tall += rows_weight[:, tap, None, None] * image[rows_index[:, tap]]
    cols_index, cols_weight = _lanczos_taps(in_width, width)
    wide = np.zeros((height, width, image.shape[2]), dtype=np.float32)
    for tap in range(cols_index.shape[1]):
        wide += cols_weight[None, :, tap, None] * tall[:, cols_index[:, tap]]
    return np.clip(np.rint(wide), 0, 255).astype(np.uint8)


def png_bytes(pixels: np.ndarray) -> bytes:
    """``pixels`` (``h`` x ``w`` x 3, 8-bit RGB) as a PNG."""
    height, width = pixels.shape[:2]
    rows = np.ascontiguousarray(pixels, dtype=np.uint8).reshape(height, width * 3)
    raw = np.hstack([np.zeros((height, 1), dtype=np.uint8), rows]).tobytes()

    def chunk(kind: bytes, data: bytes) -> bytes:
        body = kind + data
        return struct.pack(">I", len(data)) + body + struct.pack(">I", zlib.crc32(body))

    header = struct.pack(">IIBBBBB", width, height, 8, 2, 0, 0, 0)
    return (
        b"\x89PNG\r\n\x1a\n"
        + chunk(b"IHDR", header)
        + chunk(b"IDAT", zlib.compress(raw, 1))
        + chunk(b"IEND", b"")
    )


# --- the reply -------------------------------------------------------------------

_LABELS: Final = "|".join(map(re.escape, BLOCK_LABELS))
_HEADER: Final = re.compile(
    rf"<\|(?P<label>{_LABELS})\|>"
    r"<\|(?P<a>\d{1,4})\|><\|(?P<b>\d{1,4})\|><\|(?P<c>\d{1,4})\|><\|(?P<d>\d{1,4})\|>"
    r"|<div\b(?P<attrs>[^<>]*\bdata-(?:label|bbox)\s*=[^<>]*)>",
    re.IGNORECASE,
)
_ATTRIBUTE: Final = re.compile(
    r"""([a-zA-Z-]+)\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s"'<>]+))"""
)
_MARKER: Final = re.compile(r"<\|[^<>|]{0,40}\|>")
_BREAK: Final = re.compile(
    r"<\s*/?\s*(?:br|p|div|h[1-6]|li|ul|ol|tr|td|th|table|thead|tbody|caption|hr|pre)"
    r"\b[^>]*>",
    re.IGNORECASE,
)
_TAG: Final = re.compile(r"<[^>]*>")
_FENCE: Final = re.compile(r"^```[a-zA-Z]*\n|\n```\s*$")


def html_lines(fragment: str) -> list[str]:
    """The text lines of one block's HTML: a line per block-level element,
    ``<br>`` or table cell (opening or closing tag: Surya 2.5 leaves out
    ``</td>`` and ``</tr>``), other tags and Surya's markers removed,
    entities decoded, spaces collapsed, blank lines dropped. A table row of
    a dish and its price therefore gives the dish, then the price, as a
    PDF's text layer has it (#505's ``html_lines``)."""
    text = _MARKER.sub("", _BREAK.sub("\n", fragment))
    text = html.unescape(_TAG.sub("", text))
    return [" ".join(line.split()) for line in text.split("\n") if line.strip()]


def strip_end_marker(text: str) -> str:
    """``text`` without the end marker ``llama-server --special`` leaves,
    and without a Markdown code fence around it."""
    stripped = text.rstrip()
    for marker in END_MARKERS:
        if stripped.endswith(marker):
            stripped = stripped[: -len(marker)].rstrip()
            break
    return _FENCE.sub("", stripped.strip())


def blocks_of(reply: str, width: int, height: int) -> list[SuryaBlock]:
    """Surya's full-page ``reply`` as blocks in its reading order, each
    box in pixels of the ``width`` x ``height`` picture it was sent. Text
    before the first block header is a block with no box; figures, images
    and blocks with no text are dropped. Never raises."""
    text = strip_end_marker(reply)
    heads = list(_HEADER.finditer(text))
    blocks: list[SuryaBlock] = []
    first = heads[0].start() if heads else len(text)
    lead = html_lines(text[:first])
    if lead:
        blocks.append(SuryaBlock(tuple(lead)))
    for index, head in enumerate(heads):
        end = heads[index + 1].start() if index + 1 < len(heads) else len(text)
        label, box = _header(head)
        if label.lower() in SKIPPED_LABELS:
            continue
        lines = html_lines(text[head.end() : end])
        if not lines:
            continue
        x0, y0, x1, y1 = box
        blocks.append(
            SuryaBlock(
                tuple(lines),
                x0 / BOX_SCALE * width,
                y0 / BOX_SCALE * height,
                x1 / BOX_SCALE * width,
                y1 / BOX_SCALE * height,
                label.lower(),
            )
        )
    return blocks


def _header(head: re.Match[str]) -> tuple[str, tuple[float, float, float, float]]:
    """A block header's label and its box (0-1000, ordered, clamped); a
    ``div`` header without a readable box has an all-zero one."""
    if head.group("label"):
        values = [float(head.group(key)) for key in "abcd"]
        label = head.group("label")
    else:
        attrs = {
            match.group(1).lower(): next(
                (g for g in match.group(2, 3, 4) if g is not None), ""
            )
            for match in _ATTRIBUTE.finditer(head.group("attrs"))
        }
        label = attrs.get("data-label", "")
        try:
            values = [float(part) for part in attrs.get("data-bbox", "").split()]
        except ValueError:
            values = []
        if len(values) != 4:
            return label, (0.0, 0.0, 0.0, 0.0)
    a, b, c, d = (min(max(value, 0.0), BOX_SCALE) for value in values)
    return label, (min(a, c), min(b, d), max(a, c), max(b, d))


# --- Tesseract in Surya's place ----------------------------------------------------


def tesseract_blocks(
    words: Sequence[Word], scale_x: float, scale_y: float
) -> list[SuryaBlock]:
    """Tesseract's ``words`` as one block a line, in Tesseract's line
    order, each line's words in reading order (right to left when it holds
    Hebrew), boxes multiplied by ``scale_x`` and ``scale_y``."""
    lines: dict[int | None, list[Word]] = {}
    for word in words:
        lines.setdefault(word.line, []).append(word)
    blocks: list[SuryaBlock] = []
    for line in lines.values():
        rtl = has_hebrew(" ".join(word.text for word in line))
        text = " ".join(word.text for word in reading_order(line, rtl))
        blocks.append(
            SuryaBlock(
                (text,),
                min(word.x0 for word in line) * scale_x,
                min(word.y0 for word in line) * scale_y,
                max(word.x1 for word in line) * scale_x,
                max(word.y1 for word in line) * scale_y,
                from_tesseract=True,
            )
        )
    return blocks


# --- lines to dishes, for now ------------------------------------------------------


def surya_text(pages: Sequence[SuryaPage]) -> str:
    """The pages' lines as one text: a blank line between blocks and
    between pages, as the bake-off fed the paste parser."""
    return "\n\n".join(
        "\n".join(block.lines) for page in pages for block in page.blocks if block.lines
    )


def surya_menu(pages: Sequence[SuryaPage], *, now: datetime | str) -> Menu | None:
    """The scan ``Menu`` the pages' lines describe, through the paste
    parser (``app.keto.text_menu.parse``, unchanged), or ``None`` when they
    hold no dish. Its dishes carry no page: the paste parser reads one
    text. #569's structurer replaces this step."""
    return text_menu.parse(surya_text(pages), now=now)
