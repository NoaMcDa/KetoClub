"""Tests for the seed's candidate list (D49, #674): OpenStreetMap and
Overture parsed from synthetic fixtures in their real shapes, the websites
the seed never reads, and the deduplication. Pure: no network."""

import json
from dataclasses import replace
from pathlib import Path
from typing import Any

import pytest

from app.seed.candidates import (
    NO_WEBSITE,
    NOT_OWN_WEBSITE,
    PLATFORM_WEBSITE,
    Candidate,
    distance_metres,
    from_overpass,
    from_overture,
    from_sources,
    host_skip_reason,
    is_same_place,
    listed_first,
    merge,
    name_key,
    website_skip_reason,
)

_FIXTURES = Path(__file__).parent / "fixtures" / "seed"


def _load(name: str) -> Any:
    return json.loads((_FIXTURES / name).read_text(encoding="utf-8"))


def _candidate(**fields: Any) -> Candidate:
    base: dict[str, Any] = {
        "id": "osm:node/1",
        "name": "Cafe",
        "latitude": 32.07,
        "longitude": 34.77,
        "website": "https://cafe.example.co.il",
    }
    base.update(fields)
    return Candidate(**base)


# --- which websites are read -------------------------------------------------


@pytest.mark.parametrize(
    "website",
    [
        "https://wolt.com/he/isr/tel-aviv/restaurant/x",
        "https://www.10bis.co.il/next/restaurants/menu/delivery/1",
        "https://10bis.co.il",
        "https://tabitisrael.co.il/site/x",
        "https://tbit.be/abc",
        "https://ontopo.com/he/il/page/1",
        "https://wolt.app.link/x",
    ],
)
def test_a_platform_website_is_never_read(website: str) -> None:
    assert website_skip_reason(website) == PLATFORM_WEBSITE


@pytest.mark.parametrize(
    "website",
    [
        "https://www.instagram.com/x",
        "https://he-il.facebook.com/x",
        "https://linktr.ee/x",
        "https://bit.ly/abc",
        "https://www.rest.co.il/rest/1",
        "https://maps.app.goo.gl/x",
        "https://www.mishloha.co.il/r/1",
    ],
)
def test_a_website_that_is_not_the_restaurants_own_is_skipped(website: str) -> None:
    assert website_skip_reason(website) == NOT_OWN_WEBSITE


@pytest.mark.parametrize(
    "website",
    ["https://notwolt.com", "https://wolt.com.example", "https://my10bis.co.il"],
)
def test_a_lookalike_host_is_a_restaurants_own(website: str) -> None:
    assert website_skip_reason(website) is None


@pytest.mark.parametrize("website", ["ftp://x.example.com", "https://localhost", "x"])
def test_an_address_that_is_no_public_website_is_none(website: str) -> None:
    assert website_skip_reason(website) == NO_WEBSITE


def test_a_host_is_judged_lower_cased_without_its_trailing_dot() -> None:
    assert host_skip_reason("WWW.Wolt.COM.") == PLATFORM_WEBSITE
    assert host_skip_reason("grill.example.co.il") is None


# --- OpenStreetMap -----------------------------------------------------------


def test_overpass_places_with_a_name_a_position_and_a_website() -> None:
    candidates = {c.id: c for c in from_overpass(_load("overpass.json"))}

    assert set(candidates) == {
        "osm:node/1001",
        "osm:way/2002",
        "osm:node/1003",
        "osm:node/1004",
        "osm:node/1005",
    }
    grill = candidates["osm:node/1001"]
    assert grill.name == "מסעדת הגריל"
    assert grill.address == "דיזנגוף 50, תל אביב-יפו"
    assert grill.city == "תל אביב-יפו"
    assert grill.osm_id == "osm:node/1001"
    assert grill.skip_reason is None
    cafe = candidates["osm:way/2002"]
    # A way's centre; the first of several websites, given a scheme.
    assert (cafe.latitude, cafe.longitude) == (32.0801, 34.7802)
    assert cafe.website == "https://www.cafelev.example.com"
    assert cafe.address is None
    assert candidates["osm:node/1003"].skip_reason == PLATFORM_WEBSITE
    assert candidates["osm:node/1004"].skip_reason == PLATFORM_WEBSITE
    assert candidates["osm:node/1005"].skip_reason == NOT_OWN_WEBSITE


@pytest.mark.parametrize(
    "reply",
    [
        {},
        {"elements": "x"},
        {"elements": [1, {"type": "node"}, {"type": "area", "id": 1, "tags": {}}]},
        {
            "elements": [
                {
                    "type": "node",
                    "id": 1,
                    "lat": 95.0,
                    "lon": 34.0,
                    "tags": {"amenity": "cafe", "name": "x", "website": "a.example"},
                },
                {
                    "type": "node",
                    "id": True,
                    "lat": 32.0,
                    "lon": 34.0,
                    "tags": {"amenity": "cafe", "name": "x", "website": "a.example"},
                },
                {
                    "type": "node",
                    "id": 2,
                    "lat": 32.0,
                    "lon": 34.0,
                    "tags": {"amenity": "cafe", "name": "x", "website": " ;  "},
                },
            ]
        },
    ],
)
def test_odd_overpass_data_is_skipped_never_raised(reply: dict[str, Any]) -> None:
    assert from_overpass(reply) == []


# --- Overture ---------------------------------------------------------------


def test_overture_food_places_in_tel_aviv_with_a_website() -> None:
    candidates = {c.id: c for c in from_overture(_load("overture_places.geojson"))}

    # Left out: Ramat Gan (3), a law firm (4), confidence 0.22 (5),
    # permanently closed (6), no website (8).
    assert set(candidates) == {
        "overture:aaaaaaaa-0000-4000-8000-000000000001",
        "overture:aaaaaaaa-0000-4000-8000-000000000002",
        "overture:aaaaaaaa-0000-4000-8000-000000000007",
    }
    hummus = candidates["overture:aaaaaaaa-0000-4000-8000-000000000002"]
    assert hummus.name == "חומוס הירקון"
    assert (hummus.latitude, hummus.longitude) == (32.0750, 34.7790)
    assert hummus.address == "הירקון 12, Tel Aviv-Yafo"
    assert hummus.city == "Tel Aviv-Yafo"
    assert hummus.overture_id == hummus.id
    assert hummus.osm_id is None
    assert (
        candidates["overture:aaaaaaaa-0000-4000-8000-000000000007"].skip_reason
        == PLATFORM_WEBSITE
    )


def test_overture_confidence_and_localities_are_settings() -> None:
    collection = _load("overture_places.geojson")

    everyone = from_overture(
        collection, localities=frozenset({"רמת גן"}), min_confidence=0.0
    )

    assert [c.name for c in everyone] == ["Ramat Gan Bistro"]


@pytest.mark.parametrize(
    "feature",
    [
        "x",
        {"id": "a", "properties": {}, "geometry": None},
        {"id": "", "properties": {}, "geometry": {"type": "Point"}},
        {
            "id": "a",
            "geometry": {"type": "Point", "coordinates": [34.7]},
            "properties": {
                "taxonomy": {"hierarchy": ["food_and_drink"]},
                "names": {"primary": "x"},
                "websites": ["https://x.example.com"],
                "addresses": [{"locality": "Tel Aviv"}],
            },
        },
        {
            "id": "a",
            "geometry": {"type": "Polygon", "coordinates": []},
            "properties": {"taxonomy": {"hierarchy": ["food_and_drink"]}},
        },
        {
            "id": "a",
            "geometry": {"type": "Point", "coordinates": [34.7, 32.0]},
            "properties": {
                "taxonomy": {"hierarchy": ["food_and_drink"]},
                "names": {"primary": "x"},
                "websites": ["https://x.example.com"],
                "addresses": ["not an address"],
            },
        },
        {
            "id": "a",
            "geometry": {"type": "Point", "coordinates": [34.7, 32.0]},
            "properties": {"taxonomy": "food_and_drink"},
        },
    ],
)
def test_odd_overture_features_are_skipped_never_raised(feature: object) -> None:
    assert from_overture({"features": [feature]}) == []
    assert from_overture({"features": "x"}) == []


# --- deduplication ----------------------------------------------------------


def test_name_key_folds_case_punctuation_and_hebrew_points() -> None:
    assert name_key("  Café  NOIR!! ") == "cafe noir"
    assert name_key("שָׁלוֹם-בַּיִת") == name_key("שלום בית")


def test_distance_is_in_metres() -> None:
    a = _candidate(latitude=32.0, longitude=34.0)
    b = _candidate(latitude=32.001, longitude=34.0)

    assert distance_metres(a, b) == pytest.approx(111.2, abs=0.5)


def test_same_place_needs_closeness_and_a_shared_name_or_website() -> None:
    here = _candidate(name="Ruben")
    near = replace(here, latitude=here.latitude + 0.0003, name="Ruben Rothschild")
    far = replace(near, latitude=here.latitude + 0.001)
    other = replace(near, name="Someone Else", website="https://else.example.com")
    same_site = replace(other, website="https://CAFE.example.co.il/")
    tiny = replace(near, name="Ru", website="https://ru.example.com")

    assert is_same_place(here, near)
    assert not is_same_place(here, far)
    assert not is_same_place(here, other)
    assert is_same_place(here, same_site)
    assert not is_same_place(here, tiny)
    assert not is_same_place(here, replace(near, name="!!!", website="x"))


def test_merge_keeps_osm_and_adds_what_overture_alone_lists() -> None:
    osm = from_overpass(_load("overpass.json"))
    overture = from_overture(_load("overture_places.geojson"))

    merged = {c.id: c for c in merge(osm, overture)}

    grill = merged["osm:node/1001"]
    assert grill.overture_id == "overture:aaaaaaaa-0000-4000-8000-000000000001"
    assert grill.name == "מסעדת הגריל"
    assert grill.address == "דיזנגוף 50, תל אביב-יפו"
    assert "overture:aaaaaaaa-0000-4000-8000-000000000001" not in merged
    assert "overture:aaaaaaaa-0000-4000-8000-000000000002" in merged
    assert len(merged) == len(osm) + len(overture) - 1


def test_a_merged_place_takes_overtures_website_only_when_osms_is_skipped() -> None:
    osm = _candidate(website="https://instagram.com/cafe", skip_reason=NOT_OWN_WEBSITE)
    overture = _candidate(
        id="overture:x",
        overture_id="overture:x",
        address="Allenby 1, Tel Aviv",
        city="Tel Aviv",
    )

    (merged,) = merge([osm], [overture])

    assert merged.id == "osm:node/1"
    assert merged.website == "https://cafe.example.co.il"
    assert merged.skip_reason is None
    assert merged.address == "Allenby 1, Tel Aviv"
    assert merged.city == "Tel Aviv"


def test_a_candidate_round_trips_through_json() -> None:
    candidate = _candidate(address="x", osm_id="osm:node/1", skip_reason=None)

    assert Candidate.from_json(candidate.to_json()) == candidate
    assert Candidate.from_json({**candidate.to_json(), "address": 3}).address is None


# --- a hand-made sources file ------------------------------------------------


def _row(**fields: str) -> dict[str, str]:
    base = {
        "id": "osm:node/77",
        "name": "מסעדת הדג",
        "address": "הירקון 10, תל אביב-יפו",
        "latitude": "32.0801",
        "longitude": "34.7680",
        "website": "https://dag.example.co.il",
        "menu_url": "https://dag.example.co.il/files/menu.pdf",
        "cuisine": "fish",
    }
    base.update(fields)
    return base


def test_a_sources_row_is_read_from_its_menu_address() -> None:
    candidates, problems = from_sources([_row()])

    assert problems == []
    assert candidates == [
        Candidate(
            id="osm:node/77",
            name="מסעדת הדג",
            latitude=32.0801,
            longitude=34.768,
            website="https://dag.example.co.il/files/menu.pdf",
            address="הירקון 10, תל אביב-יפו",
            osm_id="osm:node/77",
        )
    ]


def test_a_sources_row_falls_back_to_its_website_and_takes_overture_ids() -> None:
    candidates, _ = from_sources(
        [_row(id="overture:08f2", menu_url=" ", website="dag.example.co.il")]
    )

    assert candidates[0].website == "https://dag.example.co.il"
    assert candidates[0].overture_id == "overture:08f2"
    assert candidates[0].osm_id is None


def test_a_sources_row_on_a_platform_is_listed_but_never_read() -> None:
    candidates, _ = from_sources(
        [_row(menu_url="https://wolt.com/he/isr/tel-aviv/restaurant/dag")]
    )

    assert candidates[0].skip_reason == PLATFORM_WEBSITE


@pytest.mark.parametrize(
    ("row", "problem"),
    [
        (_row(id=""), "sources line 2: no place id (osm:… or overture:…)"),
        (_row(id="place/1"), "sources line 2: no place id (osm:… or overture:…)"),
        (_row(name=" "), "sources line 2: no name"),
        (_row(latitude="north"), "sources line 2: no position"),
        (_row(longitude="200"), "sources line 2: no position"),
        (_row(menu_url="", website=""), "sources line 2: no menu_url or website"),
    ],
)
def test_a_sources_row_that_cannot_be_read_is_left_out_and_named(
    row: dict[str, str], problem: str
) -> None:
    assert from_sources([row]) == ([], [problem])


def test_a_place_listed_twice_in_the_sources_keeps_its_first_row() -> None:
    candidates, problems = from_sources([_row(), _row(name="again")])

    assert [candidate.name for candidate in candidates] == ["מסעדת הדג"]
    assert problems == ["sources line 3: osm:node/77 is listed twice"]


def test_listed_places_come_first_and_their_open_data_twins_are_dropped() -> None:
    listed = _candidate(id="osm:node/1", website="https://cafe.example.co.il/menu.pdf")
    twin = _candidate(
        id="overture:abc",
        osm_id=None,
        overture_id="overture:abc",
        name="Cafe Tel Aviv",
        latitude=32.0702,
        address="Allenby 1",
    )
    same_id = _candidate(id="osm:node/1", name="Other", latitude=33.0)
    other = _candidate(id="osm:node/9", name="Bar", latitude=32.2)

    merged = listed_first([listed], [twin, same_id, other])

    assert [candidate.id for candidate in merged] == ["osm:node/1", "osm:node/9"]
    assert merged[0].website == "https://cafe.example.co.il/menu.pdf"
    assert merged[0].overture_id == "overture:abc"
    assert merged[0].address == "Allenby 1"
    assert listed_first([], [other]) == [other]
