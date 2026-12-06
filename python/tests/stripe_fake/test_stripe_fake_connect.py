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
