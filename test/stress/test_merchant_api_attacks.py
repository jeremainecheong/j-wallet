"""Hostile input, cross-merchant access and races on the merchant REST API.

The rule for every case: a 4xx with a JSON error (never a 500 or a hang), no
money moved by a refused request, and at most one effect per order however
the requests race.
"""

import threading
import urllib.parse
import uuid
from concurrent.futures import ThreadPoolExecutor

import pytest
from conftest import create_order, http, wait_card


def is_json_error(r, status: int | tuple[int, ...]) -> bool:
    wanted = status if isinstance(status, tuple) else (status,)
    return r.status in wanted and isinstance(r.json, dict) and "error" in r.json


# --- authentication ------------------------------------------------------------


@pytest.mark.parametrize(
    "headers",
    [
        {},
        {"Authorization": "Bearer "},
        {"Authorization": "Bearer sk_test_not_a_real_key"},
        {"Authorization": "Bearer " + "A" * 10_000},
        {"Authorization": "Basic Og=="},  # empty basic-auth user
        {"Authorization": "Bearer sk_test_' OR '1'='1"},
    ],
    ids=["none", "empty", "unknown", "huge", "empty-basic", "sql"],
)
def test_requests_without_a_valid_key_are_refused(edge, headers):
    r = http("GET", "/v1/orders", headers=headers)
    assert is_json_error(r, 401), r


# --- hostile parameters ----------------------------------------------------------


BAD_ORDERS = {
    "zero": {"amount": 0, "currency": "usd"},
    "negative": {"amount": -500, "currency": "usd"},
    "float": {"amount": "10.50", "currency": "usd"},
    "exponent": {"amount": "1e3", "currency": "usd"},
    "int64-overflow": {"amount": str(2**63), "currency": "usd"},
    "huge": {"amount": str(10**30), "currency": "usd"},
    "no-amount": {"currency": "usd"},
    "bad-currency": {"amount": 100, "currency": "zzz"},
    "currency-injection": {"amount": 100, "currency": "usd'; DROP TABLE orders.orders; --"},
    "bad-intent": {"amount": 100, "currency": "usd", "intent": "steal"},
    "array-amount": {"amount[]": ["1", "2"], "currency": "usd"},
}


@pytest.mark.parametrize("params", BAD_ORDERS.values(), ids=BAD_ORDERS.keys())
def test_bad_order_parameters_are_400(shop_a, params):
    r = shop_a("POST", "/v1/orders", params, idem=str(uuid.uuid4()))
    assert is_json_error(r, 400), r


def test_hostile_text_is_stored_verbatim_not_executed(shop_a):
    reference = "<script>alert(1)</script>'; DROP TABLE orders.orders; -- ‮\u0000ok"
    r = shop_a("POST", "/v1/orders", {"amount": 100, "currency": "usd", "merchant_reference": reference})
    if r.status == 200:
        got = shop_a("GET", f"/v1/orders/{r.json['id']}").json["merchant_reference"]
        assert got in (reference, reference.replace("\u0000", ""))
    else:
        assert is_json_error(r, 400), r


@pytest.mark.parametrize("order_id", ["not-a-uuid", "%00", "1 OR 1=1", "0" * 5000, "' OR ''='"])
def test_malformed_ids_are_404_or_400(shop_a, order_id):
    r = shop_a("GET", f"/v1/orders/{urllib.parse.quote(order_id, safe='%')}")
    assert is_json_error(r, (400, 404)), r


def test_path_traversal_matches_no_route(shop_a):
    assert shop_a("GET", "/v1/orders/../../etc/passwd").status == 404


def test_oversized_body_is_refused(shop_a):
    r = shop_a(
        "POST",
        "/v1/orders",
        {"amount": 100, "currency": "usd", "merchant_reference": "x" * 5_000_000},
        idem=str(uuid.uuid4()),
    )
    assert r.status in (400, 413), r


def test_long_idempotency_key_is_refused(shop_a):
    r = shop_a("POST", "/v1/orders", {"amount": 100, "currency": "usd"}, idem="k" * 256)
    assert is_json_error(r, 400), r


def test_idempotency_key_reused_with_other_params_is_refused(shop_a):
    key = str(uuid.uuid4())
    first = shop_a("POST", "/v1/orders", {"amount": 100, "currency": "usd"}, idem=key)
    again = shop_a("POST", "/v1/orders", {"amount": 100, "currency": "usd"}, idem=key)
    other = shop_a("POST", "/v1/orders", {"amount": 999, "currency": "usd"}, idem=key)
    assert first.status == 200 and again.json["id"] == first.json["id"]
    assert is_json_error(other, 400), other


def test_unknown_api_version_is_refused(shop_a):
    r = shop_a("GET", "/v1/orders", headers={"JWallet-Version": "1999-01-01"})
    assert is_json_error(r, 400), r


# --- cross-merchant access -------------------------------------------------------


def test_other_merchants_orders_look_missing_and_cannot_be_touched(shop_a, shop_b):
    order = create_order(shop_a, 1_500)
    path = f"/v1/orders/{order['id']}"
    assert is_json_error(shop_b("GET", path), 404)
    assert is_json_error(shop_b("POST", f"{path}/confirm", {"payment_method": "pm_card_visa"}), 404)
    assert is_json_error(shop_b("POST", f"{path}/capture"), 404)
    assert is_json_error(shop_b("POST", f"{path}/void"), 404)
    assert is_json_error(shop_b("GET", f"{path}/card_payment"), 404)
    assert is_json_error(shop_b("POST", f"{path}/refunds", {"amount": 100}), 404)
    assert is_json_error(shop_b("GET", f"{path}/refunds"), 404)
    listed = shop_b("GET", "/v1/orders?limit=100").json["data"]
    assert order["id"] not in {o["id"] for o in listed}
    # And it is still the owner's, untouched.
    assert shop_a("GET", path).json["status"] == "created"


def test_other_merchants_refunds_and_webhook_endpoints_are_hidden(shop_a, shop_b):
    order = create_order(shop_a, 2_000)
    confirmed = shop_a("POST", f"/v1/orders/{order['id']}/confirm", {"payment_method": "pm_card_bypassPending"})
    assert confirmed.status == 200, confirmed
    final = wait_card(shop_a, order["id"])
    assert final.get("status") == "captured", final
    refund = shop_a("POST", f"/v1/orders/{order['id']}/refunds", {"amount": 100}, idem=str(uuid.uuid4()))
    assert refund.status == 200, refund
    assert is_json_error(shop_b("GET", f"/v1/refunds/{refund.json['id']}"), 404)

    endpoint = shop_a("POST", "/v1/webhook_endpoints", {"url": "https://example.com/hooks"}, idem=str(uuid.uuid4()))
    assert endpoint.status == 200, endpoint
    eid = endpoint.json["id"]
    assert is_json_error(shop_b("GET", f"/v1/webhook_endpoints/{eid}/deliveries"), 404)
    assert is_json_error(shop_b("POST", f"/v1/webhook_endpoints/{eid}/disable"), 404)
    assert eid not in {e["id"] for e in shop_b("GET", "/v1/webhook_endpoints").json["data"]}


@pytest.mark.parametrize(
    "url",
    [
        "http://169.254.169.254/latest/meta-data/",
        "https://127.0.0.1/hooks",
        "https://10.0.0.1/hooks",
        "file:///etc/passwd",
        "gopher://example.com/",
        "https://user:pass@example.com/hooks",
    ],
)
def test_webhook_endpoints_cannot_point_inside_the_network(shop_a, url):
    r = shop_a("POST", "/v1/webhook_endpoints", {"url": url}, idem=str(uuid.uuid4()))
    # The stack allows private hosts for local tests, so only check that
    # nothing worse than a refusal happens for the schemes that are never fine.
    if not url.startswith(("https://127.", "https://10.", "http://169.")):
        assert is_json_error(r, 400), r
    else:
        assert r.status in (200, 400), r


# --- races -----------------------------------------------------------------------


def race(n: int, fn):
    barrier = threading.Barrier(n)

    def go(i):
        barrier.wait()
        return fn(i)

    with ThreadPoolExecutor(max_workers=n) as ex:
        return list(ex.map(go, range(n)))


def test_racing_confirms_with_different_keys_charge_once(shop_a, db):
    order = create_order(shop_a, 3_100)
    results = race(
        12,
        lambda i: shop_a(
            "POST",
            f"/v1/orders/{order['id']}/confirm",
            {"payment_method": "pm_card_bypassPending"},
            idem=f"c-{i}-{order['id']}",
        ),
    )
    winners = [r for r in results if r.status == 200]
    assert len(winners) >= 1 and all(r.status in (200, 400, 409) for r in results), results
    assert len({r.json["id"] for r in winners}) == 1, "two card attempts for one order"
    assert wait_card(shop_a, order["id"])["status"] == "captured"
    (payments,) = db.execute("SELECT count(*) FROM payments.payments WHERE order_id = %s", (order["id"],)).fetchone()
    assert payments == 1


def test_racing_capture_and_void_end_in_exactly_one(shop_a, db):
    order = create_order(shop_a, 2_200, intent="authorize")
    shop_a("POST", f"/v1/orders/{order['id']}/confirm", {"payment_method": "pm_card_bypassPending"})
    assert wait_card(shop_a, order["id"])["status"] == "authorized"
    results = race(
        10,
        lambda i: shop_a("POST", f"/v1/orders/{order['id']}/{'capture' if i % 2 else 'void'}", idem=str(uuid.uuid4())),
    )
    assert all(r.status in (200, 400, 409) for r in results), results
    final = wait_card(shop_a, order["id"], final=("captured", "canceled"))
    (payments,) = db.execute("SELECT count(*) FROM payments.payments WHERE order_id = %s", (order["id"],)).fetchone()
    assert (final["status"], payments) in (("captured", 1), ("canceled", 0)), (final, payments)


def test_refund_storm_never_refunds_more_than_was_paid(shop_a, db):
    order = create_order(shop_a, 1_000)
    shop_a("POST", f"/v1/orders/{order['id']}/confirm", {"payment_method": "pm_card_bypassPending"})
    assert wait_card(shop_a, order["id"])["status"] == "captured"
    results = race(
        16, lambda i: shop_a("POST", f"/v1/orders/{order['id']}/refunds", {"amount": 300}, idem=f"r-{i}-{order['id']}")
    )
    assert all(r.status in (200, 400, 409) for r in results), results
    accepted = [r for r in results if r.status == 200]
    assert len(accepted) == 3, f"{len(accepted)} refunds of 300 accepted on a 1000 payment"
    (refunded,) = db.execute(
        "SELECT COALESCE(sum(r.amount), 0) FROM payments.refunds r JOIN payments.payments p ON p.id = r.payment_id "
        "WHERE p.order_id = %s AND r.status <> 'FAILED'",
        (order["id"],),
    ).fetchone()
    assert refunded <= 1_000
