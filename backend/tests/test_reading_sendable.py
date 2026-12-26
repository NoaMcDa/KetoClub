"""A photograph made ready to leave the server (D107): nothing but the picture
goes, and it goes the right way up. Every picture is drawn here."""

import struct
import zlib

import numpy as np
import pytest

from app.facts_model.photos import MAX_IMAGE_SIDE, MAX_IMAGE_TOKENS, image_tokens
from app.reading import images, pdf, pdf_process, sendable
from app.reading.budget import ReadBudget
from app.services.photo_copy import ready_to_send
from tests.reading_support import (
    TextLine,
    exif_segment,
    half_dark_jpeg,
    jpeg_segment,
    png,
    text_pdf,
    webp,
)

PLACE = b"32.0853N 34.7818E"
"""Where a photograph says it was taken."""


def _pixels(data: bytes) -> np.ndarray:
    wrapped = images.image_pdf(data)
    assert wrapped is not None
    with pdf.open_pdf(wrapped.pdf) as document:
        assert document is not None
        pixels = pdf.render_pixels(document, 0, 1.0, exact=True)
    assert pixels is not None
    return pixels


def _chunk(kind: bytes, body: bytes) -> bytes:
    crc = struct.pack(">I", zlib.crc32(kind + body))
    return struct.pack(">I", len(body)) + kind + body + crc


# --- what is left out ------------------------------------------------------------


def test_a_jpeg_loses_everything_but_its_picture() -> None:
    colours = jpeg_segment(0xE2, b"ICC_PROFILE\x00\x01\x01profile")
    photo = half_dark_jpeg(
        640,
        800,
        jpeg_segment(0xE0, b"JFIF\x00\x01\x02\x00\x00\x01\x00\x01\x00\x00"),
        exif_segment(1, PLACE),
        colours,
        jpeg_segment(0xE2, b"MPF\x00" + PLACE),
        jpeg_segment(0xED, b"Photoshop 3.0\x00" + PLACE),
        jpeg_segment(0xFE, PLACE),
    )
    second = half_dark_jpeg(8, 8, exif_segment(1, PLACE))

    ready = ready_to_send(photo + second, ReadBudget())

    assert ready is not None
    kind, sent = ready
    assert kind == "image/jpeg"
    assert PLACE not in sent and b"Exif" not in sent and b"MPF" not in sent
    assert b"JFIF" in sent and colours in sent
    assert sent.endswith(b"\xff\xd9") and sent.count(b"\xff\xd8") == 1
    assert np.array_equal(_pixels(sent), _pixels(photo))


def test_a_png_loses_its_words_and_keeps_its_picture() -> None:
    plain = png(700, 900, value=90)
    said = _chunk(b"tEXt", b"Comment\x00" + PLACE) + _chunk(b"eXIf", PLACE)
    head = 8 + 25  # The signature and the header chunk.
    with_words = plain[:head] + said + plain[head:]

    assert ready_to_send(with_words, ReadBudget()) == ("image/png", plain)


def test_a_plain_webp_goes_and_one_that_carries_more_does_not() -> None:
    frame = b"\x00\x00\x00\x9d\x01\x2a" + struct.pack("<HH", 800, 900) + bytes(10)
    plain = b"RIFF" + struct.pack("<I", 12 + len(frame)) + b"WEBP"
    plain += b"VP8 " + struct.pack("<I", len(frame)) + frame

    assert ready_to_send(plain + PLACE, ReadBudget()) == ("image/webp", plain)
    assert ready_to_send(webp(800, 900), ReadBudget()) is None


# --- the right way up, and no larger than it is looked at ---------------------------


def test_a_photo_found_to_be_turned_is_turned() -> None:
    """The reader saw it upside down, though its file does not say so (D111)."""
    ready = ready_to_send(half_dark_jpeg(700, 900), ReadBudget(), 2)

    assert ready is not None
    pixels = _pixels(ready[1])
    assert pixels.shape == (900, 700)
    # Its dark half is at the bottom now.
    assert abs(int(pixels[:400].mean()) - 228) < 3
    assert abs(int(pixels[500:].mean()) - 28) < 3


def test_a_photo_marked_as_turned_is_turned() -> None:
    lying = half_dark_jpeg(900, 700, exif_segment(6, PLACE))

    ready = ready_to_send(lying, ReadBudget())

    assert ready is not None
    kind, sent = ready
    assert kind == "image/png" and PLACE not in sent
    pixels = _pixels(sent)
    # Its top is its right-hand side once it stands.
    assert pixels.shape == (900, 700)
    assert abs(int(pixels[:, :300].mean()) - 228) < 3
    assert abs(int(pixels[:, 400:].mean()) - 28) < 3


@pytest.mark.parametrize("size", [(3000, 4000), (2500, 2560), (1000, 7000)])
def test_a_large_photo_is_made_to_fit_what_the_model_looks_at(
    size: tuple[int, int],
) -> None:
    ready = ready_to_send(half_dark_jpeg(*size), ReadBudget())

    assert ready is not None
    width, height = images.picture_size(ready[1]) or (0, 0)
    assert max(width, height) <= MAX_IMAGE_SIDE
    assert image_tokens(width, height) <= MAX_IMAGE_TOKENS
    assert abs(width / height - size[0] / size[1]) < 0.01
    # As large as it may be: nothing is lost that did not have to be.
    longer = (max(width, height) + 30, round(min(width, height) * 1.02) + 28)
    assert longer[0] > MAX_IMAGE_SIDE or image_tokens(*longer) > MAX_IMAGE_TOKENS


def test_the_grey_png_loses_nothing() -> None:
    noise = np.random.default_rng(1).integers(0, 256, (41, 67), dtype=np.uint8)
    assert np.array_equal(_pixels(sendable.grey_png(noise)), noise)


# --- what is never sent ---------------------------------------------------------------


@pytest.mark.parametrize(
    "page",
    [
        text_pdf([[TextLine("Grilled salmon", 72, 100)]]),
        text_pdf([[]]),
        png(599, 2000),
        b"\xff\xd8\xff\xe0 nothing of a picture",
        half_dark_jpeg(800, 900)[:300],
        b"GIF89a" + bytes(100),
        b"",
    ],
    ids=["pdf", "scanned pdf", "too small", "broken", "cut short", "gif", "empty"],
)
def test_what_is_no_whole_photo_of_a_good_size_stays_here(page: bytes) -> None:
    assert ready_to_send(page, ReadBudget()) is None


def test_no_picture_is_drawn_once_the_time_is_up() -> None:
    spent = ReadBudget()
    spent.stop()
    assert pdf_process.upright(half_dark_jpeg(800, 900), spent, 1.0) is None
