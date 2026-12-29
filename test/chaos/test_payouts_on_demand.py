"""Shops paying themselves out while everything around them goes wrong.

A crowd of team members ask for payouts at the same moments as the daily run,
some banks turn instant payouts down, and core, the workers, the database or
Temporal die in the middle. Afterwards every shop's money is in exactly one
place, to the cent, and Stripe agrees: one payout that landed for each one
J-Wallet calls paid, none for one it took back.

The shops give 10% back as rewards. What they have set aside for their regulars
is still theirs, but it is in no balance a payout may take from.

Needs ADMIN_DATABASE_URL (it gives test shops a real account at the Stripe
fake), STRIPE_FAKE_URL and CHAOS_TEMPORAL_CLI. Each crash also needs its own
command: CHAOS_CORE_*_CMD, CHAOS_WORKERS_*_CMD, CHAOS_DATABASE_RESTART_CMD,
CHAOS_TEMPORAL_RESTART_CMD.
"""

import json
import os
import subprocess
import threading
import time
import uuid
from collections import Counter
from concurrent.futures import ThreadPoolExecutor
from dataclasses import dataclass

import psycopg
import pytest
from conftest import USD, funded_wallets, run_temporal, wait_for
from jwallet_loadgen import proto, verify
from jwallet_loadgen.core import FUNDS, ORDERS, Core, Outcome

ADMIN_URL = os.environ.get("ADMIN_DATABASE_URL")
PAYOUTS = "/jwallet.core.v1.PayoutsService/"
REWARDS = "/jwallet.core.v1.RewardsService/"
STANDARD, INSTANT = 1, 2
SHOPS = int(os.environ.get("CHAOS_PAYOUT_SHOPS", "24"))
START, PROOF = 11_000, 1_000
SECOND_SALE = 1_000  # part of START, on an order of its own
FINAL = {"PAID", "RELEASED"}
CRASHES = {
    "core": ["CHAOS_CORE_KILL_CMD", "CHAOS_CORE_START_CMD"],
    "workers": ["CHAOS_WORKERS_KILL_CMD", "CHAOS_WORKERS_START_CMD"],
    "database": ["CHAOS_DATABASE_RESTART_CMD"],
    "temporal": ["CHAOS_TEMPORAL_RESTART_CMD"],
}


@dataclass(frozen=True)
class Shop:
    merchant: str
    account: str
    regular: str  # a wallet that has been here twice and has money left
    second_order: str


def query(sql, args=()):
    """A connection per question: the tests restart the database."""
    with psycopg.connect(ADMIN_URL, autocommit=True, connect_timeout=5) as conn:
        cursor = conn.execute(sql, args)
        return cursor.fetchall() if cursor.description else []


@pytest.fixture
def quick_banks(fake):
    """Standard payouts land at once and instant ones after two seconds."""
    before = fake.control("GET", "config")
    fake.control("POST", "config", {"payout_days": 0, "instant_payout_seconds": 2})
    fake.control("POST", "balance_transactions", {"type": "topup", "amount": 100_000_000})
    yield fake
    fake.control("POST", "config", {k: before[k] for k in ("payout_days", "instant_payout_seconds")})


@pytest.fixture
def shops(core, actor, quick_banks, temporal):
    if not ADMIN_URL:
        pytest.skip("set ADMIN_DATABASE_URL to open shops with a bank account")
    opened = [open_shop(core, actor, quick_banks) for _ in range(SHOPS)]
    release = core.submit(FUNDS + "RunReleases", proto.encode({1: USD, 2: 0}), max_attempts=30)
    assert release.outcome is Outcome.COMMITTED
    # Instant payouts open once a regular one has reached the bank.
    for shop in opened:
        assert ask(core, shop, PROOF, STANDARD).outcome is Outcome.COMMITTED
    sweep(temporal)
    assert wait_for(lambda: settled(opened), timeout=90, every=0.5), statuses(opened)
    assert statuses(opened) == {"PAID": SHOPS}
    return opened


def open_shop(core, actor, fake) -> Shop:
    """A verified shop that sold for START, gives rewards, and has a bank account at Stripe."""
    merchant = core.create_merchant(actor, str(uuid.uuid4()), "payout chaos shop", 0)
    cashback = {2: "CASHBACK", 3: USD, 6: 1_000, 8: 12}
    terms = proto.encode({1: merchant, 2: actor, 3: proto.encode(cashback)})
    assert as_edge(core).submit(REWARDS + "SetRewardProgram", terms).outcome is Outcome.COMMITTED
    status, account = fake.stripe(
        "POST", "/v1/accounts", {"type": "express", "country": "US", "capabilities": {"transfers": {"requested": True}}}
    )
    assert status == 200, account
    acct = account["id"]
    query("UPDATE onboarding.connected_accounts SET stripe_account_id = %s WHERE merchant_id = %s", (acct, merchant))
    [bank] = fake.control("POST", f"accounts/{acct}/verify", {})["external_accounts"]["data"]
    query(
        "UPSERT INTO onboarding.payout_accounts (merchant_id, external_account_id, kind, name, last4, instant, "
        "fingerprint, since, changed_at) VALUES (%s, %s, 'bank_account', %s, %s, true, %s, "
        "now() - INTERVAL '1 hour', NULL)",
        (merchant, bank["id"], bank["bank_name"], bank["last4"], bank["fingerprint"]),
    )
    [wallet] = funded_wallets(core, actor, 1, 50_000)
    order(core, actor, merchant, wallet, START - SECOND_SALE)
    return Shop(merchant, acct, wallet, order(core, actor, merchant, wallet, SECOND_SALE))


def order(core, actor, merchant, wallet, amount, reward=0) -> str:
    """Sells something to a buyer who pays from their balance, and with this much of their reward."""
    order_id = core.create_order(actor, str(uuid.uuid4()), merchant, proto.Money(amount, USD))
    payment = proto.encode({1: proto.idempotency(actor, str(uuid.uuid4())), 2: order_id, 3: wallet, 4: reward})
    paid = core.submit(ORDERS + "PayWithWallet", payment, give_up_after_s=240)
    assert paid.outcome is Outcome.COMMITTED, paid
    return order_id


def as_edge(core) -> Core:
    return Core(core.target, token=os.environ.get("CORE_TOKEN_EDGE_API", "local-only-edge-api-caller-token"))


def fee(gross: int, method: int) -> int:
    return max((gross * 150 + 5_000) // 10_000, 50) if method == INSTANT else 0


def ask(core, shop, gross, method, key=None, patience=240):
    fields = {
        1: proto.idempotency(f"merchant:{shop.merchant}", key or str(uuid.uuid4())),
        2: shop.merchant,
        3: proto.Money(gross, USD).wire(),
        4: method,
        5: fee(gross, method),
    }
    return core.submit(PAYOUTS + "RequestPayout", proto.encode(fields), give_up_after_s=patience)


def daily_run(core, shop):
    """What the schedule asks core for. Only the orchestrator may."""
    token = os.environ.get("CORE_TOKEN_ORCHESTRATOR", "local-only-orchestrator-caller-token")
    key = proto.idempotency("orchestrator", f"payout-{shop.merchant}-USD-chaos")
    payload = proto.encode({1: key, 2: shop.merchant, 3: USD, 4: 1})
    return Core(core.target, token=token).submit(PAYOUTS + "CreatePayout", payload, give_up_after_s=240)


def hold(core, actor, shop, amount):
    fields = {1: proto.idempotency(actor, str(uuid.uuid4())), 2: shop.merchant, 3: proto.Money(amount, USD).wire(),
              4: "chaos", 5: 1}  # fmt: skip
    return core.submit(FUNDS + "PlaceHold", proto.encode(fields), give_up_after_s=240)


def sweep(temporal):
    """What the recovery-sweep schedule runs; everything a second old counts as stuck."""
    time.sleep(1.2)
    run_temporal(
        temporal,
        "start",
        *("--type", "RecoverySweepWorkflow", "--task-queue", "jwallet-core"),
        *("--workflow-id", f"recovery-sweep-{uuid.uuid4()}", "--input", json.dumps({"min_age_seconds": 1})),
    )


def merchants(shops):
    return [s.merchant for s in shops]


def statuses(shops) -> Counter:
    rows = query("SELECT status FROM funds.payouts WHERE merchant_id = ANY(%s::UUID[])", (merchants(shops),))
    return Counter(s for (s,) in rows)


def settled(shops) -> bool:
    try:
        found = statuses(shops)
    except psycopg.OperationalError:
        return False
    return bool(found) and set(found) <= FINAL


def signed(value: int) -> int:
    return value - 2**64 if value >= 2**63 else value


def assert_explained(core, payout_id, amount):
    """The payout's own page adds up to it, rewards included."""
    reply = as_edge(core).submit(PAYOUTS + "ExplainPayout", proto.encode({1: str(payout_id)}))
    fields = proto.decode(reply.reply.body)
    assert fields.get(4) == 1, "core calls this payout incomplete"
    summary = proto.decode(fields[5])
    parts = {n: signed(v) for n, v in summary.items() if n not in (7, 8)}  # 7 and 8 are counts
    assert sum(parts.values()) == amount, parts


def assert_every_cent(core, fake, shops):
    """What came in from buyers is what the shop has, plus what reached its bank, plus the fees it paid."""
    with verify.connect(ADMIN_URL) as conn:
        assert verify.ledger_problems(conn) == []
    kept = {}
    for merchant, purpose, amount in query(
        "SELECT a.owner_id, a.purpose, sum(b.amount)::INT8 FROM ledger.ledger_accounts a "
        "JOIN (SELECT ledger_account_id, amount FROM ledger.balances UNION ALL "
        "SELECT ledger_account_id, amount FROM ledger.balance_shards) b ON b.ledger_account_id = a.id "
        "WHERE a.owner_type = 'merchant' AND a.owner_id = ANY(%s::UUID[]) GROUP BY 1, 2",
        (merchants(shops),),
    ):
        kept.setdefault(str(merchant), {})[purpose] = amount
    rows = query(
        "SELECT merchant_id, id, status, amount, fee, stripe_payout_id FROM funds.payouts "
        "WHERE merchant_id = ANY(%s::UUID[])",
        (merchants(shops),),
    )
    earned = dict(query(
        "SELECT p.merchant_id::STRING, (sum(p.sold) - sum(p.returned))::INT8 FROM ("
        "SELECT o.merchant_id, y.amount - y.reward_amount AS sold, "
        "(SELECT COALESCE(sum(r.amount - r.reward_amount), 0) "
        "FROM payments.refunds r WHERE r.payment_id = y.id) AS returned "
        "FROM payments.payments y JOIN orders.orders o ON o.id = y.order_id "
        "WHERE o.merchant_id = ANY(%s::UUID[])) p GROUP BY 1", (merchants(shops),),
    ))  # fmt: skip
    promised = dict(query(
        "SELECT merchant_id::STRING, sum(GREATEST(credit, 0))::INT8 FROM rewards.members "
        "WHERE merchant_id = ANY(%s::UUID[]) GROUP BY 1", (merchants(shops),),
    ))  # fmt: skip
    for shop in shops:
        mine = [r for r in rows if str(r[0]) == shop.merchant]
        balances = kept[shop.merchant]
        assert balances["available"] >= 0, balances
        gone = sum(amount + charged for _, _, status, amount, charged, _ in mine if status != "RELEASED")
        in_transit = sum(r[3] + r[4] for r in mine if r[2] not in FINAL)
        assert balances.get("payout_in_transit", 0) == in_transit, (balances, mine)
        assert sum(balances.values()) - in_transit + gone == earned[shop.merchant], (shop, balances, mine)
        assert balances["rewards"] == promised[shop.merchant], "rewards buyers hold are not all set aside"
        for _, payout_id, status, amount, *_ in mine:
            if status == "PAID":
                assert_explained(core, payout_id, amount)

        landed = {str(r[5]): r[3] for r in mine if r[2] == "PAID"}
        _, listed = fake.stripe("GET", "/v1/payouts", {"limit": 100}, account=shop.account)
        at_bank = {p["id"]: p["amount"] for p in listed["data"] if p["status"] == "paid"}
        assert at_bank == landed, (shop, at_bank, mine)
        assert all(p["status"] in ("paid", "failed") for p in listed["data"]), listed["data"]
        _, left = fake.stripe("GET", "/v1/balance", account=shop.account)
        assert sum(b["amount"] for b in left["available"]) == 0, "money was left at Stripe between the two"


def test_people_the_daily_run_and_holds_all_at_once(core, actor, fake, temporal, shops):
    """Eleven per shop released together: askers who send twice, the daily run, holds, a sale and a refund."""

    def go(shop, barrier, i):
        barrier.wait()
        if i < 5:
            key = str(uuid.uuid4())
            method = INSTANT if i % 2 else STANDARD
            first, second = ask(core, shop, 4_000, method, key), ask(core, shop, 4_000, method, key)
            assert first.outcome is second.outcome, "a repeated request got another answer"
            return "ask", first.outcome
        if i < 7:
            return "daily", daily_run(core, shop).outcome
        if i == 9:
            order(core, actor, shop.merchant, shop.regular, 2_000, reward=500)
            return "sale", Outcome.COMMITTED
        if i == 10:
            core.refund_order(actor, str(uuid.uuid4()), shop.second_order)
            return "refund", Outcome.COMMITTED
        return "hold", hold(core, actor, shop, 700).outcome

    with ThreadPoolExecutor(max_workers=11 * 8) as pool:
        for at in range(0, len(shops), 8):
            batch = shops[at : at + 8]
            barriers = {s: threading.Barrier(11) for s in batch}
            answers = [(s, pool.submit(go, s, barriers[s], i)) for s in batch for i in range(11)]
            outcomes = [(s, *f.result()) for s, f in answers]
            assert {o for _, kind, o in outcomes if kind != "ask"} == {Outcome.COMMITTED}, outcomes
            for shop in batch:
                said_yes = sum(o is Outcome.COMMITTED for s, kind, o in outcomes if s is shop and kind == "ask")
                requested = query(
                    "SELECT count(*) FROM funds.payouts WHERE merchant_id = %s AND origin = 'REQUEST'", (shop.merchant,)
                )[0][0]
                assert requested - 1 == said_yes <= 1, (shop, outcomes)
    sweep(temporal)
    assert wait_for(lambda: settled(shops), timeout=120, every=0.5), statuses(shops)
    assert_every_cent(core, fake, shops)


def test_what_rewards_set_aside_is_never_paid_out(core, actor, fake, temporal, shops):
    """A sale is refunded after its money was released, so the shop owes the sale less the reward it takes back."""
    shop = shops[0]
    core.refund_order(actor, str(uuid.uuid4()), shop.second_order)
    given = START // 10
    may_go = (START - given) - PROOF - (SECOND_SALE - SECOND_SALE // 10)
    assert ask(core, shop, may_go + 1, STANDARD).outcome is Outcome.DECLINED
    assert ask(core, shop, may_go, STANDARD).outcome is Outcome.COMMITTED
    sweep(temporal)
    assert wait_for(lambda: settled(shops), timeout=60, every=0.5), statuses(shops)
    assert_every_cent(core, fake, shops)


@pytest.mark.parametrize("victim", CRASHES)
def test_instant_payouts_survive_a_crash(core, actor, fake, temporal, shops, victim):
    commands = [os.environ.get(name) for name in CRASHES[victim]]
    if not all(commands):
        pytest.skip(f"set {' and '.join(CRASHES[victim])}")
    # A third of the banks are too slow for instant payouts, and a third have closed the account.
    for i, shop in enumerate(shops):
        if code := (None, "could_not_process", "account_closed")[i % 3]:
            fake.control("POST", f"accounts/{shop.account}/instant_payouts", {"failure_code": code})

    # Transfers take a second, so the crash finds some on their way.
    fake.control("POST", "faults", {"match": {"method": "POST", "path_prefix": "/v1/transfers"},
                                    "action": "delay", "delay_ms": 1_000, "count": 10_000})  # fmt: skip
    asked = threading.Semaphore(0)

    def press(shop):
        try:
            return ask(core, shop, 4_000, INSTANT).outcome
        finally:
            asked.release()

    with ThreadPoolExecutor(max_workers=16) as pool:
        answers = [pool.submit(press, shop) for _ in range(2) for shop in shops]
        sales = [pool.submit(order, core, actor, s.merchant, s.regular, 2_000, 300) for s in shops]
        for _ in range(SHOPS // 2):
            asked.acquire(timeout=60)
        sweep(temporal)  # starts the payouts asked for so far, as edge_api would
        time.sleep(1)
        assert not settled(shops), "nothing was on its way when the crash came"
        for command in commands:
            subprocess.run(command, shell=True, check=True, capture_output=True)
            time.sleep(1)
        outcomes = Counter(a.result() for a in answers)
        assert all(s.result() for s in sales)
    assert set(outcomes) <= {Outcome.COMMITTED, Outcome.DECLINED}, outcomes
    assert outcomes[Outcome.COMMITTED] >= SHOPS, outcomes

    def finished():
        try:
            sweep(temporal)
        except subprocess.CalledProcessError:
            return False  # Temporal is still starting
        return settled(shops)

    assert wait_for(finished, timeout=300, every=5), statuses(shops)
    made = query(
        "SELECT merchant_id, status, method, fee, waived_fee FROM funds.payouts "
        "WHERE merchant_id = ANY(%s::UUID[]) AND requested_method = 'INSTANT'",
        (merchants(shops),),
    )
    assert len(made) == outcomes[Outcome.COMMITTED], "a payout nobody was told about, or one that got lost"
    ends = {0: ("PAID", "INSTANT", 60, 0), 1: ("PAID", "STANDARD", 0, 60), 2: ("RELEASED", "INSTANT", 60, 0)}
    bank = {s.merchant: i % 3 for i, s in enumerate(shops)}
    for merchant, *end in made:
        assert tuple(end) == ends[bank[str(merchant)]], (merchant, end)
    assert_every_cent(core, fake, shops)
