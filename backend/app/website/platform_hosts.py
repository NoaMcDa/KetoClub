"""The delivery and reservation platforms the website reader leaves alone
(D39, #603).

The Python twin of ``lib/utils/platform_hosts.dart``. Wolt's, 10bis's,
Tabit's and Ontopo's terms forbid copying their content, so while it looks
for a restaurant's menu the reader never requests a page on one of their
hosts: a link there is skipped as if the page did not have it. The hosts are
the golden vocabulary's ``website.platformHosts``, so both sides skip the
same links. Pure: no I/O and nothing raises.
"""

from app.keto.dart_text import dart_lower
from app.keto.vocabulary import vocabulary
from app.website.html import DartUri


def is_platform_link(uri: DartUri) -> bool:
    """Whether ``uri`` points at a platform host or a subdomain of one.

    Lower-cased and with one trailing dot dropped (``WOLT.com.`` is
    ``wolt.com``); a lookalike such as ``wolt.com.example`` or
    ``notwolt.com`` is not a platform.
    """
    host = dart_lower(uri.host_text)
    if host.endswith("."):
        host = host[:-1]
    return any(
        host == platform or host.endswith(f".{platform}")
        for platform in vocabulary().website.platform_hosts
    )
