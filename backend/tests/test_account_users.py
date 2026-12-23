"""The contributors' records (D50): one contract, on every kind of store (D47)."""

from collections.abc import AsyncIterator
from datetime import UTC, datetime, timedelta

import pytest

from app.accounts.users import (
    DocumentUserRepository,
    UserRepository,
    user_path,
    user_repository_for,
)
from app.store.documents import InMemoryDocuments
from tests.store_support import STORE_KINDS, open_store

_NOW = datetime(2026, 12, 13, 9, 30, tzinfo=UTC)


@pytest.fixture(params=STORE_KINDS)
async def users(request: pytest.FixtureRequest) -> AsyncIterator[UserRepository]:
    """The repository each store gives (``user_repository_for``)."""
    async with open_store(request.param) as store:
        yield user_repository_for(store)


async def test_get_or_create_makes_an_anonymous_record_once(
    users: UserRepository,
) -> None:
    first = await users.get_or_create("u1", _NOW)
    later = await users.get_or_create("u1", _NOW + timedelta(days=1))

    assert first.nickname is None
    assert first.anonymous is True
    assert first.created_at == _NOW
    assert later == first


async def test_get_answers_none_for_a_stranger(users: UserRepository) -> None:
    assert await users.get("nobody") is None


async def test_save_profile_updates_and_creates(users: UserRepository) -> None:
    made = await users.save_profile("u2", "Noa", False, _NOW)
    changed = await users.save_profile("u2", None, True, _NOW + timedelta(hours=1))

    assert (made.nickname, made.anonymous) == ("Noa", False)
    assert (changed.nickname, changed.anonymous) == (None, True)
    assert changed.created_at == _NOW
    assert await users.get("u2") == changed


async def test_delete_says_whether_there_was_a_record(users: UserRepository) -> None:
    await users.get_or_create("u1", _NOW)

    assert await users.delete("u1") is True
    assert await users.delete("u1") is False
    assert await users.get("u1") is None


async def test_a_document_holds_only_the_profile() -> None:
    documents = InMemoryDocuments()
    users = DocumentUserRepository(documents)

    await users.save_profile("u1", "Noa", False, _NOW)

    assert documents.documents == {
        "users/u1": {
            "nickname": "Noa",
            "anonymous": False,
            "created_at": _NOW,
            "trusted": False,
            "trusted_at": None,
        }
    }


def test_a_uid_never_names_another_collection() -> None:
    assert user_path("abc123") == "users/abc123"
    assert user_path("a/b") == "users/a%2Fb"


async def test_the_repository_is_made_from_the_store() -> None:
    async with open_store("firestore-memory") as store:
        assert isinstance(user_repository_for(store), DocumentUserRepository)
    with pytest.raises(TypeError):
        user_repository_for(object())  # type: ignore[arg-type]
