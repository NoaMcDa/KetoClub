"""Read the dish facts of the restaurants on the map once, before the launch
(#840), so that every pin says how it suits each preference.

It asks a running server (``/v1/admin/map-facts``), which asks the paid model
under its own monthly budget. **By itself it only looks**: it prints each
restaurant that waits, its dishes and what reading it can cost::

    cd backend
    export KETOCLUB_ADMIN_TOKEN=…   # the server's ADMIN_TOKEN
    uv run python tools/read_map_facts.py --server https://…

**With** ``--read`` **it spends real money**, so it needs ``--max-usd`` and the
owner's yes to that run. It stops before a restaurant whose most possible cost
could pass the maximum. What other people read meanwhile counts too, so it can
stop early and never late. Run it again to go on: what is done is not listed.
Then make the map file again (``tools/export_map_file.py``).
"""

import argparse
import math
import os
import sys
from collections.abc import Callable, Mapping, Sequence
from typing import Any, Final

import httpx

ROUTE: Final = "/v1/admin/map-facts"
TOKEN_VARIABLE: Final = "KETOCLUB_ADMIN_TOKEN"  # noqa: S105 - a name
READ_SECONDS: Final = 150.0
"""A menu has 100 seconds on the server, and it may have to wake first."""

STOPS: Final = frozenset({"budgetSpent", "notConfigured", "unauthorized"})
"""Reasons that the next restaurant would meet too."""


class ServerError(Exception):
    """An answer that is not 200; the message is its reason."""


def _dollars(text: str) -> float:
    value = float(text)
    if not math.isfinite(value) or value <= 0:
        raise argparse.ArgumentTypeError("must be more than 0")
    return value


def parser() -> argparse.ArgumentParser:
    """The command line."""
    made = argparse.ArgumentParser(
        description="List, or read for money, the map's restaurants with no tally."
    )
    made.add_argument("--server", required=True, help="the server's https address")
    made.add_argument("--read", action="store_true", help="spend money")
    made.add_argument("--max-usd", type=_dollars, help="the most this run may cost")
    return made


def _answer(response: httpx.Response) -> dict[str, Any]:
    try:
        body = response.json()
    except ValueError:
        body = None
    if response.status_code != 200 or not isinstance(body, dict):
        reason = body.get("reason") if isinstance(body, dict) else None
        raise ServerError(str(reason or f"status {response.status_code}"))
    return body


def _show(listed: dict[str, Any]) -> None:
    for menu in listed["waiting"]:
        cost = (
            f"cannot be read: {menu['reason']}"
            if menu["reason"]
            else f"{menu['dishes']} dishes, about ${menu['expected_usd']:.3f}, "
            f"at most ${menu['most_usd']:.3f}"
        )
        print(f"- {menu['name']}: {cost}")
    waiting = listed["waiting"]
    print(
        f"{listed['with_tally']} restaurants have a tally, {len(waiting)} do not.\n"
        f"Reading them with {listed['model']}: "
        f"about ${sum(m['expected_usd'] for m in waiting):.3f}, "
        f"at most ${sum(m['most_usd'] for m in waiting):.3f}.\n"
        f"This month so far: ${listed['month_usd']:.2f} of "
        f"${listed['budget_usd']:.2f}."
    )


def _read(client: httpx.Client, listed: dict[str, Any], max_usd: float) -> bool:
    """Reads one after another; whether every one now has a tally."""
    start = now = listed["month_usd"]
    left: list[str] = []
    stopped = False
    for menu in listed["waiting"]:
        name = menu["name"]
        if stopped or menu["reason"]:
            left.append(f"{name}: {menu['reason'] or 'not reached'}")
            continue
        if now - start + menu["most_usd"] > max_usd:
            print("Stopped: the next one could pass the maximum.")
            stopped = True
            left.append(f"{name}: not reached")
            continue
        try:
            done = _answer(
                client.post(
                    ROUTE,
                    json={k: menu[k] for k in ("source", "platform_id")},
                    timeout=READ_SECONDS,
                )
            )
        except (ServerError, httpx.HTTPError) as error:
            reason = str(error) or type(error).__name__
            left.append(f"{name}: {reason}")
            # With no answer nobody knows what it cost: count the most.
            now += menu["most_usd"] if isinstance(error, httpx.HTTPError) else 0.0
            stopped = reason in STOPS
            continue
        now = max(now, done["month_usd"])
        print(f"- {name}: {done['read']} dishes read, {done['unread']} not")
        if not done["tally"]:
            left.append(f"{name}: read, but no tally was kept")
    print(f"This run cost at most ${now - start:.3f}.")
    if left:
        print("With no tally:", *(f"- {line}" for line in left), sep="\n")
    return not left


def main(
    argv: Sequence[str] | None = None,
    *,
    env: Mapping[str, str] | None = None,
    client_factory: Callable[..., httpx.Client] = httpx.Client,
) -> int:
    """Runs the tool: 0 when done, 1 when restaurants are left with no tally
    after a real run, 2 when it could not start."""
    args = parser().parse_args(argv)
    token = (os.environ if env is None else env).get(TOKEN_VARIABLE, "").strip()
    if not token:
        print(f"set {TOKEN_VARIABLE} to the server's ADMIN_TOKEN", file=sys.stderr)
        return 2
    address = httpx.URL(args.server)
    if address.scheme != "https" and address.host not in ("localhost", "127.0.0.1"):
        print("--server must be https: it is sent the password", file=sys.stderr)
        return 2
    if args.read and args.max_usd is None:
        print(
            "--read spends money: it needs --max-usd and the owner's yes",
            file=sys.stderr,
        )
        return 2
    with client_factory(
        base_url=args.server, headers={"Authorization": f"Bearer {token}"}
    ) as client:
        try:
            listed = _answer(client.get(ROUTE, timeout=READ_SECONDS))
        except (ServerError, httpx.HTTPError) as error:
            print(f"the server says: {error}", file=sys.stderr)
            return 2
        _show(listed)
        if not args.read:
            print("Nothing was read and nothing was spent.")
            return 0
        return 0 if _read(client, listed, args.max_usd) else 1


if __name__ == "__main__":
    sys.exit(main())
