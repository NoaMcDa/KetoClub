"""Tests for ``app.db``: engine configuration and the session dependency."""

from pathlib import Path

import pytest
from sqlalchemy import (
    Column,
    Engine,
    Float,
    Index,
    Integer,
    MetaData,
    Table,
    Text,
    inspect,
    text,
)
from sqlalchemy.orm import Session
from sqlalchemy.pool import StaticPool

from app.config import Settings
from app.db import add_missing_columns, build_engine, get_session


def _file_engine(tmp_path: Path) -> Engine:
    return build_engine(Settings(DATABASE_URL=f"sqlite:///{tmp_path / 'test.db'}"))


def _create_table(engine: Engine) -> None:
    with engine.begin() as conn:
        conn.execute(text("CREATE TABLE rows (id INTEGER PRIMARY KEY, v TEXT)"))


def _row_count(engine: Engine) -> int:
    with Session(engine) as session:
        return session.execute(text("SELECT COUNT(*) FROM rows")).scalar_one()


def test_sqlite_engine_enables_wal_journal_mode(tmp_path: Path) -> None:
    # A file-backed database is the only kind that can actually report "wal":
    # an in-memory one answers "memory" whether or not the listener ran.
    engine = _file_engine(tmp_path)

    with engine.connect() as conn:
        mode = conn.execute(text("PRAGMA journal_mode")).scalar()

    assert mode == "wal"


def test_in_memory_url_uses_a_shared_static_pool() -> None:
    engine = build_engine(Settings(DATABASE_URL="sqlite:///:memory:"))

    assert isinstance(engine.pool, StaticPool)


def test_file_backed_url_does_not_use_static_pool(tmp_path: Path) -> None:
    engine = _file_engine(tmp_path)

    assert not isinstance(engine.pool, StaticPool)


def test_get_session_commits_on_success(tmp_path: Path) -> None:
    engine = _file_engine(tmp_path)
    _create_table(engine)

    generator = get_session(engine)
    session = next(generator)
    session.execute(text("INSERT INTO rows (v) VALUES ('kept')"))
    with pytest.raises(StopIteration):
        next(generator)

    # A fresh session on a fresh connection sees the row only if it was
    # committed, not merely written inside the request's own transaction.
    assert _row_count(engine) == 1


def test_get_session_rolls_back_on_error(tmp_path: Path) -> None:
    engine = _file_engine(tmp_path)
    _create_table(engine)

    generator = get_session(engine)
    session = next(generator)
    session.execute(text("INSERT INTO rows (v) VALUES ('lost')"))
    with pytest.raises(RuntimeError, match="boom"):
        generator.throw(RuntimeError("boom"))

    assert _row_count(engine) == 0


# --- add_missing_columns (#652) -------------------------------------------------


def _metadata(*, nullable: bool = True) -> MetaData:
    metadata = MetaData()
    Table(
        "rows",
        metadata,
        Column("id", Integer, primary_key=True),
        Column("v", Text),
        Column("added", Float, nullable=nullable),
        Index("ix_rows_added", "added"),
    )
    Table("later", metadata, Column("id", Integer, primary_key=True))
    return metadata


def test_add_missing_columns_adds_a_nullable_column_and_its_index(
    tmp_path: Path,
) -> None:
    engine = _file_engine(tmp_path)
    _create_table(engine)
    with engine.begin() as conn:
        conn.execute(text("INSERT INTO rows (v) VALUES ('old')"))

    added = add_missing_columns(engine, _metadata())

    assert added == ["rows.added"]
    columns = {c["name"] for c in inspect(engine).get_columns("rows")}
    assert columns == {"id", "v", "added"}
    assert {i["name"] for i in inspect(engine).get_indexes("rows")} == {"ix_rows_added"}
    # A table that does not exist is create_all's, not this function's.
    assert "later" not in inspect(engine).get_table_names()
    with Session(engine) as session:
        old = session.execute(text("SELECT v, added FROM rows")).one()
    assert tuple(old) == ("old", None)
    # Idempotent: a second start adds nothing.
    assert add_missing_columns(engine, _metadata()) == []


def test_add_missing_columns_refuses_a_column_that_is_not_nullable(
    tmp_path: Path,
) -> None:
    engine = _file_engine(tmp_path)
    _create_table(engine)

    with pytest.raises(ValueError, match="rows.added needs a migration"):
        add_missing_columns(engine, _metadata(nullable=False))

    assert {c["name"] for c in inspect(engine).get_columns("rows")} == {"id", "v"}
