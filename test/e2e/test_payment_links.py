"""Buying from a payment link without an account, end to end against the Stripe fake.

A merchant makes a link over REST; someone opens it and pays by card over
GraphQL with no token; the order completes and the link counts the sale.
"""

from __future__ import annotations

import json
import time
import urllib.request
import uuid

import pytest
from test_checkout_card import EDGE, FINAL, MERCHANT_KEY, graphql, post

pytestmark = pytest.mark.skipif(not (EDGE and MERCHANT_KEY), reason="set E2E_EDGE_URL and E2E_MERCHANT_KEY")

LINK = "query($code: String!) { paymentLink(code: $code) { availability remaining } }"
ORDER = """
mutation($input: OpenPaymentLinkOrderInput!) {
  openPaymentLinkOrder(input: $input) { order { id status } errors { code } }
}
"""
PAY = """
mutation($input: PayAsGuestInput!) {
  payAsGuest(input: $input) { paymentAttempt { id status } guestToken errors { code } }
}
"""
FOLLOW = "query($token: String!) { guestPayment(token: $token) { status } }"


def create_link(**params: str) -> dict:
    body = "&".join(f"{key}={value}" for key, value in {"title": "Class", "currency": "usd", **params}.items())
    return post(
        "/v1/payment_links",
        body.encode(),
        {"Authorization": f"Bearer {MERCHANT_KEY}", "Idempotency-Key": str(uuid.uuid4())},
    )


def retrieve(link: dict) -> dict:
    request = urllib.request.Request(
        f"{EDGE}/v1/payment_links/{link['id']}", headers={"Authorization": f"Bearer {MERCHANT_KEY}"}
    )
    with urllib.request.urlopen(request, timeout=15) as response:
        return json.load(response)


def order(link: dict, amount: int) -> dict:
    input_ = {"code": link["url"].rsplit("/", 1)[1], "amountMinor": str(amount), "idempotencyKey": str(uuid.uuid4())}
    return graphql(ORDER, {"input": input_})["openPaymentLinkOrder"]


def pay(order_id: str, card: str) -> dict:
    input_ = {"orderId": order_id, "stripePaymentMethodId": card, "idempotencyKey": str(uuid.uuid4())}
    return graphql(PAY, {"input": input_})["payAsGuest"]


def follow(paid: dict, timeout: float = 60.0) -> str:
    assert paid["errors"] == [], paid
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        status = graphql(FOLLOW, {"token": paid["guestToken"]})["guestPayment"]["status"]
        if status in FINAL:
            return status
        time.sleep(0.5)
    pytest.fail(f"guest payment still {status} after {timeout}s")


def test_a_guest_buys_the_last_one() -> None:
    link = create_link(amount="1200", quantity="1")
    late = order(link, 1200)["order"]["id"]
    assert follow(pay(order(link, 1200)["order"]["id"], "pm_card_visa")) == "CAPTURED"

    assert graphql(LINK, {"code": link["url"].rsplit("/", 1)[1]})["paymentLink"] == {
        "availability": "SOLD_OUT",
        "remaining": 0,
    }
    assert pay(late, "pm_card_visa")["errors"] == [{"code": "SOLD_OUT"}]
    after = retrieve(link)
    assert (after["sales"], after["amount_collected"], after["remaining"]) == (1, 1200, 0)


def test_a_declined_card_puts_it_back_on_sale() -> None:
    link = create_link(amount="900", quantity="1")
    order_id = order(link, 900)["order"]["id"]
    assert follow(pay(order_id, "pm_card_chargeDeclined")) == "DECLINED"
    assert retrieve(link)["remaining"] == 1
    assert follow(pay(order_id, "pm_card_visa")) == "CAPTURED"


def test_the_buyer_chooses_the_amount_within_limits() -> None:
    link = create_link(pricing="open", minimum="300")
    assert order(link, 200)["errors"] != []
    assert follow(pay(order(link, 725)["order"]["id"], "pm_card_visa")) == "CAPTURED"
    assert retrieve(link)["amount_collected"] == 725
