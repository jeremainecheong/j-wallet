"""Keeps one changefeed for each table running, from CockroachDB straight into our storage.

A feed sends what changes from the moment it begins, and history.py reads what was there at that moment. So one that died is
replaced without anybody having to know what it missed.
"""

import logging
import re
from decimal import Decimal
from urllib.parse import urlencode

import psycopg

from .history import History, TooLate
from .landing import Landing
from .settings import Settings
from .store import Lease, Store
from .tables import TABLES, Table

log = logging.getLogger(__name__)
ALIVE = ("running", "pending", "paused", "pause-requested")
CONNECTION = "lake_landing"


class Feeds:
    def __init__(self, settings: Settings, landing: Landing):
        self.settings, self.landing = settings, landing

    def _jobs(self, conn: psycopg.Connection) -> list[tuple[int, str, int, str]]:
        """[(job, table, number of the feed, status)]"""
        rows = conn.execute(
            f"SELECT job_id, sink_uri, status FROM [SHOW CHANGEFEED JOBS] WHERE sink_uri LIKE 'external://{CONNECTION}/%'"
        ).fetchall()
        found = [(job, re.fullmatch(rf"external://{CONNECTION}/(\w+)/(\d+)", uri), status) for job, uri, status in rows]
        return [(job, match[1], int(match[2]), status) for job, match, status in found if match]

    def keep_running(self, store: Store, lease: Lease, since: Decimal | None) -> dict[str, int]:
        """{table: number of the feed that is alive}. Starts the ones that are missing, and reads what was there before them.

        `since`: up to when the lake has everything already.
        """
        alive = {}
        with store.connect() as conn:
            jobs = self._jobs(conn)
            running = {table: (job, number) for job, table, number, status in jobs if status in ALIVE}
            for table in TABLES:
                if table.name not in running:
                    used = {number for _, name, number, _ in jobs if name == table.name} | self.landing.feeds(table.name)
                    number = max(used, default=0) + 1
                    running[table.name] = (self._start(conn, table, number), number)
                job, alive[table.name] = running[table.name]
                if not self.landing.is_read(table.name, alive[table.name]):
                    try:
                        History(store, self.landing, table, alive[table.name], lease, since).read()
                    except TooLate:
                        conn.execute(f"CANCEL JOB {job}")  # the next load begins with a new one
                        raise
        return alive

    def _start(self, conn: psycopg.Connection, table: Table, number: int) -> int:
        """The job. It sends what is committed after now."""
        self.landing.make_bucket()
        conn.execute(f"CREATE EXTERNAL CONNECTION IF NOT EXISTS {CONNECTION} AS '{self._address()}'")
        every = f"{self.settings.send_every}s"
        (now,) = conn.execute("SELECT cluster_logical_timestamp()").fetchone()
        self.landing.begin(table.name, number, now)
        (job,) = conn.execute(
            f"CREATE CHANGEFEED INTO 'external://{CONNECTION}/{table.name}/{number}' WITH format = 'parquet', "
            f"compression = 'zstd', resolved = '{every}', min_checkpoint_frequency = '{every}', "
            f"cursor = '{now}' AS SELECT {table.asked()} FROM {table.source} WHERE event_op() != 'delete'"
        ).fetchone()
        log.info("started feed %s of %s", number, table.name)
        return job

    def _address(self) -> str:
        options = {
            "AWS_ACCESS_KEY_ID": self.settings.access_key,
            "AWS_SECRET_ACCESS_KEY": self.settings.secret_key,
            "AWS_ENDPOINT": self.settings.storage_for_database,
            "AWS_REGION": self.settings.region,
            "AWS_USE_PATH_STYLE": "true",
        }
        return f"s3://{self.settings.bucket}/landing?{urlencode(options)}"

    def stop(self, conn: psycopg.Connection) -> None:
        """Asks for the end of them all. One may still write for a moment, in its own directory, which the next load clears."""
        for job, _, _, status in self._jobs(conn):
            if status in ALIVE:
                conn.execute(f"CANCEL JOB {job}")
        # Its keys may be other ones the next time.
        if conn.execute("SELECT 1 FROM [SHOW EXTERNAL CONNECTIONS] WHERE connection_name = %s", (CONNECTION,)).fetchone():
            conn.execute(f"DROP EXTERNAL CONNECTION {CONNECTION}")
