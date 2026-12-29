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
    # An account without a floor keeps part of its balance in shards. This one
    # has no postings to explain them.
    sharded = admin.execute(
        "INSERT INTO ledger.ledger_accounts (owner_type, owner_id, purpose, currency, non_negative) "
        "VALUES ('merchant', gen_random_uuid(), 'pending', 'USD', false) RETURNING id"
    ).fetchone()[0]
    admin.execute("INSERT INTO ledger.balances (ledger_account_id, amount) VALUES (%s, 0)", (sharded,))
    admin.execute(
        "INSERT INTO ledger.balance_shards (ledger_account_id, shard, amount) VALUES (%s, 0, 30), (%s, 1, 12)",
        (sharded, sharded),
    )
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
    # A shop whose customer holds a reward and a gift card that no money was set aside for.
    merchant = admin.execute(
        "INSERT INTO onboarding.merchants (id, name) VALUES (gen_random_uuid(), 'Integrity test shop') RETURNING id"
    ).fetchone()[0]
    admin.execute(
        "INSERT INTO rewards.members (merchant_id, buyer_id, currency, credit, held) "
        "VALUES (%s, gen_random_uuid(), 'USD', 0, 450)",
        (merchant,),
    )
    order = admin.execute(
        "INSERT INTO orders.orders (id, merchant_id, intent, amount, currency, merchant_reference) "
        "VALUES (gen_random_uuid(), %s, 'CAPTURE', 2000, 'USD', '') RETURNING id",
        (merchant,),
    ).fetchone()[0]
    admin.execute(
        "INSERT INTO prepaid.credits (merchant_id, kind, currency, paid, value, balance, held, status, order_id) "
        "VALUES (%s, 'GIFT_CARD', 'USD', 2000, 2000, 1500, 500, 'ACTIVE', %s)",
        (merchant, order),
    )
    # Its reports say it sold something the ledger never saw.
    admin.execute(
        "INSERT INTO reports.shops (merchant_id, time_zone, version, built_through) "
        "VALUES (%s, 'UTC', 1, '2020-01-02')",
        (merchant,),
    )
    admin.execute(
        "INSERT INTO reports.accounts (merchant_id, day, currency, purpose, change) "
        "VALUES (%s, '2020-01-02', 'USD', 'pending', 900), (%s, '2020-01-03', 'USD', 'pending', 50)",
        (merchant, merchant),
    )
    key = f"test-{uuid.uuid4()}"
    # Queued as the oldest run, so this test claims its own run and never
    # one a running stack queued.
    admin.execute(
        "INSERT INTO recon.runs (run_type, idempotency_key, created_at) VALUES ('ledger_integrity', %s, '2000-01-01')",
        (key,),
    )

    pool = db.pool()
    with pool.connection() as conn:
        run = jobs.claim(conn, "pytest", ["ledger_integrity"])
    assert run is not None
    ledger_integrity.run(pool, run.id)
    with pool.connection() as conn:
        jobs.finish(conn, run.id, "pytest")

    try:
        refs = {
            r[0]
            for r in admin.execute("SELECT reference FROM recon.exceptions WHERE run_id = %s", (run.id,)).fetchall()
        }
        assert f"ledger_account:{acct}" in refs
        assert f"ledger_account:{sharded}" in refs
        assert f"journal:{journal}" in refs
        assert f"rewards:{merchant}" in refs
        assert f"prepaid:{merchant}" in refs
        details = admin.execute(
            "SELECT detail FROM recon.exceptions WHERE run_id = %s AND reference = %s", (run.id, f"reports:{merchant}")
        ).fetchall()
        # The day after built_through is not finished, so it does not count.
        assert [(d["account"], d["ledger"], d["reports"]) for (d,) in details] == [("pending", 0, 900)]
    finally:
        # Take the broken books out again, or every later integrity run on this
        # database (the stack shares it) reports them.
        admin.execute("DELETE FROM reports.accounts WHERE merchant_id = %s", (merchant,))
        admin.execute("DELETE FROM reports.shops WHERE merchant_id = %s", (merchant,))
        admin.execute("DELETE FROM rewards.members WHERE merchant_id = %s", (merchant,))
        admin.execute("DELETE FROM prepaid.credits WHERE merchant_id = %s", (merchant,))
        admin.execute("DELETE FROM orders.orders WHERE id = %s", (order,))
        admin.execute("DELETE FROM onboarding.merchants WHERE id = %s", (merchant,))
        admin.execute("DELETE FROM ledger.postings WHERE journal_id = %s", (journal,))
        admin.execute("DELETE FROM ledger.journals WHERE id = %s", (journal,))
        admin.execute("DELETE FROM ledger.balance_shards WHERE ledger_account_id = %s", (sharded,))
        admin.execute("DELETE FROM ledger.balances WHERE ledger_account_id IN (%s, %s)", (acct, sharded))
        admin.execute("DELETE FROM ledger.ledger_accounts WHERE id IN (%s, %s)", (acct, sharded))
