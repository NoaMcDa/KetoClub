"""The ``VenueRef`` a restaurant website is addressed by (D19; #334).

The Python twin of ``VenueRefResolver.normaliseWebsiteUrl``
(``lib/services/venue/venue_ref_resolver.dart``): ``website/<normalised
url>``, so the menu ``POST /v1/website-menu`` returns and the row it writes
to ``stored_menus`` are keyed exactly as the app keys the same paste.

Normalising lower-cases the scheme and host (``DartUri.parse`` does), drops
the fragment, a default port and one trailing ``/``, and keeps the path and
query as given. A URL that is not ``http``/``https``, has user info, or whose
host has no inner dot or is not public by name (``*.local``,
``*.localhost``, a private IPv4 literal), or whose port is not 80 or 443
(#283), has no ref. The route still checks
every address the host resolves to before it fetches anything.

A host with letters outside ASCII (``קפה.co.il``), which ``DartUri``
percent-encodes, is stored in its ASCII form (``xn--8db5ai.co.il``): the
twin of ``asciiHost`` in ``lib/utils/idna_host.dart`` (R5 T8).
"""

import ipaddress
import re
from typing import Final
from urllib.parse import unquote

from app.keto.dart_text import dart_lower
from app.keto.models import VenueRef
from app.website.html import DartUri, UriFormatError

_NUMERIC_LABEL: Final = re.compile(r"(?:[0-9]+|0x[0-9a-f]*)")
_OCTET: Final = re.compile(r"0|[1-9][0-9]{0,2}")
_ASCII_HOST_CHAR: Final = re.compile(r"[a-z0-9._-]")


def normalise_website_url(raw: str) -> str | None:
    """``raw`` in the form a website ref stores it, or ``None`` when it is
    not a public ``http``/``https`` web address."""
    try:
        uri = DartUri.parse(raw.strip())
    except UriFormatError:
        return None
    scheme = uri.scheme.lower()
    if scheme not in ("http", "https") or uri.user_info:
        return None
    host = _ascii_host((uri.host or "").lower())
    if host is None:
        return None
    if "." not in host or host.startswith(".") or host.endswith("."):
        return None
    if not _is_public_name(host):
        return None
    if uri.port is not None and uri.port not in (80, 443):
        return None
    path = uri.path[:-1] if uri.path.endswith("/") else uri.path
    return DartUri(
        scheme=scheme, host=host, port=uri.port, path=path, query=uri.query
    ).to_string()


def website_ref(raw: str) -> VenueRef | None:
    """``website/<normalised raw>``, or ``None`` (see
    :func:`normalise_website_url`)."""
    normalised = normalise_website_url(raw)
    if normalised is None:
        return None
    return VenueRef(source="website", platform_id=normalised)


def _ascii_host(host: str) -> str | None:
    """Dart ``asciiHost``: ``host`` with each label holding a non-ASCII
    letter as ``xn--`` and its Punycode (RFC 3492), lower-cased first.

    A host with no ``%`` is returned as it is; ``None`` when its escapes are
    not UTF-8 or decode to an ASCII character a host cannot hold.
    """
    if "%" not in host:
        return host
    try:
        decoded = dart_lower(unquote(host, errors="strict"))
    except UnicodeDecodeError:
        return None
    labels: list[str] = []
    for label in decoded.split("."):
        if any(
            ord(char) < 0x80 and not _ASCII_HOST_CHAR.fullmatch(char)
            for char in label
        ):
            return None
        if label.isascii():
            labels.append(label)
        else:
            labels.append("xn--" + label.encode("punycode").decode("ascii"))
    return ".".join(labels)


def _is_public_name(host: str) -> bool:
    """Dart ``isPublicHost`` for a host with a dot: no ``.local`` or
    ``.localhost`` name, and an IPv4 literal only when it is public."""
    if host.endswith(".localhost") or host.endswith(".local"):
        return False
    last = host.rsplit(".", 1)[-1]
    if not _NUMERIC_LABEL.fullmatch(last):
        return True
    parts = host.split(".")
    if len(parts) != 4 or not all(_OCTET.fullmatch(part) for part in parts):
        return False
    if any(int(part) > 255 for part in parts):
        return False
    address = ipaddress.ip_address(host)
    return address.is_global and not address.is_multicast
