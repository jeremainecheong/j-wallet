"""Shared fixtures for chaos tests. They run against a live core (and, where
named, a live stripe-bridge) and skip cleanly when those are not reachable.

    cd python && uv run pytest ../test/chaos -v

Environment:
    CORE_GRPC_TARGET          core's gRPC address (default localhost:50051)
    LOADGEN_DATABASE_URL      read-only ledger checks (falls back to ADMIN_DATABASE_URL)
    CHAOS_CORE_KILL_CMD       shell command that kills core hard (for example: docker kill core)
    CHAOS_CORE_START_CMD      shell command that starts it again (for example: docker start core)
    STRIPE_BRIDGE_URL         stripe-bridge base URL (for example http://localhost:4010)
    STRIPE_WEBHOOK_SECRET     the signing secret stripe-bridge was started with
    STRIPE_FAKE_URL           stripe_fake base URL (for example http://127.0.0.1:12111)
    CHAOS_TEMPORAL_CLI        Temporal CLI prefix (for example: docker exec jwallet-temporal-1 temporal)
    CHAOS_TEMPORAL_ADDRESS    Temporal frontend as that CLI sees it (default localhost:7233)
    CHAOS_WORKERS_KILL_CMD    kills the orchestrator and stripe-bridge workers hard
    CHAOS_WORKERS_START_CMD   starts them again
    CHAOS_DATABASE_RESTART_CMD  restarts CockroachDB (for example: docker restart -t 0 jwallet-cockroach-1)
    CHAOS_TEMPORAL_RESTART_CMD  restarts Temporal
    CHAOS_CONSUMER_KILL_CMD   kills the webhook dispatcher's Karafka consumer hard
    CHAOS_CONSUMER_START_CMD  starts it again
    CHAOS_WEBHOOKS_CMD        the dispatcher's bin/webhooks (to register a test endpoint)
    ADMIN_DATABASE_URL        read-write; the recovery tests make rows look older than they are
    CHAOS_BACKFILL_WITHIN     seconds within which stripe-bridge's sweeper fetches undelivered events
"""

import json
import os
import shlex
import socket
import subprocess
import time
import uuid
from collections.abc import Callable

import pytest
from jwallet_loadgen import core as core_mod
from jwallet_loadgen import proto, verify

TARGET = os.environ.get("CORE_GRPC_TARGET", "localhost:50051")
DB_URL = os.environ.get("LOADGEN_DATABASE_URL") or os.environ.get("ADMIN_DATABASE_URL")
USD = "USD"


def reachable(target: str, timeout: float = 1.0) -> bool:
    host, _, port = target.rpartition(":")
    try:
        socket.create_connection((host or "localhost", int(port)), timeout=timeout).close()
        return True
    except OSError:
        return False


def wait_for(predicate: Callable[[], bool], timeout: float = 30.0, every: float = 0.1) -> bool:
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        if predicate():
            return True
        time.sleep(every)
    return False


@pytest.fixture(scope="session")
def core() -> core_mod.Core:
    if not reachable(TARGET):
        pytest.skip(f"core is not reachable at {TARGET}")
    return core_mod.Core(TARGET)


# Made anew for each test: some of them restart the database.
@pytest.fixture
def db():
    if not DB_URL:
        pytest.skip("set LOADGEN_DATABASE_URL or ADMIN_DATABASE_URL to check the ledger")
    with verify.connect(DB_URL) as conn:
        yield conn


@pytest.fixture
def actor() -> str:
    return f"chaos-{uuid.uuid4()}"


@pytest.fixture(autouse=True)
def ledger_still_counts(request):
    """Whatever a test did, the whole ledger must still balance afterwards."""
    yield
    if DB_URL and "db" in request.fixturenames:
        # Not the test's own connection: that one is closed by now, or died with the database.
        with verify.connect(DB_URL) as conn:
            assert verify.ledger_problems(conn) == []


def funded_wallets(core: core_mod.Core, actor: str, count: int, amount_minor: int) -> list[str]:
    wallets = []
    for _ in range(count):
        wallet_id = core.open_wallet(str(uuid.uuid4()), USD)
        if amount_minor:
            core.fund_for_test(actor, str(uuid.uuid4()), wallet_id, proto.Money(amount_minor, USD))
        wallets.append(wallet_id)
    return wallets


def balance(core: core_mod.Core, wallet_id: str) -> int:
    return core.balance(wallet_id).amount_minor


def idempotency_record(db, actor: str, operation: str, key: str) -> tuple[str, dict] | None:
    row = db.execute(
        "SELECT status, response FROM integration.idempotency_requests WHERE actor = %s AND operation = %s "
        "AND idem_key = %s",
        (actor, operation, key),
    ).fetchone()
    return (row[0], row[1]) if row else None


# --- card payments through Temporal and the Stripe fake ------------------------

FAKE_URL = os.environ.get("STRIPE_FAKE_URL")
# How to run the Temporal CLI, for example "docker exec jwallet-temporal-1 temporal".
# In the product edge_api starts PaymentWorkflow after StartCardPayment
# (PaymentWorkflows.start). These tests start it themselves, with the same
# workflow id, so the chaos stack does not need edge_api and Rails.
TEMPORAL_CLI = os.environ.get("CHAOS_TEMPORAL_CLI")
TEMPORAL_ADDRESS = os.environ.get("CHAOS_TEMPORAL_ADDRESS", "localhost:7233")
ORDER_INTENT_CAPTURE = 1
CAPTURED = "CAPTURED"
WORKFLOW_INPUT_KEYS = (
    "attempt_id",
    "order_id",
    "kind",
    "amount_minor",
    "currency",
    "capture_method",
    "stripe_payment_method_id",
    "created_at",
)


@pytest.fixture(scope="session")
def fake():
    if not FAKE_URL:
        pytest.skip("set STRIPE_FAKE_URL to run card payment faults against stripe_fake")
    from stripe_fake.client import FakeClient

    client = FakeClient(FAKE_URL, api_key="sk_test_chaos")
    try:
        client.control("GET", "faults")
    except OSError:
        pytest.skip(f"stripe_fake is not reachable at {FAKE_URL}")
    return client


@pytest.fixture(scope="session")
def temporal() -> list[str]:
    if not TEMPORAL_CLI:
        pytest.skip("set CHAOS_TEMPORAL_CLI to start payment workflows")
    return shlex.split(TEMPORAL_CLI)


@pytest.fixture(autouse=True)
def no_leftover_stripe_faults(request):
    yield
    if "fake" in request.fixturenames:
        fake = request.getfixturevalue("fake")
        fake.control("DELETE", "faults")
        fake.control("POST", "webhooks/faults", {})


def new_card_attempts(core, actor, merchant_id, count, amount=4_200, method="pm_card_bypassPending", intent=None):
    """Creates orders and starts a card attempt for each in core, but no workflow."""
    attempts = []
    for _ in range(count):
        order = core.create_order_with_intent(
            actor, str(uuid.uuid4()), merchant_id, proto.Money(amount, USD), intent or ORDER_INTENT_CAPTURE
        )
        attempts.append(core.start_card_payment(actor, str(uuid.uuid4()), order, method))
    return attempts


def start_card_payments(core, temporal, actor, merchant_id, count, **options):
    """Card attempts in core plus the PaymentWorkflow of each, as edge_api does. Returns attempts."""
    attempts = new_card_attempts(core, actor, merchant_id, count, **options)
    for attempt in attempts:
        workflow_input = {k: attempt[k] for k in WORKFLOW_INPUT_KEYS}
        run_temporal(
            temporal,
            "start",
            *("--type", "PaymentWorkflow", "--task-queue", "jwallet-core"),
            *("--workflow-id", f"card-payment-{attempt['attempt_id']}", "--input", json.dumps(workflow_input)),
        )
    return attempts


def run_temporal(temporal: list[str], command: str, *args: str) -> str:
    """Runs `temporal workflow <command>` and returns what it printed."""
    return subprocess.run(
        [*temporal, "workflow", command, "--address", TEMPORAL_ADDRESS, *args],
        check=True,
        capture_output=True,
        text=True,
    ).stdout


def wait_until_final(core, attempts, timeout=120.0) -> dict[str, str]:
    """Polls core until every attempt has a final status; returns attempt_id -> status."""
    final = {"CAPTURED", "DECLINED", "CANCELED", "FAILED"}
    statuses: dict[str, str] = {}

    def done() -> bool:
        for a in attempts:
            if statuses.get(a["attempt_id"]) not in final:
                statuses[a["attempt_id"]] = core.card_payment(a["attempt_id"])["status"]
        return all(s in final for s in statuses.values())

    wait_for(done, timeout=timeout, every=0.5)
    return statuses


def card_effects(db, fake, attempt_id: str) -> dict[str, int]:
    """Every place one card payment could have been doubled."""
    payments, journals = db.execute(
        """SELECT count(DISTINCT p.id), count(DISTINCT j.id) FROM payments.payments p
             LEFT JOIN ledger.journals j ON j.reference_type = 'payments.payment' AND j.reference_id = p.id
            WHERE p.payment_attempt_id = %s""",
        (attempt_id,),
    ).fetchone()
    _, found = fake.stripe(
        "GET", "/v1/payment_intents/search", {"query": f"metadata['jwallet_attempt_id']:'{attempt_id}'"}
    )
    create = fake.control("GET", f"effects?idempotency_key={attempt_id}:create")["applied"]
    return {
        "payments": payments,
        "journals": journals,
        "stripe_payment_intents": len(found.get("data", [])),
        "stripe_creates_applied": create,
    }


ONCE = {"payments": 1, "journals": 1, "stripe_payment_intents": 1, "stripe_creates_applied": 1}


def workflow_status(temporal: list[str], workflow_id: str) -> str:
    out = run_temporal(temporal, "describe", "-w", workflow_id, "-o", "json")
    return json.loads(out)["workflowExecutionInfo"]["status"]


def wait_workflows_closed(temporal, attempts, timeout=120.0) -> dict[str, str]:
    """Waits until every attempt's PaymentWorkflow has closed; returns id -> status."""
    statuses: dict[str, str] = {}

    def closed() -> bool:
        for a in attempts:
            wid = f"card-payment-{a['attempt_id']}"
            if statuses.get(wid, "RUNNING").endswith("RUNNING"):
                statuses[wid] = workflow_status(temporal, wid)
        return not any(s.endswith("RUNNING") for s in statuses.values())

    wait_for(closed, timeout=timeout, every=2.0)
    return statuses
