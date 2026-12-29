from datetime import UTC, datetime
from http.client import HTTPConnection
from urllib.parse import urlencode

import pytest
from stripe_fake.billing import add_months

KEYS = {"growth": 4_900, "scale": 24_900}


@pytest.fixture
def prices(client):
    out = {}
    for code, amount in KEYS.items():
        _, out[code] = client.stripe(
            "POST",
            "/v1/prices",
            {"currency": "usd", "unit_amount": amount, "lookup_key": f"jwallet_{code}_v1",
             "recurring": {"interval": "month"}, "product_data": {"name": code.title()}},
        )  # fmt: skip
    return out


@pytest.fixture
def customer(client):
    return client.stripe("POST", "/v1/customers", {"email": "ana@example.com", "name": "Corner Bakery"})[1]


def checkout(client, customer, price):
    status, session = client.stripe(
        "POST",
        "/v1/checkout/sessions",
        {"mode": "subscription", "customer": customer["id"], "line_items": [{"price": price["id"], "quantity": 1}],
         "success_url": "http://shop.test/billing?checkout=success", "cancel_url": "http://shop.test/billing",
         "subscription_data": {"metadata": {"jwallet_account_id": "a1"}}},
    )  # fmt: skip
    assert status == 200
    return session


def subscribe(client, customer, price, card="pm_card_visa"):
    session = checkout(client, customer, price)
    done = client.control("POST", f"checkout/{session['id']}/complete", {"payment_method": card})
    return subscription(client, done["subscription"])


def subscription(client, sub_id):
    return client.stripe(
        "GET", f"/v1/subscriptions/{sub_id}", {"expand": ["latest_invoice", "default_payment_method"]}
    )[1]


def invoice(client, in_id):
    return client.stripe("GET", f"/v1/invoices/{in_id}", {"expand": ["payments"]})[1]


def change(client, sub, **params):
    return client.stripe("POST", f"/v1/subscriptions/{sub['id']}", params)


def to_price(sub, price):
    return [{"id": sub["items"]["data"][0]["id"], "price": price["id"]}]


def events(client):
    return [e["type"] for e in reversed(client.stripe("GET", "/v1/events", {"limit": 100})[1]["data"])]


def test_prices_are_found_by_lookup_key_and_keys_are_unique(client, prices):
    _, found = client.stripe("GET", "/v1/prices", {"lookup_keys": ["jwallet_scale_v1"]})
    assert [p["id"] for p in found["data"]] == [prices["scale"]["id"]]
    status, body = client.stripe(
        "POST", "/v1/prices",
        {"currency": "usd", "unit_amount": 1, "lookup_key": "jwallet_scale_v1", "product_data": {"name": "X"}},
    )  # fmt: skip
    assert status == 400 and body["error"]["param"] == "lookup_key"


def test_checkout_starts_a_paid_subscription(client, customer, prices):
    sub = subscribe(client, customer, prices["growth"])
    assert (sub["status"], sub["metadata"]) == ("active", {"jwallet_account_id": "a1"})
    assert sub["items"]["data"][0]["price"]["lookup_key"] == "jwallet_growth_v1"
    assert sub["default_payment_method"]["card"]["last4"] == "4242"
    paid = invoice(client, sub["latest_invoice"]["id"])
    assert (paid["status"], paid["amount_paid"], paid["billing_reason"]) == ("paid", 4_900, "subscription_create")
    assert paid["payments"]["data"][0]["payment"]["payment_intent"].startswith("pi_")
    assert events(client)[-5:] == [
        "customer.subscription.created", "invoice.created", "invoice.finalized", "invoice.paid",
        "checkout.session.completed",
    ]  # fmt: skip


def test_a_period_renews_an_hour_after_it_ends_with_usage_added(client, customer, prices):
    sub = subscribe(client, customer, prices["growth"])
    client.control("POST", "clock/advance", {"days": 31})
    renewed = subscription(client, sub["id"])
    assert renewed["items"]["data"][0]["current_period_start"] == sub["items"]["data"][0]["current_period_end"]
    draft = renewed["latest_invoice"]
    assert draft["status"] == "draft"

    usage = {"customer": customer["id"], "amount": 250, "currency": "usd", "description": "Extra payments"}
    assert client.stripe("POST", "/v1/invoiceitems", {**usage, "invoice": draft["id"]})[0] == 200
    client.control("POST", "clock/advance", {"seconds": 3_600})
    paid = invoice(client, draft["id"])
    assert (paid["status"], paid["amount_paid"]) == ("paid", 5_150)

    # Too late for this invoice: it waits for the next one.
    status, body = client.stripe("POST", "/v1/invoiceitems", {**usage, "invoice": draft["id"]})
    assert status == 400 and body["error"]["code"] == "invoice_not_editable"
    client.stripe("POST", "/v1/invoiceitems", usage)
    client.control("POST", "clock/advance", {"days": 31})
    assert subscription(client, sub["id"])["latest_invoice"]["total"] == 5_150


def test_an_upgrade_charges_the_difference_now(client, customer, prices):
    sub = subscribe(client, customer, prices["growth"])
    status, body = change(
        client, sub, items=to_price(sub, prices["scale"]), proration_behavior="always_invoice",
        payment_behavior="error_if_incomplete",
    )  # fmt: skip
    assert status == 200 and body["items"]["data"][0]["price"]["id"] == prices["scale"]["id"]
    assert invoice(client, body["latest_invoice"])["amount_paid"] == pytest.approx(20_000, abs=2)


def test_a_refused_upgrade_changes_nothing(client, customer, prices):
    sub = subscribe(client, customer, prices["growth"])
    portal = client.stripe("POST", "/v1/billing_portal/sessions", {"customer": customer["id"]})[1]
    client.control("POST", f"portal/{portal['id']}/card", {"payment_method": "pm_card_chargeCustomerFail"})
    status, body = change(
        client, sub, items=to_price(sub, prices["scale"]), proration_behavior="always_invoice",
        payment_behavior="error_if_incomplete",
    )  # fmt: skip
    assert status == 402 and body["error"]["code"] == "card_declined"
    after = subscription(client, sub["id"])
    assert after["items"]["data"][0]["price"]["id"] == prices["growth"]["id"]
    assert after["latest_invoice"]["id"] == sub["latest_invoice"]["id"]


def test_a_downgrade_without_proration_bills_less_next_time(client, customer, prices):
    sub = subscribe(client, customer, prices["scale"])
    change(client, sub, items=to_price(sub, prices["growth"]), proration_behavior="none")
    client.control("POST", "clock/advance", {"days": 31})
    assert subscription(client, sub["id"])["latest_invoice"]["total"] == 4_900


def test_cancelling_keeps_the_paid_period(client, customer, prices):
    sub = subscribe(client, customer, prices["growth"])
    assert change(client, sub, cancel_at_period_end="true")[1]["status"] == "active"
    client.control("POST", "clock/advance", {"days": 31})
    assert subscription(client, sub["id"])["status"] == "canceled"
    assert events(client)[-1] == "customer.subscription.deleted"


def fail_renewal(client, customer, price):
    sub = subscribe(client, customer, price)
    portal = client.stripe("POST", "/v1/billing_portal/sessions", {"customer": customer["id"]})[1]
    client.control("POST", f"portal/{portal['id']}/card", {"payment_method": "pm_card_chargeCustomerFail"})
    client.control("POST", "clock/advance", {"days": 31})
    client.control("POST", "clock/advance", {"seconds": 3_600})
    return subscription(client, sub["id"])


def test_an_unpaid_renewal_is_retried_then_cancelled(client, customer, prices):
    sub = fail_renewal(client, customer, prices["growth"])
    assert sub["status"] == "past_due"
    assert (sub["latest_invoice"]["status"], sub["latest_invoice"]["attempt_count"]) == ("open", 1)
    assert sub["latest_invoice"]["next_payment_attempt"]
    for days in (3, 5):
        client.control("POST", "clock/advance", {"days": days})
        assert subscription(client, sub["id"])["status"] == "past_due"
    client.control("POST", "clock/advance", {"days": 7})
    assert subscription(client, sub["id"])["status"] == "canceled"


def test_paying_the_open_invoice_restores_the_subscription(client, customer, prices):
    sub = fail_renewal(client, customer, prices["growth"])
    path = f"/_fake/invoice/{sub['latest_invoice']['id']}"
    status, html, _ = page(client, "POST", path, {"number": "5555 5555 5555 4444"})
    assert status == 200 and "Paid" in html
    assert subscription(client, sub["id"])["status"] == "active"


def test_an_amount_too_small_to_charge_waits_for_the_next_invoice(client, customer, prices):
    item = {"customer": customer["id"], "amount": 30, "currency": "usd"}
    params = {"customer": customer["id"], "auto_advance": "true", "pending_invoice_items_behavior": "include"}
    client.stripe("POST", "/v1/invoiceitems", item)
    _, small = client.stripe("POST", "/v1/invoices", params)
    client.control("POST", "clock/advance", {"seconds": 3_600})
    settled = invoice(client, small["id"])
    assert (settled["status"], settled["amount_paid"], settled["payments"]["data"]) == ("paid", 0, [])
    client.stripe("POST", "/v1/invoiceitems", item)
    _, following = client.stripe("POST", "/v1/invoices", params)
    assert following["amount_due"] == 60


def page(client, method, path, form=None):
    conn = HTTPConnection(client.host, client.port, timeout=10)
    headers = {"Content-Type": "application/x-www-form-urlencoded"} if form else {}
    conn.request(method, path, urlencode(form) if form else None, headers)
    response = conn.getresponse()
    data = response.read()
    conn.close()
    return response.status, data.decode("latin-1"), response.headers


def test_the_checkout_page_takes_a_card_and_returns(client, customer, prices):
    session = checkout(client, customer, prices["growth"])
    path = f"/_fake/checkout/{session['id']}"
    status, html, _ = page(client, "GET", path)
    assert status == 200 and "Subscribe to Growth" in html and "$49.00" in html

    status, html, _ = page(client, "POST", path, {"number": "4000 0000 0000 0002"})
    assert status == 402 and "Your card was declined." in html
    status, html, _ = page(client, "POST", path, {"number": "1234"})
    assert status == 400 and "test card numbers" in html

    status, _, headers = page(client, "POST", path, {"number": "4000 0025 0000 3155"})
    assert (status, headers["Location"]) == (303, "http://shop.test/billing?checkout=success")
    assert "Payment complete." in page(client, "GET", path)[1]


def test_an_expired_checkout_cannot_be_paid(client, customer, prices):
    session = checkout(client, customer, prices["growth"])
    assert client.stripe("POST", f"/v1/checkout/sessions/{session['id']}/expire")[1]["status"] == "expired"
    assert "expired" in page(client, "POST", f"/_fake/checkout/{session['id']}", {"number": "4242424242424242"})[1]


def test_the_portal_and_invoice_pages(client, customer, prices):
    sub = subscribe(client, customer, prices["growth"])
    _, portal = client.stripe(
        "POST", "/v1/billing_portal/sessions", {"customer": customer["id"], "return_url": "javascript:alert(1)"}
    )
    path = f"/_fake/portal/{portal['id']}"
    status, html, _ = page(client, "GET", path)
    assert status == 200 and "Visa ending in 4242" in html and "javascript:" not in html
    assert "Mastercard ending in 4444" in page(client, "POST", path, {"number": "5555555555554444"})[1]
    status, data, headers = page(client, "GET", f"/_fake/invoice/{sub['latest_invoice']['id']}/pdf")
    assert status == 200 and data.startswith("%PDF-") and headers["Content-Type"] == "application/pdf"


def test_months_end_on_their_last_day():
    def shift(date, months):
        start = int(datetime.fromisoformat(date).replace(tzinfo=UTC).timestamp())
        return datetime.fromtimestamp(add_months(start, months, 31), UTC).date().isoformat()

    assert shift("2027-01-31", 1) == "2027-02-28"
    assert shift("2027-02-28", 1) == "2027-03-31"
    assert shift("2027-12-31", 1) == "2028-01-31"
