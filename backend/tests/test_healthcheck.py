"""The container's health check (#171): ``app/healthcheck.py``.

A stand-in server on 127.0.0.1 answers ``/v1/health`` as the backend would,
refusing any ``Host`` outside its list as the backend's host check does; no
request leaves the machine.
"""

import io
import json
import threading
from collections.abc import Iterator
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

import pytest

from app.healthcheck import main, probe_host
from app.services.trusted_host import AllowedHostsMiddleware, host_of


class _Health(BaseHTTPRequestHandler):
    """Answers like the backend: 400 for a refused host, else the body the
    test set on the server."""

    def do_GET(self) -> None:  # noqa: N802 - the stdlib's name
        server = self.server
        assert isinstance(server, _Server)
        server.seen_hosts.append(self.headers.get("Host", ""))
        if host_of(self.headers.get("Host", "")) not in server.allowed:
            self._reply(400, {"reason": "invalidHost", "status_code": 400})
            return
        self._reply(server.status, server.body)

    def _reply(self, status: int, body: object) -> None:
        data = json.dumps(body).encode()
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def log_message(self, format: str, *args: object) -> None:  # noqa: A002
        """Quiet: nothing on the test's output."""


class _Server(ThreadingHTTPServer):
    allowed: set[str]
    status: int = 200
    body: object = {"status": "ok", "version": "0.1.0", "model_configured": False}
    seen_hosts: list[str]


@pytest.fixture
def server() -> Iterator[_Server]:
    httpd = _Server(("127.0.0.1", 0), _Health)
    httpd.allowed = {"api.example.com"}
    httpd.seen_hosts = []
    thread = threading.Thread(target=httpd.serve_forever, daemon=True)
    thread.start()
    try:
        yield httpd
    finally:
        httpd.shutdown()
        httpd.server_close()


def _port(httpd: _Server) -> str:
    return str(httpd.server_address[1])


def test_healthy_when_the_server_answers_ok(server: _Server) -> None:
    out = io.StringIO()
    env = {"PORT": _port(server), "ALLOWED_HOSTS": "api.example.com"}
    assert main(env, out=out) == 0
    assert server.seen_hosts == ["api.example.com"]
    assert out.getvalue().startswith('200 {"status": "ok"')


def test_unhealthy_when_the_host_is_refused(server: _Server) -> None:
    out = io.StringIO()
    env = {"PORT": _port(server), "ALLOWED_HOSTS": "other.example.com"}
    assert main(env, out=out) == 1
    assert out.getvalue().startswith("400 ")


@pytest.mark.parametrize(
    ("status", "body"),
    [(503, {"status": "ok"}), (200, {"status": "starting"}), (200, ["ok"])],
)
def test_unhealthy_unless_200_with_status_ok(
    server: _Server, status: int, body: object
) -> None:
    server.status, server.body = status, body
    env = {"PORT": _port(server), "ALLOWED_HOSTS": "api.example.com"}
    assert main(env, out=io.StringIO()) == 1


def test_unhealthy_when_nothing_listens() -> None:
    with ThreadingHTTPServer(("127.0.0.1", 0), _Health) as closed:
        port = str(closed.server_address[1])
    out = io.StringIO()
    assert main({"PORT": port}, out=out) == 1
    assert out.getvalue().startswith("no answer: ")


@pytest.mark.parametrize(
    ("allowed", "host"),
    [
        ("", "localhost"),
        ("localhost,127.0.0.1,[::1]", "localhost"),
        (" API.example.com , other", "api.example.com"),
        ("*.run.app,api.example.com", "healthcheck.run.app"),
        ("*", "localhost"),
        (",,[::1]", "[::1]"),
    ],
)
def test_the_probe_host_is_one_the_host_check_admits(allowed: str, host: str) -> None:
    assert probe_host(allowed) == host
    hosts = [h.strip().lower() for h in allowed.split(",") if h.strip()]
    middleware = AllowedHostsMiddleware(_no_app, hosts or ["localhost"])
    assert middleware.allows(host_of(host))


async def _no_app(scope: object, receive: object, send: object) -> None:
    """The ASGI app behind the middleware; never called here."""
