"""``SqlUserRepository`` (D50)."""

from datetime import UTC, datetime, timedelta

import pytest
from sqlalchemy import create_engine
from sqlalchemy.pool import StaticPool

from app.accounts.users import SqlUserRepository
from app.db import Base

_NOW = datetime(2026, 12, 13, 9, 30, tzinfo=UTC)


@pytest.fixture
def users() -> SqlUserRepository:
    engine = create_engine(
        "sqlite:///:memory:",
        connect_args={"check_same_thread": False},
        poolclass=StaticPool,
    )
    Base.metadata.create_all(engine)
    return SqlUserRepository(engine)


def test_get_or_create_makes_an_anonymous_record_once(
    users: SqlUserRepository,
) -> None:
    first = users.get_or_create("u1", _NOW)
    later = users.get_or_create("u1", _NOW + timedelta(days=1))

    assert first.nickname is None
    assert first.anonymous is True
    assert first.created_at == _NOW
    assert later == first
    assert users.count() == 1


def test_get_answers_none_for_a_stranger(users: SqlUserRepository) -> None:
    assert users.get("nobody") is None


def test_save_profile_updates_and_creates(users: SqlUserRepository) -> None:
    made = users.save_profile("u2", "Noa", False, _NOW)
    changed = users.save_profile("u2", None, True, _NOW + timedelta(hours=1))

    assert (made.nickname, made.anonymous) == ("Noa", False)
    assert (changed.nickname, changed.anonymous) == (None, True)
    assert changed.created_at == _NOW
    assert users.get("u2") == changed


def test_delete_says_whether_there_was_a_record(users: SqlUserRepository) -> None:
    users.get_or_create("u1", _NOW)

    assert users.delete("u1") is True
    assert users.delete("u1") is False
    assert users.get("u1") is None
    assert users.count() == 0
