"""Buyer GraphQL and ops GraphQL under hostile use: forged tokens, double
spending a wallet balance, two buyers racing for one order, and queries
built to exhaust the server."""

import base64
import json
import threading
import time
import uuid
from concurrent.futures import ThreadPoolExecutor

import pytest
from conftest import OPS_TOKEN, buyer_token, create_order, graphql, http
from jwallet_loadgen import proto

APPROVE = """mutation($i: ApproveOrderInput!) {
  approveOrder(input: $i) { errors { code message } payment { id } paymentAttempt { id status } order { status } }
}"""
CHECKOUT = (
    "query($id: ID!) { checkout(orderId: $id) { order { status } "
    "fundingOptions { kind enabled walletId available { amountMinor } } } }"
)


def approve(token, order_id, kind="WALLET", key=None, method=None):
    i = {"orderId": order_id, "fundingKind": kind, "idempotencyKey": key or str(uuid.uuid4())}
    if method:
        i["stripePaymentMethodId"] = method
    return graphql(APPROVE, {"i": i}, token=token)


def funded_buyer(core, actor, amount: int) -> tuple[str, str, str]:
    token, buyer_id = buyer_token()
    wallet = core.open_wallet(buyer_id, "USD")
    core.fund_for_test(actor, str(uuid.uuid4()), wallet, proto.Money(amount, "USD"))
    return token, buyer_id, wallet


def paid_payload(r) -> dict | None:
    payload = (r.json or {}).get("data", {}) and r.json["data"].get("approveOrder")
    return payload if payload and payload.get("payment") else None


# --- tokens ----------------------------------------------------------------------


def tampered(token: str) -> list[str]:
    head, _, sig = token.rpartition(".") if "." in token else (token, "", "")
    out = [token[:-1] + ("A" if token[-1] != "A" else "B"), token + "x", "", "null", "Bearer", "a.b.c"]
    if head:
        # Re-sign nothing; just claim another buyer in the payload.
        parts = token.split(".")
        try:
            claims = json.loads(base64.urlsafe_b64decode(parts[1] + "=="))
            claims["sub"] = str(uuid.uuid4())
            claims["buyer_id"] = claims["sub"]
            parts[1] = base64.urlsafe_b64encode(json.dumps(claims).encode()).decode().rstrip("=")
            out.append(".".join(parts))
        except ValueError, IndexError:
            pass
    return out


def test_forged_or_missing_buyer_tokens_cannot_pay(edge, shop_a, core, actor, db):
    token, _, wallet = funded_buyer(core, actor, 5_000)
    order = create_order(shop_a, 1_000)
    for bad in tampered(token):
        r = approve(bad or None, order["id"])
        assert r.status in (200, 401), r
        assert paid_payload(r) is None, f"forged token {bad[:20]}... paid an order"
    assert core.balance(wallet).amount_minor == 5_000
    assert shop_a("GET", f"/v1/orders/{order['id']}").json["status"] == "created"


def test_viewer_is_null_without_a_token(edge):
    r = graphql("{ viewer { id } }")
    assert r.status == 200 and r.json["data"]["viewer"] is None


# --- money races -------------------------------------------------------------------


def test_one_balance_cannot_pay_two_orders_at_once(edge, shop_a, core, actor, db):
    token, _, wallet = funded_buyer(core, actor, 1_000)
    orders = [create_order(shop_a, 800) for _ in range(2)]
    barrier = threading.Barrier(10)

    def go(i):
        barrier.wait()
        return approve(token, orders[i % 2]["id"])

    with ThreadPoolExecutor(max_workers=10) as ex:
        results = list(ex.map(go, range(10)))
    assert all(r.status == 200 for r in results), results
    paid_orders = {o["id"] for o in orders if shop_a("GET", f"/v1/orders/{o['id']}").json["status"] == "completed"}
    assert len(paid_orders) == 1, f"{len(paid_orders)} orders of 800 paid from 1000"
    assert core.balance(wallet).amount_minor == 200
    (payments,) = db.execute(
        "SELECT count(*) FROM payments.payments WHERE order_id = ANY(%s::UUID[])", ([o["id"] for o in orders],)
    ).fetchone()
    assert payments == 1


def test_two_buyers_racing_for_one_order_pay_it_once(edge, shop_a, core, actor, db):
    buyers = [funded_buyer(core, actor, 5_000) for _ in range(6)]
    order = create_order(shop_a, 1_200)
    barrier = threading.Barrier(len(buyers))

    def go(b):
        barrier.wait()
        return approve(b[0], order["id"])

    with ThreadPoolExecutor(max_workers=len(buyers)) as ex:
        results = list(ex.map(go, buyers))
    assert all(r.status == 200 for r in results), results
    balances = sorted(core.balance(b[2]).amount_minor for b in buyers)
    assert balances == [3_800] + [5_000] * 5, balances
    (payments,) = db.execute("SELECT count(*) FROM payments.payments WHERE order_id = %s", (order["id"],)).fetchone()
    assert payments == 1


def test_wallet_and_card_racing_for_one_order_pay_it_once(edge, shop_a, core, actor, db):
    token, _, wallet = funded_buyer(core, actor, 5_000)
    order = create_order(shop_a, 1_300)
    barrier = threading.Barrier(2)

    def go(kind):
        barrier.wait()
        return approve(token, order["id"], kind, method="pm_card_bypassPending" if kind == "CARD" else None)

    with ThreadPoolExecutor(max_workers=2) as ex:
        list(ex.map(go, ["WALLET", "CARD"]))

    def settled():
        (n,) = db.execute(
            "SELECT count(*) FROM payments.payment_attempts WHERE order_id = %s AND status IN "
            "('PENDING', 'CAPTURE_REQUESTED', 'UNKNOWN')",
            (order["id"],),
        ).fetchone()
        return n == 0

    from conftest import wait_for

    assert wait_for(settled, timeout=60)
    (payments,) = db.execute("SELECT count(*) FROM payments.payments WHERE order_id = %s", (order["id"],)).fetchone()
    assert payments == 1
    wallet_paid = core.balance(wallet).amount_minor == 3_700
    (card_captured,) = db.execute(
        "SELECT count(*) FROM payments.payment_attempts WHERE order_id = %s AND status = 'CAPTURED'", (order["id"],)
    ).fetchone()
    assert wallet_paid != bool(card_captured), "paid by wallet and by card"


def test_replayed_approval_returns_the_same_payment(edge, shop_a, core, actor):
    token, _, wallet = funded_buyer(core, actor, 5_000)
    order = create_order(shop_a, 700)
    key = str(uuid.uuid4())
    first, second = approve(token, order["id"], key=key), approve(token, order["id"], key=key)
    assert paid_payload(first)["payment"]["id"] == paid_payload(second)["payment"]["id"]
    assert core.balance(wallet).amount_minor == 4_300


# --- query abuse ---------------------------------------------------------------------


def nested_introspection(depth: int) -> str:
    q = "name"
    for _ in range(depth):
        q = f"name fields {{ type {{ {q} }} }}"
    return f"{{ __schema {{ types {{ {q} }} }} }}"


ABUSE = {
    "deep": nested_introspection(30),
    "aliases": "{ " + " ".join(f"a{i}: viewer {{ id }}" for i in range(5_000)) + " }",
    "huge-string": '{ checkout(orderId: "' + "x" * 2_000_000 + '") { order { id } } }',
    "fragment-cycle": "{ ...A } fragment A on Query { ...B } fragment B on Query { ...A }",
    "directives": "{ viewer " + "@include(if: true)" * 5_000 + " { id } }",
}


@pytest.mark.parametrize("query", ABUSE.values(), ids=ABUSE.keys())
def test_abusive_queries_are_refused_quickly(edge, query):
    start = time.perf_counter()
    r = graphql(query)
    took = time.perf_counter() - start
    assert r.status in (200, 400, 413), r
    if r.status == 200:
        assert r.json.get("errors"), "an abusive query ran to completion"
    assert took < 5, f"took {took:.1f}s"


@pytest.mark.parametrize(
    "raw", [b"", b"{", b"[]", b'{"query": 5}', b'{"query": "{ viewer { id } }", "variables": "[["}', b"\xff\xfe"]
)
def test_malformed_graphql_bodies_are_not_500(edge, raw):
    r = graphql("", raw=raw)
    assert r.status < 500, r


def test_batched_operations_are_not_a_free_multiplier(edge):
    body = json.dumps([{"query": "{ viewer { id } }"}] * 1_000).encode()
    r = graphql("", raw=body)
    assert r.status < 500, r


# --- ops console ---------------------------------------------------------------------------


@pytest.mark.parametrize("token", [None, "", "wrong", "Bearer", "stress-ops-token " + "x"])
def test_ops_api_refuses_without_its_token(edge, token):
    r = graphql("{ reconSummary { openCount } }", token=token, path="/ops/graphql")
    assert r.status == 401, r


def test_ops_api_refuses_the_web_server_token_without_an_operator(edge):
    if not OPS_TOKEN:
        pytest.skip("OPS_API_TOKEN not set")
    for query in ("{ reconSummary { openCount } }", 'mutation { createRefund(orderId: "x") { id } }'):
        r = graphql(query, token=OPS_TOKEN, path="/ops/graphql")
        assert r.status == 401 and r.json["errors"][0]["extensions"]["code"] == "OPERATOR_SESSION", r
    r = http("GET", "/ops/graphql", headers={"Authorization": f"Bearer {OPS_TOKEN}"})
    assert r.status == 405, r
