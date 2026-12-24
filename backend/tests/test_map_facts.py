"""Reading the facts of the restaurants on the map once (#840): the operator's
route and the tool that walks it, over a faked model."""

from collections.abc import Callable, Iterator
from contextlib import contextmanager
from typing import Any, cast

import httpx
import pytest
import respx
from fastapi.testclient import TestClient

from app.store.base import MAX_DOCUMENT_ID_BYTES, Pin, menu_key, restaurant_id
from tests.analysis_support import HEADERS, client
from tests.fact_bakeoff_support import ENV
from tests.facts_support import URL, FakeModel, dish, facts_settings, menu
from tests.server_engine import sign_in, stand_in_engine
from tests.test_admin_metrics_route import _TOKEN
from tests.test_facts_route import spend
from tools.read_map_facts import ROUTE, TOKEN_VARIABLE, main

AUTH = {"Authorization": f"Bearer {_TOKEN}"}
NAMES = ("Alef", "Bet", "Gimel")
PLACE = "place/osm:node/{}"


@pytest.fixture(autouse=True)
def keys(monkeypatch: pytest.MonkeyPatch) -> None:
    for name, value in ENV.items():
        monkeypatch.setenv(name, value)


@pytest.fixture
def model() -> FakeModel:
    return FakeModel(tokens_in=9000, tokens_out=10_000)


@contextmanager
def serve(model: FakeModel, **overrides: Any) -> Iterator[TestClient]:
    """A server with three restaurants on the map and no tally."""
    with respx.mock(assert_all_called=False) as upstream:
        upstream.post(URL).mock(side_effect=model)
        with client(facts_settings(ADMIN_TOKEN=_TOKEN, **overrides)) as server:
            stand_in_engine(server)
            for n, name in enumerate(NAMES):
                _store(server, n, name)
            yield server


@pytest.fixture
def server(model: FakeModel) -> Iterator[TestClient]:
    with serve(model) as running:
        yield running


def _store(server: TestClient, n: int, name: str) -> None:
    ref = {"source": "website", "platformId": PLACE.format(n)}
    body = {
        "source": "website",
        "platform_id": PLACE.format(n),
        "venue_name": name,
        "menu": menu(dish("a", f"סטייק {n}"), dish("b", "סלט"), venueRef=ref),
        "analysis": None,
        "latitude": 32.0785,
        "longitude": 34.774 + n / 1000,
    }
    sent = server.post("/v1/menus", json=body, headers={**HEADERS, **sign_in(server)})
    assert sent.status_code == 201, sent.text


def _list(server: TestClient) -> dict[str, Any]:
    response = server.get(ROUTE, headers=AUTH)
    assert response.status_code == 200, response.text
    return cast(dict[str, Any], response.json())


def _run(server: TestClient, *args: str) -> int:
    @contextmanager
    def factory(**given: Any) -> Iterator[Any]:
        class Through:
            def get(self, url: str, timeout: float) -> httpx.Response:
                return server.get(url, headers=given["headers"])

            def post(self, url: str, json: Any, timeout: float) -> httpx.Response:
                return server.post(url, json=json, headers=given["headers"])

        yield Through()

    return main(
        ["--server", "https://server.example", *args],
        env={TOKEN_VARIABLE: _TOKEN},
        client_factory=cast(Callable[..., httpx.Client], factory),
    )


# --- the route -------------------------------------------------------------------


@pytest.mark.parametrize("method", ["GET", "POST"])
def test_it_needs_the_operators_password(
    server: TestClient, model: FakeModel, method: str
) -> None:
    body = {"source": "website", "platform_id": PLACE.format(0)}
    for headers in ({}, {"Authorization": "Bearer wrong"}):
        response = server.request(method, ROUTE, json=body, headers=headers)
        assert response.status_code == 401
    assert model.requests == []


@pytest.mark.parametrize("method", ["GET", "POST"])
def test_it_is_off_with_the_engine(method: str) -> None:
    from tests.analysis_support import settings

    with client(settings(ADMIN_TOKEN=_TOKEN)) as off:
        body = {"source": "website", "platform_id": PLACE.format(0)}
        response = off.request(method, ROUTE, json=body, headers=AUTH)
    assert response.status_code == 503
    assert response.json()["reason"] == "notConfigured"


def test_the_list_asks_the_model_nothing(server: TestClient, model: FakeModel) -> None:
    listed = _list(server)

    assert [m["name"] for m in listed["waiting"]] == list(NAMES)
    assert listed["with_tally"] == 0
    for waiting in listed["waiting"]:
        assert (waiting["dishes"], waiting["requests"]) == (2, 1)
        assert 0 < waiting["expected_usd"] < waiting["most_usd"]
        assert waiting["reason"] is None
    assert model.requests == []
    assert spend(server) == (0, 0, 0)


def test_one_read_puts_the_tally_on_the_pin(
    server: TestClient, model: FakeModel
) -> None:
    body = {"source": "website", "platform_id": PLACE.format(1)}
    done = server.post(ROUTE, json=body, headers=AUTH).json()

    assert (done["read"], done["unread"], done["tally"]) == (2, 0, True)
    assert done["month_usd"] == pytest.approx(0.0059)
    listed = _list(server)
    assert listed["with_tally"] == 1
    assert [m["name"] for m in listed["waiting"]] == ["Alef", "Gimel"]
    pins = server.get("/v1/map/tiles/sv8wr", headers=HEADERS).json()["pins"]
    assert ["fit" in pin for pin in sorted(pins, key=lambda p: p["name"])] == [
        False,
        True,
        False,
    ]


def test_a_place_that_is_not_on_the_map_is_404(server: TestClient) -> None:
    body = {"source": "website", "platform_id": "place/nowhere"}
    response = server.post(ROUTE, json=body, headers=AUTH)
    assert (response.status_code, response.json()["reason"]) == (404, "notFound")


@pytest.mark.parametrize(
    "platform_id", ["place/osm:node/7", "place/a_b%2F c", "https://x.example/a_b?c=1"]
)
def test_a_pins_id_gives_its_menu_back(platform_id: str) -> None:
    def pin(platform_id: str) -> Pin:
        return Pin(
            id=restaurant_id("website", platform_id),
            name="",
            lat=0,
            lng=0,
            score=None,
            green=0,
            source="seed",
            menu_source="website",
        )

    assert menu_key(pin(platform_id)) == ("website", platform_id)
    long = platform_id + "x" * MAX_DOCUMENT_ID_BYTES
    assert menu_key(pin(long)) != ("website", long)


# --- the tool --------------------------------------------------------------------


def test_by_itself_the_tool_only_looks(
    server: TestClient, model: FakeModel, capsys: pytest.CaptureFixture[str]
) -> None:
    assert _run(server) == 0
    said = capsys.readouterr().out
    assert "0 restaurants have a tally, 3 do not" in said
    assert "nothing was spent" in said
    assert _TOKEN not in said
    assert model.requests == []


def test_it_does_not_read_without_a_maximum(
    server: TestClient, model: FakeModel
) -> None:
    assert _run(server, "--read") == 2
    with pytest.raises(SystemExit):
        _run(server, "--read", "--max-usd", "inf")
    assert model.requests == []


def test_a_run_reads_all_and_a_second_reads_nothing(
    server: TestClient, model: FakeModel, capsys: pytest.CaptureFixture[str]
) -> None:
    assert _run(server, "--read", "--max-usd", "1") == 0
    assert len(model.requests) == 3
    assert _list(server)["waiting"] == []
    assert _run(server, "--read", "--max-usd", "1") == 0
    assert len(model.requests) == 3
    assert "3 restaurants have a tally, 0 do not" in capsys.readouterr().out


def test_a_run_stops_at_its_maximum_and_goes_on_later(
    server: TestClient, model: FakeModel, capsys: pytest.CaptureFixture[str]
) -> None:
    most = _list(server)["waiting"][0]["most_usd"]

    # Room for one at its most, and not for a second after its bill.
    assert _run(server, "--read", "--max-usd", str(most + 0.001)) == 1

    assert len(model.requests) == 1
    said = capsys.readouterr().out
    assert "could pass the maximum" in said
    assert "Gimel: not reached" in said
    assert _run(server, "--read", "--max-usd", "1") == 0
    assert len(model.requests) == 3


def test_the_months_budget_stops_it_too(
    model: FakeModel, capsys: pytest.CaptureFixture[str]
) -> None:
    # One request holds about a cent, and the first costs over half of one.
    with serve(model, FACTS_MONTHLY_BUDGET_USD=0.0125) as server:
        assert _run(server, "--read", "--max-usd", "5") == 1
        billed, held, _ = spend(server)
    assert len(model.requests) == 1
    assert billed + held <= 12_500
    said = capsys.readouterr().out
    assert "Bet: budgetSpent" in said
    assert "Gimel: not reached" in said


def test_a_menu_the_model_cannot_read_is_named(
    capsys: pytest.CaptureFixture[str],
) -> None:
    silent = FakeModel(lambda _id, _text: None)
    with serve(silent) as server:
        assert _run(server, "--read", "--max-usd", "1") == 1
    assert "Alef: badResponse" in capsys.readouterr().out


def test_the_password_goes_only_over_https() -> None:
    env = {TOKEN_VARIABLE: _TOKEN}
    assert main(["--server", "http://server.example"], env=env) == 2
    assert main(["--server", "https://server.example"], env={}) == 2


def test_no_answer_counts_as_the_most_it_could_cost(
    capsys: pytest.CaptureFixture[str],
) -> None:
    waiting = [
        {
            "source": "website",
            "platform_id": str(n),
            "name": name,
            "dishes": 2,
            "expected_usd": 0.01,
            "most_usd": 0.02,
            "reason": None,
        }
        for n, name in enumerate(NAMES)
    ]
    listed = {
        "model": "m",
        "with_tally": 0,
        "waiting": waiting,
        "month_usd": 0.0,
        "budget_usd": 7.0,
    }

    def answer(request: httpx.Request) -> httpx.Response:
        if request.method == "GET":
            return httpx.Response(200, json=listed)
        raise httpx.ReadTimeout("slow")

    def factory(**given: Any) -> httpx.Client:
        return httpx.Client(transport=httpx.MockTransport(answer), **given)

    args = ["--server", "https://server.example", "--read", "--max-usd", "0.05"]
    assert main(args, env={TOKEN_VARIABLE: _TOKEN}, client_factory=factory) == 1
    said = capsys.readouterr().out
    assert said.count("ReadTimeout") + said.count("slow") == 2
    assert "Gimel: not reached" in said
