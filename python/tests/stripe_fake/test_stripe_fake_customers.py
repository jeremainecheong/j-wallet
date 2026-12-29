def _customer(client, email="buyer@example.com"):
    status, customer = client.stripe("POST", "/v1/customers", {"email": email, "metadata": {"jwallet_buyer_id": "b1"}})
    assert status == 200
    return customer


def test_attaching_a_test_token_creates_a_saved_card(client):
    customer = _customer(client)
    status, pm = client.stripe("POST", "/v1/payment_methods/pm_card_mastercard/attach", {"customer": customer["id"]})
    assert status == 200
    assert pm["id"] != "pm_card_mastercard" and pm["id"].startswith("pm_")
    assert pm["customer"] == customer["id"]
    assert (pm["card"]["brand"], pm["card"]["last4"]) == ("mastercard", "4444")
    assert "_template" not in pm

    # Attaching the same saved card again is a no-op.
    status, again = client.stripe("POST", f"/v1/payment_methods/{pm['id']}/attach", {"customer": customer["id"]})
    assert status == 200 and again["id"] == pm["id"]

    status, listed = client.stripe("GET", "/v1/payment_methods", {"customer": customer["id"], "type": "card"})
    assert status == 200 and [p["id"] for p in listed["data"]] == [pm["id"]]


def test_a_saved_card_pays_only_with_its_customer(client):
    customer = _customer(client)
    _, pm = client.stripe("POST", "/v1/payment_methods/pm_card_visa/attach", {"customer": customer["id"]})
    params = {"amount": 1500, "currency": "usd", "payment_method": pm["id"], "confirm": "true"}

    status, body = client.stripe("POST", "/v1/payment_intents", params)
    assert status == 400 and body["error"]["param"] == "payment_method"

    status, pi = client.stripe("POST", "/v1/payment_intents", {**params, "customer": customer["id"]})
    assert status == 200 and pi["status"] == "succeeded"


def test_saved_cards_keep_their_behaviour(client):
    customer = _customer(client)
    _, pm = client.stripe("POST", "/v1/payment_methods/pm_card_chargeDeclined/attach", {"customer": customer["id"]})
    status, body = client.stripe(
        "POST",
        "/v1/payment_intents",
        {"amount": 1500, "currency": "usd", "payment_method": pm["id"], "customer": customer["id"], "confirm": "true"},
    )
    assert status == 402
    assert body["error"]["payment_intent"]["status"] == "requires_payment_method"


def test_a_detached_card_cannot_be_used_again(client):
    customer = _customer(client)
    _, pm = client.stripe("POST", "/v1/payment_methods/pm_card_visa/attach", {"customer": customer["id"]})
    status, detached = client.stripe("POST", f"/v1/payment_methods/{pm['id']}/detach")
    assert status == 200 and detached["customer"] is None

    status, _ = client.stripe("POST", f"/v1/payment_methods/{pm['id']}/detach")
    assert status == 400
    status, _ = client.stripe("POST", f"/v1/payment_methods/{pm['id']}/attach", {"customer": customer["id"]})
    assert status == 400
    status, _ = client.stripe(
        "POST",
        "/v1/payment_intents",
        {"amount": 1500, "currency": "usd", "payment_method": pm["id"], "confirm": "true"},
    )
    assert status == 400


def test_an_expired_card_is_refused_and_unknown_ids_are_missing(client):
    customer = _customer(client)
    status, body = client.stripe(
        "POST", "/v1/payment_methods/pm_card_chargeDeclinedExpiredCard/attach", {"customer": customer["id"]}
    )
    assert status == 402 and body["error"]["code"] == "expired_card"
    status, _ = client.stripe("POST", "/v1/payment_methods/pm_nope/attach", {"customer": customer["id"]})
    assert status == 404
    status, _ = client.stripe("POST", "/v1/payment_methods/pm_card_visa/attach", {"customer": "cus_nope"})
    assert status == 404
    status, _ = client.stripe("GET", "/v1/payment_methods/pm_card_visa")
    assert status == 200


def test_a_deleted_customer_is_gone_and_loses_its_cards(client):
    customer = _customer(client)
    status, card = client.stripe("POST", "/v1/payment_methods/pm_card_visa/attach", {"customer": customer["id"]})
    assert status == 200
    status, body = client.stripe("DELETE", f"/v1/customers/{customer['id']}")
    assert status == 200 and body["deleted"] is True
    status, body = client.stripe("GET", f"/v1/payment_methods/{card['id']}")
    assert status == 200 and body["customer"] is None
    status, _ = client.stripe("POST", "/v1/payment_methods/pm_card_visa/attach", {"customer": customer["id"]})
    assert status == 404
