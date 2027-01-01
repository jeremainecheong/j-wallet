"""Fixtures for the break-it tests: the merchant REST API, buyer GraphQL and
ops GraphQL on edge_api, plus core over gRPC and a read-only ledger check.

Start the stack with test/stress/stack.sh (and --keys), then:

    set -a; . /tmp/stress/env; set +a
    cd python && uv run pytest ../test/stress -v

Every test ends by checking the guide's invariants on the whole ledger:
balanced journals, balances equal to postings, and no request left
IN_PROGRESS. Tests skip when edge_api or the keys are missing.
"""

import importlib.util
import json
import os
import sys
import time
import urllib.error
import urllib.parse
import urllib.request
import uuid
from pathlib import Path

import pytest
from jwallet_loadgen import verify

# Reuse the chaos suite's fixtures and helpers under their own module name,
# so the two conftest.py files do not shadow each other.
_spec = importlib.util.spec_from_file_location(
    "chaos_support", Path(__file__).resolve().parent.parent / "chaos" / "conftest.py"
)
chaos = importlib.util.module_from_spec(_spec)
sys.modules["chaos_support"] = chaos
_spec.loader.exec_module(chaos)
core, db, actor, fake, temporal = chaos.core, chaos.db, chaos.actor, chaos.fake, chaos.temporal
reachable, wait_for, funded_wallets = chaos.reachable, chaos.wait_for, chaos.funded_wallets

EDGE = os.environ.get("STRESS_EDGE_URL", "http://127.0.0.1:3001")
KEY_A = os.environ.get("STRESS_MERCHANT_KEY_A")
KEY_B = os.environ.get("STRESS_MERCHANT_KEY_B")
OPS_TOKEN = os.environ.get("OPS_API_TOKEN")


class Response:
    def __init__(self, status: int, body: bytes, headers):
        self.status, self.raw, self.headers = status, body, headers

    @property
    def json(self):
        try:
            return json.loads(self.raw or b"null")
        except ValueError:
            return None

    def __repr__(self) -> str:
        return f"<{self.status} {self.raw[:300]!r}>"


def http(method: str, path: str, *, data=None, body: bytes | None = None, headers=None, timeout=30.0) -> Response:
    headers = dict(headers or {})
    if data is not None:
        body = urllib.parse.urlencode(data, doseq=True).encode()
        headers.setdefault("Content-Type", "application/x-www-form-urlencoded")
    request = urllib.request.Request(f"{EDGE}{path}", data=body, headers=headers, method=method)
    try:
        with urllib.request.urlopen(request, timeout=timeout) as r:
            return Response(r.status, r.read(), r.headers)
    except urllib.error.HTTPError as e:
        return Response(e.code, e.read(), e.headers)


def merchant(key: str):
    """A merchant API caller. It waits out the per-merchant rate limit (25/s)
    so one test's burst does not fail the next; pass limited=True to see 429s."""

    def call(method: str, path: str, data=None, idem: str | None = None, limited=False, **kw) -> Response:
        headers = {"Authorization": f"Bearer {key}", **kw.pop("headers", {})}
        if idem:
            headers["Idempotency-Key"] = idem
        for _ in range(50):
            r = http(method, path, data=data, headers=headers, **kw)
            if r.status != 429 or limited:
                return r
            time.sleep(0.2)
        return r

    return call


@pytest.fixture(scope="session")
def edge():
    if not (KEY_A and KEY_B) or not reachable(EDGE.removeprefix("http://")):
        pytest.skip("start test/stress/stack.sh and source /tmp/stress/env")
    return EDGE


@pytest.fixture
def shop_a(edge):
    return merchant(KEY_A)


@pytest.fixture
def shop_b(edge):
    return merchant(KEY_B)


def graphql(query: str, variables=None, token: str | None = None, path="/graphql", raw: bytes | None = None):
    headers = {"Content-Type": "application/json"}
    if token:
        headers["Authorization"] = f"Bearer {token}"
    body = raw if raw is not None else json.dumps({"query": query, "variables": variables or {}}).encode()
    return http("POST", path, body=body, headers=headers)


def buyer_token(buyer_id: str | None = None) -> tuple[str, str]:
    r = graphql(
        "mutation($i: DemoSignInInput!) { demoSignIn(input: $i) { token viewer { id } } }",
        {"i": {"buyerId": buyer_id} if buyer_id else {}},
    )
    payload = r.json["data"]["demoSignIn"]
    return payload["token"], payload["viewer"]["id"]


def create_order(shop, amount=1_000, intent="capture") -> dict:
    r = shop("POST", "/v1/orders", {"amount": amount, "currency": "usd", "intent": intent}, idem=str(uuid.uuid4()))
    assert r.status == 200, r
    return r.json


def wait_card(shop, order_id: str, final=("captured", "declined", "canceled", "failed", "authorized"), timeout=90):
    """Polls the order's card payment until its status is in `final`; returns it."""
    seen = {}

    def done():
        r = shop("GET", f"/v1/orders/{order_id}/card_payment")
        seen["last"] = r.json
        return r.status == 200 and str(r.json.get("status", "")).lower() in final

    wait_for(done, timeout=timeout, every=0.5)
    return seen["last"]


@pytest.fixture(autouse=True)
def books_still_balance(request):
    yield
    if not chaos.DB_URL or "db" not in request.fixturenames:
        return
    with verify.connect(chaos.DB_URL) as conn:
        assert verify.ledger_problems(conn) == []
        (stuck,) = conn.execute(
            "SELECT count(*) FROM integration.idempotency_requests WHERE status = 'IN_PROGRESS' "
            "AND created_at < now() - INTERVAL '2 minutes'"
        ).fetchone()
    assert stuck == 0, f"{stuck} requests stuck IN_PROGRESS"


def elapsed(fn):
    start = time.perf_counter()
    result = fn()
    return result, time.perf_counter() - start
