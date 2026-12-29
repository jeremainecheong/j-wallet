def test_new_account_starts_restricted(client):
    _, acct = client.stripe(
        "POST", "/v1/accounts",
        {"type": "express", "business_type": "company", "business_profile": {"name": "Shop"},
         "metadata": {"jwallet_merchant_id": "m_1"}, "settings": {"payouts": {"schedule": {"interval": "manual"}}},
         "capabilities": {"card_payments": {"requested": True}, "transfers": {"requested": True}}},
        idempotency_key="m_1:account",
    )  # fmt: skip
    assert acct["charges_enabled"] is False and acct["payouts_enabled"] is False
    assert acct["capabilities"] == {"card_payments": "inactive", "transfers": "inactive"}
    assert acct["requirements"]["currently_due"] and acct["requirements"]["disabled_reason"]
    assert acct["settings"]["payouts"]["schedule"]["interval"] == "manual"
    _, link = client.stripe(
        "POST",
        "/v1/account_links",
        {"account": acct["id"], "type": "account_onboarding", "refresh_url": "http://x/r", "return_url": "http://x/ok"},
    )
    assert "/_fake/onboard/" in link["url"]


def test_verify_and_restrict_send_connect_events(client, receiver):
    _, acct = client.stripe(
        "POST", "/v1/accounts", {"type": "express", "capabilities": {"transfers": {"requested": True}}}
    )
    verified = client.control("POST", f"accounts/{acct['id']}/verify")
    assert verified["charges_enabled"] and verified["capabilities"] == {"transfers": "active"}
    assert verified["requirements"]["currently_due"] == []
    restricted = client.control(
        "POST", f"accounts/{acct['id']}/restrict",
        {"disabled_reason": "requirements.past_due", "past_due": ["individual.verification.document"]},
    )  # fmt: skip
    assert restricted["payouts_enabled"] is False
    assert restricted["requirements"]["past_due"] == ["individual.verification.document"]
    events = receiver.wait_for(4)
    assert [e["type"] for e in events] == ["account.updated", "capability.updated"] * 2
    assert all(e["account"] == acct["id"] for e in events)
    assert events[1]["data"]["object"] == {
        "id": "transfers", "object": "capability", "account": acct["id"], "requested": True, "status": "active",
    }  # fmt: skip


def test_transfer_needs_capability_and_funds(client, pay):
    _, acct = client.stripe(
        "POST", "/v1/accounts", {"type": "express", "capabilities": {"transfers": {"requested": True}}}
    )
    status, body = client.stripe("POST", "/v1/transfers", {"amount": 100, "currency": "usd", "destination": acct["id"]})
    assert body["error"]["code"] == "insufficient_capabilities_for_transfer"
    client.control("POST", f"accounts/{acct['id']}/verify")
    status, body = client.stripe("POST", "/v1/transfers", {"amount": 100, "currency": "usd", "destination": acct["id"]})
    assert body["error"]["code"] == "balance_insufficient"  # card funds are still pending


def test_money_out_transfer_then_payout_paid(client, pay, connected, receiver):
    _, pi = pay(10_000)
    _, charge = client.stripe("GET", f"/v1/charges/{pi['latest_charge']}")
    _, tr = client.stripe(
        "POST", "/v1/transfers",
        {"amount": 9000, "currency": "usd", "destination": connected, "source_transaction": charge["id"],
         "transfer_group": "order_1"},
    )  # fmt: skip
    assert tr["destination_payment"].startswith("py_")
    _, bal = client.stripe("GET", "/v1/balance", account=connected)
    assert (bal["available"][0]["amount"], bal["pending"][0]["amount"]) == (0, 9000)
    status, body = client.stripe("POST", "/v1/payouts", {"amount": 9000, "currency": "usd"}, account=connected)
    assert body["error"]["code"] == "balance_insufficient"
    client.control("POST", "clock/advance", {"days": 2})
    _, po = client.stripe("POST", "/v1/payouts", {"amount": 9000, "currency": "usd"}, account=connected)
    assert po["status"] == "pending"
    _, bts = client.stripe("GET", "/v1/balance_transactions", account=connected)
    assert [b["type"] for b in bts["data"]] == ["payout", "payment"]
    client.control("POST", "clock/advance", {"days": 2})
    _, po = client.stripe("GET", f"/v1/payouts/{po['id']}", account=connected)
    assert po["status"] == "paid"
    status, _ = client.stripe("GET", f"/v1/payouts/{po['id']}")  # not visible from the platform
    assert status == 404
    receiver.wait_for(9)
    assert receiver.types()[-3:] == ["payout.created", "payout.updated", "payout.paid"]


def test_payout_failure_returns_funds(client, connected):
    client.control("POST", "balance_transactions", {"account": connected, "amount": 5000})
    _, po = client.stripe("POST", "/v1/payouts", {"amount": 5000, "currency": "usd"}, account=connected)
    client.control("POST", f"payouts/{po['id']}/fail", {"failure_code": "account_closed"})
    client.control("POST", "clock/advance", {"days": 2})
    _, po = client.stripe("GET", f"/v1/payouts/{po['id']}", account=connected)
    assert (po["status"], po["failure_code"]) == ("failed", "account_closed")
    _, bal = client.stripe("GET", "/v1/balance", account=connected)
    assert bal["available"][0]["amount"] == 5000


def fund(client, account, amount=100_000):
    client.control("POST", "balance_transactions", {"account": account, "amount": amount})


def instant(client, account, amount, **params):
    body = {"amount": amount, "currency": "usd", "method": "instant", **params}
    return client.stripe("POST", "/v1/payouts", body, account=account)


def test_verified_account_has_a_bank_account(client, connected):
    _, acct = client.stripe("GET", f"/v1/accounts/{connected}")
    bank = acct["external_accounts"]["data"][0]
    assert (bank["last4"], bank["default_for_currency"]) == ("6789", True)
    assert bank["available_payout_methods"] == ["standard", "instant"]
    client.control("POST", f"accounts/{connected}/verify")  # reviewing again changes nothing
    _, listed = client.stripe("GET", f"/v1/accounts/{connected}/external_accounts", {"object": "bank_account"})
    assert [b["id"] for b in listed["data"]] == [bank["id"]]


def test_replacing_the_bank_account(client, connected, receiver):
    _, before = client.stripe("GET", f"/v1/accounts/{connected}")
    old = before["external_accounts"]["data"][0]
    new = client.control(
        "POST", f"accounts/{connected}/bank", {"bank_name": "Other Bank", "last4": "1111", "instant": False}
    )
    assert new["id"] != old["id"] and new["fingerprint"] != old["fingerprint"]
    receiver.wait_for(4)
    assert receiver.types()[-2:] == ["account.external_account.created", "account.updated"]
    fund(client, connected)
    _, body = instant(client, connected, 1000)
    assert body["error"]["code"] == "instant_payouts_unsupported"
    _, body = client.stripe(
        "POST", "/v1/payouts", {"amount": 1000, "currency": "usd", "destination": old["id"]}, account=connected
    )
    assert body["error"]["code"] == "resource_missing"


def test_instant_payout_lands_within_minutes(client, connected, receiver):
    fund(client, connected)
    _, bal = client.stripe("GET", "/v1/balance", account=connected)
    assert bal["instant_available"][0]["amount"] == 100_000
    _, po = instant(client, connected, 5000)
    assert (po["status"], po["method"], po["arrival_date"] - po["created"]) == ("pending", "instant", 20)
    client.control("POST", "clock/advance", {"seconds": 30})
    _, po = client.stripe("GET", f"/v1/payouts/{po['id']}", account=connected)
    assert po["status"] == "paid"


def test_instant_payout_limits(client, connected):
    fund(client, connected, 5_000_000)
    assert instant(client, connected, 49)[1]["error"]["code"] == "amount_too_small"
    assert instant(client, connected, 999_901)[1]["error"]["code"] == "amount_too_large"
    for _ in range(10):
        assert instant(client, connected, 50)[1]["object"] == "payout"
    assert instant(client, connected, 50)[1]["error"]["code"] == "instant_payouts_limit_exceeded"
    client.control("POST", "clock/advance", {"days": 1})
    assert instant(client, connected, 50)[1]["object"] == "payout"


def test_bank_that_turns_down_instant_payouts_takes_standard_ones(client, connected):
    fund(client, connected)
    client.control("POST", f"accounts/{connected}/instant_payouts", {"failure_code": "could_not_process"})
    _, fast = instant(client, connected, 5000)
    client.control("POST", "clock/advance", {"seconds": 30})
    _, fast = client.stripe("GET", f"/v1/payouts/{fast['id']}", account=connected)
    assert (fast["status"], fast["failure_code"]) == ("failed", "could_not_process")
    _, slow = client.stripe("POST", "/v1/payouts", {"amount": 100_000, "currency": "usd"}, account=connected)
    client.control("POST", "clock/advance", {"days": 2})
    _, slow = client.stripe("GET", f"/v1/payouts/{slow['id']}", account=connected)
    assert slow["status"] == "paid"


def test_transfer_reversal_claws_back(client, connected):
    client.control("POST", "balance_transactions", {"amount": 5000})
    _, tr = client.stripe("POST", "/v1/transfers", {"amount": 3000, "currency": "usd", "destination": connected})
    _, rev = client.stripe("POST", f"/v1/transfers/{tr['id']}/reversals", {"amount": 1000})
    assert rev["object"] == "transfer_reversal"
    _, tr = client.stripe("GET", f"/v1/transfers/{tr['id']}")
    assert (tr["amount_reversed"], tr["reversed"]) == (1000, False)
    _, bal = client.stripe("GET", "/v1/balance", account=connected)
    assert bal["available"][0]["amount"] == 2000


def test_dispute_lifecycle_with_sandbox_magic_evidence(client, pay, receiver):
    _, pi = pay(2000, pm="pm_card_createDispute")
    _, disputes = client.stripe("GET", "/v1/disputes", {"payment_intent": pi["id"]})
    dispute = disputes["data"][0]
    assert (dispute["status"], dispute["amount"]) == ("needs_response", 2000)
    assert dispute["balance_transactions"][0]["fee"] == 1500
    status, body = client.stripe("POST", "/v1/refunds", {"payment_intent": pi["id"]})
    assert body["error"]["code"] == "charge_disputed"
    _, dispute = client.stripe(
        "POST", f"/v1/disputes/{dispute['id']}", {"evidence": {"uncategorized_text": "winning_evidence"}}
    )
    assert dispute["status"] == "under_review"
    _, dispute = client.stripe("GET", f"/v1/disputes/{dispute['id']}")
    assert dispute["status"] == "won"
    receiver.wait_for(8)
    assert receiver.types()[-2:] == ["charge.dispute.funds_reinstated", "charge.dispute.closed"]


def test_dispute_accept_and_deadline(client, pay):
    _, pi = pay(2000)
    du = client.control("POST", f"charges/{pi['latest_charge']}/dispute", {"reason": "product_not_received"})
    _, closed = client.stripe("POST", f"/v1/disputes/{du['id']}/close")
    assert closed["status"] == "lost"
    _, pi2 = pay(2000)
    du2 = client.control("POST", f"charges/{pi2['latest_charge']}/dispute", {})
    client.control("POST", "clock/advance", {"days": 8})
    _, du2 = client.stripe("GET", f"/v1/disputes/{du2['id']}")
    assert du2["status"] == "lost" and du2["evidence_details"]["past_due"]
