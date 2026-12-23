"""The scan upload limits (architecture.md D35): chosen for hosting, equal
on the app and the server.

The app keeps every page it sends under ``maxScanPageBytes`` (shrinking a
PDF menu over it on the device) and at most ``maxScanPages`` pages; the
server refuses more. If the two disagreed, a scan the app accepts would be
refused, so the Dart constants are read from ``lib/utils/constants.dart``
and pinned to the server's here.
"""

import re
from pathlib import Path

from app.reading.pdf import MIN_TEXT_LETTERS
from app.reading.reader import MAX_OCR_PAGES, MAX_PDF_PAGES
from app.routers.scan import max_scan_body_bytes
from app.services.scan import SCAN_MAX_PAGE_BYTES, SCAN_MAX_PAGES

_CONSTANTS = Path(__file__).resolve().parents[2] / "lib" / "utils" / "constants.dart"

_CLOUD_RUN_MAX_REQUEST_BYTES = 32 * 1024 * 1024
"""The largest HTTP/1 request body Cloud Run accepts."""


def _dart_int(name: str) -> int:
    """The value of ``const int <name> = <expression>;`` in constants.dart,
    where the expression is integers multiplied together."""
    text = _CONSTANTS.read_text(encoding="utf-8")
    match = re.search(rf"const int {name} = ([0-9 *]+);", text)
    assert match is not None, f"{name} not found in {_CONSTANTS}"
    value = 1
    for factor in match.group(1).split("*"):
        value *= int(factor)
    return value


def test_the_page_limits_equal_the_apps() -> None:
    assert SCAN_MAX_PAGES == _dart_int("maxScanPages")
    assert SCAN_MAX_PAGE_BYTES == _dart_int("maxScanPageBytes")


def test_the_app_shrinks_pdfs_to_the_readers_caps() -> None:
    # The PDF shrinker keeps what this reader reads (D35): the pages it
    # reads, the pages it OCRs and what makes a page a text page.
    assert _dart_int("scanPdfMaxPages") == MAX_PDF_PAGES
    assert _dart_int("scanMaxPicturePages") == MAX_OCR_PAGES
    assert _dart_int("scanTextPageMinLetters") == MIN_TEXT_LETTERS


def test_the_largest_valid_scan_fits_one_cloud_run_request() -> None:
    assert max_scan_body_bytes() < _CLOUD_RUN_MAX_REQUEST_BYTES
