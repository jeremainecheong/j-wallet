import calendar
import datetime

import pytest
from stripe_fake.banks import arrival

MANDATE = {"customer_acceptance": {"type": "online", "online": {"ip_address": "203.0.113.1", "user_agent": "test"}}}


def link(client, token="pm_usBankAccount_success", customer=None, **extra):
    if customer is None:
        _, created = client.stripe("POST", "/v1/customers", {"email": "buyer@example.com"})
        customer = created["id"]
    params = {
        "customer": customer,
        "payment_method": token,
        "payment_method_types": ["us_bank_account"],
        "confirm": True,
        "mandate_data": MANDATE,
        "expand": ["payment_method"],
        **extra,
    }
    return client.stripe("POST", "/v1/setup_intents", params)


def debit(client, token="pm_usBankAccount_success", amount=10_000):
    _, setup = link(client, token)
    params = {
        "amount": amount,
        "currency": "usd",
        "customer": setup["customer"],
        "payment_method": setup["payment_method"]["id"],
        "payment_method_types": ["us_bank_account"],
        "confirm": True,
    }
    return client.stripe("POST", "/v1/payment_intents", params)


def read(client, pi):
    return client.stripe("GET", f"/v1/payment_intents/{pi['id']}")[1]


def movements(client, pi):
    params = {"source": pi["latest_charge"], "limit": 10}
    _, page = client.stripe("GET", "/v1/balance_transactions", params)
    return [(t["type"], t["amount"], t["fee"], t["status"]) for t in reversed(page["data"])]


def test_linking_gives_the_customer_their_own_account(client):
    status, setup = link(client)
    assert (status, setup["status"]) == (200, "succeeded")
    pm = setup["payment_method"]
    assert (pm["type"], pm["customer"]) == ("us_bank_account", setup["customer"])
    assert pm["us_bank_account"]["last4"] == "6789"
    _, again = link(client, customer=setup["customer"])
    _, other = link(client)
    prints = [s["payment_method"]["us_bank_account"]["fingerprint"] for s in (setup, again, other)]
    assert prints[0] == prints[1] != prints[2]


def test_linking_needs_a_mandate_and_a_confirmable_account(client):
    assert link(client, mandate_data={})[0] == 400
    assert link(client, "pm_usBankAccount_failMicrodeposits")[1]["status"] == "requires_action"
    assert link(client, "pm_card_visa")[0] == 400


def test_a_payment_takes_days_and_then_succeeds(client, receiver):
    status, pi = debit(client)
    assert (status, pi["status"]) == (200, "processing")
    assert movements(client, pi) == [("payment", 10_000, 80, "pending")]
    assert client.stripe("POST", f"/v1/payment_intents/{pi['id']}/cancel")[0] == 400
    client.control("POST", "clock/advance", {"days": 2})
    assert read(client, pi)["status"] == "processing"
    client.control("POST", "clock/advance", {"days": 8})
    assert read(client, pi)["status"] == "succeeded"
    assert movements(client, pi) == [("payment", 10_000, 80, "available")]
    client.control("POST", "webhooks/flush")
    assert {"payment_intent.processing", "payment_intent.succeeded"} <= set(receiver.types())


def test_the_fee_stops_at_five_dollars(client):
    _, pi = debit(client, amount=100_000)
    assert movements(client, pi)[0][2] == 500


def test_a_bounced_payment_is_undone(client):
    _, pi = debit(client, "pm_usBankAccount_insufficientFunds")
    client.control("POST", "clock/advance", {"days": 10})
    after = read(client, pi)
    assert after["status"] == "requires_payment_method"
    assert after["last_payment_error"]["code"] == "insufficient_funds"
    assert movements(client, pi) == [
        ("payment", 10_000, 80, "available"),
        ("payment_failure_refund", -10_000, -80, "available"),
    ]


def test_money_taken_back_after_it_arrived_is_a_lost_dispute(client):
    _, pi = debit(client, "pm_usBankAccount_dispute")
    client.control("POST", "clock/advance", {"days": 10})
    assert read(client, pi)["status"] == "succeeded"
    client.control("POST", "clock/advance", {"days": 1})
    _, page = client.stripe("GET", "/v1/disputes", {"payment_intent": pi["id"]})
    assert [(d["status"], d["reason"], d["amount"]) for d in page["data"]] == [("lost", "debit_not_authorized", 10_000)]


def test_a_stuck_payment_waits_for_the_controls(client):
    _, pi = debit(client, "pm_usBankAccount_processing")
    client.control("POST", "clock/advance", {"days": 30})
    assert read(client, pi)["status"] == "processing"
    client.control("POST", f"payment_intents/{pi['id']}/settle")
    assert read(client, pi)["status"] == "succeeded"
    client.control("POST", f"payment_intents/{pi['id']}/return", {"code": "account_closed"})
    _, page = client.stripe("GET", "/v1/disputes", {"payment_intent": pi["id"]})
    assert page["data"][0]["reason"] == "bank_cannot_process"


def test_the_bank_can_be_told_to_bounce_now(client):
    _, pi = debit(client)
    client.control("POST", f"payment_intents/{pi['id']}/return", {"code": "no_account"})
    client.control("POST", "clock/advance", {"days": 10})  # the arrival it had planned does nothing
    assert read(client, pi)["last_payment_error"]["code"] == "no_account"
    assert sum(amount for _, amount, _, _ in movements(client, pi)) == 0


def test_a_refused_payment_never_starts(client):
    status, body = debit(client, "pm_usBankAccount_weeklyLimitExceeded")
    assert status == 402
    assert body["error"]["payment_intent"]["status"] == "requires_payment_method"


def test_a_bank_account_needs_its_own_payment_type(client):
    _, setup = link(client)
    params = {"amount": 1_000, "currency": "usd", "customer": setup["customer"], "confirm": True}
    params["payment_method"] = setup["payment_method"]["id"]
    assert client.stripe("POST", "/v1/payment_intents", params)[0] == 400


@pytest.mark.parametrize(
    ("submitted", "arrives"),
    [
        ((2026, 12, 14, 15), (2026, 12, 18)),  # Monday to Friday
        ((2026, 12, 15, 1), (2026, 12, 18)),  # still Monday evening in New York
        ((2026, 12, 15, 3), (2026, 12, 21)),  # after 9 pm there: Tuesday's
        ((2026, 12, 19, 15), (2026, 12, 28)),  # a Saturday, with Christmas on the way
        ((2027, 7, 1, 15), (2027, 7, 8)),  # the 4th is a Sunday, kept on Monday
    ],
)
def test_arrival_counts_business_days(submitted, arrives):
    at = arrival(calendar.timegm((*submitted, 0, 0)))
    assert datetime.datetime.fromtimestamp(at, datetime.UTC).date() == datetime.date(*arrives)
