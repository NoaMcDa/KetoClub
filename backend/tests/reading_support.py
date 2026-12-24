"""Synthetic pages for the reader's tests (#506): PDFs built by hand, tiny
PNGs, Tesseract TSV and a stand-in for running Tesseract. No real menu and
no real Tesseract is needed by anything here."""

import struct
import subprocess
import zlib
from collections.abc import Sequence
from dataclasses import dataclass, field
from typing import Any

PAGE_WIDTH = 595
PAGE_HEIGHT = 842


@dataclass(frozen=True)
class TextLine:
    """One line of a hand-built PDF page: Latin text in Helvetica (bold:
    Helvetica-Bold), ``top`` points from the page's top edge."""

    text: str
    x: float
    top: float
    size: float = 11
    bold: bool = False


def _escaped(text: str, alphabet: str = "") -> bytes:
    raw = bytes(
        _FIRST_CODE + alphabet.index(char) if char in alphabet else ord(char)
        for char in text
    )
    return raw.replace(b"\\", b"\\\\").replace(b"(", b"\\(").replace(b")", b"\\)")


def _stream(data: bytes) -> bytes:
    return b"<< /Length %d >>\nstream\n" % len(data) + data + b"\nendstream"


_FIRST_CODE = 0xA0
"""The first byte an ``alphabet`` letter is drawn with."""


def _encoding(alphabet: str) -> bytes:
    if not alphabet:
        return b"/WinAnsiEncoding"
    names = b" ".join(b"/uni%04X" % ord(char) for char in alphabet)
    return (
        b"<< /Type /Encoding /BaseEncoding /WinAnsiEncoding "
        b"/Differences [%d %s] >>" % (_FIRST_CODE, names)
    )


def _content(lines: Sequence[TextLine], alphabet: str = "") -> bytes:
    parts = []
    for line in lines:
        font = b"/F2" if line.bold else b"/F1"
        baseline = PAGE_HEIGHT - line.top - line.size
        parts.append(
            b"BT %s %g Tf %g %g Td (%s) Tj ET\n"
            % (font, line.size, line.x, baseline, _escaped(line.text, alphabet))
        )
    return b"".join(parts)


def text_pdf(pages: Sequence[Sequence[TextLine]], alphabet: str = "") -> bytes:
    """A PDF whose pages carry ``pages``' lines as real text (a text layer
    PDFium reads). A page with no line is drawn with a box only, so it has
    no text: a scanned page. ``alphabet`` names letters beyond Latin-1
    (Cyrillic, Arabic, at most 96) the lines use: the fonts map them by
    glyph name, so PDFium reads them back as those letters."""
    encoding = _encoding(alphabet)
    objects: list[bytes] = [
        b"<< /Type /Catalog /Pages 2 0 R >>",
        b"",  # the page tree, filled in below
        b"<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica "
        b"/Encoding %s >>" % encoding,
        b"<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica-Bold "
        b"/Encoding %s >>" % encoding,
    ]
    kids: list[int] = []
    for lines in pages:
        content = _content(lines, alphabet) if lines else b"0.5 g 72 72 200 300 re f\n"
        objects.append(_stream(content))
        content_id = len(objects)
        objects.append(
            b"<< /Type /Page /Parent 2 0 R /MediaBox [0 0 %d %d] "
            b"/Resources << /Font << /F1 3 0 R /F2 4 0 R >> >> "
            b"/Contents %d 0 R >>" % (PAGE_WIDTH, PAGE_HEIGHT, content_id)
        )
        kids.append(len(objects))
    objects[1] = b"<< /Type /Pages /Kids [%s] /Count %d >>" % (
        b" ".join(b"%d 0 R" % kid for kid in kids),
        len(kids),
    )
    out = bytearray(b"%PDF-1.7\n")
    offsets = []
    for number, body in enumerate(objects, start=1):
        offsets.append(len(out))
        out += b"%d 0 obj\n" % number + body + b"\nendobj\n"
    xref = len(out)
    out += b"xref\n0 %d\n0000000000 65535 f \n" % (len(objects) + 1)
    out += b"".join(b"%010d 00000 n \n" % offset for offset in offsets)
    out += b"trailer\n<< /Size %d /Root 1 0 R >>\nstartxref\n%d\n%%%%EOF\n" % (
        len(objects) + 1,
        xref,
    )
    return bytes(out)


def webp(width: int, height: int) -> bytes:
    """The start of an extended WebP that says it is ``width`` x ``height``:
    its header only, since nothing here decodes one."""
    canvas = (width - 1).to_bytes(3, "little") + (height - 1).to_bytes(3, "little")
    return b"RIFF\x00\x00\x00\x00WEBPVP8X\x0a\x00\x00\x00" + bytes(4) + canvas


def png(width: int, height: int, *, colour_type: int = 0, value: int = 255) -> bytes:
    """A PNG of one flat value: grey (type 0), RGB (2) or RGBA (6, fully
    opaque), 8 bits, every row with filter 0."""
    channels = {0: 1, 2: 3, 6: 4}[colour_type]
    pixel = bytes([value] * channels)
    if colour_type == 6:
        pixel = pixel[:3] + b"\xff"
    raw = b"".join(b"\x00" + pixel * width for _ in range(height))

    def chunk(kind: bytes, data: bytes) -> bytes:
        body = kind + data
        return struct.pack(">I", len(data)) + body + struct.pack(">I", zlib.crc32(body))

    header = struct.pack(">IIBBBBB", width, height, 8, colour_type, 0, 0, 0)
    return (
        b"\x89PNG\r\n\x1a\n"
        + chunk(b"IHDR", header)
        + chunk(b"IDAT", zlib.compress(raw))
        + chunk(b"IEND", b"")
    )


@dataclass(frozen=True)
class OcrWord:
    """One word Tesseract would report, in pixels, on its OCR line."""

    text: str
    left: int
    top: int
    width: int
    height: int
    line: int = 1
    confidence: float = 95.0


def tsv(words: Sequence[OcrWord]) -> str:
    """Tesseract's TSV for ``words``: the header, a page row and one level-5
    row per word (block 1, paragraph 1, the word's line)."""
    rows = [
        "level\tpage_num\tblock_num\tpar_num\tline_num\tword_num\tleft\ttop"
        "\twidth\theight\tconf\ttext",
        "1\t1\t0\t0\t0\t0\t0\t0\t1000\t1000\t-1\t",
    ]
    for number, word in enumerate(words, start=1):
        rows.append(
            f"5\t1\t1\t1\t{word.line}\t{number}\t{word.left}\t{word.top}"
            f"\t{word.width}\t{word.height}\t{word.confidence}\t{word.text}"
        )
    return "\n".join(rows) + "\n"


def ocr_line(
    text: str, left: int, top: int, line: int, *, height: int = 30
) -> list[OcrWord]:
    """``text``'s words laid out left to right from ``left``, each 18
    pixels a character with a 15-pixel space, on OCR line ``line``."""
    words = []
    x = left
    for word in text.split():
        width = 18 * len(word)
        words.append(OcrWord(word, x, top, width, height, line))
        x += width + 15
    return words


def ocr_line_rtl(
    text: str, right: int, top: int, line: int, *, height: int = 30
) -> list[OcrWord]:
    """``text``'s words (in reading order) laid out right to left from
    ``right``, as a Hebrew line is printed."""
    words = []
    x = right
    for word in text.split():
        width = 18 * len(word)
        words.append(OcrWord(word, x - width, top, width, height, line))
        x -= width + 15
    return words


@dataclass
class FakeTesseract:
    """Stands in for :func:`subprocess.run`: answers each call with the
    next TSV in ``answers`` (``None``: exit code 1; an exception: raised),
    and records what it was given."""

    answers: list[str | BaseException | None]
    calls: list[dict[str, Any]] = field(default_factory=list)

    def __call__(self, arguments: list[str], **kwargs: Any) -> Any:
        self.calls.append({"arguments": arguments, **kwargs})
        answer = self.answers.pop(0) if self.answers else ""
        if isinstance(answer, BaseException):
            raise answer
        if answer is None:
            return subprocess.CompletedProcess(arguments, 1, b"", b"failed")
        return subprocess.CompletedProcess(arguments, 0, answer.encode(), b"")


def jpeg_segment(marker: int, body: bytes) -> bytes:
    """One JPEG segment: its marker, length and body."""
    return bytes([0xFF, marker]) + struct.pack(">H", len(body) + 2) + body


def exif_segment(orientation: int, extra: bytes = b"") -> bytes:
    """An EXIF segment that says the picture is turned, and ``extra``."""
    tiff = b"II" + struct.pack("<HIH", 42, 8, 1)
    tiff += struct.pack("<HHIHH", 0x0112, 3, 1, orientation, 0) + bytes(4)
    return jpeg_segment(0xE1, b"Exif\x00\x00" + tiff + extra)


def half_dark_jpeg(width: int, height: int, *segments: bytes) -> bytes:
    """A whole grey JPEG, its upper half dark (28) and its lower half light
    (228), with ``segments`` at its start: enough to decode, and to see which
    way up it is."""
    across, down = -(-width // 8), -(-height // 8)
    # Three code words for a block's step in brightness (none, down 100, up
    # 200) and one that ends a block with nothing else in it.
    bits = []
    for row in range(down):
        for column in range(across):
            first = "10" + format(27, "07b") if row == column == 0 else "0"
            if row == down // 2 and column == 0:
                first = "110" + format(200, "08b")
            bits.append(first + "0")
    stream = "".join(bits)
    stream += "1" * (-len(stream) % 8)
    scan = int(stream, 2).to_bytes(len(stream) // 8, "big").replace(b"\xff", b"\xff\0")
    return b"".join(
        (
            b"\xff\xd8",
            *segments,
            jpeg_segment(0xDB, b"\x00" + bytes([8] * 64)),
            jpeg_segment(0xC0, struct.pack(">BHHB", 8, height, width, 1) + b"\1\x11\0"),
            jpeg_segment(
                0xC4, b"\x00" + bytes([1, 1, 1] + [0] * 13) + bytes([0, 7, 8])
            ),
            jpeg_segment(0xC4, b"\x10" + bytes([1] + [0] * 15) + b"\x00"),
            jpeg_segment(0xDA, b"\x01\x01\x00\x00\x3f\x00"),
            scan,
            b"\xff\xd9",
        )
    )
