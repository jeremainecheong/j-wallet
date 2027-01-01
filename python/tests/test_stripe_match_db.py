"""stripe_match end to end against a real CockroachDB and the in-process Stripe stub.

Skipped unless RECON_DATABASE_URL and ADMIN_DATABASE_URL are set (CI sets both).
Our money tables for cards, refunds and payouts arrive in other pull requests, so
here only Stripe's side has items: they must become missing_internal exceptions,
and be refreshed (not duplicated) by a second run that reads nothing new from Stripe.
"""

import os
import uuid
from datetime import UTC, datetime, timedelta

import psycopg
import pytest
from jwallet_common import db
from jwallet_recon import stripe_match
from jwallet_recon.stripe_client import StripeClient
from jwallet_recon.stripe_sync import Syncer

pytestmark = pytest.mark.skipif(
    not (os.environ.get("RECON_DATABASE_URL") and os.environ.get("ADMIN_DATABASE_URL")),
    reason="needs a running CockroachDB",
)


@pytest.fixture
def admin():
    with psycopg.connect(os.environ["ADMIN_DATABASE_URL"], autocommit=True) as conn:
        yield conn


@pytest.fixture(scope="module")
def pool():
    p = db.pool()
    yield p
    p.close()


def enqueue(admin, start, end) -> str:
    return admin.execute(
        "INSERT INTO recon.runs (run_type, window_start, window_end, idempotency_key, status, claimed_by) "
        "VALUES ('stripe_match', %s, %s, %s, 'DONE', 'pytest') RETURNING id::STRING",
        (start, end, f"test-{uuid.uuid4()}"),
    ).fetchone()[0]


def test_unknown_stripe_charge_becomes_one_open_exception(admin, pool, stripe_stub):
    now = datetime.now(UTC)
    # Fresh window far in the past so other tests' rows and cursors do not interfere. Each test has years of its own.
    start = datetime(2019, 1, 1, tzinfo=UTC) + timedelta(days=uuid.uuid4().int % 1000)
    end = start + timedelta(days=1)
    created = int((start + timedelta(hours=2)).timestamp())
    pi = f"pi_{uuid.uuid4().hex[:12]}"
    txn = f"txn_{uuid.uuid4().hex[:12]}"
    stripe_stub.balance_txns["platform"] = [
        {
            "id": txn,
            "type": "charge",
            "amount": 2500,
            "fee": 103,
            "net": 2397,
            "currency": "usd",
            "status": "available",
            "created": created,
            "available_on": created + 172800,
            "reporting_category": "charge",
            "source": {"id": f"ch_{pi[3:]}", "payment_intent": pi, "metadata": {}},
        },
        {
            "id": f"txn_{uuid.uuid4().hex[:12]}",
            "type": "topup",
            "amount": 100000,
            "fee": 0,
            "currency": "usd",
            "created": created,
            "source": "tu_1",
        },
    ]
    client = StripeClient("sk_test_recon", stripe_stub.base, requests_per_second=1000)

    run1 = enqueue(admin, start, end)
    assert stripe_match.run(pool, run1, client=client, now=now) == 1
    first_requests = len(stripe_stub.requests)
    assert first_requests >= 1

    mirrored = admin.execute(
        "SELECT payment_intent_id, amount, fee, net, status FROM recon.stripe_balance_txns WHERE stripe_txn_id = %s",
        (txn,),
    ).fetchone()
    assert mirrored == (pi, 2500, 103, 2397, "available")

    rows = admin.execute(
        "SELECT kind, source, stripe_id, amount_minor, currency, owner, last_seen_run_id::STRING "
        "FROM recon.exceptions WHERE reference = %s AND resolved_at IS NULL",
        (f"capture:{pi}",),
    ).fetchall()
    assert rows == [("missing_internal", "capture", pi, 2500, "usd", "unassigned", run1)]

    # Second run over the same window: served from the mirror, same exception refreshed.
    run2 = enqueue(admin, start, end)
    assert stripe_match.run(pool, run2, client=client, now=now) == 1
    assert len(stripe_stub.requests) == first_requests
    rows = admin.execute(
        "SELECT last_seen_run_id::STRING FROM recon.exceptions WHERE reference = %s AND resolved_at IS NULL",
        (f"capture:{pi}",),
    ).fetchall()
    assert rows == [(run2,)]

    stats = admin.execute("SELECT stats FROM recon.runs WHERE id = %s", (run2,)).fetchone()[0]
    assert stats["cache_hits"] >= 1 and stats["missing_internal"] == 1 and stats["ignored"] == 1
    assert "gil_enabled" in stats


def test_a_transaction_stripe_lists_late_is_still_mirrored(admin, pool, stripe_stub):
    """Stripe's clock and list can run a little behind ours; a range read once must not hide what came in after."""
    now = datetime.now(UTC)
    account = f"acct_{uuid.uuid4().hex[:12]}"
    stripe_stub.balance_txns[account] = []
    syncer = Syncer(pool, StripeClient("sk_test_recon", stripe_stub.base, requests_per_second=1000))
    syncer.balance_transactions((now - timedelta(days=1), now), account)

    late = f"txn_{uuid.uuid4().hex[:12]}"
    created = int((now - timedelta(seconds=30)).timestamp())
    stripe_stub.balance_txns[account] = [
        {
            "id": late,
            "type": "charge",
            "amount": 500,
            "fee": 45,
            "currency": "usd",
            "created": created,
            "source": "ch_1",
        }
    ]
    later = now + timedelta(minutes=5)
    syncer.balance_transactions((later - timedelta(days=1), later), account)

    found = admin.execute("SELECT count(*) FROM recon.stripe_balance_txns WHERE stripe_txn_id = %s", (late,)).fetchone()
    assert found == (1,)


def test_captured_wallet_topup_matches_its_stripe_charge(admin, pool, stripe_stub):
    now = datetime.now(UTC)
    start = datetime(2022, 1, 1, tzinfo=UTC) + timedelta(days=uuid.uuid4().int % 1000)
    end = start + timedelta(days=1)
    at = start + timedelta(hours=3)
    pi = f"pi_{uuid.uuid4().hex[:12]}"
    admin.execute(
        "INSERT INTO payments.payment_attempts (id, kind, capture_method, amount, currency, stripe_payment_method_id, "
        "stripe_payment_intent_id, status, created_at, updated_at) "
        "VALUES (gen_random_uuid(), 'TOPUP', 'automatic', 3000, 'USD', 'pm_card_visa', %s, 'CAPTURED', %s, %s)",
        (pi, at, at),
    )
    created = int(at.timestamp())
    stripe_stub.balance_txns["platform"] = [
        {
            "id": f"txn_{uuid.uuid4().hex[:12]}",
            "type": "charge",
            "amount": 3000,
            "fee": 117,
            "net": 2883,
            "currency": "usd",
            "status": "pending",
            "created": created,
            "available_on": created + 172800,
            "reporting_category": "charge",
            "source": {"id": f"ch_{pi[3:]}", "payment_intent": pi, "metadata": {}},
        }
    ]
    client = StripeClient("sk_test_recon", stripe_stub.base, requests_per_second=1000)

    run = enqueue(admin, start, end)
    assert stripe_match.run(pool, run, client=client, now=now) == 0

    open_rows = admin.execute(
        "SELECT kind FROM recon.exceptions WHERE reference = %s AND resolved_at IS NULL", (f"capture:{pi}",)
    ).fetchall()
    assert open_rows == []
    stats = admin.execute("SELECT stats FROM recon.runs WHERE id = %s", (run,)).fetchone()[0]
    assert stats["matched"] == 1 and stats.get("missing_internal", 0) == 0
    assert stats["sources_ready"].count("capture") == 1


def test_paid_plan_invoice_matches_its_stripe_charge(admin, pool, stripe_stub):
    now = datetime.now(UTC)
    start = datetime(2016, 1, 1, tzinfo=UTC) + timedelta(days=uuid.uuid4().int % 1000)
    end = start + timedelta(days=1)
    at = start + timedelta(hours=3)
    pi = f"pi_{uuid.uuid4().hex[:12]}"
    plan = admin.execute(
        "INSERT INTO billing.plans (code, version, name, description, position, currency, monthly_price, card_fee_bps, "
        "card_fee_fixed, wallet_fee_bps, wallet_fee_fixed) "
        "VALUES (%s, 1, 'Test', '', 9, 'USD', 3000, 0, 0, 0, 0) RETURNING id",
        (f"recon-{pi}",),
    ).fetchone()[0]
    account = uuid.uuid4()
    admin.execute("INSERT INTO billing.accounts (id, plan_id) VALUES (%s, %s)", (account, plan))
    # A credit covered part of the invoice: the charge is what counts.
    admin.execute(
        "INSERT INTO billing.invoices (account_id, stripe_invoice_id, status, amount_due, amount_paid, currency, "
        "stripe_payment_intent_id, amount_charged, observed_at, issued_at, paid_at) "
        "VALUES (%s, %s, 'PAID', 4900, 4900, 'USD', %s, 3000, %s, %s, %s)",
        (account, f"in_{pi}", pi, at, at, at),
    )
    created = int(at.timestamp())
    stripe_stub.balance_txns["platform"] = [
        {
            "id": f"txn_{uuid.uuid4().hex[:12]}",
            "type": "charge",
            "amount": 3000,
            "fee": 117,
            "net": 2883,
            "currency": "usd",
            "status": "pending",
            "created": created,
            "available_on": created + 172800,
            "reporting_category": "charge",
            "source": {"id": f"ch_{pi[3:]}", "payment_intent": pi, "metadata": {}},
        }
    ]
    client = StripeClient("sk_test_recon", stripe_stub.base, requests_per_second=1000)

    run = enqueue(admin, start, end)
    assert stripe_match.run(pool, run, client=client, now=now) == 0

    open_rows = admin.execute(
        "SELECT kind FROM recon.exceptions WHERE reference = %s AND resolved_at IS NULL", (f"capture:{pi}",)
    ).fetchall()
    assert open_rows == []
    stats = admin.execute("SELECT stats FROM recon.runs WHERE id = %s", (run,)).fetchone()[0]
    assert stats["matched"] == 1 and stats.get("missing_internal", 0) == 0
    assert stats["sources_ready"].count("capture") == 1


def test_python_role_still_cannot_write_money(pool):
    with pool.connection() as conn, pytest.raises(psycopg.errors.InsufficientPrivilege):
        conn.execute(
            "INSERT INTO ledger.journals (kind, reference_type, reference_id) VALUES ('x', 'x', gen_random_uuid())"
        )
