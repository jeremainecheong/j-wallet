"""Races and replays on the money paths below the public API: split funding,
wallet top-ups, merchant holds and disputes. Each path must move money once
however its requests are duplicated or interleaved."""

import json
import os
import subprocess
import threading
import uuid
from concurrent.futures import ThreadPoolExecutor

from conftest import chaos, wait_for
from jwallet_loadgen import proto
from jwallet_loadgen.core import ORDERS, Core, Outcome

FUNDING = "/jwallet.core.v1.FundingService/"
FUNDS = "/jwallet.core.v1.FundsService/"
USD = "USD"


def call(core, method: str, fields: dict) -> tuple[Outcome, dict]:
    attempted = core.submit(method, proto.encode(fields), max_attempts=30)
    return attempted.outcome, proto.decode(attempted.reply.body) if attempted.reply.ok else {"error": attempted.reply}


def idem(actor: str, key: str | None = None) -> dict:
    return proto.idempotency(actor, key or str(uuid.uuid4()))


def race(n: int, fn):
    barrier = threading.Barrier(n)

    def go(i):
        barrier.wait()
        return fn(i)

    with ThreadPoolExecutor(max_workers=n) as ex:
        return list(ex.map(go, range(n)))


def start_workflow(temporal, run: dict) -> None:
    """Starts PaymentWorkflow for a CardAttemptToRun, as the (missing) caller would."""
    amount = proto.Money.parse(run.get(3, b""))
    workflow_input = {
        "attempt_id": proto.text(run, 1),
        "order_id": proto.text(run, 2) or None,
        "kind": proto.text(run, 6),
        "amount_minor": amount.amount_minor,
        "currency": amount.currency,
        "capture_method": proto.text(run, 4),
        "stripe_payment_method_id": proto.text(run, 5),
    }
    subprocess.run(
        [*temporal, "workflow", "start", "--address", chaos.TEMPORAL_ADDRESS, "--task-queue", "jwallet-core",
         "--type", "PaymentWorkflow", "--workflow-id", f"card-payment-{workflow_input['attempt_id']}",
         "--input", json.dumps(workflow_input)],
        check=True, capture_output=True,
    )  # fmt: skip


def merchant_balances(core, merchant_id: str) -> dict[str, int]:
    _, f = call(core, FUNDS + "GetMerchantBalances", {1: merchant_id, 2: USD})
    return {
        name: proto.Money.parse(f.get(n, b"")).amount_minor
        for n, name in ((1, "pending"), (2, "available"), (3, "held"), (4, "reserved"), (5, "total"))
    }


def wallet_paid_merchant(core, actor: str, amount: int) -> str:
    """A merchant with `amount` pending, paid from a buyer wallet (no Stripe)."""
    merchant = core.create_merchant(actor, str(uuid.uuid4()), "stress merchant", 0)
    [buyer] = chaos.funded_wallets(core, actor, 1, amount)
    order = core.create_order(actor, str(uuid.uuid4()), merchant, proto.Money(amount, USD))
    paid = core.submit(ORDERS + "PayWithWallet", proto.pay_with_wallet(actor, str(uuid.uuid4()), order, buyer))
    assert paid.outcome is Outcome.COMMITTED
    return merchant


# --- holds -------------------------------------------------------------------------


def test_racing_holds_keep_every_cent_accounted_for(core, db, actor):
    """Holds never fail for lack of funds (pending may go negative, by design),
    so twelve racing holds of 1000 on 5000 all land, and nothing is lost:
    available is used first and never goes negative, the total is unchanged."""
    merchant = wallet_paid_merchant(core, actor, 5_000)
    results = race(
        12,
        lambda i: call(core, FUNDS + "PlaceHold", {1: idem(actor), 2: merchant, 3: proto.Money(1_000, USD).wire(),
                                                    4: "stress", 5: 1}),
    )  # fmt: skip
    assert all(o is Outcome.COMMITTED for o, _ in results), results
    assert len({proto.text(f, 1) for _, f in results}) == 12
    b = merchant_balances(core, merchant)
    assert b["available"] >= 0, b
    assert (b["held"], b["pending"] + b["available"], b["total"]) == (12_000, -7_000, 5_000), b


def test_replayed_hold_releases_release_once(core, db, actor):
    merchant = wallet_paid_merchant(core, actor, 3_000)
    _, hold = call(core, FUNDS + "PlaceHold", {1: idem(actor), 2: merchant, 3: proto.Money(2_000, USD).wire(),
                                                4: "stress", 5: 1})  # fmt: skip
    hold_id = proto.text(hold, 1)
    results = race(10, lambda i: call(core, FUNDS + "ReleaseHold", {1: idem(actor), 2: hold_id}))
    journals = {proto.text(f, 2) for o, f in results if o is Outcome.COMMITTED}
    assert len(journals) <= 1, "a hold was released twice"
    b = merchant_balances(core, merchant)
    assert (b["held"], b["total"]) == (0, 3_000), b


# --- split funding -----------------------------------------------------------------------


def split_order(core, actor, wallet_balance: int, order_amount: int):
    merchant = core.create_merchant(actor, str(uuid.uuid4()), "stress merchant", 290)
    buyer_id = str(uuid.uuid4())
    wallet = core.open_wallet(buyer_id, USD)
    core.fund_for_test(actor, str(uuid.uuid4()), wallet, proto.Money(wallet_balance, USD))
    order = core.create_order(actor, str(uuid.uuid4()), merchant, proto.Money(order_amount, USD))
    outcome, approved = call(
        core,
        FUNDING + "ApproveFundingPlan",
        {1: idem(actor), 2: order, 3: buyer_id, 4: wallet, 5: wallet_balance, 6: "pm_card_bypassPending",
         7: order_amount - wallet_balance},
    )  # fmt: skip
    assert outcome is Outcome.COMMITTED, approved
    return order, wallet


def test_racing_split_executions_run_the_plan_once(core, db, actor, temporal, fake):
    order, wallet = split_order(core, actor, 600, 1_000)
    results = race(8, lambda i: call(core, FUNDING + "ExecuteFundingPlan", {1: idem(actor), 2: order}))
    runs = {proto.text(proto.decode(f[2]), 1) for o, f in results if o is Outcome.COMMITTED and f.get(2)}
    assert len(runs) == 1, f"{len(runs)} card attempts for one split plan"
    [first] = [f for o, f in results if o is Outcome.COMMITTED and f.get(2)][:1]
    start_workflow(temporal, proto.decode(first[2]))

    def paid():
        (n,) = db.execute("SELECT count(*) FROM payments.payments WHERE order_id = %s", (order,)).fetchone()
        return n >= 2

    assert wait_for(paid, timeout=90), "split payment never completed"
    # One payments row per leg, by design: the wallet's 600 and the card's 400.
    legs = db.execute(
        "SELECT method, amount FROM payments.payments WHERE order_id = %s ORDER BY method", (order,)
    ).fetchall()
    assert [tuple(r) for r in legs] == [("CARD", 400), ("WALLET", 600)], legs
    assert core.balance(wallet).amount_minor == 0


def test_split_plan_fails_cleanly_when_the_wallet_is_drained_first(core, db, actor):
    order, wallet = split_order(core, actor, 600, 1_000)
    [sink] = chaos.funded_wallets(core, actor, 1, 0)
    drained = core.submit(
        "/jwallet.core.v1.WalletService/Transfer",
        proto.transfer(actor, str(uuid.uuid4()), wallet, sink, proto.Money(600, USD)),
    )
    assert drained.outcome is Outcome.COMMITTED
    outcome, executed = call(core, FUNDING + "ExecuteFundingPlan", {1: idem(actor), 2: order})
    assert outcome is not Outcome.COMMITTED or proto.text(proto.decode(executed.get(1, b"")), 8) == "FAILED", executed
    (attempts,) = db.execute("SELECT count(*) FROM payments.payment_attempts WHERE order_id = %s", (order,)).fetchone()
    assert attempts == 0, "a card leg ran for a plan that could not be honoured"
    assert core.balance(wallet).amount_minor == 0 and core.balance(sink).amount_minor == 600


# --- top-ups -------------------------------------------------------------------------------


def test_top_ups_raced_and_replayed_credit_each_once(core, db, actor, temporal, fake):
    wallet = core.open_wallet(str(uuid.uuid4()), USD)
    keys = [str(uuid.uuid4()) for _ in range(5)]
    # Each top-up sent 3 times at once with its own key: 15 requests, 5 top-ups.
    results = race(
        15,
        lambda i: call(core, FUNDING + "StartTopup", {1: idem(actor, keys[i % 5]), 2: wallet,
                                                      3: proto.Money(1_000, USD).wire(), 4: "pm_card_bypassPending"}),
    )  # fmt: skip
    assert all(o is Outcome.COMMITTED for o, _ in results), results
    by_key: dict[str, set[str]] = {}
    runs = {}
    for i, (_, f) in enumerate(results):
        topup = proto.decode(f[1])
        by_key.setdefault(keys[i % 5], set()).add(proto.text(topup, 1))
        if f.get(2):
            run = proto.decode(f[2])
            runs[proto.text(run, 1)] = run
    assert all(len(ids) == 1 for ids in by_key.values()), "one key produced two top-ups"
    assert len(runs) == 5
    for run in runs.values():
        start_workflow(temporal, run)
    assert wait_for(lambda: core.balance(wallet).amount_minor == 5_000, timeout=120), core.balance(wallet)
    # Replays after completion change nothing.
    for key in keys:
        call(core, FUNDING + "StartTopup", {1: idem(actor, key), 2: wallet, 3: proto.Money(1_000, USD).wire(),
                                             4: "pm_card_bypassPending"})  # fmt: skip
    assert core.balance(wallet).amount_minor == 5_000


# --- disputes ------------------------------------------------------------------------------


def test_duplicated_dispute_events_open_one_case_and_debit_once(core, db, actor, temporal, fake):
    merchant = core.create_merchant(actor, str(uuid.uuid4()), "stress merchant", 290)
    [attempt] = chaos.start_card_payments(core, temporal, actor, merchant, 1, amount=2_500)
    assert chaos.wait_until_final(core, [attempt])[attempt["attempt_id"]] == "CAPTURED"
    intent = core.card_payment(attempt["attempt_id"])["payment_intent_id"]
    _, pi = fake.stripe("GET", f"/v1/payment_intents/{intent}")
    charge = pi["latest_charge"] if isinstance(pi["latest_charge"], str) else pi["latest_charge"]["id"]
    fake.control("POST", f"charges/{charge}/dispute")
    fake.control("POST", "webhooks/flush", {"timeout": 30})

    def stored_dispute_events():
        return [
            r[0]
            for r in db.execute(
                "SELECT stripe_event_id FROM integration.stripe_events WHERE type LIKE 'charge.dispute.%%' "
                "AND payload::STRING LIKE %s",
                (f"%{charge}%",),
            ).fetchall()
        ]

    assert wait_for(lambda: len(stored_dispute_events()) > 0, timeout=60), "no dispute event reached stripe-bridge"
    for event_id in stored_dispute_events():
        fake.control("POST", "webhooks/replay", {"event_id": event_id, "times": 4, "shuffle": True})
    fake.control("POST", "webhooks/flush", {"timeout": 30})

    def applied():
        (pending,) = db.execute(
            "SELECT count(*) FROM integration.stripe_events WHERE stripe_event_id = ANY(%s) AND applied_at IS NULL",
            (stored_dispute_events(),),
        ).fetchone()
        return pending == 0

    assert wait_for(applied, timeout=90), "dispute events never applied"
    cases = db.execute("SELECT id FROM cases.disputes WHERE stripe_charge_id = %s", (charge,)).fetchall()
    assert len(cases) == 1, f"{len(cases)} dispute cases for one Stripe dispute"
    (debits,) = db.execute(
        "SELECT count(*) FROM ledger.journals WHERE reference_id = %s::UUID AND kind LIKE 'dispute%%'", (cases[0][0],)
    ).fetchone()
    assert debits <= 2, f"{debits} dispute journals"  # at most the debit and its fee


# --- payouts -----------------------------------------------------------------------------

PAYOUTS = "/jwallet.core.v1.PayoutsService/"


def available_merchant(core, actor, amount: int) -> str:
    """A merchant with `amount` available: paid from a wallet, then released."""
    merchant = wallet_paid_merchant(core, actor, amount)
    outcome, _ = call(core, FUNDS + "RunReleases", {1: USD, 2: 0})
    assert outcome is Outcome.COMMITTED
    assert merchant_balances(core, merchant)["available"] == amount
    return merchant


def create_payout(core, actor, merchant, key=None):
    # Core takes payouts only from the orchestrator, whose workflow starts them.
    token = os.environ.get("CORE_TOKEN_ORCHESTRATOR", "local-only-orchestrator-caller-token")
    orchestrator = Core(core.target, token=token)
    return call(orchestrator, PAYOUTS + "CreatePayout", {1: idem(actor, key), 2: merchant, 3: USD, 4: 1})


def test_racing_payouts_pay_the_balance_out_once(core, db, actor):
    merchant = available_merchant(core, actor, 4_000)
    results = race(10, lambda i: create_payout(core, actor, merchant))
    assert all(o is Outcome.COMMITTED for o, _ in results), results
    paid = {proto.text(proto.decode(f[1]), 1): proto.Money.parse(proto.decode(f[1])[4]).amount_minor
            for _, f in results if f.get(1)}  # fmt: skip
    assert list(paid.values()) == [4_000], paid
    rows = db.execute("SELECT count(*), coalesce(sum(amount), 0) FROM funds.payouts WHERE merchant_id = %s",
                      (merchant,)).fetchone()  # fmt: skip
    assert tuple(rows) == (1, 4_000), rows
    assert merchant_balances(core, merchant)["available"] == 0


def test_a_replayed_payout_returns_the_same_payout(core, db, actor):
    merchant = available_merchant(core, actor, 2_500)
    key = str(uuid.uuid4())
    results = race(6, lambda i: create_payout(core, actor, merchant, key))
    ids = {proto.text(proto.decode(f[1]), 1) for o, f in results if o is Outcome.COMMITTED and f.get(1)}
    assert len(ids) == 1, ids
    _, again = create_payout(core, actor, merchant, key)
    assert proto.text(proto.decode(again[1]), 1) in ids


def test_payout_racing_holds_never_spends_available_twice(core, db, actor):
    merchant = available_merchant(core, actor, 3_000)

    def go(i):
        if i % 2:
            return "payout", create_payout(core, actor, merchant)
        hold = {1: idem(actor), 2: merchant, 3: proto.Money(1_000, USD).wire(), 4: "stress", 5: 1}
        return "hold", call(core, FUNDS + "PlaceHold", hold)

    results = race(8, go)
    assert all(r[1][0] is Outcome.COMMITTED for r in results), results
    paid_out = sum(proto.Money.parse(proto.decode(f[1])[4]).amount_minor
                   for kind, (_, f) in results if kind == "payout" and f.get(1))  # fmt: skip
    held_from_available = db.execute(
        "SELECT coalesce(sum(from_available), 0) FROM funds.holds WHERE merchant_id = %s", (merchant,)
    ).fetchone()[0]
    assert paid_out + held_from_available == 3_000, (paid_out, held_from_available)
    b = merchant_balances(core, merchant)
    assert b["available"] == 0 and b["held"] == 4_000, b
