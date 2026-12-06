import threading
import time

import pytest
from jwallet_recon.stripe_client import RateLimiter, StripeClient, StripeError


def txn(i, created):
    return {"id": f"txn_{i:04d}", "created": created, "amount": 100, "currency": "usd", "type": "charge"}


def test_refuses_live_keys():
    with pytest.raises(ValueError):
        StripeClient("sk_live_abc")


def test_list_all_follows_pages(stripe_stub):
    stripe_stub.balance_txns["platform"] = [txn(i, 1_000 + i) for i in range(250)]
    client = StripeClient("sk_test_x", stripe_stub.base, requests_per_second=1000)
    got = list(client.list_all("/v1/balance_transactions"))
    assert len(got) == 250 and len({t["id"] for t in got}) == 250
    assert client.requests == 3  # 100 + 100 + 50


def test_created_filter_and_connected_account(stripe_stub):
    stripe_stub.payouts["acct_1"] = [{"id": "po_1", "created": 50}, {"id": "po_2", "created": 150}]
    client = StripeClient("sk_test_x", stripe_stub.base, requests_per_second=1000)
    got = list(client.list_all("/v1/payouts", [("created[gte]", "100"), ("created[lt]", "200")], account="acct_1"))
    assert [p["id"] for p in got] == ["po_2"]
    assert stripe_stub.requests[-1] == ("/v1/payouts", "acct_1")


def test_retries_429_then_succeeds(stripe_stub):
    stripe_stub.fail_next = 2
    client = StripeClient("sk_test_x", stripe_stub.base, requests_per_second=1000)
    assert client.get("/v1/balance_transactions")["object"] == "list"
    assert client.requests == 3


def test_gives_up_after_max_retries(stripe_stub):
    stripe_stub.fail_next = 10
    client = StripeClient("sk_test_x", stripe_stub.base, requests_per_second=1000, max_retries=1)
    with pytest.raises(StripeError) as err:
        client.get("/v1/balance_transactions")
    assert err.value.status == 429


def test_rate_limiter_paces_threads():
    limiter = RateLimiter(rate_per_second=50, burst=1)
    t0 = time.perf_counter()
    threads = [threading.Thread(target=lambda: [limiter.acquire() for _ in range(5)]) for _ in range(4)]
    for t in threads:
        t.start()
    for t in threads:
        t.join()
    # 20 tokens at 50/s with a burst of 1 need at least ~0.38s, whatever the thread count.
    assert time.perf_counter() - t0 >= 0.35
