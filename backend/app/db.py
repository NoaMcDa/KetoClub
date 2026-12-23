"""Database engine and session factory.

Uses a SQLAlchemy 2 sync engine with:
- check_same_thread=False so a single SQLite file is shared across the
  threadpool workers that handle plain ``def`` routes.
- WAL journal mode for better read/write concurrency.
- A session-per-request dependency (``get_session``) for use with
  ``Depends`` in route handlers.

Postgres is an env-var swap later (set DATABASE_URL to a postgres:// URL and
remove the SQLite-specific connect_args).  Alembic arrives alongside it.

Until then ``add_missing_columns`` is the whole migration story:
``create_all`` creates a missing table but never alters an existing one, so
a nullable column a model gains later (#652) is added to an older database
at startup, with its indexes.
"""

from collections.abc import Generator
from typing import Any

from sqlalchemy import Engine, MetaData, create_engine, event, inspect
from sqlalchemy.orm import DeclarativeBase, Session
from sqlalchemy.pool import StaticPool

from app.config import Settings


def build_engine(settings: Settings) -> Engine:
    """Create and return a configured SQLAlchemy engine.

    Called once from the lifespan context in ``main.py``; the result is stored
    on ``app.state`` so routes never rebuild it.  Tests pass an in-memory URL
    with ``StaticPool`` to avoid touching the filesystem.
    """
    connect_args: dict[str, Any] = {}
    engine_kwargs: dict[str, Any] = {}
    if settings.DATABASE_URL.startswith("sqlite"):
        connect_args["check_same_thread"] = False
        if ":memory:" in settings.DATABASE_URL:
            # A plain sqlite in-memory database is per-connection: without a
            # shared pool, each checkout would see an empty database.
            engine_kwargs["poolclass"] = StaticPool

    engine = create_engine(
        settings.DATABASE_URL, connect_args=connect_args, **engine_kwargs
    )

    # Enable WAL journal mode for SQLite.  WAL lets reads proceed while a
    # write is in progress, which matters even with a single worker because the
    # cache and menu-store routes may overlap.
    if settings.DATABASE_URL.startswith("sqlite"):

        @event.listens_for(engine, "connect")
        def set_wal(dbapi_conn: Any, _connection_record: Any) -> None:
            cursor = dbapi_conn.cursor()
            cursor.execute("PRAGMA journal_mode=WAL")
            cursor.close()

    return engine


def get_session(engine: Engine) -> Generator[Session, None, None]:
    """Yield a database session for the duration of one request.

    Intended for use as a FastAPI dependency via a closure:

        def _get_session() -> Generator[Session, None, None]:
            yield from get_session(app.state.engine)

        router.get(...)(lambda db=Depends(_get_session): ...)

    The session is committed on success and rolled back + closed on any
    exception, guaranteeing no partial writes escape the request boundary.
    """
    with Session(engine) as session:
        try:
            yield session
            session.commit()
        except Exception:
            session.rollback()
            raise


class Base(DeclarativeBase):
    """Shared declarative base for all ORM models."""


def add_missing_columns(engine: Engine, metadata: MetaData) -> list[str]:
    """Add every column ``metadata`` declares that an existing table lacks.

    Runs at startup, after ``create_all``. A table ``create_all`` just made
    has every column already, so this touches only tables an older server
    created. Each missing column is added with ``ALTER TABLE ... ADD
    COLUMN``, which both SQLite and Postgres accept for a nullable column
    with no default; then every index the table declares is created if it
    does not exist. Returns the added columns as ``"table.column"``.

    A missing column that is not nullable, or carries a server default, is
    a ``ValueError``: no older row could hold a value for it, so it needs a
    real migration, not this.
    """
    existing_tables = set(inspect(engine).get_table_names())
    added: list[str] = []
    with engine.begin() as connection:
        for table in metadata.sorted_tables:
            if table.name not in existing_tables:
                continue
            present = {
                column["name"] for column in inspect(connection).get_columns(table.name)
            }
            for column in table.columns:
                if column.name in present:
                    continue
                if not column.nullable or column.server_default is not None:
                    raise ValueError(
                        f"{table.name}.{column.name} needs a migration:"
                        " only a nullable column with no default is added"
                    )
                preparer = engine.dialect.identifier_preparer
                column_type = column.type.compile(dialect=engine.dialect)
                connection.exec_driver_sql(
                    f"ALTER TABLE {preparer.quote(table.name)}"
                    f" ADD COLUMN {preparer.quote(column.name)} {column_type}"
                )
                added.append(f"{table.name}.{column.name}")
            for index in table.indexes:
                index.create(connection, checkfirst=True)
    return added
