"""``FirebaseIdentityProvider`` against a patched firebase-admin (D50).

Nothing here reaches Google: ``verify_id_token`` and ``delete_user`` are
replaced, and the named app is initialised with Application Default
Credentials, which load lazily and are never asked for.
"""

from collections.abc import Iterator
from typing import Any

import firebase_admin
import pytest
from firebase_admin import auth, exceptions
from google.auth.exceptions import DefaultCredentialsError, TransportError

from app.accounts.identity import (
    FIREBASE_APP_NAME,
    FirebaseIdentityProvider,
    IdentityUnavailable,
    InvalidToken,
    identity_provider_for,
)


@pytest.fixture(autouse=True)
def _no_leftover_app() -> Iterator[None]:
    yield
    try:
        firebase_admin.delete_app(firebase_admin.get_app(FIREBASE_APP_NAME))
    except ValueError:
        pass


def _verify_returning(result: Any, seen: list[bool] | None = None) -> Any:
    def verify(
        token: str, app: Any = None, check_revoked: bool = False, **_: Any
    ) -> Any:
        assert app.name == FIREBASE_APP_NAME
        assert app.project_id == "ketoclub-test"
        if seen is not None:
            seen.append(check_revoked)
        if isinstance(result, BaseException):
            raise result
        return result

    return verify


def test_no_project_means_no_provider() -> None:
    assert identity_provider_for("") is None
    assert identity_provider_for("   ") is None
    assert isinstance(identity_provider_for("p"), FirebaseIdentityProvider)


def test_construction_initialises_nothing() -> None:
    FirebaseIdentityProvider("ketoclub-test")

    with pytest.raises(ValueError):
        firebase_admin.get_app(FIREBASE_APP_NAME)


def test_a_valid_token_answers_its_uid(monkeypatch: pytest.MonkeyPatch) -> None:
    monkeypatch.setattr(auth, "verify_id_token", _verify_returning({"uid": "u1"}))
    provider = FirebaseIdentityProvider("ketoclub-test")

    assert provider.verify("token") == "u1"
    # The app is made once and reused.
    assert provider.verify("token") == "u1"


def test_check_revoked_is_passed_to_firebase(
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    seen: list[bool] = []
    monkeypatch.setattr(auth, "verify_id_token", _verify_returning({"uid": "u1"}, seen))
    provider = FirebaseIdentityProvider("ketoclub-test")

    provider.verify("token")
    provider.verify("token", check_revoked=True)

    assert seen == [False, True]


@pytest.mark.parametrize(
    "error",
    [
        auth.RevokedIdTokenError("revoked"),
        auth.UserDisabledError("disabled"),
        auth.UserNotFoundError("gone"),
    ],
)
def test_a_revoked_token_or_a_gone_user_is_invalid(
    monkeypatch: pytest.MonkeyPatch, error: Exception
) -> None:
    monkeypatch.setattr(auth, "verify_id_token", _verify_returning(error))

    with pytest.raises(InvalidToken):
        FirebaseIdentityProvider("ketoclub-test").verify("token", check_revoked=True)


@pytest.mark.parametrize(
    "error", [exceptions.UnavailableError("down"), RuntimeError("no credentials")]
)
def test_a_revocation_check_google_cannot_answer_is_unavailable(
    monkeypatch: pytest.MonkeyPatch,
    error: Exception,
    caplog: pytest.LogCaptureFixture,
) -> None:
    monkeypatch.setattr(auth, "verify_id_token", _verify_returning(error))

    with pytest.raises(IdentityUnavailable):
        FirebaseIdentityProvider("ketoclub-test").verify(
            "secret-id-token", check_revoked=True
        )
    assert caplog.records
    assert all("secret-id-token" not in r.getMessage() for r in caplog.records)


def test_an_unexpected_error_on_a_local_check_is_not_hidden(
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    monkeypatch.setattr(auth, "verify_id_token", _verify_returning(RuntimeError("bug")))

    with pytest.raises(RuntimeError):
        FirebaseIdentityProvider("ketoclub-test").verify("token")


def test_an_existing_named_app_is_reused(monkeypatch: pytest.MonkeyPatch) -> None:
    firebase_admin.initialize_app(
        options={"projectId": "ketoclub-test"}, name=FIREBASE_APP_NAME
    )
    monkeypatch.setattr(auth, "verify_id_token", _verify_returning({"uid": "u1"}))

    assert FirebaseIdentityProvider("ketoclub-test").verify("token") == "u1"


@pytest.mark.parametrize(
    "error",
    [
        auth.InvalidIdTokenError("bad"),
        auth.ExpiredIdTokenError("old", cause=None),
        auth.RevokedIdTokenError("revoked"),
        auth.UserDisabledError("disabled"),
        ValueError("not a string"),
    ],
)
def test_a_refused_token_is_invalid(
    monkeypatch: pytest.MonkeyPatch, error: Exception
) -> None:
    monkeypatch.setattr(auth, "verify_id_token", _verify_returning(error))

    with pytest.raises(InvalidToken):
        FirebaseIdentityProvider("ketoclub-test").verify("token")


@pytest.mark.parametrize("claims", [{}, {"uid": ""}, {"uid": 7}, "nope"])
def test_claims_with_no_uid_are_invalid(
    monkeypatch: pytest.MonkeyPatch, claims: Any
) -> None:
    monkeypatch.setattr(auth, "verify_id_token", _verify_returning(claims))

    with pytest.raises(InvalidToken):
        FirebaseIdentityProvider("ketoclub-test").verify("token")


@pytest.mark.parametrize(
    "error",
    [
        auth.CertificateFetchError("down", cause=None),
        DefaultCredentialsError("none"),
        TransportError("no metadata server"),
    ],
)
def test_unfetchable_certificates_or_credentials_are_unavailable(
    monkeypatch: pytest.MonkeyPatch, error: Exception
) -> None:
    monkeypatch.setattr(auth, "verify_id_token", _verify_returning(error))

    with pytest.raises(IdentityUnavailable):
        FirebaseIdentityProvider("ketoclub-test").verify("token")


def test_delete_user_calls_firebase(monkeypatch: pytest.MonkeyPatch) -> None:
    deleted: list[str] = []

    def delete_user(uid: str, app: Any = None) -> None:
        assert app.name == FIREBASE_APP_NAME
        deleted.append(uid)

    monkeypatch.setattr(auth, "delete_user", delete_user)
    FirebaseIdentityProvider("ketoclub-test").delete_user("u1")

    assert deleted == ["u1"]


@pytest.mark.parametrize(
    ("error", "raised"),
    [
        (auth.UserNotFoundError("gone"), None),
        (exceptions.UnavailableError("down"), IdentityUnavailable),
        (ValueError("bad uid"), IdentityUnavailable),
        (RuntimeError("no credentials"), IdentityUnavailable),
    ],
)
def test_delete_user_failures(
    monkeypatch: pytest.MonkeyPatch,
    error: Exception,
    raised: type[Exception] | None,
) -> None:
    def delete_user(uid: str, app: Any = None) -> None:
        raise error

    monkeypatch.setattr(auth, "delete_user", delete_user)
    provider = FirebaseIdentityProvider("ketoclub-test")
    if raised is None:
        provider.delete_user("u1")
    else:
        with pytest.raises(raised):
            provider.delete_user("u1")
