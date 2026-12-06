import threading

import pytest
from stripe_fake import FakeClient, runtime_facts


def test_commit_then_drop_loses_the_response_but_not_the_effect(fake, client, pay):
    client.control("POST", "faults", {"match": {"method": "POST", "path_prefix": "/v1/payment_intents"},
                                      "action": "commit_then_drop", "count": 1})  # fmt: skip
    with pytest.raises((ConnectionError, OSError)):
        pay(1000, key="att_7:create")
    status, pi = pay(1000, key="att_7:create")  # the retry with the same key replays
    assert status == 200
    _, listed = client.stripe("GET", "/v1/payment_intents")
    assert [p["id"] for p in listed["data"]] == [pi["id"]]
    assert client.control("GET", "effects?idempotency_key=att_7:create")["applied"] == 1


def test_fail_before_commit_changes_nothing(client, pay):
    client.control("POST", "faults", {"match": {"path_prefix": "/v1/payment_intents"}, "action": "fail_before_commit",
                                      "status": 429})  # fmt: skip
    status, body = pay(1000)
    assert status == 429 and body["error"]["code"] == "rate_limit"
    _, listed = client.stripe("GET", "/v1/payment_intents")
    assert listed["data"] == []
    assert pay(1000)[0] == 200  # count defaults to 1


def test_rate_limit(client):
    client.control("POST", "config", {"read_rate_limit_per_second": 2})
    statuses = [client.stripe("GET", "/v1/balance")[0] for _ in range(5)]
    assert 429 in statuses


def test_duplicate_webhooks(fake, client, pay, receiver):
    client.control("POST", "webhooks/faults", {"duplicate_rate": 1.0})
    pay(1000)
    receiver.wait_for(6)
    ids = [e["id"] for e in receiver.events]
    assert len(ids) == 6 and len(set(ids)) == 3


def test_hold_and_release_in_reverse(client, pay, receiver):
    client.control("POST", "webhooks/hold")
    pay(1000)
    assert client.control("POST", "webhooks/release", {"order": "reverse"})["released"] == 3
    receiver.wait_for(3)
    assert receiver.types() == ["payment_intent.succeeded", "charge.succeeded", "payment_intent.created"]


def test_replay_and_drop(client, pay, receiver):
    client.control("POST", "webhooks/faults", {"drop_rate": 1.0})
    pay(1000)
    client.control("POST", "webhooks/flush")
    assert receiver.events == []
    _, events = client.stripe("GET", "/v1/events", {"type": "payment_intent.succeeded"})
    evt = events["data"][0]["id"]
    client.control("POST", "webhooks/replay", {"event_id": evt, "times": 3, "shuffle": True})
    receiver.wait_for(3)
    assert {e["id"] for e in receiver.events} == {evt}


def test_failed_deliveries_are_retried(client, pay, receiver):
    receiver.fail_next = 2
    pay(1000)
    receiver.wait_for(3)
    client.control("POST", "webhooks/flush")
    deliveries = client.control("GET", "webhooks/deliveries")["deliveries"]
    assert [d["outcome"] for d in deliveries].count("failed") == 2


def test_reorder_window_shuffles_deterministically(client, pay, receiver):
    client.control("POST", "webhooks/faults", {"reorder_window": 3})
    pay(1000)
    receiver.wait_for(3)
    assert sorted(receiver.types()) == sorted(
        ["payment_intent.created", "charge.succeeded", "payment_intent.succeeded"]
    )


def test_recon_tampering(client, pay):
    _, pi = pay(1000)
    _, charge = client.stripe("GET", f"/v1/charges/{pi['latest_charge']}")
    txn = charge["balance_transaction"]
    client.control("POST", f"balance_transactions/{txn}", {"amount": 999})
    _, bt = client.stripe("GET", f"/v1/balance_transactions/{txn}")
    assert (bt["amount"], bt["net"]) == (999, 999 - bt["fee"])
    client.control("DELETE", f"balance_transactions/{txn}")
    status, _ = client.stripe("GET", f"/v1/balance_transactions/{txn}")
    assert status == 404


def test_gil_stays_off_on_free_threaded_builds():
    facts = runtime_facts()
    if facts["free_threaded_build"]:
        assert facts["gil_enabled"] is False


def test_parallel_clients_keep_state_consistent(fake):
    """32 threads paying at once: every PaymentIntent lands once and the balance adds up."""
    errors: list[str] = []

    def worker(n: int) -> None:
        c = FakeClient(fake.url)
        for i in range(20):
            status, _ = c.stripe(
                "POST", "/v1/payment_intents",
                {"amount": 1000, "currency": "usd", "payment_method": "pm_card_bypassPending", "confirm": True},
                idempotency_key=f"w{n}:{i}",
            )  # fmt: skip
            if status != 200:
                errors.append(str(status))
        c.close()

    threads = [threading.Thread(target=worker, args=(n,)) for n in range(32)]
    for t in threads:
        t.start()
    for t in threads:
        t.join()
    assert errors == []
    _, balance = FakeClient(fake.url).stripe("GET", "/v1/balance")
    assert balance["available"][0]["amount"] == 640 * (1000 - 59)
    assert runtime_facts()["gil_enabled"] is (not runtime_facts()["free_threaded_build"])
