"""The container's health check (#171): ``GET /v1/health`` on this process.

The image's ``HEALTHCHECK`` runs ``python -m app.healthcheck``. It sends one
request to ``127.0.0.1:$PORT`` with a ``Host`` header that
``ALLOWED_HOSTS`` admits (#271), prints the reply's body (Docker keeps it in
``docker inspect``) and exits 0 only when the server answers 200 with
``"status": "ok"``. It reads the environment directly and imports nothing
from the server, so a check never loads the settings or the bundle.
"""

import http.client
import json
import os
import sys
from collections.abc import Mapping
from typing import Final, TextIO

DEFAULT_PORT: Final = "8080"
"""The port when ``PORT`` is unset: the image's, and Cloud Run's."""

DEFAULT_ALLOWED_HOSTS: Final = "localhost,127.0.0.1,[::1]"
"""``ALLOWED_HOSTS``'s default in ``app.config``."""

TIMEOUT_SECONDS: Final = 4.0
"""Under the image's ``HEALTHCHECK --timeout`` of 5 s."""


def probe_host(allowed_hosts: str) -> str:
    """A ``Host`` header value the server's host check admits: the first
    name in ``allowed_hosts`` itself, a name under the first ``*.`` pattern,
    or ``localhost`` for ``*`` alone or an empty list."""
    for entry in allowed_hosts.split(","):
        host = entry.strip().lower()
        if not host:
            continue
        if host == "*":
            return "localhost"
        if host.startswith("*"):
            return f"healthcheck{host[1:]}"
        return host
    return "localhost"


def check(port: int, host_header: str, out: TextIO) -> bool:
    """Ask the server on ``127.0.0.1:port`` for ``/v1/health``; True when it
    answers 200 with ``"status": "ok"``. Prints the body, or why there is
    none, to ``out``."""
    connection = http.client.HTTPConnection("127.0.0.1", port, timeout=TIMEOUT_SECONDS)
    try:
        connection.request("GET", "/v1/health", headers={"Host": host_header})
        response = connection.getresponse()
        body = response.read().decode("utf-8", errors="replace")
    except OSError as error:
        out.write(f"no answer: {type(error).__name__}\n")
        return False
    finally:
        connection.close()
    out.write(f"{response.status} {body}\n")
    if response.status != 200:
        return False
    try:
        return bool(json.loads(body).get("status") == "ok")
    except (ValueError, AttributeError):
        return False


def main(environ: Mapping[str, str] | None = None, *, out: TextIO | None = None) -> int:
    """Run the check; 0 when healthy, 1 otherwise."""
    env: Mapping[str, str] = os.environ if environ is None else environ
    try:
        port = int(env.get("PORT") or DEFAULT_PORT)
    except ValueError:
        port = int(DEFAULT_PORT)
    host = probe_host(env.get("ALLOWED_HOSTS", DEFAULT_ALLOWED_HOSTS))
    return 0 if check(port, host, out or sys.stdout) else 1


if __name__ == "__main__":  # pragma: no cover - the image's HEALTHCHECK
    sys.exit(main())
