"""Read-only database access for the analytics service.

Two backends are supported:

* SQLite (default) — the local file shared with the hospital backend.
* Postgres — set ``DATABASE_URL`` to a managed instance (Neon/Render/Supabase)
  when the two services are deployed separately and cannot share a disk.

Every query in this package is read-only, so the connection is opened with the
read-only flag on whichever backend is in use.
"""

import sqlite3
from contextlib import contextmanager
from pathlib import Path

from config import DATABASE_URL, DB_PATH


def backend() -> str:
    return "postgres" if DATABASE_URL else "sqlite"


def placeholder() -> str:
    return "%s" if backend() == "postgres" else "?"


def _pg_dsn() -> str:
    dsn = DATABASE_URL
    for prefix in ("postgresql+psycopg://", "postgresql+psycopg2://"):
        if dsn.startswith(prefix):
            dsn = "postgresql://" + dsn[len(prefix) :]
            break
    if dsn.startswith("postgres://"):
        dsn = "postgresql://" + dsn[len("postgres://") :]
    if "sslmode=" not in dsn:
        dsn += ("&" if "?" in dsn else "?") + "sslmode=require"
    return dsn


@contextmanager
def connect(db_path: str | Path | None = None):
    """Yield a read-only connection with dict-like rows."""
    if backend() == "postgres":
        import psycopg
        from psycopg.rows import dict_row

        con = psycopg.connect(
            _pg_dsn(),
            row_factory=dict_row,
            options="-c default_transaction_read_only=on",
        )
        try:
            yield con
        finally:
            con.close()
        return

    path = Path(db_path or DB_PATH)
    con = sqlite3.connect(f"file:{path}?mode=ro", uri=True, timeout=5.0)
    con.row_factory = sqlite3.Row
    try:
        con.execute("PRAGMA busy_timeout=5000")
        con.execute("PRAGMA query_only=ON")
        yield con
    finally:
        con.close()
