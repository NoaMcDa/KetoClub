"""Finds stored records and deletes them for good (D102), for the operator.

Run it once a year for what the privacy policy promises, and when somebody
asks for a deletion. **By itself it only counts**::

    cd backend
    export KETOCLUB_ADMIN_TOKEN=…   # the server's ADMIN_TOKEN
    uv run python tools/delete_records.py --server https://… --old
    uv run python tools/delete_records.py --server https://… --account UID
    uv run python tools/delete_records.py --server https://… \\
        --restaurant SOURCE PLATFORM_ID

``--old`` is the suggestions rejected and the reports handled more than a year
ago. ``--account`` is one person's profile and everything they sent; the UID is
in Firebase's console, under Authentication, where the sign-in itself is
deleted by hand. ``--restaurant`` is one restaurant's stored menu, for example
``website place/osm:node/1`` for a place on the map, or ``website`` and the
site's address for a menu that is not on it.

**With** ``--delete`` **it deletes, and nothing brings it back** but a backup.
It prints counts and never a word that somebody wrote. The server does the work
(``/v1/admin/deletions``), so it must be open.
"""

import argparse
import os
import sys
from collections.abc import Callable, Mapping, Sequence
from typing import Any, Final

import httpx

ROUTE: Final = "/v1/admin/deletions"
TOKEN_VARIABLE: Final = "KETOCLUB_ADMIN_TOKEN"  # noqa: S105 - a name
WAIT_SECONDS: Final = 120.0
"""The server may have to wake first, and deletes up to 100 in a request."""


class ServerError(Exception):
    """An answer that is not 200; the message is its reason."""


def parser() -> argparse.ArgumentParser:
    """The command line."""
    made = argparse.ArgumentParser(
        description="Count, or delete for good, records the server keeps."
    )
    made.add_argument("--server", required=True, help="the server's https address")
    what = made.add_mutually_exclusive_group(required=True)
    what.add_argument(
        "--old",
        action="store_true",
        help="suggestions rejected and reports handled over a year ago",
    )
    what.add_argument("--account", metavar="UID", help="one person's records")
    what.add_argument(
        "--restaurant",
        nargs=2,
        metavar=("SOURCE", "PLATFORM_ID"),
        help="one restaurant's stored menu; SOURCE is scan or website",
    )
    made.add_argument("--delete", action="store_true", help="delete, not only count")
    return made


def _what(args: argparse.Namespace) -> dict[str, str]:
    if args.old:
        return {"kind": "old"}
    if args.account is not None:
        return {"kind": "account", "uid": args.account}
    source, platform_id = args.restaurant
    return {"kind": "restaurant", "source": source, "platform_id": platform_id}


def _ask(client: httpx.Client, what: dict[str, str], *, delete: bool) -> dict[str, Any]:
    response = client.post(
        ROUTE, json={"what": what, "delete": delete}, timeout=WAIT_SECONDS
    )
    try:
        body = response.json()
    except ValueError:
        body = None
    if response.status_code != 200 or not isinstance(body, dict):
        reason = body.get("reason") if isinstance(body, dict) else None
        raise ServerError(str(reason or f"status {response.status_code}"))
    return body


def _counts(found: Mapping[str, int]) -> str:
    return (
        f"{found['contributions']} suggestions and reports, "
        f"{found['profiles']} profiles, {found['passes']} menu counts and passes, "
        f"{found['menus']} menus"
    )


def main(
    argv: Sequence[str] | None = None,
    *,
    env: Mapping[str, str] | None = None,
    client_factory: Callable[..., httpx.Client] = httpx.Client,
) -> int:
    """Runs the tool: 0 when done, 1 when a deletion stopped in the middle, 2
    when it could not start."""
    args = parser().parse_args(argv)
    token = (os.environ if env is None else env).get(TOKEN_VARIABLE, "").strip()
    if not token:
        print(f"set {TOKEN_VARIABLE} to the server's ADMIN_TOKEN", file=sys.stderr)
        return 2
    address = httpx.URL(args.server)
    if address.scheme != "https" and address.host not in ("localhost", "127.0.0.1"):
        print("--server must be https: it is sent the password", file=sys.stderr)
        return 2
    what = _what(args)
    with client_factory(
        base_url=args.server, headers={"Authorization": f"Bearer {token}"}
    ) as client:
        try:
            found = _ask(client, what, delete=False)
        except (ServerError, httpx.HTTPError) as error:
            print(f"the server says: {error or type(error).__name__}", file=sys.stderr)
            return 2
        print(f"Found: {_counts(found)}.")
        if not args.delete:
            print("Nothing was deleted. Add --delete to delete them.")
            return 0
        gone = {"contributions": 0, "profiles": 0, "passes": 0, "menus": 0}
        left = 1
        try:
            while left:
                done = _ask(client, what, delete=True)
                left = done["left"]
                for key in gone:
                    gone[key] += done[key]
        except (ServerError, httpx.HTTPError) as error:
            print(f"Deleted: {_counts(gone)}.")
            print(
                f"It stopped: {error or type(error).__name__}. Run it again.",
                file=sys.stderr,
            )
            return 1
    print(f"Deleted: {_counts(gone)}.")
    print("A backup can keep them for up to four weeks more.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
