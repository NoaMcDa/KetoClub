"""The delivery and reservation platforms the website reader leaves alone
(D39, #603).

Wolt's, 10bis's,
Tabit's and Ontopo's terms forbid copying their content, so while it looks
for a restaurant's menu the reader never requests a page on one of their
hosts: a link there is skipped as if the page did not have it. The hosts are
``website.platformHosts`` in ``app/keto/vocabulary.json``. Pure: no I/O and
nothing raises.
"""

from typing import Final

from app.keto.dart_text import dart_lower
from app.keto.vocabulary import vocabulary
from app.website.html import DartUri


def is_platform_link(uri: DartUri) -> bool:
    """Whether ``uri`` points at a platform host or a subdomain of one.

    Lower-cased and with one trailing dot dropped (``WOLT.com.`` is
    ``wolt.com``); a lookalike such as ``wolt.com.example`` or
    ``notwolt.com`` is not a platform.
    """
    return _on_any(uri.host_text, vocabulary().website.platform_hosts)


NEVER_FETCHED_HOSTS: Final = ("wolt.com", "wolt.app.link", "10bis.co.il")
"""Wolt's and 10bis's own hosts, which this server never asks for anything,
whatever led there: an address a caller sent, or a site's redirect (D39,
D61). Tabit's and Ontopo's are only skipped as links."""


def is_never_fetched(host: str) -> bool:
    """Whether ``host`` is one of :data:`NEVER_FETCHED_HOSTS` or a subdomain
    of one."""
    return _on_any(host, NEVER_FETCHED_HOSTS)


def _on_any(host: str, platforms: tuple[str, ...]) -> bool:
    host = dart_lower(host)
    if host.endswith("."):
        host = host[:-1]
    return any(
        host == platform or host.endswith(f".{platform}") for platform in platforms
    )
