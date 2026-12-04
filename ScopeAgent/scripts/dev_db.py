"""Local PostgreSQL 16 + pgvector without Docker or system packages.

Uses the ``pgserver`` dev dependency, which bundles PostgreSQL binaries and the
pgvector extension inside the virtualenv. Data lives in ``.local/pgdata``
(git-ignored). Not used in deployed environments - there, point DATABASE_URL
at a managed PostgreSQL with pgvector (see docker-compose.yml).

    uv run python scripts/dev_db.py start     # prints DATABASE_URL
    uv run python scripts/dev_db.py url
    uv run python scripts/dev_db.py stop
    uv run python scripts/dev_db.py create-db holdmyscope_test
"""

from __future__ import annotations

import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
DATA_DIR = ROOT / ".local" / "pgdata"
DEFAULT_DB = "holdmyscope"


def _bin(name: str) -> str:
    import pgserver

    return str(Path(pgserver.__file__).parent / "pginstall" / "bin" / name)


def url_for(db: str = DEFAULT_DB) -> str:
    return f"postgresql+psycopg://postgres@/{db}?host={DATA_DIR}"


def start() -> None:
    import pgserver

    DATA_DIR.parent.mkdir(parents=True, exist_ok=True)
    server = pgserver.get_server(str(DATA_DIR), cleanup_mode=None)
    for db in (DEFAULT_DB,):
        _ensure_db(server, db)
    print(url_for())


def _ensure_db(server, db: str) -> None:  # type: ignore[no-untyped-def]
    exists = server.psql(f"SELECT 1 FROM pg_database WHERE datname = '{db}';")
    if "(1 row)" not in exists:
        server.psql(f'CREATE DATABASE "{db}";')


def create_db(db: str) -> None:
    import pgserver

    server = pgserver.get_server(str(DATA_DIR), cleanup_mode=None)
    _ensure_db(server, db)
    print(url_for(db))


def stop() -> None:
    if not DATA_DIR.exists():
        print("not initialised")
        return
    subprocess.run([_bin("pg_ctl"), "-D", str(DATA_DIR), "stop", "-m", "fast"], check=False)


def main() -> None:
    cmd = sys.argv[1] if len(sys.argv) > 1 else "start"
    if cmd == "start":
        start()
    elif cmd == "url":
        print(url_for(sys.argv[2] if len(sys.argv) > 2 else DEFAULT_DB))
    elif cmd == "stop":
        stop()
    elif cmd == "create-db":
        create_db(sys.argv[2])
    else:
        raise SystemExit(f"unknown command {cmd!r}")


if __name__ == "__main__":
    main()
