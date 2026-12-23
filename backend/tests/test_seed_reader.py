"""Tests for the seed's ``read`` step (D49, #674): each website read by the
backend's own ``/v1/website-menu`` in this process, behind the seed's
politeness. Every site and robots.txt is a respx route and DNS a stub; the
Keton bundle is the stand-in (``tests/keton_bundle.py``) or none."""

import json
from collections.abc import Iterator
from pathlib import Path
from typing import Any

import httpx
import pytest
import respx

from app.keto.models import Menu, MenuAnalysed
from app.seed.candidates import PLATFORM_WEBSITE, Candidate
from app.seed.polite import PAGE_BUDGET_SPENT, Pacer
from app.seed.reader import (
    ENGLISH_MENU,
    KETON,
    KETON_BUSY,
    MODEL_UNAVAILABLE,
    NO_DISHES,
    ReadResult,
    WebsiteReader,
    judge,
    load_reads,
    read_all,
    reader_settings,
    user_agent,
)

_FIXTURES = Path(__file__).parent / "fixtures" / "seed"
_HEBREW_MENU = (_FIXTURES / "hebrew_menu.html").read_text(encoding="utf-8")
_SITE = "https://grill.example.co.il"
_PUBLIC = "93.184.216.34"
_ENGLISH_MENU = """<!doctype html><html><head><script type="application/ld+json">
{"@type": "Restaurant", "hasMenu": {"@type": "Menu", "hasMenuSection": [
 {"@type": "MenuSection", "name": "Mains", "hasMenuItem": [
  {"@type": "MenuItem", "name": "Grilled steak", "description": "with fries"},
  {"@type": "MenuItem", "name": "Green salad"}]}]}}
</script></head><body>Grill</body></html>"""


async def _resolve(host: str) -> list[str]:
    return [_PUBLIC]


def _html(body: str) -> httpx.Response:
    return httpx.Response(
        200, content=body.encode(), headers={"content-type": "text/html"}
    )


class FakeTime:
    def __init__(self) -> None:
        self.now = 0.0
        self.slept: list[float] = []

    def clock(self) -> float:
        return self.now

    async def sleep(self, seconds: float) -> None:
        self.slept.append(seconds)
        self.now += seconds


@pytest.fixture
def web() -> Iterator[respx.MockRouter]:
    with respx.mock(assert_all_called=False) as router:
        yield router


def _reader(
    tmp_path: Path,
    pacer: Pacer | None = None,
    bundle: str = "",
    **overrides: Any,
) -> WebsiteReader:
    settings = reader_settings(
        bundle=bundle, delay_seconds=0.0, TESSERACT_CMD="", **overrides
    )
    return WebsiteReader(
        settings,
        pacer or Pacer(delay_seconds=0.0),
        tmp_path / "menus",
        resolve_host=_resolve,
    )


def _candidate(website: str = _SITE, **fields: Any) -> Candidate:
    base: dict[str, Any] = {
        "id": "osm:node/1001",
        "name": "מסעדת הגריל",
        "latitude": 32.07,
        "longitude": 34.77,
        "website": website,
    }
    base.update(fields)
    return Candidate(**base)


def test_the_user_agent_names_ketoclub_and_a_contact_page_not_an_email() -> None:
    agent = user_agent("https://example.org/seed")

    assert agent.startswith("KetoClubBot/1.0 (+https://example.org/seed;")
    assert "@" not in user_agent()
    settings = reader_settings(bundle=None, delay_seconds=3.0)
    assert settings.WEBSITE_USER_AGENT == user_agent()
    assert settings.MENU_STORE_ENABLED is False
    assert settings.KETON_SOURCES == "website"


async def test_a_menu_is_read_and_reported_unclassified_without_a_model(
    tmp_path: Path, web: respx.MockRouter
) -> None:
    web.get(f"{_SITE}/robots.txt").respond(404)
    page = web.get(f"{_SITE}/").mock(return_value=_html(_HEBREW_MENU))

    async with _reader(tmp_path) as reader:
        problem = reader.model_problem
        result = await reader.read(_SITE)

    assert problem == "MODEL_BUNDLE_PATH is not set"
    assert result.found
    assert result.dish_count == 4
    assert result.menu_from == "page"
    assert result.classification == MODEL_UNAVAILABLE
    assert result.score is None and result.green is None
    assert page.call_count == 1
    assert page.calls[0].request.headers["User-Agent"] == user_agent()
    saved = json.loads((tmp_path / "menus" / str(result.menu_file)).read_text())
    assert saved["website"] == _SITE
    assert saved["menu"]["venueRef"] == {"source": "website", "platformId": _SITE}
    assert saved["analysis"]["engine"] == {"kind": "rules", "reason": "notConfigured"}


async def test_with_keton_the_menu_gets_a_score_and_food_counts(
    tmp_path: Path, web: respx.MockRouter, keton_bundle: Path
) -> None:
    web.get(f"{_SITE}/robots.txt").respond(404)
    web.get(f"{_SITE}/").mock(return_value=_html(_HEBREW_MENU))

    async with _reader(tmp_path, bundle=str(keton_bundle)) as reader:
        problem = reader.model_problem
        result = await reader.read(_SITE)

    assert problem is None
    assert result.classification == KETON
    assert result.engine is not None and result.engine.startswith("keton ")
    counts = (result.green, result.yellow, result.red)
    assert all(isinstance(count, int) for count in counts)
    assert sum(count or 0 for count in counts) == 4
    assert result.score is not None


async def test_robots_txt_is_honoured_and_the_page_never_requested(
    tmp_path: Path, web: respx.MockRouter
) -> None:
    web.get(f"{_SITE}/robots.txt").respond(
        200, text="User-agent: KetoClubBot\nDisallow: /\n"
    )
    page = web.get(f"{_SITE}/").mock(return_value=_html(_HEBREW_MENU))

    async with _reader(tmp_path) as reader:
        result = await reader.read(_SITE)

    assert result == ReadResult(website=_SITE, found=False, reason="disallowedByRobots")
    assert not page.called


async def test_robots_for_other_crawlers_only_does_not_stop_the_reader(
    tmp_path: Path, web: respx.MockRouter
) -> None:
    web.get(f"{_SITE}/robots.txt").respond(
        200, text="User-agent: GPTBot\nDisallow: /\n"
    )
    web.get(f"{_SITE}/").mock(return_value=_html(_HEBREW_MENU))

    async with _reader(tmp_path) as reader:
        result = await reader.read(_SITE)

    assert result.found


async def test_a_redirect_to_a_platform_is_refused_before_it_is_sent(
    tmp_path: Path, web: respx.MockRouter
) -> None:
    web.get(f"{_SITE}/robots.txt").respond(404)
    web.get(f"{_SITE}/").respond(
        302, headers={"location": "https://wolt.com/he/isr/tel-aviv/restaurant/x"}
    )
    wolt = web.route(host="wolt.com").respond(200, text="never")

    async with _reader(tmp_path) as reader:
        result = await reader.read(_SITE)

    assert result.found is False
    assert result.reason == PLATFORM_WEBSITE
    assert not wolt.called


async def test_requests_to_one_site_are_spaced_and_budgeted(
    tmp_path: Path, web: respx.MockRouter
) -> None:
    web.get(f"{_SITE}/robots.txt").respond(404)
    web.get(f"{_SITE}/").mock(return_value=_html(_HEBREW_MENU))
    web.get(f"{_SITE}/branch").mock(return_value=_html(_HEBREW_MENU))
    web.get(f"{_SITE}/third").mock(return_value=_html(_HEBREW_MENU))
    time = FakeTime()
    pacer = Pacer(
        delay_seconds=3.0, max_pages_per_site=2, clock=time.clock, sleep=time.sleep
    )

    async with _reader(tmp_path, pacer) as reader:
        first = await reader.read(_SITE)
        second = await reader.read(f"{_SITE}/branch")
        third = await reader.read(f"{_SITE}/third")

    assert first.found and second.found
    # robots.txt, then the page 3 s later, then the branch 3 s after that.
    assert time.slept == [3.0, 3.0]
    assert third.reason == PAGE_BUDGET_SPENT


async def test_an_english_menu_is_found_but_not_classified(
    tmp_path: Path, web: respx.MockRouter
) -> None:
    web.get(f"{_SITE}/robots.txt").respond(404)
    web.get(f"{_SITE}/").mock(return_value=_html(_ENGLISH_MENU))

    async with _reader(tmp_path) as reader:
        result = await reader.read(_SITE)

    assert result.found
    assert result.classification == ENGLISH_MENU
    assert result.score is None


async def test_a_page_with_no_menu_is_menu_not_found(
    tmp_path: Path, web: respx.MockRouter
) -> None:
    web.get(f"{_SITE}/robots.txt").respond(404)
    web.get(f"{_SITE}/").mock(return_value=_html("<html><body>Hi</body></html>"))

    async with _reader(tmp_path) as reader:
        result = await reader.read(_SITE)

    assert result == ReadResult(website=_SITE, found=False, reason="menuNotFound")
    assert not (tmp_path / "menus").exists()


async def test_read_all_reads_each_own_website_once_and_resumes(
    tmp_path: Path, web: respx.MockRouter
) -> None:
    web.get(f"{_SITE}/robots.txt").respond(404)
    page = web.get(f"{_SITE}/").mock(return_value=_html(_HEBREW_MENU))
    wolt = web.route(host="wolt.com").respond(200)
    tenbis = web.route(host="www.10bis.co.il").respond(200)
    candidates = [
        _candidate(),
        _candidate(id="osm:node/2", website=f"{_SITE}/"),  # one chain, one read
        _candidate(
            id="osm:node/3",
            website="https://wolt.com/x",
            skip_reason=PLATFORM_WEBSITE,
        ),
        _candidate(
            id="osm:node/4",
            website="https://www.10bis.co.il/x",
            skip_reason=PLATFORM_WEBSITE,
        ),
    ]
    reads = tmp_path / "reads.jsonl"
    seen: list[tuple[int, int]] = []

    async with _reader(tmp_path) as reader:
        done = await read_all(
            reader,
            candidates,
            reads,
            progress=lambda index, total, _: seen.append((index, total)),
        )
        again = await read_all(reader, candidates, reads)

    assert list(done) == [_SITE] == list(again)
    assert seen == [(1, 1)]
    assert page.call_count == 1
    assert not wolt.called and not tenbis.called
    assert load_reads(reads)[_SITE].found


async def test_read_all_takes_a_limit_and_a_refresh(
    tmp_path: Path, web: respx.MockRouter
) -> None:
    web.get(f"{_SITE}/robots.txt").respond(404)
    web.get("https://b.example.co.il/robots.txt").respond(404)
    page = web.get(f"{_SITE}/").mock(return_value=_html(_HEBREW_MENU))
    other = web.get("https://b.example.co.il/").mock(return_value=_html("<p></p>"))
    candidates = [
        _candidate(),
        _candidate(id="osm:node/2", website="https://b.example.co.il"),
    ]
    reads = tmp_path / "reads.jsonl"

    async with _reader(tmp_path) as reader:
        first = await read_all(reader, candidates, reads, limit=1)
        second = await read_all(reader, candidates, reads, refresh=True)

    assert list(first) == [_SITE]
    assert set(second) == {_SITE, "https://b.example.co.il"}
    assert page.call_count == 2
    assert other.call_count == 1


def _menu(dishes: list[dict[str, Any]], page: int | None = None) -> Menu:
    return Menu.model_validate(
        {
            "categories": [
                {
                    "id": "c",
                    "name": "עיקריות",
                    "dishes": [
                        {
                            "id": dish["id"],
                            "name": dish["name"],
                            "description": "",
                            "options": [],
                            "price": 0.0,
                            "page": page,
                        }
                        for dish in dishes
                    ],
                }
            ],
            "currency": "ILS",
            "fetchedAt": "2026-01-01T00:00:00.000Z",
            "venueName": None,
            "venueRef": {"source": "website", "platformId": _SITE},
        }
    )


def _rules(reason: str) -> MenuAnalysed:
    return MenuAnalysed.model_validate(
        {
            "dishes": [],
            "unclassified": [],
            "engine": {"kind": "rules", "reason": reason},
            "analysedAt": "2026-01-01T00:00:00.000Z",
        }
    )


def test_judge_names_a_pdf_a_busy_keton_and_an_empty_menu() -> None:
    menu = _menu([{"id": "d", "name": "סטייק"}], page=1)

    busy = judge(_SITE, menu, _rules("rateLimited"), model_problem=None)
    empty = judge(_SITE, _menu([]), None, model_problem=None)
    other = judge(_SITE, _menu([{"id": "d", "name": "Борщ"}]), None, model_problem=None)

    assert busy.menu_from == "pdf"
    assert busy.classification == KETON_BUSY
    assert empty.classification == NO_DISHES
    assert empty.found is False and empty.reason == "noDishesFound"
    assert other.classification == "otherLanguage"
    assert ReadResult.from_json(busy.to_json()) == busy
