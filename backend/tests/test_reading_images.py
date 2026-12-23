"""Tests for wrapping a picture as a one-page PDF and scaling it up (#506).
Every picture is built here: PNGs by hand, JPEG headers by hand."""

import struct
import zlib

import numpy as np
import pytest

from app.reading import images, pdf
from tests.reading_support import png, webp


def _chunk(kind: bytes, data: bytes) -> bytes:
    body = kind + data
    return struct.pack(">I", len(data)) + body + struct.pack(">I", zlib.crc32(body))


def _png(
    width: int, height: int, colour_type: int, raw: bytes, **extra: bytes
) -> bytes:
    header = struct.pack(">IIBBBBB", width, height, 8, colour_type, 0, 0, 0)
    chunks = _chunk(b"IHDR", header)
    if "palette" in extra:
        chunks += _chunk(b"PLTE", extra["palette"])
    return (
        b"\x89PNG\r\n\x1a\n"
        + chunks
        + _chunk(b"IDAT", zlib.compress(raw))
        + _chunk(b"IEND", b"")
    )


def _render(data: bytes) -> np.ndarray:
    wrapped = images.image_pdf(data)
    assert wrapped is not None
    with pdf.open_pdf(wrapped.pdf) as document:
        assert document is not None
        pixels = pdf.render_pixels(document, 0, 1.0, exact=True)
    assert pixels is not None
    return pixels


def _exif(orientation: int, order: str) -> bytes:
    mark = b"II" if order == "<" else b"MM"
    tiff = (
        mark
        + struct.pack(order + "HI", 42, 8)
        + struct.pack(order + "H", 1)
        + struct.pack(order + "HHIHH", 0x0112, 3, 1, orientation, 0)
        + struct.pack(order + "I", 0)
    )
    body = b"Exif\x00\x00" + tiff
    return b"\xff\xe1" + struct.pack(">H", len(body) + 2) + body


def _jpeg(width: int, height: int, *segments: bytes, components: int = 3) -> bytes:
    frame = (
        struct.pack(">BHHB", 8, height, width, components)
        + b"\x01\x11\x00" * components
    )
    sof = b"\xff\xc0" + struct.pack(">H", len(frame) + 2) + frame
    return b"\xff\xd8" + b"".join(segments) + sof + b"\xff\xda\x00\x02"


# --- what a picture is ----------------------------------------------------------


@pytest.mark.parametrize(
    ("data", "kind"),
    [
        (b"\xff\xd8\xff\xe0 jpeg", "jpeg"),
        (b"\x89PNG\r\n\x1a\n png", "png"),
        (b"RIFF\x00\x00\x00\x00WEBPVP8 ", "webp"),
        (b"%PDF-1.7", "pdf"),
        (b"\n  %PDF-1.4", "pdf"),
        (b"GIF89a", None),
        (b"", None),
    ],
)
def test_a_picture_is_known_by_its_first_bytes(data: bytes, kind: str | None) -> None:
    assert images.sniff(data) == kind


@pytest.mark.parametrize(
    ("data", "size"),
    [
        pytest.param(webp(4032, 3024), (4032, 3024), id="extended WebP"),
        pytest.param(
            b"RIFF\x00\x00\x00\x00WEBPVP8L\x0a\x00\x00\x00\x2f"
            + (4031 | 3023 << 14).to_bytes(4, "little")
            + bytes(5),
            (4032, 3024),
            id="lossless WebP",
        ),
        pytest.param(
            b"RIFF\x00\x00\x00\x00WEBPVP8 \x0a\x00\x00\x00\x10\x02\x00\x9d\x01\x2a"
            + struct.pack("<HH", 4032, 3024),
            (4032, 3024),
            id="lossy WebP",
        ),
        pytest.param(png(30, 20), (30, 20), id="PNG"),
        pytest.param(b"\x89PNG\r\n\x1a\n cut", None, id="PNG with no header"),
        pytest.param(b"\xff\xd8\xff\xda\x00\x02", None, id="JPEG with no frame"),
        pytest.param(b"RIFF\x00\x00\x00\x00WEBPVP8 ", None, id="cut WebP"),
        pytest.param(b"GIF89a", None, id="not a picture we take"),
    ],
)
def test_a_picture_says_its_size(data: bytes, size: tuple[int, int] | None) -> None:
    assert images.picture_size(data) == size


@pytest.mark.parametrize(
    ("size", "factor"),
    [
        ((800, 1000), 3.0),
        ((1200, 1600), 2.0),
        ((3000, 4000), 1.0),
        ((100, 5000), 1.4),
        ((0, 10), 1.0),
    ],
)
def test_a_small_picture_is_scaled_up(size: tuple[int, int], factor: float) -> None:
    assert images.upscale_factor(*size) == pytest.approx(factor)


# --- JPEG -----------------------------------------------------------------------


@pytest.mark.parametrize("order", ["<", ">"])
def test_a_jpeg_header_gives_its_size_and_orientation(order: str) -> None:
    data = _jpeg(400, 300, _exif(6, order))

    info = images.jpeg_info(data)

    assert info == images.JpegInfo(400, 300, 3, 6, adobe=False)


def test_an_adobe_cmyk_jpeg_is_inverted() -> None:
    adobe = b"\xff\xee\x00\x0eAdobe\x00\x64\x00\x00\x00\x00\x02"
    data = _jpeg(40, 30, adobe, components=4)

    info = images.jpeg_info(data)
    wrapped = images.image_pdf(data)

    assert info is not None and info.adobe
    assert wrapped is not None
    assert b"/DeviceCMYK" in wrapped.pdf and b"/Decode [1 0 1 0" in wrapped.pdf


@pytest.mark.parametrize(
    "data",
    [b"\xff\xd8\xff\xda\x00\x02", b"\xff\xd8garbage", b"\xff\xd8"],
    ids=["scan_before_frame", "not_a_marker", "nothing"],
)
def test_a_jpeg_with_no_frame_is_none(data: bytes) -> None:
    assert images.jpeg_info(data) is None
    assert images.image_pdf(data) is None


def test_a_turned_jpeg_is_drawn_upright() -> None:
    data = _jpeg(400, 300, _exif(6, ">"))

    wrapped = images.image_pdf(data)

    assert wrapped is not None
    assert (wrapped.width, wrapped.height) == (300, 400)
    assert b"/Filter /DCTDecode" in wrapped.pdf
    assert data in wrapped.pdf


@pytest.mark.parametrize("orientation", range(1, 9))
def test_every_orientation_has_a_matrix(orientation: int) -> None:
    _, width, height = images.orientation_matrix(orientation, 400, 300)

    turned = orientation >= 5
    assert (width, height) == ((300, 400) if turned else (400, 300))


# --- PNG ------------------------------------------------------------------------


def test_a_grey_png_renders_as_it_is() -> None:
    data = png(40, 30, value=200)

    wrapped = images.image_pdf(data)
    pixels = _render(data)

    assert wrapped is not None
    assert (wrapped.width, wrapped.height, wrapped.scale) == (40, 30, 3.0)
    assert pixels.shape == (30, 40)
    assert np.all(np.abs(pixels.astype(int) - 200) <= 1)


def test_a_colour_png_renders_in_grey() -> None:
    pixels = _render(png(20, 10, colour_type=2, value=100))

    assert pixels.shape == (10, 20)
    assert np.all(np.abs(pixels.astype(int) - 100) <= 2)


def test_a_png_with_alpha_is_laid_on_white() -> None:
    raw = b"".join(b"\x00" + b"\x00\x00\x00\x80" * 4 for _ in range(3))

    pixels = _render(_png(4, 3, 6, raw))

    assert pixels.shape == (3, 4)
    assert np.all(np.abs(pixels.astype(int) - 127) <= 2)


def test_a_grey_png_with_alpha_is_laid_on_white() -> None:
    raw = b"".join(b"\x00" + b"\x00\xff\xff\x00" for _ in range(2))

    pixels = _render(_png(2, 2, 4, raw))

    assert pixels.tolist() == [[0, 255], [0, 255]]


def test_a_palette_png_renders() -> None:
    raw = b"".join(b"\x00" + b"\x00\x01" for _ in range(2))

    pixels = _render(_png(2, 2, 3, raw, palette=b"\x00\x00\x00\xff\xff\xff"))

    assert pixels.tolist() == [[0, 255], [0, 255]]


def test_a_png_that_cannot_be_carried_is_none() -> None:
    interlaced = bytearray(png(4, 4))
    interlaced[28] = 1  # IHDR's interlace byte, its CRC left wrong
    no_palette = _png(2, 2, 3, b"\x00\x00\x00" * 2)

    assert images.image_pdf(bytes(interlaced)) is None
    assert images.image_pdf(no_palette) is None
    assert images.image_pdf(b"\x89PNG\r\n\x1a\n") is None
    assert images.image_pdf(b"RIFF\x00\x00\x00\x00WEBP") is None


@pytest.mark.parametrize(
    ("raw", "expected"),
    [
        (b"\x00\x0a\x14\x00\x1e\x32", b"\x0a\x14\x1e\x32"),
        (b"\x01\x0a\x0a\x02\x14\x1e", b"\x0a\x14\x1e\x32"),
        (b"\x00\x0a\x14\x03\x19\x19", b"\x0a\x14\x1e\x32"),
        (b"\x00\x0a\x14\x04\x14\x14", b"\x0a\x14\x1e\x32"),
    ],
    ids=["none", "sub_and_up", "average", "paeth"],
)
def test_png_row_filters_are_undone(raw: bytes, expected: bytes) -> None:
    assert images.unfilter(raw, 2, 2, 1) == expected


def test_an_unknown_filter_or_short_rows_are_none() -> None:
    assert images.unfilter(b"\x07\x00\x00\x00\x00\x00", 2, 2, 1) is None
    assert images.unfilter(b"\x00\x00", 2, 2, 1) is None


# --- scaling up -----------------------------------------------------------------


def test_a_flat_picture_stays_flat_when_scaled_up() -> None:
    pixels = np.full((10, 20), 180, dtype=np.uint8)

    scaled = images.lanczos_scale(pixels, 2.5)

    assert scaled.shape == (25, 50)
    assert scaled.dtype == np.uint8
    assert np.all(scaled == 180)


def test_an_edge_stays_sharp_when_scaled_up() -> None:
    pixels = np.zeros((4, 8), dtype=np.uint8)
    pixels[:, 4:] = 255

    scaled = images.lanczos_scale(pixels, 3.0)

    assert scaled.shape == (12, 24)
    assert np.all(scaled[:, :10] <= 30)
    assert np.all(scaled[:, 14:] >= 225)


def test_a_factor_of_one_or_less_changes_nothing() -> None:
    pixels = np.zeros((4, 4), dtype=np.uint8)

    assert images.lanczos_scale(pixels, 1.0) is pixels
    assert images.lanczos_scale(pixels, 0.5) is pixels
