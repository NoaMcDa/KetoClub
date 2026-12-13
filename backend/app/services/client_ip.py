"""Which client a request came from, for the per-address limits (D52).

The per-address rate limit (``app.services.ip_rate_limit``) and the admin
guard (``app.services.admin_guard``) key on the sender's network address.
Behind Cloud Run the socket peer is Google's front end, so the address is
read from ``X-Forwarded-For``:

* A client may send its own ``X-Forwarded-For``; each proxy in front of
  this server **appends** the address it received the request from. Only
  the entries the trusted proxies appended can be believed, and those are
  at the right-hand end.
* ``FORWARDED_FOR_CLIENT_POSITION`` says which entry, counted from the
  right, is the client's. ``1`` (the default): the last entry, which is
  what Cloud Run's front end appends on a ``*.run.app`` URL. ``2``: the
  second from the right, for an external Application Load Balancer in
  front of Cloud Run, which appends ``<client>, <load balancer>``. ``0``:
  ``X-Forwarded-For`` is never read, for a server with no proxy in front
  (a client could otherwise write any address it likes there).
* With no ``X-Forwarded-For``, or fewer entries than the position, or an
  entry that is not an address, the socket peer is used.

**Unverified on a real Cloud Run service**: that its front end appends
the client's address as the last entry is what Google's forum answers and
tests by others report, not a documented contract (the container runtime
contract does not mention the header). Check it on the first deployment:
send a request with ``X-Forwarded-For: 192.0.2.1`` and confirm the server
keys on your own address, not on ``192.0.2.1``.

The address is never logged or stored. :func:`client_key` turns it into
a keyed digest with a random key made when the process starts, so even
the limiters' memory holds no address, only a digest no one outside this
process can link back; an IPv6 address is keyed by its /64 network, which
one subscriber holds whole and can rotate addresses inside.
"""

import hashlib
import ipaddress
import secrets
from typing import Final

from starlette.datastructures import Headers
from starlette.types import Scope

_PROCESS_KEY: Final = secrets.token_bytes(32)
"""The digest key: random per process, never written anywhere."""

UNKNOWN_CLIENT: Final = "unknown"
"""What :func:`client_address` answers when the request names no peer."""

_IPV6_NETWORK_BITS: Final = 64


def _address(value: str) -> str | None:
    """``value`` as a canonical address, or ``None`` when it is not one."""
    try:
        return str(ipaddress.ip_address(value.strip()))
    except ValueError:
        return None


def forwarded_for_entries(headers: Headers) -> list[str]:
    """Every ``X-Forwarded-For`` entry, left to right, over every copy of
    the header in the order received (RFC 9110 §5.3)."""
    return [
        entry.strip()
        for value in headers.getlist("x-forwarded-for")
        for entry in value.split(",")
        if entry.strip()
    ]


def client_address(scope: Scope, position: int) -> str:
    """The request's client address; see the module docstring."""
    if position > 0:
        entries = forwarded_for_entries(Headers(scope=scope))
        if len(entries) >= position:
            chosen = _address(entries[-position])
            if chosen is not None:
                return chosen
    client = scope.get("client")
    if client:
        host = str(client[0])
        return _address(host) or host
    return UNKNOWN_CLIENT


def client_key(address: str) -> str:
    """A digest of ``address`` under this process's random key; an IPv6
    address by its /64 network. Never the address itself."""
    parsed: ipaddress.IPv4Address | ipaddress.IPv6Address | None
    try:
        parsed = ipaddress.ip_address(address)
    except ValueError:
        parsed = None
    if isinstance(parsed, ipaddress.IPv6Address) and parsed.ipv4_mapped is None:
        network = ipaddress.IPv6Network((parsed, _IPV6_NETWORK_BITS), strict=False)
        address = str(network)
    elif isinstance(parsed, ipaddress.IPv6Address) and parsed.ipv4_mapped:
        address = str(parsed.ipv4_mapped)
    return hashlib.blake2b(
        address.encode("utf-8"), key=_PROCESS_KEY, digest_size=16
    ).hexdigest()


def request_client_key(scope: Scope, position: int) -> str:
    """:func:`client_key` of :func:`client_address`."""
    return client_key(client_address(scope, position))
