"""Time how long a sleeping server takes to answer (#838).

A person-run tool, for the hosted server after its first deploy
(docs/DEPLOY_CLOUD_RUN.md, step 11). It deploys nothing and needs no
account: it leaves the server alone for ``--idle-minutes``, sends one
request on a new connection (the answer the sleeping server gives), then the
same request twice more on new connections (the server awake)::

    cd backend
    uv run python tools/wake_bench.py --url https://<service> --out wake.jsonl

One wake can time one route only, so five times each for the health route,
the map and a pasted menu are 15 wakes: 15 hours at an idle hour each. Every
measurement is added to ``--out`` when it is made and a rerun goes on from
there, so it can be stopped (a closed Cloud Shell too) at any time. The idle
wait always starts again. Anything else that asks the server in the meantime
wakes it: the owner's phone, or the daily reminder (section 12). A first
answer less than :data:`WAKING_ADDS_AT_LEAST` seconds slower than an awake
one is printed as ``awake?`` and left out of the summary.

The requests are a cell of the map, and a menu of invented dishes whose ids
carry the time, so no answer comes from the analysis cache. With Keton on,
the menu is five dishes in the analysis cache and in the prediction log.
"""

import argparse
import json
import statistics
import sys
import time
from collections.abc import Callable, Sequence
from dataclasses import asdict, dataclass
from datetime import UTC, datetime
from pathlib import Path
from typing import Any, Final, TextIO

import httpx

ROUTES: Final = ("health", "map", "menu")
"""What is timed: ``GET /v1/health``, one map tile, ``POST /v1/classify``."""

MAP_PATH: Final = "/v1/map/tiles/sv8wr"
"""The middle of Tel Aviv."""

WAKING_ADDS_AT_LEAST: Final = 1.0
"""How many seconds longer than an awake answer a first one takes when it
woke the server. In a container on one core the start alone was 2.4 s."""

REQUEST_SECONDS: Final = 300.0
"""Cloud Run's own limit on one request (``REQUEST_TIMEOUT``)."""

_DISHES: Final = (
    "סלט ירוק",
    "סטייק אנטריקוט",
    "פסטה ברוטב שמנת",
    "חומוס",
    "פילה סלמון",
)


@dataclass(frozen=True, slots=True)
class Wake:
    """One measurement. ``status`` is 0 when no answer came."""

    route: str
    at: str
    idle_minutes: float
    status: int
    first_seconds: float
    awake_seconds: float

    @property
    def woke(self) -> bool:
        """Whether the server answered, and seems to have been asleep."""
        return (
            self.status == 200
            and self.first_seconds - self.awake_seconds >= WAKING_ADDS_AT_LEAST
        )


def menu_body(tag: str) -> dict[str, Any]:
    """A pasted menu of invented dishes whose ids carry ``tag``."""
    return {
        "menu": {
            "venueRef": {"source": "scan", "platformId": f"scan/{tag}"},
            "currency": "ILS",
            "fetchedAt": "2026-01-01T00:00:00.000Z",
            "categories": [
                {
                    "id": f"c-{tag}",
                    "name": "עיקריות",
                    "dishes": [
                        {"id": f"d{i}-{tag}", "name": name, "price": 50, "options": []}
                        for i, name in enumerate(_DISHES)
                    ],
                }
            ],
        },
        "options": {"netCarbLimitGrams": 6, "dietaryConstraints": []},
    }


def ask(
    url: str,
    route: str,
    *,
    transport: httpx.BaseTransport | None = None,
    clock: Callable[[], float] = time.perf_counter,
) -> tuple[int, float]:
    """The status (0 for no answer) and seconds of one request on a
    connection of its own, as a phone's first request is."""
    started = clock()
    try:
        with httpx.Client(
            base_url=url, timeout=REQUEST_SECONDS, transport=transport
        ) as client:
            if route == "health":
                response = client.get("/v1/health")
            elif route == "map":
                response = client.get(MAP_PATH)
            else:
                response = client.post(
                    "/v1/classify", json=menu_body(str(time.time_ns()))
                )
            status = response.status_code
    except httpx.HTTPError:
        status = 0
    return status, clock() - started


def read_wakes(path: Path) -> list[Wake]:
    """What earlier runs wrote to ``path``; nothing when it is not there."""
    if not path.exists():
        return []
    lines = path.read_text(encoding="utf-8").splitlines()
    return [Wake(**json.loads(line)) for line in lines if line.strip()]


def next_route(wakes: Sequence[Wake], routes: Sequence[str], times: int) -> str | None:
    """The route with the fewest good measurements, or ``None`` when each
    has ``times``."""
    counts = {
        route: sum(wake.woke for wake in wakes if wake.route == route)
        for route in routes
    }
    route = min(routes, key=counts.__getitem__)
    return route if counts[route] < times else None


def summary(wakes: Sequence[Wake], routes: Sequence[str]) -> str:
    """One line a route: the median, lowest and highest first answer."""
    lines = []
    for route in routes:
        good = [wake for wake in wakes if wake.route == route and wake.woke]
        if not good:
            lines.append(f"{route:8} no measurement")
            continue
        first = [wake.first_seconds for wake in good]
        awake = statistics.median(wake.awake_seconds for wake in good)
        lines.append(
            f"{route:8} {len(good)} wakes: median {statistics.median(first):.2f} s,"
            f" {min(first):.2f} to {max(first):.2f} s; awake {awake:.2f} s"
        )
    return "\n".join(lines)


def main(
    argv: Sequence[str] | None = None,
    *,
    transport: httpx.BaseTransport | None = None,
    sleep: Callable[[float], None] = time.sleep,
    clock: Callable[[], float] = time.perf_counter,
    stdout: TextIO | None = None,
) -> int:
    """Run the tool; returns the exit status."""
    out = stdout or sys.stdout
    parser = argparse.ArgumentParser(description="Time how long a server takes to wake")
    parser.add_argument("--url", required=True, help="the server, https://...")
    parser.add_argument(
        "--out", required=True, type=Path, help="where results are kept"
    )
    parser.add_argument("--routes", nargs="+", choices=ROUTES, default=list(ROUTES))
    parser.add_argument("--times", type=int, default=5, help="wakes a route")
    parser.add_argument("--idle-minutes", type=float, default=60.0)
    args = parser.parse_args(argv)
    wakes = read_wakes(args.out)
    # A server that never sleeps, or refuses, must not keep this going.
    tries = 2 * args.times * len(args.routes)
    try:
        while tries and (route := next_route(wakes, args.routes, args.times)):
            tries -= 1
            out.write(f"leaving it alone for {args.idle_minutes:g} minutes\n")
            out.flush()
            sleep(args.idle_minutes * 60)
            status, first = ask(args.url, route, transport=transport, clock=clock)
            awake = min(
                ask(args.url, route, transport=transport, clock=clock)[1]
                for _ in range(2)
            )
            wake = Wake(
                route=route,
                at=datetime.now(UTC).strftime("%Y-%m-%dT%H:%M:%SZ"),
                idle_minutes=args.idle_minutes,
                status=status,
                first_seconds=round(first, 3),
                awake_seconds=round(awake, 3),
            )
            wakes.append(wake)
            with args.out.open("a", encoding="utf-8") as file:
                file.write(json.dumps(asdict(wake)) + "\n")
            note = "" if wake.woke else " awake?" if status == 200 else " refused"
            out.write(
                f"{wake.at} {route:8} {status} first {first:.2f} s,"
                f" awake {awake:.2f} s{note}\n"
            )
    except KeyboardInterrupt:
        out.write("stopped; run it again to go on\n")
    out.write(summary(wakes, args.routes) + "\n")
    return 0 if next_route(wakes, args.routes, args.times) is None else 1


if __name__ == "__main__":
    sys.exit(main())
