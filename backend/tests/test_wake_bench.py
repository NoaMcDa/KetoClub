"""``tools/wake_bench.py`` against a stand-in server that falls asleep
(#838). No network and no waiting: the clock and the sleep are fakes."""

import io
import json
from pathlib import Path

import httpx
import pytest

from tools.wake_bench import Wake, main, read_wakes


class _Server:
    """Answers in 0.1 s awake, and in ``wake_seconds`` more once it was left
    alone for 15 minutes."""

    def __init__(self, wake_seconds: float = 4.0, status: int = 200) -> None:
        self.now = 0.0
        self.idle_since = -10_000.0
        self.wake_seconds = wake_seconds
        self.status = status
        self.paths: list[str] = []
        self.bodies: list[bytes] = []
        self.slept: list[float] = []

    def handle(self, request: httpx.Request) -> httpx.Response:
        asleep = self.now - self.idle_since >= 15 * 60
        self.now += 0.1 + (self.wake_seconds if asleep else 0.0)
        self.idle_since = self.now
        self.paths.append(request.url.path)
        self.bodies.append(request.content)
        return httpx.Response(self.status, json={})

    def sleep(self, seconds: float) -> None:
        self.slept.append(seconds)
        self.now += seconds

    def run(self, out: Path, *extra: str) -> tuple[int, str]:
        text = io.StringIO()
        status = main(
            ["--url", "https://server.example", "--out", str(out), *extra],
            transport=httpx.MockTransport(self.handle),
            sleep=self.sleep,
            clock=lambda: self.now,
            stdout=text,
        )
        return status, text.getvalue()


def test_each_route_is_woken_and_timed_the_times_asked(tmp_path: Path) -> None:
    server = _Server()
    out = tmp_path / "wake.jsonl"

    status, text = server.run(out, "--times", "2")

    assert status == 0
    assert server.slept == [3600.0] * 6
    wakes = read_wakes(out)
    assert [wake.route for wake in wakes] == ["health", "map", "menu"] * 2
    assert {(wake.first_seconds, wake.awake_seconds) for wake in wakes} == {(4.1, 0.1)}
    assert "map      2 wakes: median 4.10 s, 4.10 to 4.10 s; awake 0.10 s" in text
    assert set(server.paths) == {
        "/v1/health",
        "/v1/map/tiles/sv8wr",
        "/v1/classify",
    }


def test_no_menu_is_sent_twice(tmp_path: Path) -> None:
    server = _Server()

    server.run(tmp_path / "wake.jsonl", "--times", "1", "--routes", "menu")

    assert len(server.bodies) == len(set(server.bodies)) == 3
    dishes = json.loads(server.bodies[0])["menu"]["categories"][0]["dishes"]
    assert len(dishes) == 5


def test_a_rerun_goes_on_from_the_file(tmp_path: Path) -> None:
    out = tmp_path / "wake.jsonl"
    _Server().run(out, "--times", "1")
    server = _Server()

    status, _text = server.run(out, "--times", "2", "--routes", "map")

    assert status == 0
    assert len(server.slept) == 1
    assert len(read_wakes(out)) == 4


def test_a_server_that_was_awake_is_not_counted(tmp_path: Path) -> None:
    server = _Server()
    out = tmp_path / "wake.jsonl"

    status, text = server.run(
        out, "--times", "1", "--routes", "map", "--idle-minutes", "1"
    )

    # The first one found it asleep: it had never been asked.
    assert (status, len(server.slept)) == (0, 1)
    status, text = server.run(
        out, "--times", "2", "--routes", "map", "--idle-minutes", "1"
    )
    assert status == 1
    assert "awake?" in text
    assert len(server.slept) == 1 + 4  # Twice the wakes asked for, then it stops.


@pytest.mark.parametrize("answer", [403, None])
def test_a_refusal_or_no_answer_is_no_measurement(
    tmp_path: Path, answer: int | None
) -> None:
    server = _Server(status=answer or 200)
    if answer is None:

        def down(_request: httpx.Request) -> httpx.Response:
            raise httpx.ConnectError("down")

        server.handle = down  # type: ignore[method-assign]
    out = tmp_path / "wake.jsonl"

    status, text = server.run(out, "--times", "1", "--routes", "health")

    assert status == 1
    assert "refused" in text
    assert "health   no measurement" in text
    assert {wake.status for wake in read_wakes(out)} == {answer or 0}


def test_stopping_it_keeps_what_was_measured(tmp_path: Path) -> None:
    server = _Server()
    out = tmp_path / "wake.jsonl"

    def sleep(seconds: float) -> None:
        if server.paths:
            raise KeyboardInterrupt
        server.now += seconds

    server.sleep = sleep  # type: ignore[method-assign]
    status, text = server.run(out, "--times", "2")

    assert status == 1
    assert "run it again to go on" in text
    assert len(read_wakes(out)) == 1


def test_a_first_answer_like_an_awake_one_did_not_wake_it() -> None:
    wake = Wake("map", "2026-12-23T00:00:00Z", 60, 200, 0.5, 0.05)
    assert not wake.woke
