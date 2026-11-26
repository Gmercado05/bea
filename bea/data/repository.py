"""SQLite persistence for the demo's reports and current walk."""

from contextlib import contextmanager
import json
from pathlib import Path
import sqlite3

from .campus import CATEGORIES, SEED_REPORTS


SCHEMA = """
CREATE TABLE IF NOT EXISTS demo_state (
    key TEXT PRIMARY KEY,
    value TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS reports (
    id INTEGER PRIMARY KEY,
    edge_id TEXT NOT NULL,
    category TEXT NOT NULL,
    reporter TEXT NOT NULL,
    notes TEXT NOT NULL,
    created_at REAL NOT NULL,
    expires_at REAL NOT NULL CHECK (expires_at > created_at)
);

CREATE INDEX IF NOT EXISTS reports_lookup
    ON reports (edge_id, category, reporter, expires_at);
"""


class Repository:
    def __init__(self, path):
        self.path = Path(path)

    @contextmanager
    def _connect(self, write=False):
        connection = sqlite3.connect(self.path, timeout=10)
        connection.row_factory = sqlite3.Row
        try:
            with connection:
                if write:
                    connection.execute("BEGIN IMMEDIATE")
                yield connection
        finally:
            connection.close()

    def initialize(self, now):
        self.path.parent.mkdir(parents=True, exist_ok=True)
        with self._connect() as connection:
            connection.executescript(SCHEMA)
        with self._connect(write=True) as connection:
            inserted = connection.execute(
                "INSERT OR IGNORE INTO demo_state (key, value) VALUES ('initialized', '1')"
            )
            if inserted.rowcount:
                self._seed_reports(connection, now)

    def _seed_reports(self, connection, now):
        for edge_id, category, reporter, notes, age_hours in SEED_REPORTS:
            self._insert_report(
                connection, edge_id, category, reporter, notes, now - age_hours * 3600
            )

    def reset(self, now):
        with self._connect(write=True) as connection:
            connection.execute("DELETE FROM demo_state WHERE key = 'walk'")
            connection.execute("DELETE FROM reports")
            self._seed_reports(connection, now)

    def reports(self, now):
        with self._connect() as connection:
            rows = connection.execute(
                """
                SELECT * FROM reports
                WHERE created_at <= ? AND expires_at > ?
                ORDER BY created_at DESC, id DESC
                """,
                (now, now),
            )
            return [dict(row) for row in rows]

    def add_report(self, edge_id, category, reporter, notes, now):
        with self._connect(write=True) as connection:
            existing = connection.execute(
                """
                SELECT * FROM reports
                WHERE edge_id = ? AND category = ? AND reporter = ?
                    AND created_at <= ? AND expires_at > ?
                ORDER BY expires_at DESC
                LIMIT 1
                """,
                (edge_id, category, reporter, now, now),
            ).fetchone()
            if existing is not None:
                return dict(existing)

            report_id = self._insert_report(connection, edge_id, category, reporter, notes, now)
            row = connection.execute("SELECT * FROM reports WHERE id = ?", (report_id,)).fetchone()
            return dict(row)

    @staticmethod
    def _insert_report(connection, edge_id, category, reporter, notes, created_at):
        expires_at = created_at + CATEGORIES[category]["hours"] * 3600
        result = connection.execute(
            """
            INSERT INTO reports (edge_id, category, reporter, notes, created_at, expires_at)
            VALUES (?, ?, ?, ?, ?, ?)
            """,
            (edge_id, category, reporter, notes, created_at, expires_at),
        )
        return result.lastrowid

    def mutate_walk(self, update):
        """Read, update, and save the walk and its alert history as one operation."""
        with self._connect(write=True) as connection:
            row = connection.execute("SELECT value FROM demo_state WHERE key = 'walk'").fetchone()
            current_json = row["value"] if row else None
            walk = update(json.loads(current_json) if current_json else None)

            if walk is None:
                if row:
                    connection.execute("DELETE FROM demo_state WHERE key = 'walk'")
                return None

            updated_json = json.dumps(walk)
            if updated_json != current_json:
                connection.execute(
                    """
                    INSERT INTO demo_state (key, value) VALUES ('walk', ?)
                    ON CONFLICT(key) DO UPDATE SET value = excluded.value
                    """,
                    (updated_json,),
                )
            return walk
