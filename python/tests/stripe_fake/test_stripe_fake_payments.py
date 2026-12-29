import pytest
from stripe_fake import forms


def test_form_encoding_round_trips_nested_params():
    params = {"a": 1, "metadata": {"k": "v"}, "types": ["card", "x"], "cap": {"t": {"requested": True}}}
    assert forms.decode(forms.encode(params)) == {
        "a": "1", "metadata": {"k": "v"}, "types": ["card", "x"], "cap": {"t": {"requested": "true"}},
    }  # fmt: skip
    assert forms.decode("expand[]=a&expand[]=b") == {"expand": ["a", "b"]}


def test_rejects_missing_and_live_keys(fake, client):
    status, body, _ = client.raw("GET", "/v1/balance", None, {})
    assert status == 401
    client.api_key = "sk_live_nope"
    status, _ = client.stripe("GET", "/v1/balance")
    assert status == 401


def test_unknown_params_are_rejected_like_stripe(client):
    status, body = client.stripe("POST", "/v1/payment_intents", {"amount": 1000, "currency": "usd", "colour": "red"})
    assert status == 400
    assert body["error"]["code"] == "parameter_unknown"
    assert body["error"]["param"] == "colour"


def test_automatic_capture_succeeds_settles_and_signs_webhooks(client, pay, receiver):
    status, pi = pay(1000, metadata={"jwallet_attempt_id": "att_1"})
    assert status == 200
    assert pi["status"] == "succeeded"
    assert pi["amount_received"] == 1000
    _, charge = client.stripe("GET", f"/v1/charges/{pi['latest_charge']}")
    assert charge["captured"] and charge["metadata"] == {"jwallet_attempt_id": "att_1"}
    _, bt = client.stripe("GET", f"/v1/balance_transactions/{charge['balance_transaction']}")
    assert (bt["type"], bt["amount"], bt["fee"], bt["net"], bt["status"]) == ("charge", 1000, 59, 941, "pending")
    receiver.wait_for(3)
    assert receiver.types() == ["payment_intent.created", "charge.succeeded", "payment_intent.succeeded"]
    assert receiver.bad_signatures == 0


def test_decline_answers_402_with_the_payment_intent(pay):
    status, body = pay(1000, pm="pm_card_chargeDeclinedInsufficientFunds")
    assert status == 402
    err = body["error"]
    assert (err["type"], err["code"], err["decline_code"]) == ("card_error", "card_declined", "insufficient_funds")
    assert err["payment_intent"]["status"] == "requires_payment_method"
    assert err["payment_intent"]["last_payment_error"]["decline_code"] == "insufficient_funds"


def test_manual_capture_partial_and_over_capture(client, pay):
    _, pi = pay(5000, capture_method="manual")
    assert (pi["status"], pi["amount_capturable"]) == ("requires_capture", 5000)
    status, body = client.stripe("POST", f"/v1/payment_intents/{pi['id']}/capture", {"amount_to_capture": 6000})
    assert status == 400 and body["error"]["code"] == "amount_too_large"
    _, pi = client.stripe("POST", f"/v1/payment_intents/{pi['id']}/capture", {"amount_to_capture": 3000})
    assert (pi["status"], pi["amount_received"]) == ("succeeded", 3000)
    status, body = client.stripe("POST", f"/v1/payment_intents/{pi['id']}/capture")
    assert status == 400 and body["error"]["code"] == "payment_intent_unexpected_state"


def test_uncaptured_authorisation_expires_after_seven_days(client, pay, receiver):
    _, pi = pay(5000, capture_method="manual")
    client.control("POST", "clock/advance", {"days": 7})
    _, pi = client.stripe("GET", f"/v1/payment_intents/{pi['id']}")
    assert (pi["status"], pi["cancellation_reason"]) == ("canceled", "automatic")
    receiver.wait_for(5)
    assert receiver.types()[-2:] == ["charge.expired", "payment_intent.canceled"]


def test_cancel(client, pay):
    _, pi = pay(5000, capture_method="manual")
    _, pi = client.stripe("POST", f"/v1/payment_intents/{pi['id']}/cancel", {"cancellation_reason": "abandoned"})
    assert pi["status"] == "canceled"


def test_idempotency_replays_rejects_mismatch_and_expires(client, pay):
    status1, first = pay(1000, key="att_1:create")
    status2, again, headers = client.stripe_full(
        "POST", "/v1/payment_intents",
        {"amount": 1000, "currency": "usd", "payment_method": "pm_card_visa", "confirm": True},
        idempotency_key="att_1:create",
    )  # fmt: skip
    assert (status1, status2) == (200, 200)
    assert again["id"] == first["id"]
    assert headers["Idempotent-Replayed"] == "true"
    status, body = pay(2000, key="att_1:create")
    assert status == 400 and body["error"]["type"] == "idempotency_error"
    assert client.control("GET", "effects?idempotency_key=att_1:create")["applied"] == 1
    client.control("POST", "clock/advance", {"days": 1})
    _, fresh = pay(2000, key="att_1:create")
    assert fresh["id"] != first["id"]


def test_declines_are_replayed_too(pay):
    s1, b1 = pay(1000, pm="pm_card_chargeDeclined", key="k")
    s2, b2 = pay(1000, pm="pm_card_chargeDeclined", key="k")
    assert s1 == s2 == 402
    assert b1["error"]["payment_intent"]["id"] == b2["error"]["payment_intent"]["id"]


def test_search_by_metadata(client, pay):
    pay(1000, metadata={"jwallet_attempt_id": "att_9"})
    pay(1000, metadata={"jwallet_attempt_id": "att_10"})
    _, found = client.stripe("GET", "/v1/payment_intents/search", {"query": "metadata['jwallet_attempt_id']:'att_9'"})
    assert found["object"] == "search_result"
    assert [p["metadata"]["jwallet_attempt_id"] for p in found["data"]] == ["att_9"]
    _, found = client.stripe(
        "GET", "/v1/payment_intents/search", {"query": "metadata['jwallet_attempt_id']:'att_10' AND status:'succeeded'"}
    )
    assert len(found["data"]) == 1


def test_three_d_secure_waits_for_the_buyer(client, pay, receiver):
    _, pi = pay(1000, pm="pm_card_threeDSecure2Required")
    assert pi["status"] == "requires_action" and pi["next_action"]["type"] == "use_stripe_sdk"
    done = client.control("POST", f"payment_intents/{pi['id']}/authenticate", {"outcome": "succeed"})
    assert done["status"] == "succeeded"
    _, pi2 = pay(1000, pm="pm_card_threeDSecure2Required")
    failed = client.control("POST", f"payment_intents/{pi2['id']}/authenticate", {"outcome": "fail"})
    assert failed["status"] == "requires_payment_method"
    assert failed["last_payment_error"]["code"] == "payment_intent_authentication_failure"


def test_three_d_secure_is_declined_when_the_buyer_is_not_there(client):
    params = {"amount": 1000, "currency": "usd", "payment_method": "pm_card_threeDSecure2Required", "confirm": "true"}
    status, body = client.stripe("POST", "/v1/payment_intents", params | {"off_session": "true"})
    assert (status, body["error"]["decline_code"]) == (402, "authentication_required")
    assert body["error"]["payment_intent"]["status"] == "requires_payment_method"


@pytest.mark.parametrize("amount", [None, 400])
def test_refunds(client, pay, amount):
    _, pi = pay(1000)
    params = {"payment_intent": pi["id"]} | ({"amount": amount} if amount else {})
    _, refund = client.stripe("POST", "/v1/refunds", params)
    assert (refund["status"], refund["amount"]) == ("succeeded", amount or 1000)
    _, bt = client.stripe("GET", f"/v1/balance_transactions/{refund['balance_transaction']}")
    assert (bt["type"], bt["amount"]) == ("refund", -(amount or 1000))
    status, body = client.stripe("POST", "/v1/refunds", {"payment_intent": pi["id"], "amount": 1000})
    assert status == 400


def test_refund_can_fail_later(client, pay, receiver):
    _, pi = pay(1000, pm="pm_card_refundFail")
    _, refund = client.stripe("POST", "/v1/refunds", {"payment_intent": pi["id"]})
    assert refund["status"] == "succeeded"
    _, refund = client.stripe("GET", f"/v1/refunds/{refund['id']}")
    assert (refund["status"], refund["failure_reason"]) == ("failed", "expired_or_canceled_card")
    receiver.wait_for(7)
    assert "refund.failed" in receiver.types()


def test_lists_page_newest_first_and_expand(client, pay):
    ids = [pay(1000 + i)[1]["id"] for i in range(5)]
    _, page = client.stripe("GET", "/v1/payment_intents", {"limit": 2})
    assert [p["id"] for p in page["data"]] == ids[::-1][:2] and page["has_more"]
    _, page2 = client.stripe("GET", "/v1/payment_intents", {"limit": 10, "starting_after": page["data"][-1]["id"]})
    assert [p["id"] for p in page2["data"]] == ids[::-1][2:] and not page2["has_more"]
    _, bts = client.stripe("GET", "/v1/balance_transactions", {"type": "charge", "expand": ["data.source"]})
    assert bts["data"][0]["source"]["payment_intent"] == ids[-1]


def test_ids_are_random_by_default_and_repeatable_with_a_seed():
    from stripe_fake import Config, FakeClient, FakeStripe

    def first_pi_id(config):
        with FakeStripe(port=0, config=config) as fake:
            client = FakeClient(fake.url)
            params = {"amount": 1000, "currency": "usd", "payment_method": "pm_card_visa", "confirm": True}
            first = client.stripe("POST", "/v1/payment_intents", params)[1]["id"]
            client.control("POST", "reset")
            after_reset = client.stripe("POST", "/v1/payment_intents", params)[1]["id"]
            client.close()
            return first, after_reset

    a, a_reset = first_pi_id(Config())
    b, _ = first_pi_id(Config())
    assert len({a, a_reset, b}) == 3
    assert first_pi_id(Config(seed="fixed")) == first_pi_id(Config(seed="fixed"))
