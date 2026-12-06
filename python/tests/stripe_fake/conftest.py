import json
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

import pytest
from stripe_fake import Config, FakeClient, FakeStripe, verify

SECRET = "whsec_test_secret"


class Receiver:
    """A webhook endpoint that records every delivery and checks its signature."""

    def __init__(self) -> None:
        self.events: list[dict] = []
        self.bad_signatures = 0
        self.fail_next = 0
        self.lock = threading.Lock()
        receiver = self

        class Handler(BaseHTTPRequestHandler):
            def log_message(self, *args):
                pass

            def do_POST(self):
                body = self.rfile.read(int(self.headers["Content-Length"]))
                with receiver.lock:
                    if not verify(body, self.headers.get("Stripe-Signature", ""), SECRET):
                        receiver.bad_signatures += 1
                    if receiver.fail_next:
                        receiver.fail_next -= 1
                        status = 500
                    else:
                        receiver.events.append(json.loads(body))
                        status = 200
                self.send_response(status)
                self.send_header("Content-Length", "0")
                self.end_headers()

        self.httpd = ThreadingHTTPServer(("127.0.0.1", 0), Handler)
        self.url = f"http://127.0.0.1:{self.httpd.server_address[1]}/stripe/webhooks"
        threading.Thread(target=self.httpd.serve_forever, args=(0.05,), daemon=True).start()

    def types(self) -> list[str]:
        with self.lock:
            return [e["type"] for e in self.events]

    def wait_for(self, n: int, timeout: float = 5.0) -> list[dict]:
        deadline = time.monotonic() + timeout
        while time.monotonic() < deadline:
            with self.lock:
                if len(self.events) >= n:
                    return list(self.events)
            time.sleep(0.01)
        raise AssertionError(f"expected {n} webhooks, got {self.types()}")


@pytest.fixture
def receiver():
    r = Receiver()
    yield r
    r.httpd.shutdown()


@pytest.fixture
def fake(receiver):
    with FakeStripe(
        port=0, config=Config(), webhook_url=receiver.url, webhook_secret=SECRET, retry_delays=(0.05, 0.1)
    ) as f:
        yield f


@pytest.fixture
def client(fake):
    c = FakeClient(fake.url)
    yield c
    c.close()


@pytest.fixture
def connected(client):
    """A verified connected account with the transfers capability."""
    _, acct = client.stripe(
        "POST", "/v1/accounts", {"type": "express", "capabilities": {"transfers": {"requested": True}}}
    )
    client.control("POST", f"accounts/{acct['id']}/verify")
    return acct["id"]


@pytest.fixture
def pay(client):
    """Create and confirm a PaymentIntent; returns (status, body)."""

    def pay(amount=1000, pm="pm_card_visa", key=None, **extra):
        params = {"amount": amount, "currency": "usd", "payment_method": pm, "confirm": True, **extra}
        return client.stripe("POST", "/v1/payment_intents", params, idempotency_key=key)

    return pay
