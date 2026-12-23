"""Tests for the seed's ``approve`` step (D49, #674): the rows the owner
marked are uploaded through ``POST /v1/menus`` with their place and the
``seed`` origin, never a Wolt or 10bis payload, never an Authorization
header. A respx backend, and once the real route in process."""

import csv
import json
from pathlib import Path
from typing import Any

import httpx
import pytest
import respx
from fastapi.testclient import TestClient

from app.main import create_app
from app.seed.approve import (
    DEFAULT_CITY,
    SEED_ROUTE,
    NotUploadable,
    approve,
    load_saved_menus,
    upload_body,
    work_install_id,
)
from app.seed.candidates import PLATFORM_WEBSITE, Candidate
from app.seed.report import COLUMNS
from app.store import geohash
from tests.analysis_support import settings
from tests.server_engine import sign_in

_BACKEND = "https://backend.example.org"
_TOKEN = "operator-token-for-tests-of-32-characters"
_SITE = "https://grill.example.co.il"
_MENU: dict[str, Any] = {
    "categories": [
        {
            "id": "c1",
            "name": "עיקריות",
            "dishes": [
                {
                    "id": "d1",
                    "name": "סטייק אנטריקוט",
                    "description": "על הגריל",
                    "options": [],
                    "price": 148.0,
                    "page": None,
                },
                {
                    "id": "d2",
                    "name": "סלט ירוק",
                    "description": "",
                    "options": [],
                    "price": 48.0,
                    "page": None,
                },
            ],
        }
    ],
    "currency": "ILS",
    "fetchedAt": "2026-12-13T00:00:00.000Z",
    "venueName": None,
    "venueRef": {"source": "website", "platformId": _SITE},
}


def _dish(dish_id: str, name: str, verdict: str) -> dict[str, Any]:
    return {
        "dishId": dish_id,
        "name": name,
        "verdict": verdict,
        "why": "x",
        "modification": None,
        "confidence": 0.9,
    }


_KETON = {
    "dishes": [
        _dish("d1", "סטייק אנטריקוט", "orderAsIs"),
        _dish("d2", "סלט ירוק", "orderAsIs"),
    ],
    "unclassified": [],
    "engine": {"kind": "model", "model": "keton", "version": "0.5.1"},
    "analysedAt": "2026-12-13T00:00:00.000Z",
    "options": {"netCarbLimitGrams": 6, "dietaryConstraints": []},
    "schemaVersion": 1,
}


def _candidate(number: int = 1001, **fields: Any) -> Candidate:
    base: dict[str, Any] = {
        "id": f"osm:node/{number}",
        "name": "מסעדת הגריל",
        "latitude": 32.0702,
        "longitude": 34.7741,
        "website": _SITE,
        "address": "דיזנגוף 50, תל אביב-יפו",
        "osm_id": f"osm:node/{number}",
    }
    base.update(fields)
    return Candidate(**base)


def _mark(work: Path, approvals: dict[str, str]) -> None:
    work.mkdir(parents=True, exist_ok=True)
    with (work / "report.csv").open("w", encoding="utf-8-sig", newline="") as f:
        writer = csv.DictWriter(f, fieldnames=COLUMNS, extrasaction="ignore")
        writer.writeheader()
        for candidate_id, mark in approvals.items():
            writer.writerow({"id": candidate_id, "approve": mark})


def _saved(analysis: dict[str, Any] | None = _KETON) -> dict[str, Any]:
    return {"website": _SITE, "menu": _MENU, "analysis": analysis}


class Sleeps:
    def __init__(self) -> None:
        self.slept: list[float] = []

    def __call__(self, seconds: float) -> None:
        self.slept.append(seconds)


def test_the_body_is_the_apps_named_place_upload() -> None:
    body = upload_body(_candidate(), _saved(), city=DEFAULT_CITY)

    assert body["source"] == "website"
    assert body["platform_id"] == "place/osm:node/1001"
    assert body["place_id"] == "osm:node/1001"
    assert (body["latitude"], body["longitude"]) == (32.0702, 34.7741)
    assert body["address"] == "דיזנגוף 50, תל אביב-יפו"
    assert body["venue_name"] == "מסעדת הגריל"
    assert body["city"] == DEFAULT_CITY
    assert "origin" not in body
    assert body["menu"] == _MENU
    assert "options" not in body["analysis"]
    assert body["analysis"]["engine"]["kind"] == "model"


def test_a_rules_analysis_is_never_sent() -> None:
    rules = {**_KETON, "engine": {"kind": "rules", "reason": "notConfigured"}}

    assert upload_body(_candidate(), _saved(rules), city="x")["analysis"] is None
    assert upload_body(_candidate(), _saved(None), city="x")["analysis"] is None


def test_long_names_and_addresses_are_cut_to_what_the_store_takes() -> None:
    body = upload_body(
        _candidate(name="א" * 250, address="ב" * 350), _saved(), city="x"
    )

    assert len(body["venue_name"]) == 200
    assert len(body["address"]) == 300


@pytest.mark.parametrize(
    ("candidate", "saved"),
    [
        (
            _candidate(website="https://wolt.com/x", skip_reason=PLATFORM_WEBSITE),
            _saved(),
        ),
        (_candidate(website="https://www.10bis.co.il/next/x"), _saved()),
        (_candidate(), {"menu": "x"}),
        (
            _candidate(),
            {"menu": {**_MENU, "venueRef": {"source": "wolt", "platformId": "x"}}},
        ),
        (
            _candidate(),
            {
                "menu": {
                    **_MENU,
                    "venueRef": {
                        "source": "website",
                        "platformId": "https://www.10bis.co.il/x",
                    },
                }
            },
        ),
    ],
)
def test_a_wolt_or_10bis_payload_is_never_built(
    candidate: Candidate, saved: dict[str, Any]
) -> None:
    with pytest.raises(NotUploadable):
        upload_body(candidate, saved, city="x")


def test_approved_rows_are_uploaded_spaced_and_logged(tmp_path: Path) -> None:
    grill, cafe, wolt, unmarked = (
        _candidate(1001),
        _candidate(2002, name="Cafe Lev"),
        _candidate(1003, website="https://wolt.com/x", skip_reason=PLATFORM_WEBSITE),
        _candidate(1009),
    )
    _mark(
        tmp_path,
        {
            grill.id: "yes",
            cafe.id: "כן",
            wolt.id: "yes",
            unmarked.id: "",
            "osm:node/404": "yes",
        },
    )
    saved = {grill.id: _saved(), cafe.id: _saved(), wolt.id: _saved()}
    sleeps = Sleeps()
    with respx.mock(assert_all_called=False) as router:
        store = router.post(f"{_BACKEND}{SEED_ROUTE}").mock(
            side_effect=[httpx.Response(201, json={}), httpx.Response(200, json={})]
        )
        wolt_host = router.route(host="wolt.com").respond(200)
        with httpx.Client() as client:
            outcomes = approve(
                tmp_path,
                client,
                _BACKEND + "/",
                [grill, cafe, wolt, unmarked],
                saved,
                interval=13.0,
                sleep=sleeps,
                admin_token=_TOKEN,
            )

    assert [(o.id, o.status) for o in outcomes] == [
        (grill.id, "created"),
        (cafe.id, "refreshed"),
        (wolt.id, "refused"),
        ("osm:node/404", "refused"),
    ]
    assert store.call_count == 2
    assert not wolt_host.called
    assert sleeps.slept == [13.0]
    for call in store.calls:
        request = call.request
        assert request.headers["authorization"] == f"Bearer {_TOKEN}"
        assert request.headers["X-KetoClub-Install-Id"] == work_install_id(tmp_path)
        sent = json.loads(request.content)
        assert sent["source"] == "website"
        assert "wolt" not in json.dumps(sent)
    log = (tmp_path / "uploads.csv").read_text(encoding="utf-8-sig")
    assert "created" in log and "refreshed" in log


def test_a_429_waits_a_minute_and_tries_again(tmp_path: Path) -> None:
    grill = _candidate()
    _mark(tmp_path, {grill.id: "yes"})
    sleeps = Sleeps()
    with respx.mock() as router:
        store = router.post(f"{_BACKEND}{SEED_ROUTE}").mock(
            side_effect=[
                httpx.Response(429, json={"reason": "rateLimited"}),
                httpx.Response(201, json={}),
            ]
        )
        with httpx.Client() as client:
            (outcome,) = approve(
                tmp_path,
                client,
                _BACKEND,
                [grill],
                {grill.id: _saved()},
                sleep=sleeps,
                admin_token=_TOKEN,
            )

    assert outcome.status == "created"
    assert store.call_count == 2
    assert sleeps.slept == [61.0]


@pytest.mark.parametrize(
    ("response", "status", "detail"),
    [
        (httpx.Response(429, json={"reason": "rateLimited"}), "failed", "rateLimited"),
        (httpx.Response(404, json={"reason": "notFound"}), "failed", "no menu store"),
    ],
)
def test_a_lasting_refusal_stops_the_run(
    tmp_path: Path, response: httpx.Response, status: str, detail: str
) -> None:
    first, second = _candidate(1), _candidate(2)
    _mark(tmp_path, {first.id: "yes", second.id: "yes"})
    saved = {first.id: _saved(), second.id: _saved()}
    with respx.mock() as router:
        store = router.post(f"{_BACKEND}{SEED_ROUTE}").mock(return_value=response)
        with httpx.Client() as client:
            outcomes = approve(
                tmp_path,
                client,
                _BACKEND,
                [first, second],
                saved,
                max_retries=1,
                sleep=Sleeps(),
                admin_token=_TOKEN,
            )

    assert [(o.status, o.detail) for o in outcomes] == [
        (status, detail),
        ("notSent", ""),
    ]
    assert store.call_count in (1, 2)


def test_a_refusal_by_the_store_and_an_unreachable_backend(tmp_path: Path) -> None:
    first, second, third = _candidate(1), _candidate(2), _candidate(3)
    _mark(tmp_path, {first.id: "yes", second.id: "yes", third.id: "yes"})
    saved = {c.id: _saved() for c in (first, second, third)}
    with respx.mock() as router:
        router.post(f"{_BACKEND}{SEED_ROUTE}").mock(
            side_effect=[
                httpx.Response(422, json={"reason": "unsupportedLanguage"}),
                httpx.Response(500, text="oops"),
                httpx.ConnectError("down"),
            ]
        )
        with httpx.Client() as client:
            outcomes = approve(
                tmp_path,
                client,
                _BACKEND,
                [first, second, third],
                saved,
                sleep=Sleeps(),
                admin_token=_TOKEN,
            )

    assert [(o.status, o.detail) for o in outcomes] == [
        ("refused", "unsupportedLanguage"),
        ("failed", "status 500"),
        ("failed", "ConnectError"),
    ]


def test_a_dry_run_sends_nothing(tmp_path: Path) -> None:
    grill = _candidate()
    _mark(tmp_path, {grill.id: "yes"})
    with respx.mock() as router, httpx.Client() as client:
        outcomes = approve(
            tmp_path,
            client,
            _BACKEND,
            [grill],
            {grill.id: _saved()},
            dry_run=True,
            admin_token=_TOKEN,
        )
        assert not router.calls

    assert [o.status for o in outcomes] == ["dryRun"]


def test_the_install_id_is_made_once_per_work_folder(tmp_path: Path) -> None:
    first = work_install_id(tmp_path)

    assert first == work_install_id(tmp_path)
    assert len(first) == 32 and int(first, 16) >= 0


def test_saved_menus_are_found_by_website(tmp_path: Path) -> None:
    (tmp_path / "menus").mkdir()
    (tmp_path / "menus" / "a.json").write_text(json.dumps(_saved()))
    grill, other = _candidate(1), _candidate(2, website="https://b.example.co.il")

    saved = load_saved_menus(
        tmp_path, [grill, other], {_SITE: "a.json", "https://x.example": "gone.json"}
    )

    assert set(saved) == {grill.id}


def test_the_real_store_route_takes_the_upload_and_puts_it_on_the_map(
    tmp_path: Path,
) -> None:
    grill = _candidate()
    _mark(tmp_path, {grill.id: "yes"})
    with TestClient(create_app(settings=settings(ADMIN_TOKEN=_TOKEN))) as backend:
        (outcome,) = approve(
            tmp_path,
            backend,
            "http://testserver",
            [grill],
            {grill.id: _saved()},
            sleep=Sleeps(),
            admin_token=_TOKEN,
        )
        install = {"X-KetoClub-Install-Id": "fedcba9876543210fedcba9876543210"}
        stored = backend.get("/v1/menus/website/place/osm:node/1001")
        area = backend.get(
            "/v1/restaurants",
            params={"bbox": "34.70,32.00,34.85,32.15"},
            headers=install,
        )
        cell = geohash.encode(32.0702, 34.7741, 5)
        tile = backend.get(f"/v1/map/tiles/{cell}", headers=install)

    assert outcome.status == "created"
    assert stored.status_code == 200
    assert stored.json()["venue_name"] == "מסעדת הגריל"
    assert stored.json()["analysis"]["engine"]["kind"] == "model"
    (pin,) = area.json()["restaurants"]
    assert pin["place_id"] == "osm:node/1001"
    assert (pin["latitude"], pin["longitude"]) == (32.0702, 34.7741)
    assert pin["counts"]["green"] == 2
    # "Added by KetoClub" (#649): the operator route marks the pin seed.
    (tile_pin,) = tile.json()["pins"]
    assert tile_pin["source"] == "seed"


def test_only_the_operator_route_marks_a_pin_seed(tmp_path: Path) -> None:
    body = upload_body(_candidate(), _saved(), city=DEFAULT_CITY)
    install = {"X-KetoClub-Install-Id": "fedcba9876543210fedcba9876543210"}
    with TestClient(create_app(settings=settings(ADMIN_TOKEN=_TOKEN))) as backend:
        public = backend.post(
            "/v1/menus",
            json={**body, "origin": "seed"},
            headers={**install, **sign_in(backend)},
        )
        no_token = backend.post(SEED_ROUTE, json=body)
        wrong = backend.post(
            SEED_ROUTE, json=body, headers={"Authorization": "Bearer nope"}
        )
        named = backend.post(
            SEED_ROUTE,
            json={**body, "origin": "website"},
            headers={"Authorization": f"Bearer {_TOKEN}"},
        )
        scan = backend.post(
            SEED_ROUTE,
            json={**body, "source": "scan"},
            headers={"Authorization": f"Bearer {_TOKEN}"},
        )

    assert public.status_code == 422
    assert no_token.status_code == 401
    assert wrong.status_code == 401
    assert named.status_code == 422
    assert scan.status_code == 422


def test_the_seed_route_is_off_without_an_admin_token() -> None:
    body = upload_body(_candidate(), _saved(), city=DEFAULT_CITY)
    with TestClient(create_app(settings=settings())) as backend:
        response = backend.post(
            SEED_ROUTE, json=body, headers={"Authorization": f"Bearer {_TOKEN}"}
        )

    assert response.status_code == 503


def test_a_refused_token_stops_the_run(tmp_path: Path) -> None:
    grill, cafe = _candidate(1001), _candidate(2002, name="Cafe Lev")
    _mark(tmp_path, {grill.id: "yes", cafe.id: "yes"})
    with respx.mock() as router:
        router.post(f"{_BACKEND}{SEED_ROUTE}").mock(
            return_value=httpx.Response(401, json={"reason": "unauthorized"})
        )
        with httpx.Client() as client:
            outcomes = approve(
                tmp_path,
                client,
                _BACKEND,
                [grill, cafe],
                {grill.id: _saved(), cafe.id: _saved()},
                sleep=Sleeps(),
                admin_token="wrong",
            )

    assert [(o.status, o.detail) for o in outcomes] == [
        ("failed", "unauthorized"),
        ("notSent", ""),
    ]
