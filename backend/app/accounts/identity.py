"""Who signed in: Firebase ID tokens and Firebase Auth users (D50).

:class:`IdentityProvider` is the seam the account routes use; tests pass a
fake and never reach Google. :class:`FirebaseIdentityProvider` is the real
one: it imports firebase-admin and initialises its own named app on the
first call, never at import or construction, so a server with no
``FIREBASE_PROJECT_ID`` never loads the SDK at all.

Verifying a token uses only the project id: firebase-admin checks the
signature against Google's public certificates (fetched and cached by the
SDK), the audience, the issuer and the expiry. The SDK still refuses to start
without credentials of its own, so a server with none answers
:class:`IdentityUnavailable`. That local check cannot see
a session revoked since the token was minted (a password change, "sign
out everywhere", an account disabled or deleted in the console), so a
write and an account deletion also ask Firebase (``check_revoked``, D52):
a revoked token, a disabled user or a user that no longer exists is
:class:`InvalidToken`. That asks Google's user API, so it needs the same
credentials as deleting a user, and costs one call. Deleting a user also needs
credentials allowed to manage the project's users, which the SDK reads from
Application Default Credentials (Cloud Run's service account).

Nothing here logs a token, a uid or an email; the exceptions carry none of
them either.
"""

import logging
import threading
from typing import Any, Final, Protocol

logger = logging.getLogger("ketoclub.accounts")

FIREBASE_APP_NAME: Final = "ketoclub-accounts"
"""firebase-admin's app name for accounts, apart from the default app, so
another part of the server (Firestore, D47) may initialise its own."""


class InvalidToken(Exception):
    """The ID token is malformed, expired, revoked, for another project, or
    its user is disabled. Carries no part of the token."""


class IdentityUnavailable(Exception):
    """Google could not be asked: the certificates or the user API did not
    answer, or this server has no credentials for it."""


class IdentityProvider(Protocol):
    """Verifies ID tokens and deletes users. Both methods block (they may
    reach Google), so routes call them in a worker thread."""

    def verify(self, id_token: str, *, check_revoked: bool = False) -> str:
        """The Firebase uid the token names, or :class:`InvalidToken`, or
        :class:`IdentityUnavailable`. With ``check_revoked`` Firebase is
        also asked whether the token was revoked or its user disabled or
        deleted (D52); either is :class:`InvalidToken`."""
        ...

    def delete_user(self, uid: str) -> None:
        """Deletes the Firebase Auth user ``uid``; a user already gone is
        not an error. :class:`IdentityUnavailable` when Google refused or
        did not answer."""
        ...


class FirebaseIdentityProvider:
    """:class:`IdentityProvider` over firebase-admin, for ``project_id``."""

    def __init__(self, project_id: str) -> None:
        self._project_id = project_id
        self._app: Any = None
        self._lock = threading.Lock()

    def _firebase_app(self) -> Any:
        """firebase-admin's app for accounts, initialised on first use."""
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

    def verify(self, id_token: str, *, check_revoked: bool = False) -> str:
        from firebase_admin import auth, exceptions
        from google.auth.exceptions import GoogleAuthError

        app = self._firebase_app()
        try:
            claims = auth.verify_id_token(
                id_token, app=app, check_revoked=check_revoked
            )
        except auth.CertificateFetchError:
            logger.warning("account token check: certificates unavailable")
            raise IdentityUnavailable from None
        except (
            # RevokedIdTokenError is an InvalidIdTokenError.
            auth.InvalidIdTokenError,
            auth.UserDisabledError,
            auth.UserNotFoundError,
            ValueError,
        ):
            raise InvalidToken from None
        except exceptions.FirebaseError:
            # Only the revocation check calls the user API.
            logger.warning("account token check: the identity service refused")
            raise IdentityUnavailable from None
        except GoogleAuthError as error:
            # The SDK asks for this server's own credentials before it looks
            # at a token, even for the check that needs none of them.
            logger.warning(
                "account token check: no credentials type=%s", type(error).__name__
            )
            raise IdentityUnavailable from None
        except Exception as error:  # noqa: BLE001 - e.g. no credentials
            if not check_revoked:
                raise
            logger.warning(
                "account token check: identity service unavailable type=%s",
                type(error).__name__,
            )
            raise IdentityUnavailable from None
        uid = claims.get("uid") if isinstance(claims, dict) else None
        if not isinstance(uid, str) or not uid:
            raise InvalidToken
        return uid

    def delete_user(self, uid: str) -> None:
        from firebase_admin import auth, exceptions

        app = self._firebase_app()
        try:
            auth.delete_user(uid, app=app)
        except auth.UserNotFoundError:
            return
        except (exceptions.FirebaseError, ValueError):
            logger.warning("account deletion: the identity service refused")
            raise IdentityUnavailable from None
        except Exception as error:  # noqa: BLE001 - e.g. no credentials
            logger.warning(
                "account deletion: identity service unavailable type=%s",
                type(error).__name__,
            )
            raise IdentityUnavailable from None


def identity_provider_for(project_id: str) -> IdentityProvider | None:
    """The provider for ``project_id``, or ``None`` when it is blank (the
    account routes then answer 503 ``notConfigured``). Imports nothing."""
    project = project_id.strip()
    return FirebaseIdentityProvider(project) if project else None
