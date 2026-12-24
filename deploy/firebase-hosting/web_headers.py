"""Writes the web build's ``firebase.json`` for Firebase Hosting (#707, D65).

    python3 deploy/firebase-hosting/web_headers.py --out build/firebase.json

``build.sh`` runs it after ``flutter build web``, and ``firebase deploy
--config build/firebase.json`` reads it: which folder to upload, that an
unknown path is the app's own (path URLs), and the headers sent with every
file. The Content-Security-Policy allows exactly what this build needs, so
the file is written per build, never committed, from the same ``KETOCLUB_*`` values ``build.sh``
passes to Flutter as ``--dart-define``s:

``KETOCLUB_BACKEND_URL``
    The backend. Its origin is the one ``connect-src`` names for it.
``KETOCLUB_MAP_TILE_URL``
    The map's tiles; OpenStreetMap's own when empty, as in the app
    (``lib/utils/map_tiles.dart``). Tiles are fetched, so ``connect-src``.
``KETOCLUB_MAP_TILE_ALT_URLS``
    More tile servers the backend may switch the map to without a new
    build (``GET /v1/map/config``, D63), separated by spaces or commas:
    each one's origin is allowed too. A server the policy does not name
    draws no tiles in a browser, so name one here, and redeploy the web
    build's headers, before setting it as the backend's
    ``MAP_TILE_URL_TEMPLATE``.
``KETOCLUB_CONTACT_URL``
    Where the contact form writes (D102): the documents of a database in the
    web app's own project. The policy names that one project's path, not all
    of Google's address. Empty: no form.
``KETOCLUB_FIREBASE_API_KEY``, ``_APP_ID``, ``_SENDER_ID``, ``_PROJECT_ID``
    All four set: the build can sign contributors in (D50), so the policy
    allows the Firebase JS SDK, Google's sign-in scripts and Firebase Auth's
    endpoints and frame (``KETOCLUB_FIREBASE_AUTH_DOMAIN``, or
    ``<project>.firebaseapp.com``), and the inline scripts FlutterFire
    writes to load the SDK, by hash (read from the locked
    ``firebase_core_web`` in ``.dart_tool/package_config.json``).
``KETOCLUB_FIREBASE_APP_CHECK_SITE_KEY``
    With Firebase: App Check on the web (D52), so reCAPTCHA v3's scripts and
    frames and App Check's token exchange.
``KETOCLUB_CANVASKIT_CDN=true``
    ``build.sh`` left CanvasKit to ``www.gstatic.com``. The policy then allows
    the one folder there that holds this build's CanvasKit, whose name is read
    from the build's ``flutter_bootstrap.js``.
``KETOCLUB_CSP_REPORT_ONLY=true``
    Sends the policy as ``Content-Security-Policy-Report-Only``: the browser
    reports what it would block and blocks nothing. For checking a build
    whose policy has not been seen working yet.

Always allowed: the page's own files; CanvasKit's WebAssembly, served from
the page's origin (``build.sh`` builds with ``--no-web-resources-cdn``, unless
``KETOCLUB_CANVASKIT_CDN`` is on), so
``'wasm-unsafe-eval'``; Photon (``photon.komoot.io``, the street and place
search, D28); Flutter's fallback fonts from ``fonts.gstatic.com`` (emoji and
any script no bundled font covers); ``blob:`` for a picked photo's bytes;
inline styles, which Flutter's engine writes at start and which differ per
browser, so no hash can name them. No inline script is allowed unless
Firebase is on, and then only FlutterFire's, by hash.

Never allowed: Google's Identity Services script
(``accounts.google.com/gsi/client``). The ``google_sign_in`` web plugin
loads it at every start, but the web build signs in with Firebase's popup
and never uses it, so a browser reports it blocked once per page load
(docs/DEPLOY_WEB.md, "What the policy allows").

Standard library only.
"""

from __future__ import annotations

import argparse
import base64
import hashlib
import json
import os
import re
import sys
from collections.abc import Mapping
from pathlib import Path
from urllib.parse import unquote, urlsplit

OSM_TILES = "https://tile.openstreetmap.org/{z}/{x}/{y}.png"
"""``defaultMapTileUrl`` in ``lib/utils/map_tiles.dart``."""

PHOTON = "https://photon.komoot.io"
FALLBACK_FONTS = "https://fonts.gstatic.com"
CANVASKIT_CDN = "https://www.gstatic.com/flutter-canvaskit"
LOOPBACK = frozenset({"localhost", "127.0.0.1", "[::1]"})

FIREBASE_REQUIRED = (
    "KETOCLUB_FIREBASE_API_KEY",
    "KETOCLUB_FIREBASE_APP_ID",
    "KETOCLUB_FIREBASE_SENDER_ID",
    "KETOCLUB_FIREBASE_PROJECT_ID",
)
"""The four values without which the app offers no sign-in
(``FirebaseConfig.fromDefines``)."""

FIREBASE_SCRIPTS = (
    # The Firebase JS SDK, which FlutterFire imports from Google's CDN.
    "https://www.gstatic.com/firebasejs/",
    # Firebase Auth's popup and redirect helper (gapi).
    "https://apis.google.com",
)
FIREBASE_CONNECT = (
    "https://identitytoolkit.googleapis.com",
    "https://securetoken.googleapis.com",
)
RECAPTCHA_SCRIPTS = (
    "https://www.google.com/recaptcha/",
    "https://www.gstatic.com/recaptcha/",
)
RECAPTCHA_FRAMES = (
    "https://www.google.com/recaptcha/",
    "https://recaptcha.google.com/recaptcha/",
)
APP_CHECK_CONNECT = (
    # App Check's token exchange.
    "https://content-firebaseappcheck.googleapis.com",
    # reCAPTCHA v3's own calls from the page (api2/clr, seen 2026-12-16).
    "https://www.google.com/recaptcha/",
)

FLUTTERFIRE_SERVICES = {
    # web package: (the SDK file's suffix, FlutterFire's window variable)
    "firebase_core_web": ("app", "firebase_core"),
    "firebase_auth_web": ("auth", "firebase_auth"),
    "firebase_app_check_web": ("app-check", "firebase_app_check"),
}
"""The FlutterFire web plugins this app depends on, and what each one's
loader script names (``FirebaseCoreWeb._services`` and each plugin's
``registerService``). A plugin missing from the build is skipped."""

OTHER_HEADERS = (
    ("Strict-Transport-Security", "max-age=31536000"),
    ("X-Content-Type-Options", "nosniff"),
    ("X-Frame-Options", "DENY"),
    # Not no-referrer: OpenStreetMap's tile policy asks a web page's tile
    # requests to carry a Referer. Another origin is sent the origin only.
    ("Referrer-Policy", "strict-origin-when-cross-origin"),
    # The map's "my location" asks the browser for a position (geolocator's
    # web part), from the page itself and never from a frame. The web build
    # has no camera of its own: a browser picks files, and QR scanning is
    # phones only.
    (
        "Permissions-Policy",
        "camera=(), geolocation=(self), microphone=(), payment=(), usb=()",
    ),
    # Firebase's sign-in popup must still talk back to the page.
    ("Cross-Origin-Opener-Policy", "same-origin-allow-popups"),
)


class ConfigError(ValueError):
    """A build setting the policy cannot be written for."""


def _value(env: Mapping[str, str], name: str) -> str:
    return env.get(name, "").strip()


def origin(url: str, *, what: str) -> str:
    """``scheme://host[:port]`` of ``url``, for a policy source.

    https only, except a loopback host for a local check. A host whose
    first label is a ``{placeholder}`` (a tile server's ``{s}``) becomes a
    ``*.`` wildcard. Raises :class:`ConfigError` naming ``what``."""
    try:
        parts = urlsplit(url.strip())
        port = parts.port
    except ValueError as error:
        raise ConfigError(f"{what} is not a URL: {url!r}") from error
    host = unquote(parts.hostname or "")
    if parts.username is not None or parts.password is not None:
        raise ConfigError(f"{what} must not carry a user name or password")
    if parts.scheme not in ("https", "http") or not host:
        raise ConfigError(f"{what} must be an https URL: {url!r}")
    bracketed = f"[{host}]" if ":" in host else host
    if parts.scheme == "http" and bracketed not in LOOPBACK:
        raise ConfigError(f"{what} must be https (http only for localhost): {url!r}")
    labels = bracketed.split(".")
    if re.fullmatch(r"\{[a-z]+\}", labels[0]) and len(labels) > 2:
        labels[0] = "*"
        bracketed = ".".join(labels)
    if not re.fullmatch(r"(\*\.)?[A-Za-z0-9.-]+|\[[0-9a-fA-F:.]+\]", bracketed):
        raise ConfigError(f"{what} has a host a policy cannot name: {url!r}")
    return f"{parts.scheme}://{bracketed}" + (f":{port}" if port else "")


def contact_source(url: str) -> str:
    """The part of ``url`` the contact form needs: one project's databases.

    A policy matches a path that ends in ``/`` as a prefix, so every other
    project at the same address stays blocked."""
    what = "KETOCLUB_CONTACT_URL"
    match = re.fullmatch(
        r"(/v1/projects/[a-z0-9-]+/)databases/[a-z0-9()-]+/documents",
        urlsplit(url).path,
    )
    if not match:
        raise ConfigError(f"{what} is not the address of a database's documents")
    return origin(url, what=what) + match.group(1)


def firebase_on(env: Mapping[str, str]) -> bool:
    """Whether this build can sign in (all four Firebase values set)."""
    return all(_value(env, name) for name in FIREBASE_REQUIRED)


def _dart_multiline(literal: str) -> str:
    """A ``'''`` string's value: Dart drops a first line that holds only
    whitespace, with its line break."""
    match = re.match(r"[ \t]*\r?\n", literal)
    return literal[match.end() :] if match else literal


def _csp_hash(text: str) -> str:
    digest = hashlib.sha256(text.encode("utf-8")).digest()
    return "'sha256-" + base64.b64encode(digest).decode("ascii") + "'"


def flutterfire_hashes(package_config: Path) -> list[str]:
    """The hashes of the inline scripts FlutterFire's web plugins write to
    import the Firebase JS SDK, for this build's locked versions.

    ``firebase_core_web`` writes one ``<script>`` per service, holding
    ``window.ff_trigger_<service> = async (callback) => ...import("<SDK
    URL>")``, in one of two spellings (with Trusted Types, as in Chromium,
    or without). Both are hashed for each service. Raises
    :class:`ConfigError` when the package or its loader cannot be read,
    so a FlutterFire upgrade that changes it stops the build rather than
    shipping a policy that blocks sign-in."""
    try:
        config = json.loads(package_config.read_text(encoding="utf-8"))
    except (OSError, ValueError) as error:
        raise ConfigError(
            f"cannot read {package_config}: run flutter pub get first"
        ) from error
    roots: dict[str, Path] = {}
    for package in config.get("packages", []):
        name = package.get("name")
        if name in FLUTTERFIRE_SERVICES:
            root = package.get("rootUri", "")
            if root.startswith("file://"):
                path = unquote(urlsplit(root).path)
                # file:///C:/... on Windows
                if re.match(r"/[A-Za-z]:/", path):
                    path = path[1:]
                roots[name] = Path(path)
            else:
                roots[name] = (package_config.parent / root).resolve()
    core = roots.get("firebase_core_web")
    if core is None:
        raise ConfigError("firebase_core_web is not in the build's packages")
    try:
        source = (core / "lib/src/firebase_core_web.dart").read_text(encoding="utf-8")
        version_source = (core / "lib/src/firebase_sdk_version.dart").read_text(
            encoding="utf-8"
        )
    except OSError as error:
        raise ConfigError(f"cannot read firebase_core_web at {core}") from error
    version = re.search(
        r"supportedFirebaseJsSdkVersion\s*=\s*'([^']+)'", version_source
    )
    trusted = re.search(r"createScript\(\s*'''(.*?)'''", source, re.DOTALL)
    plain = re.search(r"script\.text\s*=\s*'''(.*?)'''", source, re.DOTALL)
    if not (version and trusted and plain):
        raise ConfigError(
            "firebase_core_web no longer loads the Firebase SDK the way this "
            "script expects; read its injectSrcScript and update web_headers.py"
        )
    templates = [_dart_multiline(trusted.group(1)), _dart_multiline(plain.group(1))]
    for template in templates:
        if "$windowVar" not in template or "$stringUrl" not in template:
            raise ConfigError("firebase_core_web's loader script changed shape")
    hashes: list[str] = []
    for package, (suffix, window_var) in FLUTTERFIRE_SERVICES.items():
        if package not in roots:
            continue
        url = f"https://www.gstatic.com/firebasejs/{version.group(1)}/firebase-{suffix}.js"
        for template in templates:
            text = template.replace("$windowVar", window_var).replace("$stringUrl", url)
            hashes.append(_csp_hash(text))
    return hashes


def canvaskit_on_cdn(env: Mapping[str, str]) -> bool:
    """Whether Google's address serves this build's CanvasKit."""
    return _value(env, "KETOCLUB_CANVASKIT_CDN").lower() == "true"


def canvaskit_source(bootstrap: Path) -> str:
    """The folder on Google's address that this build loads CanvasKit from.

    Raises :class:`ConfigError` when ``bootstrap`` does not say so, rather
    than ship a policy that leaves every visitor on the splash."""
    try:
        text = bootstrap.read_text(encoding="utf-8")
    except OSError as error:
        raise ConfigError(f"cannot read {bootstrap}: build the app first") from error
    revision = re.search(r'"engineRevision":"([0-9a-f]{40})"', text)
    if CANVASKIT_CDN not in text or not revision or '"useLocalCanvasKit":true' in text:
        raise ConfigError(f"{bootstrap} does not load CanvasKit from {CANVASKIT_CDN}")
    return f"{CANVASKIT_CDN}/{revision.group(1)}/"


def policy(
    env: Mapping[str, str], script_hashes: list[str], canvaskit: str = ""
) -> str:
    """The Content-Security-Policy for a build with these settings.

    ``canvaskit`` is :func:`canvaskit_source`'s answer, or empty when the page
    serves its own."""
    backend = _value(env, "KETOCLUB_BACKEND_URL")
    if not backend:
        raise ConfigError(
            "KETOCLUB_BACKEND_URL is empty: a web build with no backend has "
            "no analysis and no scans"
        )
    tiles = _value(env, "KETOCLUB_MAP_TILE_URL") or OSM_TILES
    alternatives = [
        origin(url, what="KETOCLUB_MAP_TILE_ALT_URLS")
        for url in re.split(r"[\s,]+", _value(env, "KETOCLUB_MAP_TILE_ALT_URLS"))
        if url
    ]
    contact = _value(env, "KETOCLUB_CONTACT_URL")
    script = ["'self'", "'wasm-unsafe-eval'"]
    connect = [
        "'self'",
        origin(backend, what="KETOCLUB_BACKEND_URL"),
        origin(tiles, what="KETOCLUB_MAP_TILE_URL"),
        *alternatives,
        *([contact_source(contact)] if contact else []),
        PHOTON,
        FALLBACK_FONTS,
        "blob:",
    ]
    if canvaskit:
        # Its script is imported and its WebAssembly fetched.
        script.append(canvaskit)
        connect.append(canvaskit)
    frames: list[str] = []
    if firebase_on(env):
        project = _value(env, "KETOCLUB_FIREBASE_PROJECT_ID")
        auth_domain = (
            _value(env, "KETOCLUB_FIREBASE_AUTH_DOMAIN") or f"{project}.firebaseapp.com"
        )
        script += [*FIREBASE_SCRIPTS, *script_hashes]
        connect += FIREBASE_CONNECT
        frames.append(
            origin(f"https://{auth_domain}", what="KETOCLUB_FIREBASE_AUTH_DOMAIN")
        )
        if _value(env, "KETOCLUB_FIREBASE_APP_CHECK_SITE_KEY"):
            script += RECAPTCHA_SCRIPTS
            frames += RECAPTCHA_FRAMES
            connect += APP_CHECK_CONNECT
    directives = [
        ("default-src", ["'self'"]),
        ("script-src", script),
        ("style-src", ["'self'", "'unsafe-inline'"]),
        ("img-src", ["'self'", "data:", "blob:"]),
        ("font-src", ["'self'"]),
        ("connect-src", _unique(connect)),
        ("worker-src", ["'self'"]),
        ("manifest-src", ["'self'"]),
        ("frame-src", frames or ["'none'"]),
        ("object-src", ["'none'"]),
        ("base-uri", ["'self'"]),
        ("form-action", ["'none'"]),
        ("frame-ancestors", ["'none'"]),
    ]
    return "; ".join(f"{name} {' '.join(sources)}" for name, sources in directives)


def _unique(sources: list[str]) -> list[str]:
    seen: list[str] = []
    for source in sources:
        if source not in seen:
            seen.append(source)
    return seen


CACHE_CONTROL = "public, max-age=0, must-revalidate"
"""Every file is asked for again and answered 304 when it has not changed.
Flutter's files keep their names between builds, so a longer life would mix
two builds in one page; Firebase Hosting's own default is one hour."""


def headers(
    env: Mapping[str, str], script_hashes: list[str], canvaskit: str = ""
) -> dict[str, str]:
    """Every header sent with every file of the build."""
    csp_name = (
        "Content-Security-Policy-Report-Only"
        if _value(env, "KETOCLUB_CSP_REPORT_ONLY").lower() == "true"
        else "Content-Security-Policy"
    )
    return {
        csp_name: policy(env, script_hashes, canvaskit),
        **dict(OTHER_HEADERS),
        "Cache-Control": CACHE_CONTROL,
    }


def config_file(
    env: Mapping[str, str], script_hashes: list[str], canvaskit: str = ""
) -> str:
    """The whole ``firebase.json``, for a file beside the ``web`` folder."""
    sent = headers(env, script_hashes, canvaskit)
    config = {
        "hosting": {
            "public": "web",
            "ignore": ["**/.*", "firebase.json"],
            # A file that exists is served; any other path is the app's.
            "rewrites": [{"source": "**", "destination": "/index.html"}],
            "headers": [
                {
                    "source": "**",
                    "headers": [{"key": k, "value": v} for k, v in sent.items()],
                }
            ],
        }
    }
    return json.dumps(config, indent=2) + "\n"


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--out", type=Path, help="write here instead of printing")
    parser.add_argument(
        "--package-config",
        type=Path,
        default=Path(".dart_tool/package_config.json"),
        help="the build's package_config.json (for FlutterFire's hashes)",
    )
    parser.add_argument(
        "--bootstrap",
        type=Path,
        default=Path("build/web/flutter_bootstrap.js"),
        help="the build's flutter_bootstrap.js (for KETOCLUB_CANVASKIT_CDN)",
    )
    args = parser.parse_args(argv)
    env = dict(os.environ)
    try:
        hashes = flutterfire_hashes(args.package_config) if firebase_on(env) else []
        canvaskit = canvaskit_source(args.bootstrap) if canvaskit_on_cdn(env) else ""
        text = config_file(env, hashes, canvaskit)
    except ConfigError as error:
        print(f"web_headers.py: {error}", file=sys.stderr)
        return 1
    if args.out is None:
        sys.stdout.write(text)
    else:
        with open(args.out, "w", encoding="utf-8", newline="\n") as out:
            out.write(text)
        print(f"wrote {args.out}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
