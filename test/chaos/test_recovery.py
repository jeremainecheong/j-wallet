"""Work whose workflow is gone: it finishes by itself, and still happens once.

Core commits first and a Temporal workflow does the rest, so a crash at the
wrong moment leaves a row in core that nobody is carrying. Each test makes such
a row, or loses the one webhook that would have told J-Wallet something, and
then lets recovery work: RecoverySweepWorkflow, which the recovery-sweep
schedule runs every five minutes, or stripe-bridge's search for undelivered
events. The tests run the sweep themselves and make rows look old in the
database, so they need ADMIN_DATABASE_URL.
"""

import json
import os
import time
import uuid

import psycopg
import pytest
from conftest import (
    CAPTURED,
    ONCE,
    USD,
    card_effects,
    new_card_attempts,
    run_temporal,
    start_card_payments,
    wait_for,
    wait_until_final,
    workflow_status,
)

ADMIN_URL = os.environ.get("ADMIN_DATABASE_URL")
BACKFILL_WITHIN = os.environ.get("CHAOS_BACKFILL_WITHIN")
ORDER_INTENT_AUTHORIZE = 2
PAYMENT_INTENTS = {"method": "POST", "path_prefix": "/v1/payment_intents"}


@pytest.fixture(scope="module")
def admin():
    if not ADMIN_URL:
        pytest.skip("set ADMIN_DATABASE_URL to age rows")
    with psycopg.connect(ADMIN_URL, autocommit=True) as conn:
        yield conn


@pytest.fixture
def merchant(core, actor):
    return core.create_merchant(actor, str(uuid.uuid4()), "recovery merchant", 290)


def sweep(temporal):
    """One run of what the recovery-sweep schedule starts; everything a second old counts as stuck."""
    time.sleep(1.2)
    run_temporal(
        temporal,
        "execute",
        *("--type", "RecoverySweepWorkflow", "--task-queue", "jwallet-core"),
        *("--workflow-id", f"recovery-sweep-{uuid.uuid4()}", "--input", json.dumps({"min_age_seconds": 1})),
    )


def kill_workflow(temporal, workflow_id):
    run_temporal(temporal, "terminate", "-w", workflow_id, "--reason", "chaos")


def age(admin, table, row_id, interval):
    admin.execute(
        f"UPDATE {table} SET created_at = created_at - %s::INTERVAL, updated_at = updated_at - %s::INTERVAL "
        "WHERE id = %s",
        (interval, interval, row_id),
    )


def slow(fake, match, seconds):
    fake.control("POST", "faults", {"match": match, "action": "delay", "delay_ms": seconds * 1000, "count": 10})


def count_calls(fake, match):
    """Counts matching Stripe calls from now on, without disturbing them."""
    fake.control("DELETE", "faults")
    fake.control("POST", "faults", {"match": match, "action": "delay", "delay_ms": 0, "count": 1000})
    return lambda: sum(rule["fired"] for rule in fake.control("GET", "faults")["rules"])


def test_payments_whose_workflow_never_started(core, db, fake, temporal, actor, merchant):
    """edge_api died between core's commit and the workflow start."""
    attempts = new_card_attempts(core, actor, merchant, 3)
    sweep(temporal)
    sweep(temporal)  # finds them running or done; must not add anything
    assert set(wait_until_final(core, attempts).values()) == {CAPTURED}
    for attempt in attempts:
        assert card_effects(db, fake, attempt["attempt_id"]) == ONCE


def test_payment_resumed_days_later_is_found_and_not_charged_again(core, db, fake, temporal, actor, merchant, admin):
    """The workflow died while Stripe was charging, and Stripe has since forgotten the idempotency key."""
    fake.control("POST", "webhooks/faults", {"drop_rate": 1.0})  # no webhook will tell core either
    slow(fake, PAYMENT_INTENTS, 3)
    [attempt] = start_card_payments(core, temporal, actor, merchant, 1)
    time.sleep(1.5)
    kill_workflow(temporal, f"card-payment-{attempt['attempt_id']}")
    time.sleep(3)
    assert core.card_payment(attempt["attempt_id"])["status"] == "PENDING"
    age(admin, "payments.payment_attempts", attempt["attempt_id"], "2 days")

    creates = count_calls(fake, PAYMENT_INTENTS)
    sweep(temporal)

    assert wait_until_final(core, [attempt]) == {attempt["attempt_id"]: CAPTURED}
    assert creates() == 0, "asked Stripe to create a payment it may already have made"
    assert card_effects(db, fake, attempt["attempt_id"]) == ONCE


def test_payment_that_never_reached_stripe_fails_and_the_order_can_be_paid(
    core, db, fake, temporal, actor, merchant, admin
):
    [attempt] = new_card_attempts(core, actor, merchant, 1)
    age(admin, "payments.payment_attempts", attempt["attempt_id"], "2 days")
    creates = count_calls(fake, PAYMENT_INTENTS)
    sweep(temporal)
    assert wait_until_final(core, [attempt]) == {attempt["attempt_id"]: "FAILED"}
    assert creates() == 0, "charged a buyer two days after they left"

    again = core.start_card_payment(actor, str(uuid.uuid4()), attempt["order_id"], "pm_card_bypassPending")
    sweep(temporal)
    assert wait_until_final(core, [again]) == {again["attempt_id"]: CAPTURED}
    assert card_effects(db, fake, again["attempt_id"]) == ONCE


def test_authorized_payment_is_watched_again(core, fake, temporal, actor, merchant, admin):
    """An authorization nobody watches would never be captured, voided or released."""
    [attempt] = start_card_payments(
        core, temporal, actor, merchant, 1, method="pm_card_visa", intent=ORDER_INTENT_AUTHORIZE
    )
    attempt_id, workflow_id = attempt["attempt_id"], f"card-payment-{attempt['attempt_id']}"
    assert wait_for(lambda: core.card_payment(attempt_id)["status"] == "AUTHORIZED")
    kill_workflow(temporal, workflow_id)
    age(admin, "payments.payment_attempts", attempt_id, "2 hours")

    sweep(temporal)

    assert workflow_status(temporal, workflow_id).endswith("RUNNING")
    run_temporal(temporal, "signal", "-w", workflow_id, "--name", "cancel", "--input", "{}")
    assert wait_until_final(core, [attempt]) == {attempt_id: "CANCELED"}


@pytest.mark.parametrize("workflow", ["never started", "died while Stripe was refunding"])
def test_refund_happens_once(core, db, fake, temporal, actor, merchant, workflow):
    [attempt] = start_card_payments(core, temporal, actor, merchant, 1)
    wait_until_final(core, [attempt])
    refund_id = core.refund_order(actor, str(uuid.uuid4()), attempt["order_id"])
    intent = core.card_payment(attempt["attempt_id"])["payment_intent_id"]

    if workflow != "never started":
        fake.control("POST", "webhooks/faults", {"drop_rate": 1.0})
        slow(fake, {"method": "POST", "path_prefix": "/v1/refunds"}, 3)
        run_temporal(
            temporal,
            "start",
            *("--type", "RefundWorkflow", "--task-queue", "jwallet-core", "--workflow-id", f"refund-{refund_id}"),
            *("--input", json.dumps({"refund_id": refund_id, "payment_intent_id": intent, "amount_minor": 4_200})),
        )
        time.sleep(1.5)
        kill_workflow(temporal, f"refund-{refund_id}")
        time.sleep(3)

    sweep(temporal)

    def status():
        return db.execute("SELECT status FROM payments.refunds WHERE id = %s", (refund_id,)).fetchone()[0]

    assert wait_for(lambda: status() == "SUCCEEDED", timeout=60), status()
    _, listed = fake.stripe("GET", "/v1/refunds", {"payment_intent": intent})
    assert [refund["amount"] for refund in listed["data"]] == [4_200]


def test_payout_whose_workflow_died_ends_with_the_money_in_one_place(core, db, fake, temporal, actor, merchant):
    """Killed while the transfer is in flight. Stripe does not know this merchant's test account and refuses
    the transfer, so the resumed payout must return the money to the merchant, once."""
    attempts = start_card_payments(core, temporal, actor, merchant, 1)
    wait_until_final(core, attempts)

    def available():
        row = db.execute(
            "SELECT b.amount FROM ledger.ledger_accounts a JOIN ledger.balances b ON b.ledger_account_id = a.id "
            "WHERE a.owner_id = %s AND a.purpose = 'available' AND a.currency = %s",
            (merchant, USD),
        ).fetchone()
        return row[0] if row else 0

    def payout():
        return db.execute(
            "SELECT id, status, amount FROM funds.payouts WHERE merchant_id = %s ORDER BY created_at", (merchant,)
        ).fetchall()

    run_temporal(
        temporal,
        "execute",
        *("--type", "FundReleases", "--task-queue", "jwallet-core", "--workflow-id", f"release-{uuid.uuid4()}"),
        *("--input", json.dumps({"currency": USD, "settle_delay_seconds": 0})),
    )
    before = available()
    assert before > 0

    slow(fake, {"method": "GET", "path_prefix": "/v1/transfers"}, 3)
    workflow_id = f"payout-{merchant}-USD-chaos"
    run_temporal(
        temporal,
        "start",
        *("--type", "PayoutWorkflow", "--task-queue", "jwallet-core", "--workflow-id", workflow_id),
        *("--input", json.dumps({"merchant_id": merchant, "currency": USD, "minimum_minor": 1})),
    )
    assert wait_for(lambda: len(payout()) == 1)
    kill_workflow(temporal, workflow_id)
    assert available() == 0
    fake.control("DELETE", "faults")

    sweep(temporal)
    sweep(temporal)

    assert wait_for(lambda: payout()[0][1] == "RELEASED", timeout=60), payout()
    assert len(payout()) == 1
    assert available() == before


@pytest.mark.skipif(not BACKFILL_WITHIN, reason="set CHAOS_BACKFILL_WITHIN (and run stripe-bridge's sweeper)")
def test_dispute_whose_webhook_never_arrived(core, db, fake, temporal, actor, merchant):
    """Only a webhook ever tells J-Wallet about a new dispute. Stripe fails to deliver every one of them."""
    fake.control("POST", "webhooks/faults", {"drop_rate": 1.0})
    [attempt] = start_card_payments(core, temporal, actor, merchant, 1, method="pm_card_createDispute")
    assert wait_until_final(core, [attempt]) == {attempt["attempt_id"]: CAPTURED}
    intent = core.card_payment(attempt["attempt_id"])["payment_intent_id"]

    def case():
        return db.execute(
            "SELECT stripe_dispute_id, status FROM cases.disputes WHERE stripe_payment_intent_id = %s", (intent,)
        ).fetchone()

    assert wait_for(lambda: case() is not None, timeout=float(BACKFILL_WITHIN), every=0.5), "nobody noticed the dispute"
    dispute_id, status = case()
    assert status == "NEEDS_RESPONSE"
    assert workflow_status(temporal, f"dispute-{dispute_id}").endswith("RUNNING")
    sources = db.execute("SELECT DISTINCT source FROM integration.stripe_events WHERE object_id = %s", (dispute_id,))
    assert sources.fetchall() == [("backfill",)]
