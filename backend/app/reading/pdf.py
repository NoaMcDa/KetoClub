"""A PDF's own text layer as positioned words, and pages rendered for OCR.

Both go through PDFium (pypdfium2, #506): the only new dependency D33 takes.
#505 measured a PDF's text layer as the best reader of the three it tried,
near perfect on the Hebrew menus, so a page whose text layer holds words is
read from it and never photographed; only a page without one (a scanned
PDF) is rendered and handed to Tesseract.

The text layer gives characters, each with its box, font size and weight, in
the order the PDF draws them. :func:`text_words` joins neighbouring
characters into words and puts each word's letters in logical order by their
position (right to left when the word holds Hebrew), so it does not matter
whether the PDF drew a Hebrew line in logical or in visual order.

PDFium is not thread-safe: every call into it holds :data:`PDFIUM_LOCK`.
Nothing here writes a file. A request's own files are never opened in the
server's process: :mod:`app.reading.pdf_worker` runs this module in a
process of its own, which can be ended (#760).
"""

import ctypes
import re
import statistics
import threading
from collections.abc import Iterator
from contextlib import contextmanager
from dataclasses import dataclass
from typing import Final

import numpy as np
import pypdfium2 as pdfium
import pypdfium2.raw as pdfium_c

from app.reading.words import Word, has_hebrew

PDFIUM_LOCK: Final = threading.Lock()
"""Held around every call into PDFium, which is not thread-safe."""

OCR_DPI: Final = 300
"""The resolution a PDF page without text is rendered at for Tesseract."""

MAX_RENDER_SIDE: Final = 7000
"""The longest side, in pixels, any rendered page may have."""

MIN_TEXT_LETTERS: Final = 20
"""A page's text layer is used when it holds at least this many letters."""

MAX_UNREADABLE_SHARE: Final = 0.2
"""A text layer with more than this share of unreadable characters (private
use, replacement characters: a font with no Unicode map) is not used."""

_BOLD_FONT: Final = re.compile(r"bold|black|heavy|semibold|demibold|extrabold", re.I)
_BOLD_WEIGHT: Final = 600

_SPACE_GAP: Final = 0.25
"""Two characters with a gap wider than this share of their size are two
words even when the PDF has no space between them."""


@dataclass(frozen=True, slots=True)
class TextPage:
    """One PDF page's text layer: its size in points (as displayed, after
    the page's rotation), its words, and how many letters they hold."""

    width: float
    height: float
    words: tuple[Word, ...]
    letters: int
    unreadable: int
    chars: int = 0
    """How many characters the layer holds, spaces included: what reading it
    cost (#760)."""

    @property
    def usable(self) -> bool:
        """Whether the text layer is worth reading instead of the pixels."""
        total = self.letters + self.unreadable
        return (
            self.letters >= MIN_TEXT_LETTERS
            and self.unreadable <= MAX_UNREADABLE_SHARE * total
        )


@dataclass(frozen=True, slots=True)
class GreyImage:
    """A rendered page: 8-bit grey pixels, ``width`` x ``height``, as the
    binary PGM (P5) Tesseract reads from its standard input."""

    width: int
    height: int
    pgm: bytes


class TooManyCharacters(Exception):
    """A page's text layer holds more characters than it may (#760)."""

    def __init__(self, chars: int) -> None:
        super().__init__(f"{chars} characters")
        self.chars = chars


@contextmanager
def open_pdf(data: bytes) -> Iterator[pdfium.PdfDocument | None]:
    """The PDF ``data`` opened, under :data:`PDFIUM_LOCK`; ``None`` when
    PDFium cannot open it (damaged, encrypted). Closed on exit."""
    with PDFIUM_LOCK:
        try:
            document = pdfium.PdfDocument(data)
        except Exception:  # PDFium reports every bad input as an error.
            yield None
            return
        try:
            yield document
        finally:
            document.close()


@dataclass(slots=True)
class _Char:
    text: str
    x0: float
    y0: float
    x1: float
    y1: float
    bold: bool


def _font_is_bold(
    text_page: object, index: int, name: ctypes.Array[ctypes.c_char]
) -> bool:
    weight = pdfium_c.FPDFText_GetFontWeight(text_page, index)
    if weight >= _BOLD_WEIGHT:
        return True
    flags = ctypes.c_int()
    length = pdfium_c.FPDFText_GetFontInfo(
        text_page, index, name, len(name), ctypes.byref(flags)
    )
    if length <= 0:
        return False
    return _BOLD_FONT.search(name.value.decode("utf-8", "replace")) is not None


class _DisplayMap:
    """Page space (PDF points, ``y`` up, unrotated) to display space
    (points, ``y`` down, after the page's rotation)."""

    _PRECISION: Final = 16

    def __init__(self, page: pdfium.PdfPage, width: float, height: float) -> None:
        self._page = page
        self._rotation = (page.get_rotation() // 90) % 4
        self._size_x = int(round(width * self._PRECISION))
        self._size_y = int(round(height * self._PRECISION))
        self._x = ctypes.c_int()
        self._y = ctypes.c_int()

    def point(self, x: float, y: float) -> tuple[float, float]:
        pdfium_c.FPDF_PageToDevice(
            self._page.raw,
            0,
            0,
            self._size_x,
            self._size_y,
            self._rotation,
            x,
            y,
            ctypes.byref(self._x),
            ctypes.byref(self._y),
        )
        return self._x.value / self._PRECISION, self._y.value / self._PRECISION

    def box(
        self, left: float, bottom: float, right: float, top: float
    ) -> tuple[float, float, float, float]:
        ax, ay = self.point(left, bottom)
        bx, by = self.point(right, top)
        return min(ax, bx), min(ay, by), max(ax, bx), max(ay, by)


def text_page(
    document: pdfium.PdfDocument, index: int, max_chars: int | None = None
) -> TextPage:
    """Page ``index`` (0-based) of ``document``'s text layer as words. The
    caller holds :data:`PDFIUM_LOCK` (see :func:`open_pdf`). Raises
    :class:`TooManyCharacters`, before any character is read, when the layer
    holds more than ``max_chars``: each costs several calls into PDFium."""
    page = document[index]
    try:
        width, height = page.get_size()
        mapping = _DisplayMap(page, width, height)
        text = page.get_textpage()
        try:
            count = max(pdfium_c.FPDFText_CountChars(text.raw), 0)
            if max_chars is not None and count > max_chars:
                raise TooManyCharacters(count)
            chars, letters, unreadable = _chars(text.raw, mapping, count)
        finally:
            text.close()
    finally:
        page.close()
    words = tuple(_words(chars))
    return TextPage(width, height, words, letters, unreadable, count)


def _chars(
    text_page: object, mapping: _DisplayMap, count: int
) -> tuple[list[_Char | None], int, int]:
    """Each of the ``count`` characters of ``text_page`` with its display
    box, ``None`` for a break (a space, a line end, a generated character);
    and how many were letters and how many unreadable."""
    name = ctypes.create_string_buffer(128)
    rect = pdfium_c.FS_RECTF()
    chars: list[_Char | None] = []
    letters = unreadable = 0
    for index in range(count):
        code = pdfium_c.FPDFText_GetUnicode(text_page, index)
        char = chr(code) if 0 < code < 0x110000 else "�"
        if char.isspace() or pdfium_c.FPDFText_IsGenerated(text_page, index) == 1:
            chars.append(None)
            continue
        if code == 0xFFFD or 0xE000 <= code <= 0xF8FF or code < 0x20:
            unreadable += 1
            chars.append(None)
            continue
        angle = pdfium_c.FPDFText_GetCharAngle(text_page, index)
        if angle > 0.2 and abs(angle - 6.2832) > 0.2:
            # Rotated text (a vertical caption): not part of the menu's lines.
            chars.append(None)
            continue
        if not pdfium_c.FPDFText_GetLooseCharBox(text_page, index, rect):
            chars.append(None)
            continue
        x0, y0, x1, y1 = mapping.box(rect.left, rect.bottom, rect.right, rect.top)
        if x1 - x0 <= 0 or y1 - y0 <= 0:
            chars.append(None)
            continue
        if char.isalpha():
            letters += 1
        chars.append(_Char(char, x0, y0, x1, y1, _font_is_bold(text_page, index, name)))
    return chars, letters, unreadable


def _same_word(a: _Char, b: _Char) -> bool:
    """Whether ``b``, drawn right after ``a``, continues ``a``'s word: on its
    row and touching it on either side."""
    height = max(min(a.y1 - a.y0, b.y1 - b.y0), 1e-3)
    overlap = min(a.y1, b.y1) - max(a.y0, b.y0)
    if overlap < 0.5 * height:
        return False
    gap = max(b.x0 - a.x1, a.x0 - b.x1)
    return gap <= _SPACE_GAP * height


def _words(chars: list[_Char | None]) -> Iterator[Word]:
    run: list[_Char] = []
    for char in [*chars, None]:
        if char is not None and (not run or _same_word(run[-1], char)):
            run.append(char)
            continue
        if run:
            yield _word(run)
        run = [char] if char is not None else []


def _word(run: list[_Char]) -> Word:
    """``run`` as one word, its letters in logical order."""
    rtl = has_hebrew("".join(char.text for char in run))
    ordered = sorted(run, key=lambda char: -char.x1 if rtl else char.x0)
    if rtl:
        ordered = _digits_left_to_right(ordered)
    text = "".join(char.text for char in ordered)
    letters = [char for char in run if char.text.isalpha()] or run
    bold = sum(1 for char in letters if char.bold) * 2 > len(letters)
    return Word(
        text=text,
        x0=min(char.x0 for char in run),
        y0=min(char.y0 for char in run),
        x1=max(char.x1 for char in run),
        y1=max(char.y1 for char in run),
        size=statistics.median(char.y1 - char.y0 for char in run),
        bold=bold,
    )


def _digits_left_to_right(ordered: list[_Char]) -> list[_Char]:
    """A right-to-left word's runs of digits put back left to right
    (``₪65`` beside Hebrew letters)."""
    result: list[_Char] = []
    index = 0
    while index < len(ordered):
        if ordered[index].text.isdigit():
            end = index
            while end + 1 < len(ordered) and (
                ordered[end + 1].text.isdigit() or ordered[end + 1].text in ".,"
            ):
                end += 1
            result.extend(reversed(ordered[index : end + 1]))
            index = end + 1
        else:
            result.append(ordered[index])
            index += 1
    return result


def page_count(document: pdfium.PdfDocument) -> int:
    """How many pages ``document`` has."""
    return len(document)


def render_grey(
    document: pdfium.PdfDocument, index: int, scale: float
) -> GreyImage | None:
    """Page ``index`` (0-based) of ``document`` rendered in grey at
    ``scale`` (pixels per point), its long side at most
    :data:`MAX_RENDER_SIDE`, as a PGM; ``None`` when PDFium cannot render
    it. The caller holds :data:`PDFIUM_LOCK`."""
    pixels = render_pixels(document, index, scale)
    return None if pixels is None else grey_image(pixels)


def render_pixels(
    document: pdfium.PdfDocument, index: int, scale: float, *, exact: bool = False
) -> np.ndarray | None:
    """Page ``index`` (0-based) of ``document`` rendered in grey at
    ``scale``, its long side at most :data:`MAX_RENDER_SIDE`: one byte a
    pixel, rows top to bottom (``height`` x ``width``). ``exact`` turns off
    PDFium's image smoothing, for a picture drawn one pixel to a point.
    ``None`` when PDFium cannot render it. The caller holds
    :data:`PDFIUM_LOCK`."""
    page = document[index]
    try:
        width, height = page.get_size()
        longest = max(width, height, 1e-3)
        scale = min(scale, MAX_RENDER_SIDE / longest)
        try:
            bitmap = page.render(
                scale=scale,
                grayscale=True,
                may_draw_forms=False,
                no_smoothimage=exact,
            )
        except Exception:  # PDFium reports a page it cannot draw as an error.
            return None
        try:
            return _pixels(bitmap)
        finally:
            bitmap.close()
    finally:
        page.close()


def _pixels(bitmap: pdfium.PdfBitmap) -> np.ndarray | None:
    width, height, stride = bitmap.width, bitmap.height, bitmap.stride
    if width <= 0 or height <= 0:
        return None
    channels = bitmap.n_channels
    raw = np.frombuffer(bitmap.buffer, dtype=np.uint8, count=stride * height)
    rows = raw.reshape(height, stride)[:, : width * channels]
    if channels > 1:
        # Not asked for, but a renderer may give colour: keep the green.
        rows = rows.reshape(height, width, channels)[:, :, 1]
    return np.ascontiguousarray(rows).copy()


def grey_image(pixels: np.ndarray) -> GreyImage:
    """``pixels`` (8-bit grey, ``height`` x ``width``) as a PGM."""
    height, width = pixels.shape
    header = f"P5\n{width} {height}\n255\n".encode("ascii")
    data = np.ascontiguousarray(pixels, dtype=np.uint8).tobytes()
    return GreyImage(width, height, header + data)


def ocr_scale(width: float, height: float) -> float:
    """The scale a PDF page of ``width`` x ``height`` points is rendered at
    for Tesseract: :data:`OCR_DPI`, its long side at most
    :data:`MAX_RENDER_SIDE`."""
    scale = OCR_DPI / 72
    longest = max(width, height, 1e-3)
    return min(scale, MAX_RENDER_SIDE / longest)
