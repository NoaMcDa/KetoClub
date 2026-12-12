"""The scan upload limits (architecture.md D35): chosen for hosting, equal
on the app and the server, and still read under their old names.

The app keeps every page it sends under ``maxScanPageBytes`` (shrinking a
PDF menu over it on the device) and at most ``maxScanPages`` pages; the
server refuses more. If the two disagreed, a scan the app accepts would be
refused, so the Dart constants are read from ``lib/utils/constants.dart``
and pinned to the server's defaults here.
"""

import logging
import re
from pathlib import Path

import pytest

from app.config import RENAMED_SETTINGS, Settings
from app.reading.pdf import MIN_TEXT_LETTERS
from app.reading.reader import MAX_OCR_PAGES, MAX_PDF_PAGES
from app.routers.scan import max_scan_body_bytes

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


def _defaults() -> Settings:
    return Settings(DATABASE_URL="sqlite:///:memory:")


def test_the_page_limits_equal_the_apps() -> None:
    settings = _defaults()

    assert settings.SCAN_MAX_PAGES == _dart_int("maxScanPages")
    assert settings.SCAN_MAX_PAGE_BYTES == _dart_int("maxScanPageBytes")


def test_the_website_pdf_cap_equals_the_apps() -> None:
    assert _defaults().WEBSITE_MAX_PDF_BYTES == _dart_int("websiteMaxPdfBytes")
    assert _defaults().WEBSITE_MAX_HTML_BYTES == _dart_int("websiteMaxHtmlBytes")


def test_the_app_shrinks_pdfs_to_the_readers_caps() -> None:
    # The PDF shrinker keeps what this reader reads (D35): the pages it
    # reads, the pages it OCRs and what makes a page a text page.
    assert _dart_int("scanPdfMaxPages") == MAX_PDF_PAGES
    assert _dart_int("scanMaxPicturePages") == MAX_OCR_PAGES
    assert _dart_int("scanTextPageMinLetters") == MIN_TEXT_LETTERS


def test_the_largest_valid_scan_fits_one_cloud_run_request() -> None:
    assert max_scan_body_bytes(_defaults()) < _CLOUD_RUN_MAX_REQUEST_BYTES


@pytest.mark.parametrize(("old", "new"), sorted(RENAMED_SETTINGS.items()))
def test_an_old_name_is_still_read_with_a_warning(
    old: str, new: str, caplog: pytest.LogCaptureFixture
) -> None:
    with caplog.at_level(logging.WARNING, logger="ketoclub.config"):
        settings = Settings(DATABASE_URL="sqlite:///:memory:", **{old: 5})  # type: ignore[arg-type]

    assert getattr(settings, new) == 5
    assert f"{old} -> {new}" in caplog.text
    # It is read, so it is not among the settings nothing reads (D34).
    assert len(caplog.records) == 1


def test_the_new_name_wins_over_the_old() -> None:
    settings = Settings(
        DATABASE_URL="sqlite:///:memory:",
        SCAN_MAX_PAGES=4,
        VISION_MAX_IMAGES=2,  # type: ignore[call-arg]
    )

    assert settings.SCAN_MAX_PAGES == 4


def test_an_old_name_in_dot_env_is_read_with_a_warning(
    tmp_path: Path, caplog: pytest.LogCaptureFixture
) -> None:
    env = tmp_path / ".env"
    env.write_text(
        "VISION_MAX_IMAGES=4\nDATABASE_URL=sqlite:///:memory:\n", encoding="utf-8"
    )
    with caplog.at_level(logging.WARNING, logger="ketoclub.config"):
        settings = Settings(_env_file=env)  # type: ignore[call-arg]

    assert settings.SCAN_MAX_PAGES == 4
    assert "VISION_MAX_IMAGES -> SCAN_MAX_PAGES" in caplog.text
    assert "nothing reads" not in caplog.text


def test_an_old_name_in_the_environment_is_read_with_a_warning(
    monkeypatch: pytest.MonkeyPatch, caplog: pytest.LogCaptureFixture
) -> None:
    monkeypatch.setenv("VISION_MAX_IMAGE_BYTES", "1234")

    with caplog.at_level(logging.WARNING, logger="ketoclub.config"):
        settings = _defaults()

    assert settings.SCAN_MAX_PAGE_BYTES == 1234
    assert "VISION_MAX_IMAGE_BYTES -> SCAN_MAX_PAGE_BYTES" in caplog.text
    assert "nothing reads" not in caplog.text
