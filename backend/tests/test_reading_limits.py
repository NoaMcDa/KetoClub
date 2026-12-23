"""What one request may cost the reader (#760): the characters of a text
layer, the memory and time of the process that opens a file, and a read's
budget. Every file is synthetic."""

import os
import subprocess
import sys
import time
import zlib
from typing import Any

import pytest

from app.reading import pdf_process, process
from app.reading.budget import ReadBudget
from app.reading.reader import PageReader
from app.reading.tesseract import Tesseract
from tests.reading_support import (
    FakeTesseract,
    TextLine,
    ocr_line,
    png,
    text_pdf,
    tsv,
)

_LINE = TextLine("Grilled salmon with lemon butter", 72, 100)
_SHORT = [_LINE]
_LONG = [
    TextLine("Grilled salmon with lemon butter", 72, 80 + 20 * i) for i in range(20)
]
_PHOTO = png(300, 420)
_ONE_LINE = tsv(ocr_line("Grilled salmon 68", 60, 120, 1))


def _form_bomb(calls: int) -> bytes:
    """A PDF of a few KB whose one page draws a form of 624,000 characters
    ``calls`` times: 3.9 GiB in PDFium at 40."""
    form = zlib.compress(
        b"BT /F1 1 Tf 5 5 Td "
        + (b"(" + b"abcd ef " * 130 + b") Tj 0 1.2 Td ") * 600
        + b" ET",
        9,
    )
    content = b"/X Do " * calls
    objects = [
        b"<</Type/Catalog/Pages 2 0 R>>",
        b"<</Type/Pages/Count 1/Kids[6 0 R]>>",
        b"<</Type/Font/Subtype/Type1/BaseFont/Helvetica>>",
        b"<</Type/XObject/Subtype/Form/BBox[0 0 600 800]"
        b"/Resources<</Font<</F1 3 0 R>>>>/Length %d/Filter/FlateDecode>>stream\n"
        % len(form)
        + form
        + b"\nendstream",
        b"<</Length %d>>stream\n" % len(content) + content + b"\nendstream",
        b"<</Type/Page/Parent 2 0 R/MediaBox[0 0 600 800]"
        b"/Resources<</XObject<</X 4 0 R>>>>/Contents 5 0 R>>",
    ]
    out = b"%PDF-1.4\n"
    offsets = []
    for number, value in enumerate(objects, start=1):
        offsets.append(len(out))
        out += b"%d 0 obj\n" % number + value + b"\nendobj\n"
    table = b"".join(b"%010d 00000 n \n" % offset for offset in offsets)
    return out + (
        b"xref\n0 7\n0000000000 65535 f \n" + table + b"trailer<</Size 7/Root 1 0 R>>\n"
        b"startxref\n%d\n%%%%EOF" % len(out)
    )


def test_a_page_over_its_characters_is_unreadable_and_the_others_are_read() -> None:
    reader = PageReader(tesseract=None, max_page_chars=200)

    reading = reader.read([text_pdf([_SHORT, _LONG, _SHORT])])

    assert len(reading.pages) == 2
    assert (reading.unreadable, reading.skipped, reading.needs_ocr) == (1, 0, 0)


def test_the_characters_of_a_request_are_counted_over_all_its_pdfs() -> None:
    reader = PageReader(tesseract=None, max_chars=80)

    reading = reader.read([text_pdf([_SHORT, _SHORT]), text_pdf([_SHORT, _SHORT])])

    assert [page.page for page in reading.pages] == [1, 1]
    assert (reading.unreadable, reading.skipped) == (0, 2)


@pytest.mark.skipif(sys.platform == "win32", reason="no memory limit on Windows")
def test_a_small_pdf_that_asks_for_gigabytes_costs_the_server_nothing() -> None:
    bomb = _form_bomb(40)
    assert len(bomb) < 10_000

    started = time.monotonic()
    reading = PageReader(tesseract=None).read([bomb, text_pdf([_SHORT])])

    assert time.monotonic() - started < 20
    assert reading.unreadable == 1
    assert [page.page for page in reading.pages] == [2]


def test_the_files_process_sees_none_of_the_servers_settings(
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    monkeypatch.setenv("ADMIN_TOKEN", "x" * 40)
    seen: dict[str, Any] = {}

    def run(arguments: list[str], **kwargs: Any) -> Any:
        seen.update(kwargs)
        return subprocess.CompletedProcess(arguments, 0, b'{"none":true}\n', b"")

    monkeypatch.setattr(process, "run", run)

    assert pdf_process.photo(_PHOTO, ReadBudget()) is None
    assert "ADMIN_TOKEN" not in seen["env"]


def test_the_pages_read_before_the_process_ends_are_kept(
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    page = b'{"width":1.0,"height":2.0,"chars":4,"words":[["soup",0,0,1,1,1,false]]}\n'

    def run(arguments: list[str], **_: Any) -> Any:
        raise subprocess.TimeoutExpired(
            arguments, 1, output=b'{"count":3}\n' + page + b'{"wid'
        )

    monkeypatch.setattr(process, "run", run)
    limits = {"max_pages": 9, "max_page_chars": 9, "max_chars": 9}

    slow = pdf_process.pdf_text(b"", ReadBudget(), **limits)
    late = pdf_process.pdf_text(b"", ReadBudget(deadline=0.0), **limits)

    assert [layer.words[0].text for layer in slow.pages if layer.words] == ["soup"]
    assert (slow.unreadable, slow.timed_out) == (2, 0)
    assert (late.unreadable, late.timed_out) == (0, 2)


def test_a_spent_budget_reads_nothing_more() -> None:
    fake = FakeTesseract([_ONE_LINE, _ONE_LINE, _ONE_LINE])
    budget = ReadBudget()

    def run(arguments: list[str], **kwargs: Any) -> Any:
        budget.stop()  # The client leaves while the first page is read.
        return fake(arguments, **kwargs)

    reading = PageReader(Tesseract("tesseract"), runner=run).read(
        [_PHOTO, _PHOTO, _PHOTO], budget
    )

    assert len(fake.calls) == 1
    assert [page.page for page in reading.pages] == [1]
    assert reading.timed_out == 2


def test_a_page_gets_no_more_than_the_time_that_is_left() -> None:
    fake = FakeTesseract([_ONE_LINE])
    budget = ReadBudget(deadline=100.0, clock=lambda: 95.0)

    PageReader(Tesseract("tesseract", timeout_seconds=30), runner=fake).read(
        [_PHOTO], budget
    )

    assert fake.calls[0]["timeout"] == 5.0


def _sleeper() -> list[str]:
    return [
        sys.executable,
        "-c",
        "import time; print('hi', flush=True); time.sleep(60)",
    ]


def test_a_process_is_killed_when_the_budget_is_spent() -> None:
    until = time.monotonic() + 1.0

    with pytest.raises(subprocess.TimeoutExpired) as raised:
        process.run(
            _sleeper(),
            input=b"x" * 200_000,
            timeout=50,
            env=dict(os.environ),
            spent=lambda: time.monotonic() > until,
        )

    assert time.monotonic() < until + 10
    assert (raised.value.output or b"").strip() == b"hi"


def test_a_process_slow_to_start_still_gets_its_whole_file() -> None:
    # Slower to its first read than POLL_SECONDS, and sent more than a pipe
    # holds: a photograph on a server with one busy core.
    late = "import sys, time; time.sleep(0.8); print(len(sys.stdin.buffer.read()))"

    done = process.run(
        [sys.executable, "-c", late],
        input=b"x" * 2_000_000,
        timeout=20,
        env=dict(os.environ),
    )

    assert (done.returncode, done.stdout.strip()) == (0, b"2000000")


def test_a_process_that_never_reads_its_file_is_killed_at_its_timeout() -> None:
    started = time.monotonic()
    with pytest.raises(subprocess.TimeoutExpired):
        process.run(
            _sleeper(), input=b"x" * 2_000_000, timeout=0.5, env=dict(os.environ)
        )
    assert time.monotonic() - started < 5


@pytest.mark.parametrize("output", [b"", b'{"width":1', b'{"width":1}\n'])
def test_a_picture_whose_process_took_too_long_is_unreadable(
    monkeypatch: pytest.MonkeyPatch, output: bytes
) -> None:
    def run(arguments: list[str], **_: Any) -> Any:
        raise subprocess.TimeoutExpired(arguments, 1, output=output)

    monkeypatch.setattr(process, "run", run)

    with pytest.raises(pdf_process.Unreadable):
        pdf_process.photo(_PHOTO, ReadBudget())
    assert pdf_process.pdf_page(b"", ReadBudget(), 0, 1.0) is None


def test_a_process_is_killed_at_its_timeout() -> None:
    started = time.monotonic()

    with pytest.raises(subprocess.TimeoutExpired):
        process.run(_sleeper(), input=b"", timeout=0.5, env=dict(os.environ))

    assert time.monotonic() - started < 10
