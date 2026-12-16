"""Tests for ``POST /v1/website-menu`` (D19, D25, #334, #557).

The pages are the golden website corpus (``website.json``, exported from the
Dart reader over ``test/fixtures/website/``); every site and robots.txt is a
respx route nested inside the autouse network block from ``conftest``, and
DNS is a stub table. Nothing leaves the sandbox. No language model is behind
the route (#557): a menu is Keton's or the rule engine's. A PDF menu is read
with no tokens (D33, #506): the PDFs here are built by hand
(``tests/reading_support.py``) and no test needs Tesseract.
"""

import json
import logging
import re
from collections.abc import Iterator
from contextlib import contextmanager
from pathlib import Path
from typing import Any

import httpx
import pytest
import respx
from fastapi.testclient import TestClient
from sqlalchemy import select
from sqlalchemy.orm import Session

from app.config import Settings
from app.keto.models import Menu, to_json
from app.keto.vocabulary import vocabulary
from app.main import create_app
from app.models import StoredMenu
from app.reading.reader import PageReader
from app.reading.tesseract import Tesseract
from app.schemas import WebsiteMenuResponse
from app.services import menu_store
from app.website.ref import normalise_website_url, website_ref
from tests.analysis_support import (
    GOOGLE_HOST,
    HEADERS,
    INSTALL_ID,
    database_text,
    golden_entry,
    keton_settings,
    settings,
)
from tests.reading_support import FakeTesseract, TextLine, text_pdf, tsv

# These menus are English and their subject is not the menu's language:
# served as if an engine answered English (D40, ``conftest.english_served``).
pytestmark = pytest.mark.usefixtures("english_served")

_PATH = "/v1/website-menu"
_SITE = "https://cafe-noir.example"
_HOME = f"{_SITE}/"
_PUBLIC = "93.184.216.34"
_OPTIONS = {"netCarbLimitGrams": 6, "dietaryConstraints": []}
_PDF_URL = "https://files.example-cdn.com/cafe-noir/Menu-2026.pdf?v=3"
_PDF = b"%PDF-1.7\n" + b"a menu " * 16
_MENU_PDF = text_pdf(
    [
        [
            TextLine("Mains", 72, 60, size=18, bold=True),
            TextLine("Grilled salmon", 72, 100, bold=True),
            TextLine("68", 480, 100),
            TextLine("Lemon butter, green beans", 72, 116),
            TextLine("Ribeye steak", 72, 150, bold=True),
            TextLine("112", 480, 150),
            TextLine("Chimichurri, roasted vegetables", 72, 166),
        ]
    ]
)
_KETON = {"kind": "model", "model": "keton", "version": "0.4"}
_NOT_CONFIGURED = {"kind": "rules", "reason": "notConfigured"}
_PDF_NOT_READ = {"reason": "notConfigured", "status_code": 502}


class _FakeClock:
    def __call__(self) -> float:
        return 1000.0


@contextmanager
def _client(
    app_settings: Settings, addresses: dict[str, list[str]] | None = None
) -> Iterator[TestClient]:
    app = create_app(settings=app_settings)
    table = addresses or {}

    async def resolve(host: str) -> list[str]:
        return table.get(host, [_PUBLIC])

    app.state.resolve_host = resolve
    app.state.website_clock = _FakeClock()
    with TestClient(app) as test_client:
        yield test_client


@pytest.fixture
def web() -> Iterator[respx.MockRouter]:
    with respx.mock(assert_all_called=False) as router:
        router.get(f"{_SITE}/robots.txt").respond(404)
        router.get("https://files.example-cdn.com/robots.txt").respond(404)
        yield router


@pytest.fixture
def app_client() -> Iterator[TestClient]:
    with _client(settings()) as test_client:
        yield test_client


def _page(name: str) -> str:
    return str(golden_entry("website.json", name)["html"])


def _html(body: str, **headers: str) -> httpx.Response:
    return httpx.Response(
        200,
        content=body.encode(),
        headers={"content-type": "text/html; charset=utf-8", **headers},
    )


def _pdf(content: bytes = _PDF) -> httpx.Response:
    return httpx.Response(
        200, content=content, headers={"content-type": "application/pdf"}
    )


def _post(
    test_client: TestClient,
    url: str = _SITE,
    options: Any = None,
    headers: dict[str, str] | None = None,
) -> httpx.Response:
    return test_client.post(
        _PATH,
        json={"url": url, "options": options or _OPTIONS},
        headers=HEADERS if headers is None else headers,
    )


def _stored(test_client: TestClient) -> list[StoredMenu]:
    app: Any = test_client.app
    with Session(app.state.engine) as session:
        rows = list(session.scalars(select(StoredMenu)))
        session.expunge_all()
    return rows


def _assert_round_trips(body: dict[str, Any]) -> None:
    assert to_json(WebsiteMenuResponse.model_validate(body)) == body


# --- the ref ------------------------------------------------------------------


@pytest.mark.parametrize(
    ("raw", "normalised"),
    [
        ("https://Cafe-Noir.Example/", "https://cafe-noir.example"),
        ("  https://cafe-noir.example  ", "https://cafe-noir.example"),
        (
            "HTTP://cafe-noir.example:80/menu/?a=1#top",
            "http://cafe-noir.example/menu?a=1",
        ),
        # A port the fetcher refuses has no ref, as in the app (#283).
        ("https://cafe-noir.example:8443/x/", None),
        (
            "https://cafe-noir.example/תפריט/",
            "https://cafe-noir.example/%D7%AA%D7%A4%D7%A8%D7%99%D7%98",
        ),
        ("https://8.8.8.8/", "https://8.8.8.8"),
        # R5 T8: a host in Hebrew letters is stored in its ASCII form.
        (
            "https://קפה.co.il/תפריט/",
            "https://xn--8db5ai.co.il/%D7%AA%D7%A4%D7%A8%D7%99%D7%98",
        ),
        ("https://CAFÉ.example/", "https://xn--caf-dma.example"),
        ("https://קפה-נואר.co.il", "https://xn----0hckf8cvauo.co.il"),
        ("https://a%2Fb.co.il/", None),
        ("https://%FF.co.il/", None),
        ("ftp://cafe-noir.example/", None),
        ("https://localhost/", None),
        ("https://cafe.local/", None),
        ("https://10.0.0.1/", None),
        ("https://1.2.3/", None),
        ("https://999.1.1.1/", None),
        ("https://user@cafe-noir.example/", None),
        ("https://.cafe-noir.example/", None),
        ("https:// bad", None),
        ("http://[bad", None),
    ],
)
def test_a_website_url_is_normalised_as_the_app_does(
    raw: str, normalised: str | None
) -> None:
    assert normalise_website_url(raw) == normalised
    ref = website_ref(raw)
    if normalised is None:
        assert ref is None
    else:
        assert ref is not None
        assert (ref.source, ref.platform_id) == ("website", normalised)


# --- a menu in the page itself ------------------------------------------------


def test_a_json_ld_menu_is_read_and_classified_by_the_rules_with_keton_off(
    web: respx.MockRouter,
) -> None:
    web.get(_HOME).mock(return_value=_html(_page("jsonld_menu.html")))
    google = web.route(host=GOOGLE_HOST).respond(500)
    with _client(settings()) as test_client:
        response = _post(test_client)
        rows = _stored(test_client)

    assert response.status_code == 200
    body = response.json()
    _assert_round_trips(body)
    entry = golden_entry("website.json", "jsonld_menu.html")
    assert body["menu"]["categories"] == entry["located"]["categories"]
    assert body["menu"]["venueRef"] == {"source": "website", "platformId": _SITE}
    assert body["menu"]["currency"] == "ILS"
    assert body["menu"]["venueName"] is None
    assert body["analysis"]["engine"] == _NOT_CONFIGURED
    assert body["analysis"]["schemaVersion"] == 1
    assert body["analysis"]["options"] == _OPTIONS
    assert not google.called
    assert [(row.source, row.platform_id) for row in rows] == [("website", _SITE)]
    # The menu is stored; a rules result is not (D24).
    assert rows[0].analysis_json is None


def test_a_keton_analysis_is_cached_and_stored_without_options_or_install_id(
    keton_bundle: Path,
    web: respx.MockRouter,
    caplog: pytest.LogCaptureFixture,
) -> None:
    caplog.set_level(logging.DEBUG)
    web.get(_HOME).mock(return_value=_html(_page("jsonld_menu.html")))
    google = web.route(host=GOOGLE_HOST).respond(500)
    app_settings = keton_settings(keton_bundle, KETON_SOURCES="wolt,website")
    with _client(app_settings) as test_client:
        first = _post(test_client)
        second = _post(test_client)
        rows = _stored(test_client)
        app: Any = test_client.app
        dumped = database_text(app.state.engine)

    assert first.status_code == 200
    assert first.headers["X-KetoClub-Cache"] == "miss"
    assert second.headers["X-KetoClub-Cache"] == "hit"
    body = first.json()
    _assert_round_trips(body)
    assert body["analysis"]["engine"] == _KETON
    assert body["analysis"]["options"] == _OPTIONS
    assert body["analysis"]["schemaVersion"] == 1

    assert len(rows) == 1
    assert rows[0].submission_count == 2
    assert rows[0].venue_name is None
    stored_analysis = json.loads(rows[0].analysis_json or "{}")
    assert "options" not in stored_analysis
    assert stored_analysis["engine"] == _KETON
    assert json.loads(rows[0].menu_json)["venueRef"]["platformId"] == _SITE

    assert INSTALL_ID not in dumped
    assert INSTALL_ID[:8] not in caplog.text
    ours = "\n".join(
        record.getMessage()
        for record in caplog.records
        if record.name.startswith("ketoclub")
    )
    assert "https://cafe-noir.example" not in ours
    assert not google.called


def test_an_empty_keton_bucket_keeps_the_menu_with_the_rules(
    keton_bundle: Path, web: respx.MockRouter
) -> None:
    web.get(_HOME).mock(return_value=_html(_page("jsonld_menu.html")))
    google = web.route(host=GOOGLE_HOST).respond(500)
    app_settings = keton_settings(
        keton_bundle, KETON_SOURCES="wolt,website", KETON_RATE_LIMIT_PER_MINUTE=0
    )
    with _client(app_settings) as test_client:
        response = _post(test_client)

    assert response.status_code == 200
    assert response.json()["analysis"]["engine"] == {
        "kind": "rules",
        "reason": "rateLimited",
    }
    assert not google.called


def test_a_json_ld_menu_with_no_dish_is_menu_not_found(
    app_client: TestClient, web: respx.MockRouter
) -> None:
    page = (
        '<script type="application/ld+json">'
        '{"@type": "Menu", "hasMenuSection": [{"name": "Empty"}]}'
        "</script><p>Welcome</p>"
    )
    web.get(_HOME).mock(return_value=_html(page))

    response = _post(app_client)

    assert response.json() == {"reason": "menuNotFound", "status_code": 404}
    assert _stored(app_client) == []


def test_the_menu_store_is_not_written_when_disabled(web: respx.MockRouter) -> None:
    web.get(_HOME).mock(return_value=_html(_page("jsonld_menu.html")))
    with _client(settings(MENU_STORE_ENABLED=False)) as test_client:
        response = _post(test_client)
        rows = _stored(test_client)

    assert response.json()["analysis"] is not None
    assert rows == []


def test_the_menu_store_is_not_written_once_the_write_cap_is_full(
    web: respx.MockRouter, caplog: pytest.LogCaptureFixture
) -> None:
    """D56: the copy this route keeps spends the server-wide write cap;
    once it is full the menu is answered and not stored."""
    web.get(_HOME).mock(return_value=_html(_page("jsonld_menu.html")))
    with _client(settings(MENU_STORE_WRITES_PER_HOUR=1)) as test_client:
        app: Any = test_client.app
        assert app.state.store_write_cap.spend().allowed  # another write
        response = _post(test_client)
        rows = _stored(test_client)

    assert response.status_code == 200
    assert response.json()["analysis"] is not None
    assert rows == []
    assert "website_menu store refused=storeRateLimited window=hour" in caplog.text


def test_a_store_failure_never_fails_the_read(
    app_client: TestClient,
    web: respx.MockRouter,
    monkeypatch: pytest.MonkeyPatch,
    caplog: pytest.LogCaptureFixture,
) -> None:
    def broken(*_args: object, **_kwargs: object) -> None:
        raise RuntimeError("database gone")

    monkeypatch.setattr(menu_store, "upsert", broken)
    web.get(_HOME).mock(return_value=_html(_page("jsonld_menu.html")))

    response = _post(app_client)

    assert response.status_code == 200
    assert "website_menu store failed" in caplog.text


# --- one link hop -------------------------------------------------------------


def test_a_menu_link_is_followed_once_and_its_page_read(
    app_client: TestClient, web: respx.MockRouter
) -> None:
    web.get(_HOME).mock(return_value=_html(_page("menu_link.html")))
    linked = web.get(f"{_SITE}/food/menu/").mock(
        return_value=_html(_page("menu_page_inline_prices.html"))
    )

    response = _post(app_client)

    assert response.status_code == 200
    assert linked.call_count == 1
    body = response.json()
    _assert_round_trips(body)
    entry = golden_entry("website.json", "menu_page_inline_prices.html")
    assert body["menu"]["categories"] == entry["textMenu"]["categories"]
    assert body["menu"]["venueRef"] == {"source": "website", "platformId": _SITE}
    assert body["analysis"]["engine"] == _NOT_CONFIGURED


def test_a_linked_page_is_never_followed_further(
    app_client: TestClient, web: respx.MockRouter
) -> None:
    web.get(_HOME).mock(return_value=_html(_page("menu_link.html")))
    # The linked page links to a menu again, and holds none itself.
    web.get(f"{_SITE}/food/menu/").mock(return_value=_html(_page("menu_link.html")))

    response = _post(app_client)

    assert response.json() == {"reason": "menuNotFound", "status_code": 404}
    assert len(web.calls) == 3  # robots.txt, the page, the linked page


def test_every_fetch_spends_the_install_website_budget(
    web: respx.MockRouter,
) -> None:
    web.get(_HOME).mock(return_value=_html(_page("menu_link.html")))
    web.get(f"{_SITE}/food/menu/").mock(
        return_value=_html(_page("menu_page_inline_prices.html"))
    )
    with _client(settings(WEBSITE_RATE_LIMIT_PER_MINUTE=3)) as test_client:
        first = _post(test_client)
        # One fetch left: the page, then the link hop is refused, and the
        # page has no text of its own to fall back on.
        second = _post(test_client)
        third = _post(test_client)

    assert first.status_code == 200
    assert second.json() == {"reason": "rateLimited", "status_code": 429}
    assert third.json() == {"reason": "rateLimited", "status_code": 429}


def test_the_link_hop_spends_the_site_budget_too(web: respx.MockRouter) -> None:
    web.get(_HOME).mock(return_value=_html(_page("menu_link.html")))
    web.get(f"{_SITE}/food/menu/").mock(
        return_value=_html(_page("menu_page_inline_prices.html"))
    )
    with _client(settings(WEBSITE_HOST_RATE_LIMIT_PER_MINUTE=1)) as test_client:
        response = _post(test_client)

    assert response.json() == {"reason": "siteRateLimited", "status_code": 429}


def test_a_failed_link_falls_back_to_the_pages_own_text(
    app_client: TestClient, web: respx.MockRouter
) -> None:
    web.get(_HOME).mock(return_value=_html(_page("menu_page_separate_prices.html")))
    web.get(f"{_SITE}/menu").respond(404)

    response = _post(app_client)

    assert response.status_code == 200
    entry = golden_entry("website.json", "menu_page_separate_prices.html")
    assert response.json()["menu"]["categories"] == entry["textMenu"]["categories"]


@pytest.mark.parametrize(
    ("linked", "status", "reason"),
    [
        (httpx.Response(404), 404, "notFound"),
        (httpx.Response(503), 502, "upstreamStatus"),
        (httpx.ConnectError("down"), 502, "offline"),
        (_html(_page("no_menu.html")), 404, "menuNotFound"),
        (_html(_page("inline_js_only_script")), 422, "jsOnlyPage"),
        (_html(_page("inline_reserves_ai_robots")), 403, "aiReserved"),
        (_html("<p>x</p>", **{"X-Robots-Tag": "noai"}), 403, "aiReserved"),
    ],
    ids=[
        "not_found",
        "upstream_status",
        "offline",
        "no_menu",
        "js_only",
        "meta_noai",
        "header_noai",
    ],
)
def test_with_no_text_to_fall_back_on_the_links_failure_is_the_answer(
    app_client: TestClient,
    web: respx.MockRouter,
    linked: httpx.Response | Exception,
    status: int,
    reason: str,
) -> None:
    web.get(_HOME).mock(return_value=_html(_page("menu_link.html")))
    web.get(f"{_SITE}/food/menu/").mock(
        **(
            {"side_effect": linked}
            if isinstance(linked, Exception)
            else {"return_value": linked}
        )
    )

    response = _post(app_client)

    assert response.json() == {"reason": reason, "status_code": status}


# --- delivery and reservation platforms are never fetched (#603) ---------------


def _platform_links(host: str) -> str:
    """A JSON-LD ``hasMenu``, a menu PDF and a menu page on ``host`` and its
    subdomains. The links carry no text, so the page's own lines are those
    of the markup after them."""
    return (
        '<script type="application/ld+json">{"@type": "Restaurant", '
        f'"hasMenu": "https://{host}/cafe-noir/menu"}}</script>'
        f'<a href="https://{host}/cafe-noir/menu.pdf"></a>'
        f'<a href="https://www.{host}/menu/"></a>'
        f'<a href="https://cdn.{host}/files/menu.pdf"></a>'
    )


def _platform_route(web: respx.MockRouter, host: str) -> respx.Route:
    """Every request to ``host`` or a subdomain of it, answered with a menu
    PDF so that following one would visibly change the answer."""
    return web.route(host__regex=rf"(^|\.){re.escape(host)}$").mock(
        return_value=_pdf(_MENU_PDF)
    )


@pytest.mark.parametrize("host", vocabulary().website.platform_hosts)
def test_a_menu_link_to_a_platform_is_skipped_and_the_page_read(
    app_client: TestClient, web: respx.MockRouter, host: str
) -> None:
    platform = _platform_route(web, host)
    web.get(_HOME).mock(
        return_value=_html(_platform_links(host) + _page("inline_currency_words"))
    )

    response = _post(app_client)

    assert not platform.called
    assert len(web.calls) == 2  # robots.txt and the page, nothing else
    assert response.status_code == 200
    entry = golden_entry("website.json", "inline_currency_words")
    assert response.json()["menu"]["categories"] == entry["textMenu"]["categories"]


@pytest.mark.parametrize("host", vocabulary().website.platform_hosts)
def test_a_page_with_only_platform_links_has_no_menu(
    app_client: TestClient, web: respx.MockRouter, host: str
) -> None:
    platform = _platform_route(web, host)
    web.get(_HOME).mock(return_value=_html(_platform_links(host)))

    response = _post(app_client)

    assert not platform.called
    assert len(web.calls) == 2
    assert response.json() == {"reason": "menuNotFound", "status_code": 404}


# --- PDF menus ----------------------------------------------------------------


def test_a_linked_pdf_is_read_from_its_text_layer(
    app_client: TestClient, web: respx.MockRouter
) -> None:
    """The page has no text of its own, so the PDF is the menu (D33): read
    with no tokens, addressed to the site, analysed under ``website``."""
    web.get(_HOME).mock(return_value=_html(_page("pdf_link.html")))
    pdf = web.get(_PDF_URL).mock(return_value=_pdf(_MENU_PDF))
    google = web.route(host=GOOGLE_HOST).respond(500)

    response = _post(app_client)

    assert response.status_code == 200
    body = response.json()
    _assert_round_trips(body)
    menu = Menu.model_validate(body["menu"])
    assert menu.venue_ref == website_ref(_SITE)
    assert menu.currency == "ILS"
    assert [category.name for category in menu.categories] == ["Mains"]
    assert [(dish.name, dish.description) for dish in menu.all_dishes()] == [
        ("Grilled salmon", "Lemon butter, green beans"),
        ("Ribeye steak", "Chimichurri, roasted vegetables"),
    ]
    assert body["analysis"]["engine"] == _NOT_CONFIGURED
    assert response.headers["X-KetoClub-Cache"] == "bypass"
    assert pdf.call_count == 1
    assert not google.called


def test_a_pasted_pdf_is_classified_by_keton_and_stored(
    keton_bundle: Path, web: respx.MockRouter
) -> None:
    web.get(f"{_SITE}/menu.pdf").mock(return_value=_pdf(_MENU_PDF))
    google = web.route(host=GOOGLE_HOST).respond(500)
    app_settings = keton_settings(keton_bundle, KETON_SOURCES="wolt,website")
    with _client(app_settings) as test_client:
        first = _post(test_client, url=f"{_SITE}/menu.pdf")
        second = _post(test_client, url=f"{_SITE}/menu.pdf")
        rows = _stored(test_client)

    assert first.status_code == 200
    assert first.json()["analysis"]["engine"] == _KETON
    assert first.headers["X-KetoClub-Cache"] == "miss"
    assert second.headers["X-KetoClub-Cache"] == "hit"
    assert len(rows) == 1
    assert rows[0].source == "website"
    assert rows[0].analysis_json is not None
    assert not google.called


def test_a_pdf_menu_is_classified_under_website_not_scan(
    keton_bundle: Path, web: respx.MockRouter
) -> None:
    """The allow-list reads the menu's own source (#536): ``scan`` listed
    and ``website`` not is the rules."""
    web.get(_HOME).mock(return_value=_html(_page("pdf_link.html")))
    web.get(_PDF_URL).mock(return_value=_pdf(_MENU_PDF))
    app_settings = keton_settings(keton_bundle, KETON_SOURCES="wolt,scan")
    with _client(app_settings) as test_client:
        response = _post(test_client)

    assert response.status_code == 200
    assert response.json()["analysis"]["engine"] == _NOT_CONFIGURED


def test_a_pdf_with_no_text_and_no_tesseract_is_502_not_configured(
    app_client: TestClient, web: respx.MockRouter
) -> None:
    web.get(_HOME).mock(return_value=_html(_page("pdf_link.html")))
    web.get(_PDF_URL).mock(return_value=_pdf(text_pdf([[]])))

    response = _post(app_client)

    assert response.json() == _PDF_NOT_READ
    assert _stored(app_client) == []


def test_a_pdf_that_is_no_pdf_is_422_no_dishes(
    app_client: TestClient, web: respx.MockRouter
) -> None:
    web.get(f"{_SITE}/menu.pdf").mock(return_value=_pdf())

    response = _post(app_client, url=f"{_SITE}/menu.pdf")

    assert response.json() == {"reason": "noDishesFound", "status_code": 422}


def test_a_scanned_pdf_with_no_writing_stays_422_no_dishes(
    app_client: TestClient, web: respx.MockRouter
) -> None:
    # A scan's own 422s, tooSmall and noText (#588), are not a website's:
    # its PDF with nothing read keeps the one reason the app knows here.
    app: Any = app_client.app
    app.state.page_reader = PageReader(
        tesseract=Tesseract("tesseract"), runner=FakeTesseract([tsv([])])
    )
    web.get(_HOME).mock(return_value=_html(_page("pdf_link.html")))
    web.get(_PDF_URL).mock(return_value=_pdf(text_pdf([[]])))

    response = _post(app_client)

    assert response.json() == {"reason": "noDishesFound", "status_code": 422}


def test_a_pdf_larger_than_a_scan_page_is_read(web: respx.MockRouter) -> None:
    # D35: a website's PDF is read on the server, within the reader's page
    # caps, whatever the scan page cap; only the download cap bounds it.
    web.get(_PDF_URL).mock(return_value=_pdf(_MENU_PDF))
    with _client(settings(SCAN_MAX_PAGE_BYTES=16)) as test_client:
        response = _post(test_client, url=_PDF_URL)

    assert response.status_code == 200
    assert response.json()["menu"]["categories"]


def test_a_pdf_over_the_download_cap_is_413_too_large(web: respx.MockRouter) -> None:
    web.get(_PDF_URL).mock(return_value=_pdf(_MENU_PDF))
    with _client(settings(WEBSITE_MAX_PDF_BYTES=16)) as test_client:
        response = _post(test_client, url=_PDF_URL)

    assert response.json() == {"reason": "tooLarge", "status_code": 413}


def test_a_failed_pdf_link_falls_back_to_the_pages_own_text(
    app_client: TestClient, web: respx.MockRouter
) -> None:
    page = _page("menu_page_inline_prices.html").replace(
        "</body>", '<a href="/files/menu.pdf">Menu</a></body>'
    )
    web.get(_HOME).mock(return_value=_html(page))
    web.get(f"{_SITE}/files/menu.pdf").mock(return_value=_pdf())

    response = _post(app_client)

    assert response.status_code == 200
    entry = golden_entry("website.json", "menu_page_inline_prices.html")
    assert response.json()["menu"]["categories"] == entry["textMenu"]["categories"]
    assert response.json()["analysis"]["engine"] == _NOT_CONFIGURED


# --- the page's own failures --------------------------------------------------


@pytest.mark.parametrize(
    ("name", "status", "reason"),
    [
        ("no_menu.html", 404, "menuNotFound"),
        ("inline_js_only_script", 422, "jsOnlyPage"),
        ("inline_js_only_noscript", 422, "jsOnlyPage"),
        ("inline_reserves_ai_robots", 403, "aiReserved"),
        ("inline_reserves_ai_tdm", 403, "aiReserved"),
        ("inline_too_few_prices", 404, "menuNotFound"),
    ],
)
def test_a_page_with_nothing_readable_is_its_reason(
    app_client: TestClient,
    web: respx.MockRouter,
    name: str,
    status: int,
    reason: str,
) -> None:
    web.get(_HOME).mock(return_value=_html(_page(name)))

    response = _post(app_client)

    assert response.json() == {"reason": reason, "status_code": status}


def test_json_ld_is_read_before_the_javascript_only_test(
    app_client: TestClient, web: respx.MockRouter
) -> None:
    page = _page("jsonld_menu.html").replace(
        "<body>", '<body><div id="root"></div><script src="app.js"></script>'
    )
    web.get(_HOME).mock(return_value=_html(page))

    response = _post(app_client)

    assert response.status_code == 200


@pytest.mark.parametrize(
    ("answer", "status", "reason"),
    [
        (httpx.Response(404), 404, "notFound"),
        (httpx.Response(410), 404, "notFound"),
        (httpx.Response(500), 502, "upstreamStatus"),
        (httpx.Response(403), 502, "siteRefused"),
        (
            httpx.Response(
                200, content=b"\x89PNG", headers={"content-type": "image/png"}
            ),
            415,
            "unsupportedContent",
        ),
        (_html("<p>menu</p>", **{"X-Robots-Tag": "noai"}), 403, "aiReserved"),
        (_html("<p>menu</p>", **{"tdm-reservation": "1"}), 403, "aiReserved"),
        (httpx.ConnectError("down"), 502, "offline"),
        (httpx.ReadTimeout("slow"), 504, "timeout"),
    ],
    ids=[
        "not_found",
        "gone",
        "upstream_status",
        "refused",
        "unsupported",
        "header_noai",
        "header_tdm",
        "offline",
        "timeout",
    ],
)
def test_a_fetch_failure_is_the_website_fetch_reason(
    app_client: TestClient,
    web: respx.MockRouter,
    answer: httpx.Response | Exception,
    status: int,
    reason: str,
) -> None:
    route = web.get(_HOME)
    if isinstance(answer, Exception):
        route.mock(side_effect=answer)
    else:
        route.mock(return_value=answer)

    response = _post(app_client)

    assert response.json() == {"reason": reason, "status_code": status}


def test_robots_txt_is_honoured() -> None:
    with respx.mock(assert_all_called=False) as site:
        site.get(f"{_SITE}/robots.txt").respond(
            200, text="User-agent: ketoclubbot\nDisallow: /\n"
        )
        page = site.get(_HOME).mock(return_value=_html(_page("jsonld_menu.html")))
        with _client(settings()) as test_client:
            response = _post(test_client)

    assert response.json() == {"reason": "disallowedByRobots", "status_code": 403}
    assert not page.called


def test_a_redirect_is_followed_within_the_hygiene(
    app_client: TestClient, web: respx.MockRouter
) -> None:
    web.get(_HOME).respond(301, headers={"location": "/en/"})
    web.get(f"{_SITE}/en/").mock(return_value=_html(_page("jsonld_menu.html")))

    response = _post(app_client)

    assert response.status_code == 200
    # The ref is the pasted URL, not where it redirected to.
    assert response.json()["menu"]["venueRef"]["platformId"] == _SITE


def test_a_private_address_is_never_fetched(web: respx.MockRouter) -> None:
    page = web.get(_HOME).mock(return_value=_html(_page("jsonld_menu.html")))
    with _client(settings(), {"cafe-noir.example": ["10.0.0.7"]}) as test_client:
        response = _post(test_client)

    assert response.json() == {"reason": "invalidUrl", "status_code": 400}
    assert not page.called


@pytest.mark.parametrize(
    "url",
    [
        "ftp://cafe-noir.example/",
        "https://localhost/",
        "https://10.0.0.1/",
        "https://user:pw@cafe-noir.example/",
        "not a url",
        "https://cafe-noir.example:8443/",
    ],
)
def test_a_url_that_is_no_public_website_is_400_before_any_fetch(
    app_client: TestClient, web: respx.MockRouter, url: str
) -> None:
    response = _post(app_client, url=url)

    assert response.json() == {"reason": "invalidUrl", "status_code": 400}
    assert not web.calls


# --- the request --------------------------------------------------------------


@pytest.mark.parametrize(
    "headers",
    [
        {},
        {"X-KetoClub-Install-Id": "NOT-HEX"},
        {**HEADERS, "Authorization": "Bearer x"},
    ],
    ids=["missing_install_id", "malformed_install_id", "authorization_header"],
)
def test_a_refused_header_is_400(
    app_client: TestClient, web: respx.MockRouter, headers: dict[str, str]
) -> None:
    response = _post(app_client, headers=headers)

    assert response.json() == {"reason": "badResponse", "status_code": 400}
    assert not web.calls


@pytest.mark.parametrize(
    "body",
    [
        {"url": "", "options": _OPTIONS},
        {"url": "https://x.example/" + "a" * 2048, "options": _OPTIONS},
        {"url": _SITE, "options": {"netCarbLimitGrams": 0, "dietaryConstraints": []}},
        {
            "url": _SITE,
            "options": {"netCarbLimitGrams": 6, "dietaryConstraints": ["be nice"]},
        },
        {"url": _SITE},
    ],
    ids=["empty_url", "long_url", "limit_zero", "unknown_constraint", "no_options"],
)
def test_a_malformed_body_is_422(
    app_client: TestClient, web: respx.MockRouter, body: dict[str, Any]
) -> None:
    response = app_client.post(_PATH, json=body, headers=HEADERS)

    assert response.status_code == 422
    assert "be nice" not in response.text
    assert not web.calls


def test_the_options_come_back_on_the_analysis(
    app_client: TestClient, web: respx.MockRouter
) -> None:
    web.get(_HOME).mock(return_value=_html(_page("jsonld_menu.html")))
    fragment = vocabulary().dietary.seed_oil_free_constraint
    options = {"netCarbLimitGrams": 12, "dietaryConstraints": [fragment]}

    response = _post(app_client, options=options)

    assert response.status_code == 200
    assert response.json()["analysis"]["options"] == options


def test_with_website_unlisted_a_website_menu_is_the_rules(
    keton_bundle: Path, web: respx.MockRouter
) -> None:
    """A source not in ``KETON_SOURCES`` is the rules (#536)."""
    web.get(_HOME).mock(return_value=_html(_page("jsonld_menu.html")))
    google = web.route(host=GOOGLE_HOST).respond(500)
    with _client(keton_settings(keton_bundle, KETON_SOURCES="wolt")) as test_client:
        response = _post(test_client)
        rows = _stored(test_client)

    assert response.status_code == 200
    assert response.json()["analysis"]["engine"] == _NOT_CONFIGURED
    assert rows[0].analysis_json is None
    assert not google.called


def test_a_text_page_is_answered_by_keton_by_default(
    keton_bundle: Path, web: respx.MockRouter
) -> None:
    """#547's allow-list step: listed, a page's own text reaches Keton, and
    ``website`` is on the default list since the owner's decision on #504."""
    page = "menu_page_inline_prices.html"
    web.get(_HOME).mock(return_value=_html(_page(page)))
    google = web.route(host=GOOGLE_HOST).respond(500)
    with _client(keton_settings(keton_bundle)) as test_client:
        response = _post(test_client)
        rows = _stored(test_client)

    assert response.status_code == 200
    body = response.json()
    _assert_round_trips(body)
    entry = golden_entry("website.json", page)
    assert body["menu"]["categories"] == entry["textMenu"]["categories"]
    menu = Menu.model_validate(body["menu"])
    # Dishes read from the page's text, not from JSON-LD.
    assert all(dish.id.startswith("p") for dish in menu.all_dishes())
    analysis = body["analysis"]
    assert analysis["engine"] == _KETON
    assert {d["dishId"] for d in analysis["dishes"]} <= {
        d.id for d in menu.all_dishes()
    }
    assert rows[0].analysis_json is not None
    assert not google.called
