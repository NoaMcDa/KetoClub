"""Which preferences a menu's dishes suit, for a map pin (D64): the tally
itself, and how it gets beside a stored menu. The phone's reader of it,
``lib/models/menu_fit.dart``, replays ``test/fixtures/diet/menu_fit.json``;
from ``backend/``, this rewrites it::

    uv run python -m tests.test_diet_fit
"""

import json
from collections.abc import Iterator
from typing import Any

import pytest
import respx
from fastapi.testclient import TestClient

from app.facts.fit import FIT_VERSION, MAX_MASK, answers_mask, menu_fit, readable_fit
from app.facts.names import Profile, Verdict
from app.facts.profiles import combined_verdict
from app.facts.record import parse
from app.model.runtime_state import ModelReady
from app.services.write_cap import CapCheck
from tests.analysis_support import HEADERS, INSTALL_ID, client, database_text
from tests.fact_bakeoff_support import ENV, facts
from tests.facts_support import (
    PROVIDER,
    URL,
    FakeModel,
    dish,
    facts_settings,
    menu,
)
from tests.server_engine import sign_in, stand_in_engine
from tests.test_diet_profiles_table import TABLE
from tests.test_diet_rules_fixture import COMBINATIONS, FIXTURE

FIT_FIXTURE = FIXTURE.with_name("menu_fit.json")

TABLE_FACTS = [parse(row.record()) for row in TABLE]


def _counts(chosen: tuple[str, ...]) -> list[int]:
    """How many of the unit table's dishes suit ``chosen``, need a change
    and do not suit."""
    answers = [combined_verdict(facts_, chosen).verdict for facts_ in TABLE_FACTS]
    return [
        answers.count(answer)
        for answer in (Verdict.SUITABLE, Verdict.MODIFIABLE, Verdict.NOT_SUITABLE)
    ]


def fixture_text() -> str:
    document = {
        "profiles": [profile.value for profile in Profile],
        "fit": menu_fit(TABLE_FACTS),
        "choices": [
            {"profiles": list(chosen), "counts": _counts(chosen)}
            for chosen in COMBINATIONS
        ],
    }
    return json.dumps(document, ensure_ascii=False, indent=1) + "\n"


# --- the tally -----------------------------------------------------------------


def test_the_committed_fixture_is_fresh() -> None:
    """A verdict changed, or the order of the profiles: stored tallies mean
    something else now. Bump ``FIT_VERSION`` here and in
    ``lib/models/menu_fit.dart``, then rewrite the file."""
    assert FIT_FIXTURE.read_text(encoding="utf-8") == fixture_text()


def test_the_masks_answer_every_choice() -> None:
    fit = menu_fit(TABLE_FACTS)
    assert fit is not None
    places = {profile: i for i, profile in enumerate(Profile)}

    for chosen in COMBINATIONS:
        names = {Profile(name) for name in chosen}
        counting = names - {Profile.HIGH_PROTEIN} or names
        need = sum(1 << places[profile] for profile in counting)
        found = [0, 0, 0]
        for key, count in fit["dishes"].items():
            mask = int(key)
            refused = mask >> len(Profile) & need
            found[2 if refused else 0 if mask & need == need else 1] += count
        assert found == _counts(chosen)


def test_what_is_not_a_dish_is_not_counted() -> None:
    line = parse(
        facts(item_type="not_a_dish", protein_level="unknown", carb_load="unknown")
    )

    assert answers_mask(line) is None
    assert menu_fit([line]) is None
    assert menu_fit([]) is None


@pytest.mark.parametrize(
    "value",
    [
        None,
        [],
        {"v": FIT_VERSION + 1, "dishes": {"1": 1}},
        {"v": FIT_VERSION},
        {"v": FIT_VERSION, "dishes": {}},
        {"v": FIT_VERSION, "dishes": {"-1": 1}},
        {"v": FIT_VERSION, "dishes": {"²": 1}},
        {"v": FIT_VERSION, "dishes": {str(MAX_MASK + 1): 1}},
        {"v": FIT_VERSION, "dishes": {"1": 0}},
        {"v": FIT_VERSION, "dishes": {"1": True}},
    ],
)
def test_another_versions_or_a_broken_tally_reads_as_none(value: object) -> None:
    assert readable_fit(value) is None


# --- beside a stored menu ----------------------------------------------------------

AT = {"latitude": 32.0785, "longitude": 34.774}
PLACE = "place/osm:node/7"


@pytest.fixture(autouse=True)
def keys(monkeypatch: pytest.MonkeyPatch) -> None:
    for name, value in ENV.items():
        monkeypatch.setenv(name, value)


@pytest.fixture
def server() -> Iterator[TestClient]:
    """The facts engine on, over a model that reads a steak as meat and a
    lasagna as meat with cheese."""

    def read(_id: str, text: str) -> dict[str, Any]:
        cheese = {"dairy": "core", "dairy_kind": "other"} if "לזניה" in text else {}
        return facts(meat="core", protein_level="high", **cheese)

    with respx.mock(assert_all_called=False) as upstream:
        upstream.post(URL).mock(side_effect=FakeModel(read))
        with client(facts_settings()) as test_client:
            stand_in_engine(test_client)
            yield test_client


MENU = menu(
    dish("a", "סטייק אנטריקוט"),
    dish("b", "לזניה"),
    venueRef={"source": "website", "platformId": PLACE},
)


def _upload(server: TestClient, body: dict[str, Any] = MENU, **changes: Any) -> None:
    ref = body["venueRef"]
    sent = {
        "source": ref["source"],
        "platform_id": ref["platformId"],
        "venue_name": "Inventa",
        "menu": body,
        "analysis": None,
        **AT,
        **changes,
    }
    headers = {**HEADERS, **sign_in(server)}
    response = server.post("/v1/menus", json=sent, headers=headers)
    assert response.status_code in (200, 201), response.text


def _read_facts(server: TestClient, body: dict[str, Any] = MENU) -> None:
    response = server.post(
        "/v1/facts", json={"menu": body, "provider": PROVIDER}, headers=HEADERS
    )
    assert response.status_code == 200


def _pin(server: TestClient) -> dict[str, Any]:
    response = server.get("/v1/map/tiles/sv8wr", headers=HEADERS)
    [pin] = response.json()["pins"]
    assert isinstance(pin, dict)
    return pin


def _dairy_free(pin: dict[str, Any]) -> tuple[int, int]:
    bit = 1 << list(Profile).index(Profile.DAIRY_FREE)
    dishes = pin["fit"]["dishes"]
    return sum(n for mask, n in dishes.items() if int(mask) & bit), sum(dishes.values())


def test_a_pin_has_no_fit_until_its_facts_are_read(server: TestClient) -> None:
    _upload(server)
    assert "fit" not in _pin(server)

    _read_facts(server)

    assert _dairy_free(_pin(server)) == (1, 2)
    read = server.get(f"/v1/restaurants/website/{PLACE}", headers=HEADERS).json()
    assert read["fit"] == _pin(server)["fit"]


def test_a_menu_whose_facts_are_known_is_stored_with_its_fit(
    server: TestClient,
) -> None:
    _read_facts(server)

    _upload(server)

    assert _dairy_free(_pin(server)) == (1, 2)


STEAK = menu(dish("a", "סטייק אנטריקוט"), venueRef=MENU["venueRef"])


def test_with_no_keton_a_pin_still_says_how_a_menu_suits_keto() -> None:
    """D82: the server as it starts by itself, with no stand-in for Keton. No
    engine scores the menu, and the tally alone carries keto's answers."""
    with respx.mock(assert_all_called=False) as upstream:
        upstream.post(URL).mock(
            side_effect=FakeModel(
                lambda _id, _text: facts(
                    meat="core", protein_level="high", carb_facts=["keto_core"]
                )
            )
        )
        with client(facts_settings()) as server:
            keton = server.app.state.keton  # type: ignore[attr-defined]
            assert not isinstance(keton, ModelReady)
            _upload(server, STEAK)
            _read_facts(server, STEAK)
            pin = _pin(server)

    assert pin["score"] is None
    keto = 1 << list(Profile).index(Profile.KETO)
    [mask] = pin["fit"]["dishes"]
    assert int(mask) & keto


def test_a_place_opened_under_the_other_source_is_found(server: TestClient) -> None:
    _upload(server)

    _read_facts(server, {**MENU, "venueRef": {"source": "scan", "platformId": PLACE}})

    assert _dairy_free(_pin(server)) == (1, 2)


def test_naming_a_restaurant_with_other_dishes_changes_nothing(
    server: TestClient,
) -> None:
    _upload(server)

    _read_facts(server, menu(dish("a", "לזניה"), venueRef=MENU["venueRef"]))

    assert "fit" not in _pin(server)


def test_no_write_past_the_server_wide_cap(
    server: TestClient, monkeypatch: pytest.MonkeyPatch
) -> None:
    _upload(server)
    cap = server.app.state.store_write_cap  # type: ignore[attr-defined]
    monkeypatch.setattr(cap, "spend", lambda: CapCheck(refused_by="hour"))

    _read_facts(server)

    assert "fit" not in _pin(server)


def test_a_store_that_breaks_never_fails_the_answer(
    server: TestClient, monkeypatch: pytest.MonkeyPatch
) -> None:
    _upload(server)

    async def broken(*_: object, **__: object) -> None:
        raise RuntimeError("no database")

    monkeypatch.setattr(
        server.app.state.store.menus,  # type: ignore[attr-defined]
        "set_fit",
        broken,
    )

    _read_facts(server)

    assert "fit" not in _pin(server)


def test_nothing_of_who_asked_is_kept(server: TestClient) -> None:
    _upload(server)
    _read_facts(server)

    assert INSTALL_ID not in database_text(server.app.state.engine)  # type: ignore[attr-defined]


if __name__ == "__main__":
    FIT_FIXTURE.write_text(fixture_text(), encoding="utf-8")
