"""Tests for reading a scan's pages the cheapest way that works (#506).
Every page is synthetic and Tesseract is a stand-in answering TSV."""

import logging

import pytest

from app.reading.reader import PageReader
from app.reading.tesseract import Tesseract
from tests.reading_support import (
    FakeTesseract,
    OcrWord,
    TextLine,
    ocr_line,
    png,
    text_pdf,
    tsv,
    webp,
)

_MENU = text_pdf(
    [
        [
            TextLine("Grilled salmon", 72, 100, bold=True),
            TextLine("68", 480, 100),
            TextLine("Lemon butter, green beans", 72, 116),
        ]
    ]
)
_SCANNED = text_pdf([[]])
_PHOTO = png(300, 420)
_WEBP = webp(600, 800)
_ONE_LINE = tsv(ocr_line("Grilled salmon 68", 60, 120, 1))


def _reader(
    answers: list[str | BaseException | None] | None, **fields: int
) -> tuple[PageReader, FakeTesseract]:
    fake = FakeTesseract(list(answers or []))
    tesseract = None if answers is None else Tesseract("tesseract")
    return PageReader(tesseract=tesseract, runner=fake, **fields), fake


def test_a_pdf_text_layer_needs_no_tesseract() -> None:
    reader, fake = _reader(None)

    reading = reader.read([_MENU])

    assert [page.page for page in reading.pages] == [1]
    page = reading.pages[0]
    assert page.styled
    assert "salmon" in [word.text for word in page.words]
    assert (reading.needs_ocr, reading.unreadable, reading.skipped) == (0, 0, 0)
    assert fake.calls == []


def test_a_page_with_no_text_needs_tesseract() -> None:
    reader, _ = _reader(None)

    reading = reader.read([_SCANNED, _PHOTO, _WEBP])

    assert reading.pages == ()
    assert reading.needs_ocr == 3


def test_a_page_with_no_text_is_rendered_for_tesseract() -> None:
    reader, fake = _reader([_ONE_LINE])

    reading = reader.read([_SCANNED])

    assert len(fake.calls) == 1
    image = fake.calls[0]["input"]
    assert image.startswith(b"P5\n2480 3509\n255\n")
    page = reading.pages[0]
    assert (page.width, page.height) == (2480, 3509)
    assert page.scale == 1.0
    assert not page.styled
    assert [word.text for word in page.words] == ["Grilled", "salmon", "68"]


def test_a_photograph_is_scaled_up_in_grey() -> None:
    reader, fake = _reader([_ONE_LINE])

    reading = reader.read([_PHOTO])

    assert fake.calls[0]["input"].startswith(b"P5\n900 1260\n255\n")
    assert (reading.pages[0].width, reading.pages[0].height) == (900, 1260)
    # The readability gate judges the photograph's own pixels (#565).
    assert reading.pages[0].scale == 3.0


def test_a_picture_that_cannot_be_wrapped_goes_to_tesseract_as_it_is() -> None:
    answer = tsv([OcrWord("salmon", 100, 50, 90, 30), OcrWord("68", 400, 52, 40, 30)])
    reader, fake = _reader([answer])

    reading = reader.read([_WEBP])

    assert fake.calls[0]["input"] == _WEBP
    page = reading.pages[0]
    assert (page.width, page.height) == (440, 82)
    assert page.scale == 1.0


@pytest.mark.parametrize(
    "picture",
    [
        pytest.param(webp(8000, 6000), id="a WebP over the most pixels"),
        pytest.param(b"RIFF\x00\x00\x00\x00WEBPVP8 no size", id="no size to read"),
        pytest.param(b"II*\x00 a TIFF, sent as a JPEG", id="no picture we take"),
    ],
)
def test_a_picture_that_could_unpack_to_anything_never_reaches_tesseract(
    picture: bytes,
) -> None:
    """#807: Tesseract unpacks it with no bound of ours."""
    reader, fake = _reader([_ONE_LINE])

    reading = reader.read([picture])

    assert fake.calls == []
    assert reading.pages == ()
    assert reading.unreadable == 1


def test_pages_keep_their_scan_numbers_in_order() -> None:
    reader, _ = _reader([_ONE_LINE, _ONE_LINE])

    reading = reader.read([_PHOTO, _MENU, _PHOTO])

    assert [(page.page, page.styled) for page in reading.pages] == [
        (1, False),
        (2, True),
        (3, False),
    ]


def test_photographs_past_the_cap_are_skipped() -> None:
    reader, fake = _reader([_ONE_LINE] * 3, max_ocr_pages=2)

    reading = reader.read([_PHOTO, _SCANNED, _PHOTO])

    assert len(fake.calls) == 2
    assert reading.skipped == 1
    assert [page.page for page in reading.pages] == [1, 2]


def test_pdf_pages_past_the_cap_are_skipped() -> None:
    page = [TextLine("Grilled salmon with lemon butter and beans", 72, 100)]
    reader, _ = _reader(None, max_pdf_pages=2)

    reading = reader.read([text_pdf([page, page, page])])

    assert len(reading.pages) == 2
    assert reading.skipped == 1


@pytest.mark.parametrize(
    "answer", [None, OSError("gone")], ids=["failed", "not_started"]
)
def test_a_page_tesseract_cannot_read_is_unreadable(
    answer: BaseException | None,
) -> None:
    reader, _ = _reader([answer])

    reading = reader.read([_PHOTO])

    assert reading.pages == ()
    assert reading.unreadable == 1


def test_a_damaged_pdf_is_unreadable() -> None:
    reader, _ = _reader(None)

    reading = reader.read([b"%PDF-1.7 damaged"])

    assert reading.pages == ()
    assert reading.unreadable == 1


def test_several_pages_can_be_read_at_once() -> None:
    first = tsv(ocr_line("Grilled salmon", 60, 120, 1))
    second = tsv(ocr_line("Ribeye steak", 60, 120, 1))
    reader, fake = _reader([first, second], ocr_workers=2)

    reading = reader.read([_PHOTO, _PHOTO])

    assert len(fake.calls) == 2
    texts = sorted(" ".join(w.text for w in page.words) for page in reading.pages)
    assert texts == ["Grilled salmon", "Ribeye steak"]


def test_the_read_is_logged_as_counts_only(caplog: pytest.LogCaptureFixture) -> None:
    caplog.set_level(logging.INFO)
    reader, _ = _reader([_ONE_LINE])

    reader.read([_PHOTO, _MENU])

    assert "read pages=2" in caplog.text
    assert "salmon" not in caplog.text
