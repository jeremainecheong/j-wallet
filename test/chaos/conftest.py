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
"""

import os
import socket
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


@pytest.fixture(scope="session")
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
    if "db" in request.fixturenames:
        conn = request.getfixturevalue("db")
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
