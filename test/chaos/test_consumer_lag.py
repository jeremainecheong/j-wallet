"""The merchant webhook consumer falls behind, dies mid-catch-up, and recovers.

Wallet payments write payment.succeeded to the outbox; a CockroachDB
changefeed publishes it to Kafka; the webhook dispatcher's Karafka consumer
fans each event out to a delivery row; bin/deliver posts it to the merchant.
Here the consumer is down while payments pile up, then killed again partway
through the backlog, so Kafka hands it events it already processed. Every
payment must still reach the merchant, through one delivery each, signed.

Needs CHAOS_CONSUMER_KILL_CMD, CHAOS_CONSUMER_START_CMD and CHAOS_WEBHOOKS_CMD,
a running bin/deliver, and changefeeds (make changefeeds). The dispatcher and
bin/webhooks need WEBHOOK_ALLOW_HTTP=1 and WEBHOOK_ALLOW_PRIVATE_HOSTS=1 to
deliver to this test's local receiver.
"""

import hashlib
import hmac
import json
import os
import shlex
import subprocess
import threading
import time
import uuid
from collections import Counter
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

import pytest
from conftest import USD, funded_wallets, wait_for
from jwallet_loadgen import proto
from jwallet_loadgen.core import ORDERS, Outcome

KILL = os.environ.get("CHAOS_CONSUMER_KILL_CMD")
START = os.environ.get("CHAOS_CONSUMER_START_CMD")
WEBHOOKS = os.environ.get("CHAOS_WEBHOOKS_CMD")
PAYMENTS = 40

pytestmark = pytest.mark.skipif(
    not (KILL and START and WEBHOOKS),
    reason="set CHAOS_CONSUMER_KILL_CMD, CHAOS_CONSUMER_START_CMD and CHAOS_WEBHOOKS_CMD",
)


class Receiver(ThreadingHTTPServer):
    """A merchant endpoint that checks signatures and counts what arrives."""

    def __init__(self):
        super().__init__(("127.0.0.1", 0), _Handler)
        self.secret = ""
        self.lock = threading.Lock()
        self.by_event: Counter = Counter()
        self.payment_ids: set[str] = set()
        self.bad_signatures = 0

    @property
    def url(self) -> str:
        return f"http://127.0.0.1:{self.server_address[1]}/hooks"


class _Handler(BaseHTTPRequestHandler):
    def do_POST(self):  # noqa: N802
        server: Receiver = self.server  # type: ignore[assignment]
        body = self.rfile.read(int(self.headers["Content-Length"]))
        parts = dict(p.split("=", 1) for p in self.headers.get("JWallet-Signature", "").split(","))
        signed = f"{parts.get('t')}.".encode() + body
        good = hmac.compare_digest(
            hmac.new(server.secret.encode(), signed, hashlib.sha256).hexdigest(), parts.get("v1", "")
        )
        event = json.loads(body)
        with server.lock:
            if not good:
                server.bad_signatures += 1
            server.by_event[event["id"]] += 1
            if event["type"] == "payment.succeeded":
                server.payment_ids.add(event["data"]["payment_id"])
        self.send_response(200)
        self.end_headers()

    def log_message(self, *args):
        pass


def test_consumer_behind_and_killed_mid_catch_up_delivers_each_event_once(core, db, actor):
    receiver = Receiver()
    threading.Thread(target=receiver.serve_forever, daemon=True).start()
    merchant = core.create_merchant(actor, str(uuid.uuid4()), "chaos merchant", 290)
    added = subprocess.run(
        [*shlex.split(WEBHOOKS), "add", merchant, receiver.url, "payment.succeeded"],
        check=True,
        capture_output=True,
        text=True,
    ).stdout
    endpoint = json.loads(added)
    receiver.secret = endpoint["secret"]

    subprocess.run(KILL, shell=True, check=True)
    try:
        buyers = funded_wallets(core, actor, 4, 1_000_000)
        payment_ids = set()
        for i in range(PAYMENTS):
            order = core.create_order(actor, str(uuid.uuid4()), merchant, proto.Money(500 + i, USD))
            paid = core.submit(
                ORDERS + "PayWithWallet", proto.pay_with_wallet(actor, str(uuid.uuid4()), order, buyers[i % 4])
            )
            assert paid.outcome is Outcome.COMMITTED
            payment_ids.add(proto.text(proto.decode(paid.reply.body), 1))

        time.sleep(5)  # the changefeed has published; nobody is consuming
        assert deliveries(db, endpoint["id"]) == 0, "consumer was supposed to be down"
    finally:
        subprocess.run(START, shell=True, check=True)

    # Kill it again once it has started on the backlog, before it can have
    # committed every offset, so Kafka redelivers events it already fanned out.
    assert wait_for(lambda: deliveries(db, endpoint["id"]) > 0, timeout=120), "consumer never caught up"
    subprocess.run(KILL, shell=True, check=True)
    subprocess.run(START, shell=True, check=True)

    assert wait_for(lambda: receiver.payment_ids >= payment_ids, timeout=180), (
        f"{len(payment_ids - receiver.payment_ids)} of {PAYMENTS} payments never reached the merchant"
    )
    receiver.shutdown()
    assert receiver.bad_signatures == 0
    assert deliveries(db, endpoint["id"]) == PAYMENTS
    duplicates = {event: n for event, n in receiver.by_event.items() if n > 1}
    assert duplicates == {}, f"events delivered more than once: {duplicates}"


def deliveries(db, endpoint_id: str) -> int:
    (n,) = db.execute(
        "SELECT count(*) FROM integration.merchant_webhook_deliveries WHERE endpoint_id = %s", (endpoint_id,)
    ).fetchone()
    return n
