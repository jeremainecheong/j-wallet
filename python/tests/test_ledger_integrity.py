"""Integration test against a real CockroachDB (make up && make migrate).

Skipped unless RECON_DATABASE_URL and ADMIN_DATABASE_URL are set. The admin
connection seeds deliberately broken books, because python_recon cannot.
"""

import os
import uuid

import psycopg
import pytest
from jwallet_common import db, jobs
from jwallet_recon import ledger_integrity

pytestmark = pytest.mark.skipif(
    not (os.environ.get("RECON_DATABASE_URL") and os.environ.get("ADMIN_DATABASE_URL")),
    reason="needs a running CockroachDB",
)


@pytest.fixture
def admin():
    with psycopg.connect(os.environ["ADMIN_DATABASE_URL"], autocommit=True) as conn:
        yield conn


def test_drift_and_unbalanced_journal_become_exceptions(admin):
    acct = admin.execute(
        "INSERT INTO ledger.ledger_accounts (owner_type, owner_id, purpose, currency) "
        "VALUES ('wallet', gen_random_uuid(), 'available', 'USD') RETURNING id"
    ).fetchone()[0]
    admin.execute("INSERT INTO ledger.balances (ledger_account_id, amount) VALUES (%s, 5000)", (acct,))
    journal = admin.execute(
        "INSERT INTO ledger.journals (kind, reference_type, reference_id) "
        "VALUES ('test', 'test', gen_random_uuid()) RETURNING id"
    ).fetchone()[0]
    # One-sided posting: the journal does not sum to zero, and the balance (5000)
    # disagrees with its postings (3000).
    admin.execute(
        "INSERT INTO ledger.postings (journal_id, ledger_account_id, amount, currency) VALUES (%s, %s, 3000, 'USD')",
        (journal, acct),
    )
    key = f"test-{uuid.uuid4()}"
    admin.execute("INSERT INTO recon.runs (run_type, idempotency_key) VALUES ('ledger_integrity', %s)", (key,))

    pool = db.pool()
    with pool.connection() as conn:
        run = None
        while run is None or run.run_type != "ledger_integrity":
            run = jobs.claim(conn, "pytest", ["ledger_integrity"])
    ledger_integrity.run(pool, run.id)

    refs = {
        r[0] for r in admin.execute("SELECT reference FROM recon.exceptions WHERE run_id = %s", (run.id,)).fetchall()
    }
    assert f"ledger_account:{acct}" in refs
    assert f"journal:{journal}" in refs
