"""Firebase App Check on the backend's writes (D52, control 3).

The phone app sends a short-lived App Check token in ``X-Firebase-AppCheck``
on the requests that write: ``POST /v1/menus``, ``POST /v1/confirmations``
(#656) and ``PUT /v1/me``. A token
says the request came from KetoClub's own app on a device that passed Play
Integrity (Android), App Attest or DeviceCheck (iOS), or reCAPTCHA (web).
It is not a user's identity and it is not a secret: a rooted phone can
still mint one, so App Check raises the cost of scripting the writes and
nothing more.

``APP_CHECK_MODE`` picks what :func:`check_app_check`, the dependency those
routes take, does:

* ``off`` (the default): nothing. The header is not even read, and
  firebase-admin is never imported for it.
* ``monitor``: every write is checked and counted in ``Metrics``
  (``app_check`` in ``GET /v1/admin/metrics``: ``valid``, ``invalid``,
  ``missing``, ``unavailable``), and nothing is refused.
* ``enforce-writes``: as ``monitor``, and a write without a valid token is
  401 ``appCheckRequired`` (never ``unauthorized``, which tells the app the
  person is signed out); 503 ``appCheckUnavailable`` when Google's keys
  could not be fetched.

Reads, scans and classification take no part: an App Check token there is
neither asked for nor read. ``DELETE /v1/me`` is not checked either:
deleting one's own account is never refused for want of App Check, and it
already needs that account's own ID token.

A non-``off`` mode needs ``FIREBASE_PROJECT_ID`` (``Settings`` refuses to
start without one): the token's audience is the project.

**Never logged.** No log line carries the token, a part of it or its
claims; the only line this module writes names the error's type when
Google's keys cannot be fetched. :class:`InvalidAppCheckToken` and
:class:`AppCheckUnavailable` carry nothing.
"""

import logging
import threading
from typing import Annotated, Any, Final, Literal, Protocol, get_args

from fastapi import Header, Request
from starlette.concurrency import run_in_threadpool

from app.errors import BackendError
from app.services.metrics import AppCheckStatus as AppCheckStatus

# AppCheckStatus is re-exported: the statuses are defined beside the
# counters that count them, which import no web code.

logger = logging.getLogger("ketoclub.app_check")

AppCheckMode = Literal["off", "monitor", "enforce-writes"]
"""``Settings.APP_CHECK_MODE``."""

APP_CHECK_MODES: Final[tuple[AppCheckMode, ...]] = get_args(AppCheckMode)
"""Every :data:`AppCheckMode`."""

APP_CHECK_HEADER: Final = "X-Firebase-AppCheck"
"""The header the app sends the token in (Firebase's own name for it)."""

MAX_TOKEN_LENGTH: Final = 4096
"""An App Check token is about 1 KB; anything past this is refused unread."""

FIREBASE_APP_NAME: Final = "ketoclub-app-check"
"""firebase-admin's app name for App Check, apart from the accounts' app
(``app.accounts.identity``) and the default one, so each initialises its
own on first use."""


class InvalidAppCheckToken(Exception):
    """The token is malformed, expired, signed by another key, or for
    another project. Carries no part of the token."""


class AppCheckUnavailable(Exception):
    """Google's App Check keys could not be fetched, or this server could
    not start firebase-admin for the project."""


class AppCheckVerifier(Protocol):
    """Verifies App Check tokens. Blocks (it may fetch Google's keys), so
    :func:`check_app_check` calls it in a worker thread."""

    def verify(self, token: str) -> None:
        """Returns when ``token`` is valid for the project; else raises
        :class:`InvalidAppCheckToken` or :class:`AppCheckUnavailable`."""
        ...


class FirebaseAppCheckVerifier:
    """:class:`AppCheckVerifier` over firebase-admin's ``app_check``.

    The SDK is imported and its named app initialised on the first
    :meth:`verify`, never at import or construction. The SDK fetches
    Google's public keys and keeps them six hours.
    """

    def __init__(self, project_id: str) -> None:
        self._project_id = project_id
        self._app: Any = None
        self._lock = threading.Lock()

    def _firebase_app(self) -> Any:
        """firebase-admin's app for App Check, initialised on first use."""
        with self._lock:
            if self._app is None:
                import firebase_admin

                try:
                    self._app = firebase_admin.get_app(FIREBASE_APP_NAME)
                except ValueError:
                    self._app = firebase_admin.initialize_app(
                        options={"projectId": self._project_id},
                        name=FIREBASE_APP_NAME,
                    )
            return self._app

    def verify(self, token: str) -> None:
        from firebase_admin import app_check
        from jwt import PyJWKClientConnectionError, PyJWKClientError

        try:
            app = self._firebase_app()
        except Exception as error:  # noqa: BLE001 - e.g. a bad project id
            logger.warning("app check: not started type=%s", type(error).__name__)
            raise AppCheckUnavailable from None
        try:
            claims = app_check.verify_token(token, app=app)
        except PyJWKClientConnectionError:
            logger.warning("app check: Google's keys unavailable")
            raise AppCheckUnavailable from None
        except (PyJWKClientError, ValueError):
            # PyJWKClientError past a connection error: no key matches the
            # token's ``kid``, so the token is not Firebase's.
            raise InvalidAppCheckToken from None
        except Exception as error:  # noqa: BLE001 - e.g. no credentials
            logger.warning("app check: unavailable type=%s", type(error).__name__)
            raise AppCheckUnavailable from None
        if not isinstance(claims, dict) or not claims.get("sub"):
            raise InvalidAppCheckToken


def app_check_verifier_for(
    mode: AppCheckMode, project_id: str
) -> AppCheckVerifier | None:
    """The verifier for ``project_id``, or ``None`` when ``mode`` is
    ``off`` or the project is blank. Imports nothing."""
    project = project_id.strip()
    if mode == "off" or not project:
        return None
    return FirebaseAppCheckVerifier(project)


def well_formed(token: str | None) -> bool:
    """Whether ``token`` is worth asking Firebase about: present, at most
    :data:`MAX_TOKEN_LENGTH` characters, and with no whitespace."""
    if not token or len(token) > MAX_TOKEN_LENGTH:
        return False
    return not any(character.isspace() for character in token)


async def app_check_status(
    verifier: AppCheckVerifier, token: str | None
) -> AppCheckStatus:
    """What ``token`` (the header's value, or ``None``) is."""
    if token is None or not token.strip():
        return "missing"
    if not well_formed(token):
        return "invalid"
    try:
        await run_in_threadpool(verifier.verify, token)
    except InvalidAppCheckToken:
        return "invalid"
    except AppCheckUnavailable:
        return "unavailable"
    return "valid"


async def check_app_check(
    request: Request,
    x_firebase_appcheck: Annotated[str | None, Header()] = None,
) -> None:
    """The dependency a write route takes: counts and, under
    ``enforce-writes``, refuses, as the module docstring says. Under
    ``off`` it returns at once."""
    mode: AppCheckMode = request.app.state.settings.APP_CHECK_MODE
    verifier: AppCheckVerifier | None = request.app.state.app_check
    if mode == "off" or verifier is None:
        return
    status = await app_check_status(verifier, x_firebase_appcheck)
    request.app.state.metrics.count_app_check(status)
    if mode != "enforce-writes" or status == "valid":
        return
    if status == "unavailable":
        raise BackendError(503, "appCheckUnavailable")
    raise BackendError(401, "appCheckRequired")
