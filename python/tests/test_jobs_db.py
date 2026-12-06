"""Run leases against a real CockroachDB (make up && make migrate).

Uses run_type 'payout_statement', which no worker handles, so a running
stack never claims these rows.
"""

import os
import time
import uuid

import psycopg
import pytest
from jwallet_common import db, jobs

pytestmark = pytest.mark.skipif(
    not (os.environ.get("RECON_DATABASE_URL") and os.environ.get("ADMIN_DATABASE_URL")),
    reason="needs a running CockroachDB",
)

TYPE = ["payout_statement"]


@pytest.fixture
def run_id():
    with psycopg.connect(os.environ["ADMIN_DATABASE_URL"], autocommit=True) as admin:
        admin.execute("UPDATE recon.runs SET status = 'DONE' WHERE run_type = 'payout_statement' AND status <> 'DONE'")
        yield admin.execute(
            "INSERT INTO recon.runs (run_type, idempotency_key) VALUES ('payout_statement', %s) RETURNING id::STRING",
            (f"test-{uuid.uuid4()}",),
        ).fetchone()[0]


def test_a_live_lease_keeps_the_run_and_only_its_holder_finishes(run_id):
    with db.pool().connection() as conn:
        assert jobs.claim(conn, "a", TYPE).id == run_id
        assert jobs.claim(conn, "b", TYPE) is None
        assert jobs.heartbeat(conn, run_id, "a")
        assert not jobs.finish(conn, run_id, "b")
        assert jobs.finish(conn, run_id, "a")
        assert not jobs.finish(conn, run_id, "a")


def test_a_lapsed_lease_is_claimed_again_and_the_old_holder_is_shut_out(run_id):
    with db.pool().connection() as conn:
        assert jobs.claim(conn, "a", TYPE).id == run_id
        time.sleep(1.1)
        assert jobs.claim(conn, "b", TYPE, lease_seconds=1).id == run_id
        assert not jobs.heartbeat(conn, run_id, "a")
        assert not jobs.finish(conn, run_id, "a", "late")
        assert jobs.finish(conn, run_id, "b")
        status, error = conn.execute("SELECT status, error FROM recon.runs WHERE id = %s", (run_id,)).fetchone()
        assert (status, error) == ("DONE", None)
