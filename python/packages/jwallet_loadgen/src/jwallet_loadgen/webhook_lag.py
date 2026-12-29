"""How long after an order commits does the merchant hear about it?

Measures the whole asynchronous path: outbox row, changefeed, Kafka, fan-out,
signed HTTP delivery. A sink in this process plays the merchants' servers and
takes `sink_delay_s` to answer, because real endpoints are not instant and a
dispatcher that waits for one before sending the next falls behind.
"""

import json
import threading
import time
import uuid
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

from . import proto
from .core import Core
from .edge import latency_ms

CREATE_ENDPOINT = "/jwallet.core.v1.WebhookEndpointsService/CreateWebhookEndpoint"


class _Server(ThreadingHTTPServer):
    request_queue_size = 512
    daemon_threads = True


class Sink:
    """Records when each order.created webhook first arrives, and answers 200."""

    def __init__(self, delay_s: float):
        self.arrived: dict[str, float] = {}
        self.deliveries = 0
        self._lock = threading.Lock()
        sink = self

        class Handler(BaseHTTPRequestHandler):
            protocol_version = "HTTP/1.1"

            def do_POST(self) -> None:
                event = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
                sink.record(event)
                time.sleep(delay_s)
                self.send_response(200)
                self.send_header("Content-Length", "0")
                self.end_headers()

            def log_message(self, *args: object) -> None:
                pass

        self.server = _Server(("127.0.0.1", 0), Handler)
        self.url = f"http://127.0.0.1:{self.server.server_address[1]}/hook"
        threading.Thread(target=self.server.serve_forever, daemon=True).start()

    def record(self, event: dict) -> None:
        now = time.perf_counter()
        with self._lock:
            self.deliveries += 1
            self.arrived.setdefault(event["data"]["order"]["id"], now)

    def close(self) -> None:
        self.server.shutdown()


def run(
    core: Core, threads: int, duration_s: float, merchants: int = 20, sink_delay_s: float = 0.1, drain_s: float = 60.0
) -> dict:
    actor = f"loadgen-{uuid.uuid4()}"
    sink = Sink(sink_delay_s)
    shops = []
    for i in range(merchants):
        shop = core.create_merchant(actor, str(uuid.uuid4()), f"loadgen hooks {i}", 290)
        endpoint = {1: proto.idempotency(actor, str(uuid.uuid4())), 2: shop, 3: sink.url, 4: "order.created"}
        core._ok(CREATE_ENDPOINT, proto.encode(endpoint))
        shops.append(shop)

    committed: dict[str, float] = {}
    lock = threading.Lock()
    until = time.perf_counter() + duration_s

    def worker(i: int) -> None:
        n = i
        while time.perf_counter() < until:
            order = core.create_order(actor, str(uuid.uuid4()), shops[n % merchants], proto.Money(100, "USD"))
            with lock:
                committed[order] = time.perf_counter()
            n += 1
        core.close_thread_channel()

    began = time.perf_counter()
    workers = [threading.Thread(target=worker, args=(i,)) for i in range(threads)]
    for w in workers:
        w.start()
    for w in workers:
        w.join()
    created_in = time.perf_counter() - began

    give_up = time.perf_counter() + drain_s
    while len(sink.arrived) < len(committed) and time.perf_counter() < give_up:
        time.sleep(0.1)
    sink.close()
    arrived = {k: v for k, v in sink.arrived.items() if k in committed}
    # An event can beat the gRPC reply back to us; that is a lag of zero.
    lags = sorted(max(0.0, at - committed[order]) for order, at in arrived.items())
    missing = len(committed) - len(arrived)
    return {
        "journey": "webhooks",
        "description": f"order committed to merchant notified, {sink_delay_s * 1000:.0f} ms per endpoint answer",
        "status": "VALID",
        "problems": [],
        "requests": len(committed),
        "failed": missing,
        "per_s": round(len(arrived) / (max(arrived.values(), default=began) - began or 1), 1),
        "offered_per_s": round(len(committed) / created_in, 1),
        "latency_ms": latency_ms(lags),
    }
