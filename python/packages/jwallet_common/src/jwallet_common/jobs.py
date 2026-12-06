"""Claim recon.runs rows queued by Ruby workflows.

Ruby inserts a run; any number of Python workers race to claim it with
FOR UPDATE SKIP LOCKED, so each run is claimed by exactly one worker and
nobody blocks on a row another worker holds.
"""

from dataclasses import dataclass
from datetime import datetime

from psycopg import Connection
from psycopg.rows import class_row


@dataclass(frozen=True)
class Run:
    id: str
    run_type: str
    window_start: datetime | None
    window_end: datetime | None


CLAIM_SQL = """
UPDATE recon.runs
   SET status = 'CLAIMED', claimed_by = %(worker)s, claimed_at = now()
 WHERE id = (
       SELECT id FROM recon.runs
        WHERE status = 'QUEUED' AND run_type = ANY(%(types)s)
        ORDER BY created_at
        LIMIT 1
        FOR UPDATE SKIP LOCKED)
RETURNING id::STRING AS id, run_type, window_start, window_end
"""


def claim(conn: Connection, worker: str, run_types: list[str]) -> Run | None:
    with conn.transaction(), conn.cursor(row_factory=class_row(Run)) as cur:
        cur.execute(CLAIM_SQL, {"worker": worker, "types": run_types})
        return cur.fetchone()


def finish(conn: Connection, run_id: str, error: str | None = None) -> None:
    with conn.transaction():
        conn.execute(
            "UPDATE recon.runs SET status = %s, finished_at = now(), error = %s WHERE id = %s",
            ("FAILED" if error else "DONE", error, run_id),
        )
