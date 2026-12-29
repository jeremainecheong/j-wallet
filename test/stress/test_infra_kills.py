"""Infrastructure dies mid-flow: CockroachDB, Kafka, Redis and Temporal are
restarted or stopped while payments are in flight. Afterwards every payment
has moved money once or not at all, nothing is left stuck, and the ledger
still balances (checked after every test by conftest).

These tests restart Docker containers, so they only run when STRESS_DOCKER is
set (for example STRESS_DOCKER=docker) and the infra runs under Compose with
the default container names. Run them on their own, not in parallel."""

import os
import shlex
import subprocess
import threading
import time
import uuid
from concurrent.futures import ThreadPoolExecutor

import pytest
from conftest import chaos, create_order, wait_card, wait_for
from jwallet_loadgen import proto, verify
from jwallet_loadgen.core import CARDS, ORDERS, Outcome

DOCKER = shlex.split(os.environ.get("STRESS_DOCKER", ""))
PREFIX = os.environ.get("STRESS_CONTAINER_PREFIX", "jwallet-")
USD = "USD"

pytestmark = pytest.mark.skipif(not DOCKER, reason="set STRESS_DOCKER to let these tests restart containers")


@pytest.fixture
def db():
    """A fresh connection per test: a Cockroach restart kills the session one."""
    if not chaos.DB_URL:
        pytest.skip("set LOADGEN_DATABASE_URL or ADMIN_DATABASE_URL to check the ledger")

    def connect():
        try:
            return verify.connect(chaos.DB_URL)
        except Exception:  # noqa: BLE001 - Cockroach may still be starting
            return None

    conn = _Reconnecting(None, connect)
    assert wait_for(conn._reopen, timeout=120), "cannot reach Cockroach"
    try:
        yield conn
    finally:
        _close(conn.conn)


@pytest.fixture(autouse=True)
def books_still_balance(db):
    """conftest's check, against this file's reconnecting connection."""
    yield
    assert verify.ledger_problems(db) == []
    (stuck,) = db.execute(
        "SELECT count(*) FROM integration.idempotency_requests WHERE status = 'IN_PROGRESS' "
        "AND created_at < now() - INTERVAL '2 minutes'"
    ).fetchone()
    assert stuck == 0, f"{stuck} requests stuck IN_PROGRESS"


class _Reconnecting:
    """Re-opens the connection once if the server went away between queries."""

    def __init__(self, conn, connect):
        self.conn, self.connect = conn, connect

    def execute(self, *args, **kw):
        try:
            return self.conn.execute(*args, **kw)
        except Exception:  # noqa: BLE001
            _close(self.conn)
            assert wait_for(lambda: bool(self._reopen()), timeout=120), "Cockroach did not come back"
            return self.conn.execute(*args, **kw)

    def _reopen(self):
        self.conn = self.connect()
        return self.conn

    def __getattr__(self, name):
        return getattr(self.conn, name)


def _close(conn):
    try:
        conn.close()
    except Exception:  # noqa: BLE001, S110
        pass


def container(name: str, *action: str) -> None:
    subprocess.run([*DOCKER, *action, f"{PREFIX}{name}-1"], check=True, capture_output=True, timeout=180)


def wait_core_reads(core, attempt_id: str) -> None:
    """Waits until core answers again after a database restart."""
    payload = proto.get_card_payment(attempt_id)
    assert wait_for(lambda: core.call(CARDS + "GetCardPayment", payload).ok, timeout=180, every=1), (
        "core never recovered"
    )


def wallet_payments_during(core, actor, fault, n=60, threads=12):
    """Pays n orders from n wallets while `fault` runs, retrying each with its
    own key until it is final. Returns (committed, declined) keys."""
    merchant = core.create_merchant(actor, str(uuid.uuid4()), "infra merchant", 290)
    wallets = chaos.funded_wallets(core, actor, n, 1_000)
    orders = [core.create_order(actor, str(uuid.uuid4()), merchant, proto.Money(700, USD)) for _ in range(n)]
    keys = [str(uuid.uuid4()) for _ in range(n)]
    started = threading.Event()

    def pay(i):
        if i == threads:
            started.set()
        payload = proto.pay_with_wallet(actor, keys[i], orders[i], wallets[i])
        return core.submit(ORDERS + "PayWithWallet", payload, max_attempts=10_000, give_up_after_s=240).outcome

    with ThreadPoolExecutor(max_workers=threads) as ex:
        futures = [ex.submit(pay, i) for i in range(n)]
        started.wait(30)
        fault()
        outcomes = [f.result() for f in futures]
    assert Outcome.UNKNOWN not in outcomes, "a payment never reached a final answer after the outage"
    return wallets, orders, outcomes


def assert_paid_once(core, db, wallets, orders, outcomes):
    for wallet, order, outcome in zip(wallets, orders, outcomes, strict=True):
        (payments,) = db.execute("SELECT count(*) FROM payments.payments WHERE order_id = %s", (order,)).fetchone()
        expected = 1 if outcome is Outcome.COMMITTED else 0
        assert payments == expected, f"order {order}: {payments} payments, outcome {outcome}"
        assert core.balance(wallet).amount_minor == 1_000 - 700 * expected


def test_cockroach_restart_mid_payments_moves_each_payment_once(core, db, actor):
    def restart():
        time.sleep(0.5)
        container("cockroach", "restart")

    wallets, orders, outcomes = wallet_payments_during(core, actor, restart)
    assert_paid_once(core, db, wallets, orders, outcomes)
    assert outcomes.count(Outcome.COMMITTED) == len(outcomes), outcomes


def test_card_payments_survive_a_cockroach_restart(core, db, actor, temporal, fake):
    merchant = core.create_merchant(actor, str(uuid.uuid4()), "infra merchant", 290)
    attempts = chaos.start_card_payments(core, temporal, actor, merchant, 6)
    container("cockroach", "restart")
    wait_core_reads(core, attempts[0]["attempt_id"])
    statuses = chaos.wait_until_final(core, attempts, timeout=240)
    assert set(statuses.values()) == {"CAPTURED"}, statuses
    for a in attempts:
        assert chaos.card_effects(db, fake, a["attempt_id"]) == chaos.ONCE


def test_card_payments_survive_a_temporal_restart(core, db, actor, temporal, fake):
    merchant = core.create_merchant(actor, str(uuid.uuid4()), "infra merchant", 290)
    fake.control("POST", "faults", {"match": {"method": "POST", "path_prefix": "/v1/payment_intents"},
                                    "action": "delay", "delay_ms": 3_000, "count": 6})  # fmt: skip
    attempts = chaos.start_card_payments(core, temporal, actor, merchant, 6)
    container("temporal", "restart")
    assert wait_for(lambda: subprocess.run([*temporal, "operator", "cluster", "health", "--address",
                                            chaos.TEMPORAL_ADDRESS], capture_output=True).returncode == 0,
                    timeout=120)  # fmt: skip
    statuses = chaos.wait_until_final(core, attempts, timeout=240)
    assert set(statuses.values()) == {"CAPTURED"}, statuses
    for a in attempts:
        assert chaos.card_effects(db, fake, a["attempt_id"]) == chaos.ONCE
    closed = chaos.wait_workflows_closed(temporal, attempts, timeout=240)
    assert all(s.endswith("COMPLETED") for s in closed.values()), closed


def test_payments_commit_while_kafka_is_down_and_events_flow_after(core, db, actor):
    """Core does not need Kafka: the outbox absorbs events and the changefeed
    catches up when Kafka is back."""
    container("kafka", "stop")
    try:
        wallets, orders, outcomes = wallet_payments_during(core, actor, lambda: None, n=20, threads=8)
        assert outcomes.count(Outcome.COMMITTED) == 20
        assert_paid_once(core, db, wallets, orders, outcomes)
    finally:
        container("kafka", "start")

    def feeds_running():
        rows = db.execute(
            "SELECT status FROM [SHOW CHANGEFEED JOBS] WHERE status NOT IN ('canceled', 'succeeded')"
        ).fetchall()
        return rows and all(r[0] == "running" for r in rows)

    assert wait_for(feeds_running, timeout=180, every=2), db.execute(
        "SELECT job_id, status, error FROM [SHOW CHANGEFEED JOBS]"
    ).fetchall()


@pytest.mark.usefixtures("edge")
def test_merchant_api_keeps_serving_when_redis_is_down(shop_a):
    """Rate limits and the key cache fail open: requests still succeed, and fast."""
    container("redis", "stop")
    try:
        slowest, statuses = 0.0, []
        for _ in range(15):
            t = time.perf_counter()
            statuses.append(shop_a("POST", "/v1/orders", data={"amount": 500, "currency": "usd"}).status)
            slowest = max(slowest, time.perf_counter() - t)
        assert set(statuses) == {200}, statuses
        assert slowest < 2.0, f"a request took {slowest:.2f}s with Redis down"
    finally:
        container("redis", "start")
    assert wait_for(lambda: shop_a("GET", "/v1/orders?limit=1").status == 200, timeout=30)


@pytest.mark.usefixtures("edge")
def test_rest_card_payment_survives_core_restart_mid_confirm(shop_a, temporal, fake):
    """The REST confirm goes through edge_api to core; core is killed while
    confirms are in flight. Retrying with the same key gives one payment."""
    stack = shlex.split(os.environ.get("STRESS_STACK", ""))
    if not stack:
        pytest.skip("set STRESS_STACK to test/stress/stack.sh to kill core")
    orders = [create_order(shop_a, 1_200, "capture")["id"] for _ in range(8)]
    keys = {o: str(uuid.uuid4()) for o in orders}

    def confirm(order):
        for _ in range(60):
            r = shop_a(
                "POST",
                f"/v1/orders/{order}/confirm",
                data={"payment_method": "pm_card_bypassPending"},
                idem=keys[order],
            )
            if r.status < 500:
                return r
            time.sleep(1)
        return r

    with ThreadPoolExecutor(max_workers=8) as ex:
        futures = [ex.submit(confirm, o) for o in orders]
        subprocess.run([*stack, "--kill", "core"], check=True)
        subprocess.run([*stack, "core"], check=True)
        results = [f.result() for f in futures]
    assert all(r.status == 200 for r in results), results
    for order in orders:
        final = wait_card(shop_a, order, ("captured",), timeout=180)
        assert str(final.get("status")).lower() == "captured", final
