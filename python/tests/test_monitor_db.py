"""The money monitor against real tables. Each case writes a problem inside a
transaction, asks the check about it, and rolls back, so the shared database
never holds broken books."""

import os
import uuid

import psycopg
import pytest
from jwallet_common import db
from jwallet_monitor import checks
from jwallet_monitor.monitor import Monitor

ADMIN_URL = os.environ.get("ADMIN_DATABASE_URL")
MONITOR_URL = os.environ.get("MONITOR_DATABASE_URL")
pytestmark = pytest.mark.skipif(not (ADMIN_URL and MONITOR_URL), reason="needs CockroachDB with migrations applied")


@pytest.fixture
def conn():
    with psycopg.connect(ADMIN_URL) as connection:
        yield connection
        connection.rollback()


def values(samples, name, **labels):
    return [s.value for s in samples if s.name == name and labels.items() <= s.labels.items()]


def value(samples, name, **labels):
    found = values(samples, name, **labels)
    assert len(found) == 1, (name, labels, found)
    return found[0]


def add_account(conn, amount, non_negative=True):
    (account,) = conn.execute(
        "INSERT INTO ledger.ledger_accounts (owner_type, owner_id, purpose, currency, non_negative) "
        "VALUES ('wallet', %s, 'available', 'XTS', %s) RETURNING id",
        (uuid.uuid4(), non_negative),
    ).fetchone()
    conn.execute("INSERT INTO ledger.balances (ledger_account_id, amount) VALUES (%s, %s)", (account, amount))
    return account


def test_books_that_do_not_sum_to_zero_are_reported_to_the_cent(conn):
    add_account(conn, 1_000)
    add_account(conn, -999, non_negative=False)
    assert value(checks.ledger(conn), "jwallet_ledger_imbalance_minor", currency="XTS") == 1


def test_a_balance_spread_over_shards_counts_in_full(conn):
    add_account(conn, 1_000)
    account = add_account(conn, -400, non_negative=False)
    conn.execute("INSERT INTO ledger.balance_shards VALUES (%s, 0, -350), (%s, 1, -250)", (account, account))
    assert value(checks.ledger(conn), "jwallet_ledger_imbalance_minor", currency="XTS") == 0


def test_an_overdrawn_wallet_is_counted(conn):
    before = value(checks.ledger(conn), "jwallet_ledger_negative_accounts")
    add_account(conn, -5)
    add_account(conn, 5, non_negative=False)
    samples = checks.ledger(conn)
    assert value(samples, "jwallet_ledger_negative_accounts") == before + 1
    assert value(samples, "jwallet_ledger_imbalance_minor", currency="XTS") == 0


def test_a_card_payment_with_an_unknown_outcome_ages(conn):
    conn.execute(
        "INSERT INTO payments.payment_attempts (id, kind, capture_method, amount, currency, stripe_payment_method_id, "
        "status, updated_at) "
        "VALUES (%s, 'TOPUP', 'automatic', 700, 'XTS', 'pm_x', 'UNKNOWN', now() - INTERVAL '400 days')",
        (uuid.uuid4(),),
    )
    samples = checks.card_payments(conn)
    assert value(samples, "jwallet_card_attempts_oldest_seconds", status="UNKNOWN") > 399 * 86400
    assert value(samples, "jwallet_card_attempts_open_minor", status="UNKNOWN", currency="XTS") == 700


def test_a_subscription_that_should_have_renewed_is_noticed(conn):
    buyer, plan = uuid.uuid4(), uuid.uuid4()
    conn.execute("INSERT INTO identity.buyer_accounts (buyer_id, email) VALUES (%s, %s)", (buyer, f"{buyer}@x.test"))
    (merchant,) = conn.execute(
        "INSERT INTO onboarding.merchants (id, name) VALUES (gen_random_uuid(), 'X') RETURNING id"
    ).fetchone()
    conn.execute(
        "INSERT INTO subscriptions.plans (id, code, merchant_id, name, amount, currency, period_unit, period_count) "
        "VALUES (%s, %s, %s, 'Pass', 500, 'USD', 'MONTH', 1)",
        (plan, str(plan), merchant),
    )
    before = value(checks.subscriptions(conn), "jwallet_subscriptions_set_aside")
    conn.execute(
        "INSERT INTO subscriptions.subscriptions (id, plan_id, merchant_id, buyer_id, status, method, anchor_at, "
        "period_start, period_end, due_at, set_aside_at) VALUES (gen_random_uuid(), %s, %s, %s, 'ACTIVE', 'WALLET', "
        "now(), now(), now(), now() - INTERVAL '400 days', now())",
        (plan, merchant, buyer),
    )
    samples = checks.subscriptions(conn)
    assert value(samples, "jwallet_subscriptions_oldest_due_seconds") > 399 * 86400
    assert value(samples, "jwallet_subscriptions_set_aside") == before + 1


def test_money_on_its_way_without_a_reason_is_noticed(conn):
    def unexplained():
        # Nothing is said about a currency in which nothing was ever held, as in a new database.
        found = values(checks.clearing(conn), "jwallet_clearing_unexplained_minor", account="held", currency="USD")
        assert len(found) <= 1
        return sum(found)

    conn.execute(
        "INSERT INTO ledger.ledger_accounts (owner_type, owner_id, purpose, currency) "
        "VALUES ('merchant', %s, 'held', 'USD')",
        (nobody := uuid.uuid4(),),
    )
    before = unexplained()
    (account,) = conn.execute("SELECT id FROM ledger.ledger_accounts WHERE owner_id = %s", (nobody,)).fetchone()
    conn.execute("INSERT INTO ledger.balances (ledger_account_id, amount) VALUES (%s, 700)", (account,))
    assert unexplained() == before + 700
    # The right total in the wrong shop's name does not make up for it.
    shop = uuid.uuid4()
    conn.execute(
        "INSERT INTO onboarding.merchants (id, name, status, fee_bps) VALUES (%s, 'spec', 'ACTIVE', 0)", (shop,)
    )
    (journal,) = conn.execute(
        "INSERT INTO ledger.journals (id, kind, reference_type, reference_id) "
        "VALUES (gen_random_uuid(), 'spec', 'spec', gen_random_uuid()) RETURNING id"
    ).fetchone()
    conn.execute(
        "INSERT INTO funds.holds (id, merchant_id, kind, amount, currency, from_available, from_pending, reason, "
        "place_journal_id) VALUES (gen_random_uuid(), %s, 'HOLD', 700, 'USD', 700, 0, 'spec', %s)",
        (shop, journal),
    )
    assert unexplained() == before + 1_400


def test_somebody_waiting_for_a_fraud_decision_is_noticed(conn):
    before = value(checks.fraud(conn), "jwallet_fraud_reviews_waiting")
    conn.execute(
        "INSERT INTO risk.reviews (id, assessment_id, operation, subject, status, score, reasons, amount, currency, "
        "created_at) VALUES (gen_random_uuid(), gen_random_uuid(), 'transfer', %s, 'OPEN', 80, '[]', 500, 'USD', "
        "now() - INTERVAL '400 days')",
        (str(uuid.uuid4()),),
    )
    samples = checks.fraud(conn)
    assert value(samples, "jwallet_fraud_reviews_waiting") == before + 1
    assert value(samples, "jwallet_fraud_reviews_oldest_seconds") > 399 * 86400


def test_bank_topups_late_and_not_in_the_books_are_noticed(conn):
    def read():
        samples = checks.bank_topups(conn)
        names = ("jwallet_bank_advances_difference_minor", "jwallet_bank_advances_minor", "jwallet_wallet_debts")
        return [value(samples, name) for name in names], value(samples, "jwallet_bank_topups_oldest_overdue_seconds")

    (difference, ahead, debts), _ = read()
    buyer = uuid.uuid4()
    conn.execute("INSERT INTO identity.buyer_accounts (buyer_id, email) VALUES (%s, %s)", (buyer, f"{buyer}@x.test"))
    (wallet,) = conn.execute(
        "INSERT INTO wallet.wallets (id, owner_id, currency, ledger_account_id) "
        "VALUES (gen_random_uuid(), %s, 'USD', %s) RETURNING id",
        (buyer, add_account(conn, 0)),
    ).fetchone()
    (attempt,) = conn.execute(
        "INSERT INTO payments.payment_attempts (id, kind, method, capture_method, amount, currency, "
        "stripe_payment_method_id, status) "
        "VALUES (gen_random_uuid(), 'TOPUP', 'BANK', 'automatic', 5000, 'USD', 'pm_x', 'PROCESSING') RETURNING id"
    ).fetchone()
    (account,) = conn.execute(
        "INSERT INTO identity.bank_accounts (buyer_id, stripe_payment_method_id, bank_name, last4, account_type, "
        "fingerprint) VALUES (%s, 'pm_x', 'Harbor Bank', '6789', 'checking', 'fp') RETURNING id",
        (buyer,),
    ).fetchone()
    conn.execute(
        "INSERT INTO wallet.topups (id, wallet_id, payment_attempt_id, amount, currency, method, bank_account_id, "
        "accepted_at, expected_on, advanced) VALUES (gen_random_uuid(), %s, %s, 5000, 'USD', 'BANK', %s, "
        "now() - INTERVAL '400 days', now()::DATE - 390, 700)",
        (wallet, attempt, account),
    )
    conn.execute("INSERT INTO wallet.debts (wallet_id, amount, currency) VALUES (%s, 300, 'USD')", (wallet,))
    counts, late = read()
    assert counts == [difference + 700, ahead + 700, debts + 1]
    assert late > 388 * 86400


def test_an_unapplied_stripe_event_is_a_backlog_until_applied(conn):
    event = f"evt_{uuid.uuid4().hex}"
    conn.execute(
        "INSERT INTO integration.stripe_events (stripe_event_id, type, object_id, payload, received_at) "
        "VALUES (%s, 'charge.refunded', 'ch_x', '{}', now() - INTERVAL '400 days')",
        (event,),
    )
    assert value(checks.stripe_events(conn), "jwallet_stripe_events_oldest_unapplied_seconds") > 399 * 86400
    conn.execute("UPDATE integration.stripe_events SET applied_at = now() WHERE stripe_event_id = %s", (event,))
    assert value(checks.stripe_events(conn), "jwallet_stripe_events_oldest_unapplied_seconds") < 399 * 86400


def test_drift_found_by_the_integrity_job_is_reported(conn):
    before = sum(values(checks.recon(conn), "jwallet_recon_open_exceptions", kind="drift"))
    (run,) = conn.execute(
        "INSERT INTO recon.runs (run_type, idempotency_key) VALUES ('ledger_integrity', %s) RETURNING id",
        (uuid.uuid4().hex,),
    ).fetchone()
    conn.execute("INSERT INTO recon.exceptions (run_id, kind, reference) VALUES (%s, 'drift', 'journal:x')", (run,))
    assert sum(values(checks.recon(conn), "jwallet_recon_open_exceptions", kind="drift")) == before + 1


@pytest.fixture
def pool():
    with db.pool(MONITOR_URL, max_size=4) as connections:
        yield connections


def test_every_check_works_as_the_monitor_role(pool):
    monitor = Monitor(pool)
    for check in checks.CHECKS:
        monitor.run_check(check)
    text = monitor.render()
    assert text.count("jwallet_monitor_check_success{") == len(checks.CHECKS)
    assert 'jwallet_monitor_check_success{check="ledger"} 1' in text
    assert "} 0\n" not in "".join(
        line + "\n" for line in text.splitlines() if line.startswith("jwallet_monitor_check_success")
    )
    assert monitor.ready()


def test_a_failing_check_drops_its_old_numbers(pool):
    good = checks.Check("stripe_events", 15, checks.stripe_events)
    monitor = Monitor(pool, checks=(good,))
    monitor.run_check(good)
    assert "jwallet_stripe_events_unapplied" in monitor.render()
    monitor.run_check(checks.Check("stripe_events", 15, lambda conn: conn.execute("SELECT nonsense")))
    text = monitor.render()
    assert "jwallet_stripe_events_unapplied" not in text
    assert 'jwallet_monitor_check_success{check="stripe_events"} 0' in text


@pytest.mark.parametrize(
    "table", ["integration.stripe_events", "payments.payment_attempts", "cases.disputes", "identity.buyer_profiles"]
)
def test_the_monitor_role_cannot_read_the_tables_behind_the_views(table):
    with psycopg.connect(MONITOR_URL) as connection, pytest.raises(psycopg.errors.InsufficientPrivilege):
        connection.execute(f"SELECT * FROM {table} LIMIT 1")


def test_a_clean_up_rule_that_has_not_run_for_days_shows_its_age(conn):
    conn.execute("DELETE FROM personal_data.cleanups")
    assert value(checks.data_cleanup(conn), "jwallet_data_cleanup_oldest_seconds") == 0
    conn.execute(
        "INSERT INTO personal_data.cleanups (rule, ran_at) VALUES "
        "('fresh_rule', now()), ('stuck_rule', now() - INTERVAL '3 days')"
    )
    assert value(checks.data_cleanup(conn), "jwallet_data_cleanup_oldest_seconds") == pytest.approx(3 * 86400, abs=60)


def test_an_event_kept_from_kafka_is_counted_until_it_is_let_through(conn):
    before = value(checks.held_events(conn), "jwallet_events_held")
    (event,) = conn.execute(
        "INSERT INTO integration.outbox (topic, partition_key, event_type, payload) "
        "VALUES ('held:jwallet.payments.v1', 'k', 'order.paid', '{}') RETURNING event_id"
    ).fetchone()
    assert value(checks.held_events(conn), "jwallet_events_held") == before + 1
    conn.execute("UPDATE integration.outbox SET topic = 'jwallet.payments.v1' WHERE event_id = %s", (event,))
    assert value(checks.held_events(conn), "jwallet_events_held") == before
