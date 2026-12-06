"""Claim recon.runs rows queued by Ruby workflows.

Ruby inserts a run; any number of Python workers race to claim it with
FOR UPDATE SKIP LOCKED, so each run is claimed by exactly one worker and
nobody blocks on a row another worker holds.

A claim is a lease: the worker renews claimed_at while it works (heartbeat),
and a run whose lease lapsed (its worker was killed or lost the database) is
claimed again. Only the current holder can finish a run, so a worker that
wakes up after losing its lease cannot overwrite the new holder's result.
"""

from dataclasses import dataclass
from datetime import datetime

from psycopg import Connection
from psycopg.rows import class_row

LEASE_SECONDS = 300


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
        WHERE run_type = ANY(%(types)s)
          AND (status = 'QUEUED'
               OR (status = 'CLAIMED'
                   AND (claimed_at IS NULL OR claimed_at < now() - %(lease)s * INTERVAL '1 second')))
        ORDER BY created_at
        LIMIT 1
        FOR UPDATE SKIP LOCKED)
RETURNING id::STRING AS id, run_type, window_start, window_end
"""


def claim(conn: Connection, worker: str, run_types: list[str], lease_seconds: int = LEASE_SECONDS) -> Run | None:
    with conn.transaction(), conn.cursor(row_factory=class_row(Run)) as cur:
        cur.execute(CLAIM_SQL, {"worker": worker, "types": run_types, "lease": lease_seconds})
        return cur.fetchone()


def heartbeat(conn: Connection, run_id: str, worker: str) -> bool:
    """Renews the lease; False when another worker has taken the run over."""
    with conn.transaction():
        cur = conn.execute(
            "UPDATE recon.runs SET claimed_at = now() WHERE id = %s AND claimed_by = %s AND status = 'CLAIMED'",
            (run_id, worker),
        )
        return cur.rowcount == 1


def finish(conn: Connection, run_id: str, worker: str, error: str | None = None) -> bool:
    """Records the outcome; False when the lease was lost and nothing was written."""
    with conn.transaction():
        cur = conn.execute(
            "UPDATE recon.runs SET status = %s, finished_at = now(), error = %s "
            "WHERE id = %s AND claimed_by = %s AND status = 'CLAIMED'",
            ("FAILED" if error else "DONE", error, run_id, worker),
        )
        return cur.rowcount == 1
