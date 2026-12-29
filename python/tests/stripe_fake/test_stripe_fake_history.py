"""Stripe-Fake-Now: calls that write history without moving the clock for anyone else."""

import json
import time

from stripe_fake import forms

DAY = 86_400


def at(client, moment, method, path, params=None):
    headers = {"Authorization": "Bearer sk_test_jwallet", "Stripe-Fake-Now": str(moment)}
    if path.startswith("/_fake/"):
        body = json.dumps(params or {}).encode()
    else:
        body = forms.encode(params or {}).encode()
        headers["Content-Type"] = "application/x-www-form-urlencoded"
    status, out, _ = client.raw(method, path, body, headers)
    assert status == 200, out
    return out


def test_a_pinned_payment_is_dated_and_settled_in_the_past(client):
    then = int(time.time()) - 30 * DAY
    intent = at(
        client, then, "POST", "/v1/payment_intents",
        {"amount": 1000, "currency": "usd", "payment_method": "pm_card_visa", "confirm": True},
    )  # fmt: skip
    assert intent["created"] == then

    _, txns = client.stripe("GET", "/v1/balance_transactions")
    assert txns["data"][0]["created"] == then
    assert txns["data"][0]["available_on"] == then + 2 * DAY
    assert txns["data"][0]["status"] == "available"


def test_a_pinned_control_dates_the_dispute_and_leaves_the_clock_alone(client, pay):
    then = int(time.time()) - 3 * DAY
    _, intent = pay()
    dispute = at(client, then, "POST", f"/_fake/charges/{intent['latest_charge']}/dispute", {"reason": "duplicate"})

    assert dispute["evidence_details"]["due_by"] == then + 7 * DAY
    assert abs(client.control("GET", "clock")["now"] - time.time()) < 5


HOLD = {
    "amount": 1000,
    "currency": "usd",
    "payment_method": "pm_card_visa",
    "confirm": True,
    "capture_method": "manual",
}


def test_a_hold_placed_in_the_past_waits_while_the_clock_rests(client):
    then = int(time.time()) - 30 * DAY
    client.control("POST", "clock/rest", {"resting": True})
    held = at(client, then, "POST", "/v1/payment_intents", HOLD)
    client.stripe("GET", "/v1/balance_transactions")  # by today's clock the hold expired weeks ago
    captured = at(client, then + 2 * DAY, "POST", f"/v1/payment_intents/{held['id']}/capture")
    assert captured["status"] == "succeeded"

    late = at(client, then, "POST", "/v1/payment_intents", HOLD)
    client.control("POST", "clock/rest", {"resting": False})
    _, now = client.stripe("GET", f"/v1/payment_intents/{late['id']}")
    assert now["status"] == "canceled"
