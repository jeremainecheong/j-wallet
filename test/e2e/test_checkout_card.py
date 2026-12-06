"""Buyer checkout by card, end to end against the Stripe fake.

A merchant creates an order over REST, a buyer signs in and approves it by
card over GraphQL, and the attempt must reach a final status on its own:
edge_api starts PaymentWorkflow, the stripe_bridge worker calls the fake,
and core records the outcome. Start the stack with test/e2e/start-stack.sh.
"""

from __future__ import annotations

import json
import os
import time
import urllib.request
import uuid

import pytest

EDGE = os.environ.get("E2E_EDGE_URL", "")
MERCHANT_KEY = os.environ.get("E2E_MERCHANT_KEY", "")

pytestmark = pytest.mark.skipif(not (EDGE and MERCHANT_KEY), reason="set E2E_EDGE_URL and E2E_MERCHANT_KEY")

APPROVE = """
mutation($input: ApproveOrderInput!) {
  approveOrder(input: $input) {
    order { id status }
    paymentAttempt { id status }
    errors { code message }
  }
}
"""
ATTEMPT = "query($id: ID!) { paymentAttempt(id: $id) { id status failureMessage } }"
CHECKOUT = "query($id: ID!) { checkout(orderId: $id) { order { status } } }"
FINAL = {"CAPTURED", "AUTHORIZED", "DECLINED", "FAILED", "CANCELED"}


def post(path: str, body: bytes, headers: dict[str, str]) -> dict:
    request = urllib.request.Request(f"{EDGE}{path}", data=body, headers=headers, method="POST")
    with urllib.request.urlopen(request, timeout=15) as response:
        return json.load(response)


def create_order(amount: int, intent: str = "capture") -> str:
    body = f"amount={amount}&currency=usd&intent={intent}&merchant_reference=e2e-{uuid.uuid4().hex[:8]}"
    headers = {"Authorization": f"Bearer {MERCHANT_KEY}", "Idempotency-Key": str(uuid.uuid4())}
    return post("/v1/orders", body.encode(), headers)["id"]


def graphql(query: str, variables: dict, token: str | None = None) -> dict:
    headers = {"Content-Type": "application/json"}
    if token:
        headers["Authorization"] = f"Bearer {token}"
    result = post("/graphql", json.dumps({"query": query, "variables": variables}).encode(), headers)
    assert "errors" not in result, result
    return result["data"]


@pytest.fixture
def buyer() -> str:
    data = graphql("mutation { demoSignIn(input: {}) { token } }", {})
    return data["demoSignIn"]["token"]


def pay_by_card(token: str, order_id: str, payment_method: str) -> dict:
    input_ = {
        "orderId": order_id,
        "fundingKind": "CARD",
        "idempotencyKey": str(uuid.uuid4()),
        "stripePaymentMethodId": payment_method,
    }
    payload = graphql(APPROVE, {"input": input_}, token)["approveOrder"]
    assert payload["errors"] == [], payload
    return payload["paymentAttempt"]


def settle(token: str, attempt_id: str, timeout: float = 60.0) -> dict:
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        attempt = graphql(ATTEMPT, {"id": attempt_id}, token)["paymentAttempt"]
        if attempt["status"] in FINAL:
            return attempt
        time.sleep(0.5)
    pytest.fail(f"attempt {attempt_id} still {attempt['status']} after {timeout}s: is PaymentWorkflow started?")


def order_status(token: str, order_id: str) -> str:
    return graphql(CHECKOUT, {"id": order_id}, token)["checkout"]["order"]["status"]


def test_card_payment_is_captured_and_completes_the_order(buyer: str) -> None:
    order_id = create_order(2_500)
    attempt = pay_by_card(buyer, order_id, "pm_card_visa")
    assert attempt["status"] in {"PENDING", "CAPTURED"}

    assert settle(buyer, attempt["id"])["status"] == "CAPTURED"
    assert order_status(buyer, order_id) == "COMPLETED"


def test_declined_card_reopens_the_order_for_another_try(buyer: str) -> None:
    order_id = create_order(1_800)
    declined = settle(buyer, pay_by_card(buyer, order_id, "pm_card_chargeDeclined")["id"])
    assert declined["status"] == "DECLINED"
    assert order_status(buyer, order_id) == "CREATED"

    retry = settle(buyer, pay_by_card(buyer, order_id, "pm_card_visa")["id"])
    assert retry["status"] == "CAPTURED"
    assert order_status(buyer, order_id) == "COMPLETED"


def test_authorize_order_stops_at_authorized(buyer: str) -> None:
    order_id = create_order(4_000, intent="authorize")
    assert settle(buyer, pay_by_card(buyer, order_id, "pm_card_visa")["id"])["status"] == "AUTHORIZED"
