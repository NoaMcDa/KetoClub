"""A photograph made ready to leave the server (D107).

A picture file says more than the picture: where and when it was taken, on
which phone, and sometimes a second picture. :func:`without_metadata` leaves
all of it out and does not touch the picture itself, so no letter is lost. A
photograph that lies on its side, or is too large, is drawn again by
:func:`app.reading.pdf_process.upright` and written by :func:`grey_png`.

Used only while ``FACTS_ENGINE`` sends photographs to a model. Tesseract is
always given the file as it came.

Pure: no I/O; ``None`` for bytes it cannot read.
"""

import struct
import zlib
from typing import Final

import numpy as np

from app.reading import images

_JPEG_START: Final = b"\xff\xd8"
_JPEG_END: Final = 0xD9
_JPEG_SCAN: Final = 0xDA
_COLOUR_PROFILE: Final = b"ICC_PROFILE\x00"

_PNG_KEPT: Final = frozenset(
    {b"IHDR", b"PLTE", b"tRNS", b"gAMA", b"cHRM", b"sRGB", b"iCCP", b"IDAT", b"IEND"}
)
"""The PNG chunks that say how the picture looks."""


def is_upright(data: bytes) -> bool:
    """Whether the picture is stored as it is to be seen. Only a JPEG is ever
    marked as turned here (its EXIF orientation)."""
    if images.sniff(data) != "jpeg":
        return True
    info = images.jpeg_info(data)
    return info is not None and info.orientation == 1


def without_metadata(data: bytes) -> tuple[str, bytes] | None:
    """The media type of the JPEG, PNG or WebP ``data`` and its bytes less
    everything that is not the picture; ``None`` when it is none of them or
    does not read. A WebP that carries anything else, or moves, is ``None``."""
    match images.sniff(data):
        case "jpeg":
            jpeg = _jpeg(data)
            return None if jpeg is None else ("image/jpeg", jpeg)
        case "png":
            png = _png(data)
            return None if png is None else ("image/png", png)
        case "webp" if data[12:16] in (b"VP8 ", b"VP8L"):
            # A simple WebP is one frame and nothing else.
            size = 20 + int.from_bytes(data[16:20], "little")
            head = b"RIFF" + (size - 8).to_bytes(4, "little")
            return ("image/webp", head + data[8:size]) if size <= len(data) else None
        case _:
            return None


def _jpeg(data: bytes) -> bytes | None:
    """The first picture of a JPEG file: its tables, its frame and its scans,
    and of the application segments only those that change its colours."""
    out = bytearray(_JPEG_START)
    index = 2
    while index + 2 <= len(data):
        marker = data[index + 1]
        if data[index] != 0xFF:
            return None
        if marker == 0xFF:
            index += 1
            continue
        if marker == _JPEG_END:
            return bytes(out + b"\xff\xd9")
        if index + 4 > len(data):
            return None
        end = index + 2 + int.from_bytes(data[index + 2 : index + 4], "big")
        body = data[index + 4 : end]
        if marker == _JPEG_SCAN:
            end = _scan_end(data, end)
        if end > len(data):
            return None
        if _is_picture(marker, body):
            out += data[index:end]
        index = end
    return None


def _is_picture(marker: int, body: bytes) -> bool:
    if marker == 0xFE:  # A comment.
        return False
    if not 0xE0 <= marker <= 0xEF:
        return True
    return (
        body.startswith((b"JFIF\x00", b"Adobe"))
        if marker != 0xE2
        else body.startswith(_COLOUR_PROFILE)
    )


def _scan_end(data: bytes, index: int) -> int:
    """Where the compressed rows that start at ``index`` end: at the next
    marker that is neither a stuffed byte nor a restart."""
    while True:
        index = data.find(b"\xff", index)
        if index < 0 or index + 1 >= len(data):
            return len(data) + 1
        if data[index + 1] != 0x00 and not 0xD0 <= data[index + 1] <= 0xD7:
            return index
        index += 2


def _png(data: bytes) -> bytes | None:
    out = bytearray(data[:8])
    index = 8
    while index + 12 <= len(data):
        length, kind = struct.unpack(">I4s", data[index : index + 8])
        end = index + 12 + length
        if end > len(data):
            return None
        if kind in _PNG_KEPT:
            out += data[index:end]
        if kind == b"IEND":
            return bytes(out)
        index = end
    return None


def grey_png(pixels: np.ndarray) -> bytes:
    """``pixels`` (8-bit grey, ``height`` x ``width``) as a PNG, nothing
    lost."""
    height, width = pixels.shape
    # Each row as its difference from the one above (filter 2): a photograph's
    # neighbouring rows are alike, so it packs far smaller.
    rows = np.empty((height, width + 1), dtype=np.uint8)
    rows[:, 0] = 2
    rows[0, 1:] = pixels[0]
    rows[1:, 1:] = pixels[1:] - pixels[:-1]
    header = struct.pack(">IIBBBBB", width, height, 8, 0, 0, 0, 0)
    return (
        b"\x89PNG\r\n\x1a\n"
        + _chunk(b"IHDR", header)
        + _chunk(b"IDAT", zlib.compress(rows.tobytes(), 6))
        + _chunk(b"IEND", b"")
    )


def _chunk(kind: bytes, body: bytes) -> bytes:
    checksum = struct.pack(">I", zlib.crc32(kind + body))
    return struct.pack(">I", len(body)) + kind + body + checksum
