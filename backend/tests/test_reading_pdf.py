"""Tests for reading a PDF's text layer and rendering its pages (#506). The
PDFs are built by hand (``tests/reading_support.text_pdf``)."""

import pytest

from app.reading import pdf
from tests.reading_support import PAGE_HEIGHT, PAGE_WIDTH, TextLine, text_pdf

_MENU = text_pdf(
    [
        [
            TextLine("Mains", 72, 60, size=18, bold=True),
            TextLine("Grilled salmon", 72, 100, bold=True),
            TextLine("68", 480, 100),
            TextLine("Lemon butter, green beans", 72, 116),
        ],
        [],
    ]
)


def test_a_text_layer_is_read_as_words_with_their_fonts() -> None:
    with pdf.open_pdf(_MENU) as document:
        assert document is not None
        assert pdf.page_count(document) == 2
        page = pdf.text_page(document, 0)

    assert (page.width, page.height) == (PAGE_WIDTH, PAGE_HEIGHT)
    assert page.usable
    assert [word.text for word in page.words] == [
        "Mains",
        "Grilled",
        "salmon",
        "68",
        "Lemon",
        "butter,",
        "green",
        "beans",
    ]
    bold = {word.text: word.bold for word in page.words}
    assert bold["Mains"] and bold["salmon"]
    assert not bold["68"] and not bold["Lemon"]
    heading, name = page.words[0], page.words[1]
    assert heading.size > name.size
    # Display coordinates: y grows downwards, the heading above the dish.
    assert heading.y1 <= name.y0
    assert name.x0 == pytest.approx(72, abs=1)
    assert all(word.line is None for word in page.words)


def test_a_page_with_no_text_is_not_usable() -> None:
    with pdf.open_pdf(_MENU) as document:
        assert document is not None
        page = pdf.text_page(document, 1)

    assert page.words == ()
    assert page.letters == 0
    assert not page.usable


def test_a_page_with_too_few_letters_is_not_usable() -> None:
    data = text_pdf([[TextLine("Menu", 72, 60)]])

    with pdf.open_pdf(data) as document:
        assert document is not None
        page = pdf.text_page(document, 0)

    assert page.letters == 4
    assert not page.usable


@pytest.mark.parametrize("data", [b"", b"%PDF-1.7 broken", b"not a pdf"])
def test_a_document_pdfium_cannot_open_is_none(data: bytes) -> None:
    with pdf.open_pdf(data) as document:
        assert document is None
    # The lock is released whatever happened.
    assert pdf.PDFIUM_LOCK.acquire(blocking=False)
    pdf.PDFIUM_LOCK.release()


def test_the_lock_is_held_while_a_document_is_open() -> None:
    with pdf.open_pdf(_MENU) as document:
        assert document is not None
        assert not pdf.PDFIUM_LOCK.acquire(blocking=False)
    assert pdf.PDFIUM_LOCK.acquire(blocking=False)
    pdf.PDFIUM_LOCK.release()


def test_a_page_is_rendered_in_grey_as_a_pgm() -> None:
    with pdf.open_pdf(_MENU) as document:
        assert document is not None
        grey = pdf.render_grey(document, 1, 0.5)

    assert grey is not None
    width, height = round(PAGE_WIDTH * 0.5), round(PAGE_HEIGHT * 0.5)
    assert abs(grey.width - width) <= 1 and abs(grey.height - height) <= 1
    header = f"P5\n{grey.width} {grey.height}\n255\n".encode()
    assert grey.pgm.startswith(header)
    assert len(grey.pgm) == len(header) + grey.width * grey.height
    # White paper with the grey box drawn on it.
    body = grey.pgm[len(header) :]
    assert max(body) == 255 and min(body) < 200


def test_a_render_is_capped_on_its_long_side() -> None:
    with pdf.open_pdf(_MENU) as document:
        assert document is not None
        pixels = pdf.render_pixels(document, 0, 100.0)

    assert pixels is not None
    assert max(pixels.shape) <= pdf.MAX_RENDER_SIDE


def test_ocr_renders_at_300_dpi_within_the_cap() -> None:
    assert pdf.ocr_scale(595, 842) == pytest.approx(300 / 72)
    assert pdf.ocr_scale(5000, 3000) == pytest.approx(pdf.MAX_RENDER_SIDE / 5000)
