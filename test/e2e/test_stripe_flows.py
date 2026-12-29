"""Every Stripe-backed flow, end to end, through the public APIs only.

Merchant onboarding, card payments (including 3-D Secure), refunds, disputes,
payouts and buyer identity checks, each driven the way a merchant or buyer
would and followed until J-Wallet itself reports the outcome. The Stripe fake
stands in for the people Stripe talks to: the cardholder's bank, the
applicant on the hosted pages, and the bank that lands a payout.

    test/stress/stack.sh && test/stress/stack.sh --keys
    set -a; . /tmp/stress/env; set +a
    export STRIPE_FAKE_URL=http://127.0.0.1:12111
    export E2E_TEMPORAL="docker exec jwallet-temporal-1 temporal --address temporal:7233"
    cd python && uv run pytest ../test/e2e/test_stripe_flows.py
"""

from __future__ import annotations

import json
import os
import shlex
import subprocess
import time
import urllib.error
import urllib.parse
import urllib.request
import uuid

import pytest
from stripe_fake.client import FakeClient

EDGE = os.environ.get("E2E_EDGE_URL") or os.environ.get("STRESS_EDGE_URL", "")
KEY = os.environ.get("E2E_MERCHANT_KEY") or os.environ.get("STRESS_MERCHANT_KEY_A", "")
FAKE = os.environ.get("STRIPE_FAKE_URL", "")
TEMPORAL = os.environ.get("E2E_TEMPORAL", "")

NEEDS = "set E2E_EDGE_URL, E2E_MERCHANT_KEY and STRIPE_FAKE_URL"
pytestmark = pytest.mark.skipif(not (EDGE and KEY and FAKE), reason=NEEDS)


def http(method: str, path: str, data: bytes | None, headers: dict[str, str]) -> tuple[int, dict]:
    request = urllib.request.Request(f"{EDGE}{path}", data=data, headers=headers, method=method)
    try:
        with urllib.request.urlopen(request, timeout=30) as r:
            return r.status, json.load(r)
    except urllib.error.HTTPError as e:
        return e.code, json.loads(e.read() or b"{}")


def shop(method: str, path: str, expect: int | None = 200, **fields) -> dict:
    headers = {"Authorization": f"Bearer {KEY}", "Idempotency-Key": str(uuid.uuid4())}
    data = urllib.parse.urlencode(fields).encode() if method == "POST" else None
    status, body = http(method, path, data, headers)
    assert expect is None or status == expect, (status, body)
    return body


def gql(query: str, variables: dict | None = None, token: str | None = None) -> dict:
    headers = {"Content-Type": "application/json"} | ({"Authorization": f"Bearer {token}"} if token else {})
    payload = json.dumps({"query": query, "variables": variables or {}}).encode()
    status, body = http("POST", "/graphql", payload, headers)
    assert status == 200 and "errors" not in body, (status, body)
    return body["data"]


def until(read, done, timeout: float = 45.0, every: float = 0.5):
    """Polls read() until done(value); fails showing the last value."""
    deadline = time.monotonic() + timeout
    while True:
        value = read()
        if done(value):
            return value
        assert time.monotonic() < deadline, f"still {value} after {timeout}s"
        time.sleep(every)


def paid_order(amount: int, card: str = "pm_card_visa", intent: str = "capture") -> tuple[str, dict]:
    order = shop("POST", "/v1/orders", amount=amount, currency="usd", intent=intent)["id"]
    shop("POST", f"/v1/orders/{order}/confirm", payment_method=card)
    return order, wait_card(order)


FINAL = ("captured", "authorized", "declined", "requires_action", "failed", "canceled")


def wait_card(order: str, final: tuple = FINAL) -> dict:
    return until(lambda: shop("GET", f"/v1/orders/{order}/card_payment"), lambda a: a["status"] in final)


@pytest.fixture
def stripe():
    client = FakeClient(FAKE)
    yield client
    client.close()


@pytest.fixture
def buyer() -> str:
    return gql("mutation { demoSignIn(input: {}) { token } }")["demoSignIn"]["token"]


def intent_for(stripe: FakeClient, card_payment: dict) -> str:
    return card_payment["client_secret"].split("_secret_")[0]


@pytest.mark.parametrize("outcome, status", [("succeed", "captured"), ("fail", "declined")])
def test_card_that_needs_the_bank(stripe, outcome, status):
    order, attempt = paid_order(4_200, "pm_card_threeDSecure2Required")
    assert attempt["status"] == "requires_action"
    stripe.control("POST", f"payment_intents/{intent_for(stripe, attempt)}/authenticate", {"outcome": outcome})
    assert wait_card(order, ("captured", "declined", "failed"))["status"] == status
    # A declined payment is closed at Stripe too, so nobody can pay it later.
    _, at_stripe = stripe.stripe("GET", f"/v1/payment_intents/{intent_for(stripe, attempt)}")
    assert at_stripe["status"] == ("succeeded" if status == "captured" else "canceled")


def test_authorize_then_capture_and_void():
    order, attempt = paid_order(3_000, intent="authorize")
    assert attempt["status"] == "authorized"
    shop("POST", f"/v1/orders/{order}/capture")
    assert wait_card(order, ("captured", "failed"))["status"] == "captured"

    order, attempt = paid_order(3_000, intent="authorize")
    shop("POST", f"/v1/orders/{order}/void")
    assert wait_card(order, ("captured", "canceled", "failed"))["status"] == "canceled"


def test_refund_succeeds_and_a_refused_one_can_be_retried():
    order, _ = paid_order(5_000)
    refund = shop("POST", f"/v1/orders/{order}/refunds", amount=2_000)
    done = until(lambda: shop("GET", f"/v1/refunds/{refund['id']}"), lambda r: r["status"] != "pending")
    assert done["status"] == "succeeded"

    order, _ = paid_order(5_000, "pm_card_refundFail")
    refund = shop("POST", f"/v1/orders/{order}/refunds")
    failed = until(lambda: shop("GET", f"/v1/refunds/{refund['id']}"), lambda r: r["status"] == "failed")
    assert failed["failure_reason"]
    assert shop("GET", f"/v1/orders/{order}/refunds")["remaining"] == 5_000


@pytest.mark.parametrize("evidence, disposition", [("winning_evidence", "won"), ("losing_evidence", "lost")])
def test_dispute_is_answered_and_decided(evidence, disposition):
    before = shop("GET", "/v1/balance")["held"]
    seen = {d["id"] for d in shop("GET", "/v1/disputes")["data"]}
    paid_order(7_700, "pm_card_createDispute")
    new = until(lambda: [d for d in shop("GET", "/v1/disputes")["data"] if d["id"] not in seen], bool)[0]
    assert new["status"] == "needs_response"
    until(lambda: shop("GET", "/v1/balance")["held"], lambda held: held == before + 7_700)

    shop("POST", f"/v1/disputes/{new['id']}", **{"evidence[uncategorized_text]": evidence, "submit": "true"})
    closed = until(lambda: shop("GET", f"/v1/disputes/{new['id']}"), lambda d: d["disposition"])
    assert closed["disposition"] == disposition
    until(lambda: shop("GET", "/v1/balance")["held"], lambda held: held == before)


CHECK = "mutation($k: String!) { startIdentityVerification(input: {idempotencyKey: $k}) { url errors { message } } }"
IDENTITY = "{ viewer { identity { tier nextAction verification { status } } } }"


def test_buyer_identity_check_fails_then_passes(buyer):
    profile = """mutation($k: String!) { submitBuyerProfile(input: {firstName: "Ada", lastName: "Lim", country: "SG",
        idempotencyKey: $k}) { errors { message } } }"""
    assert gql(profile, {"k": str(uuid.uuid4())}, buyer)["submitBuyerProfile"]["errors"] == []

    def identity():
        return gql(IDENTITY, token=buyer)["viewer"]["identity"]

    def visit(outcome):
        started = gql(CHECK, {"k": str(uuid.uuid4())}, buyer)["startIdentityVerification"]
        assert started["errors"] == []
        session = started["url"].split("/_fake/identity/")[1].split("?")[0]
        FakeClient(FAKE).control("POST", f"identity/{session}/finish", {"outcome": outcome})

    visit("document_expired")
    until(identity, lambda i: i["nextAction"] == "VERIFY_IDENTITY")
    assert identity()["tier"] == "BASIC"
    visit("verified")
    assert until(identity, lambda i: i["tier"] == "VERIFIED")["nextAction"] == "NONE"


def test_top_up_and_saved_card_through_the_bank_step(stripe, buyer):
    top_up = """mutation($k: String!) { topUpWallet(input: {amountMinor: 2000, stripePaymentMethodId:
        "pm_card_threeDSecure2Required", idempotencyKey: $k})
        { topup { id } paymentAttempt { id } errors { message } } }"""
    started = gql(top_up, {"k": str(uuid.uuid4())}, buyer)["topUpWallet"]
    assert started["errors"] == []
    query = "query($id: ID!) { topup(id: $id) { status paymentAttempt { status clientSecret } } }"

    def topup():
        return gql(query, {"id": started["topup"]["id"]}, buyer)["topup"]

    waiting = until(topup, lambda t: t["paymentAttempt"]["status"] == "REQUIRES_ACTION")
    pi = waiting["paymentAttempt"]["clientSecret"].split("_secret_")[0]
    stripe.control("POST", f"payment_intents/{pi}/authenticate", {"outcome": "succeed"})
    until(topup, lambda t: t["paymentAttempt"]["status"] == "CAPTURED")


def schedule(name: str) -> None:
    subprocess.run([*shlex.split(TEMPORAL), "schedule", "trigger", "-s", name], check=True, capture_output=True)


@pytest.mark.skipif(not TEMPORAL, reason="set E2E_TEMPORAL to run the payout schedule")
def test_payout_reaches_the_bank(stripe):
    # Earlier card payments settle first, so Stripe holds what the ledger has released.
    stripe.control("POST", "clock/advance", {"days": 3})
    paid_order(9_000, "pm_card_bypassPending")
    schedule("fund-releases")
    until(lambda: shop("GET", "/v1/balance"), lambda b: b["pending"] <= 0 and b["available"] > 0)
    schedule("daily-payouts")
    # One payout a day: a second run on the same day finds the first one.
    payouts = until(lambda: shop("GET", "/v1/payouts")["data"], bool)
    sent = ("in_transit", "paid")
    payout = until(lambda: shop("GET", f"/v1/payouts/{payouts[0]['id']}"), lambda p: p["status"] in sent)

    def three_days_later():
        # In transit begins with the transfer; the bank payout may start a moment after a clock change.
        stripe.control("POST", "clock/advance", {"days": 3})
        return shop("GET", f"/v1/payouts/{payout['id']}")

    paid = until(three_days_later, lambda p: p["status"] in ("paid", "released"), every=2)
    assert paid["status"] == "paid" and paid["reconciled"], paid
