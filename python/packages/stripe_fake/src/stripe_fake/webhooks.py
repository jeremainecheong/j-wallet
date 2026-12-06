"""Signed webhook delivery with scripted faults: drops, delays, duplicates, reordering, hold and replay.

Signatures use Stripe's scheme (``Stripe-Signature: t=<unix>,v1=<hex HMAC-SHA256 of "t.payload">``), so
``Stripe::Webhook.construct_event`` in the bridge verifies them unchanged.
"""

import hashlib
import heapq
import hmac
import itertools
import json
import random
import threading
import time
import urllib.parse
from dataclasses import asdict, dataclass
from http.client import HTTPConnection, HTTPSConnection


def sign(payload: bytes, secret: str, timestamp: int) -> str:
    digest = hmac.new(secret.encode(), f"{timestamp}.".encode() + payload, hashlib.sha256).hexdigest()
    return f"t={timestamp},v1={digest}"


def verify(payload: bytes, header: str, secret: str, tolerance: int = 300) -> bool:
    parts = dict(item.split("=", 1) for item in header.split(",") if "=" in item)
    try:
        timestamp = int(parts["t"])
    except KeyError, ValueError:
        return False
    if abs(time.time() - timestamp) > tolerance:
        return False
    expected = sign(payload, secret, timestamp).split("v1=", 1)[1]
    return any(hmac.compare_digest(expected, v) for k, v in _pairs(header) if k == "v1")


def _pairs(header: str):
    for item in header.split(","):
        if "=" in item:
            yield tuple(item.split("=", 1))


@dataclass
class WebhookFaults:
    drop_rate: float = 0.0  # never delivered; the receiver must recover from /v1/events
    duplicate_rate: float = 0.0  # delivered twice
    delay_ms: int = 0  # every delivery waits this long
    jitter_ms: int = 0  # plus up to this much, which also reorders events
    reorder_window: int = 0  # buffer this many events, then send them shuffled


@dataclass
class Endpoint:
    url: str | None
    secret: str


class WebhookSender:
    def __init__(
        self,
        url: str | None,
        secret: str,
        *,
        connect_url: str | None = None,
        connect_secret: str | None = None,
        seed: str = "jwallet",
        retry_delays: tuple[float, ...] = (1.0, 5.0, 30.0),
        timeout: float = 10.0,
    ) -> None:
        self.endpoint = Endpoint(url, secret)
        self.connect_endpoint = Endpoint(connect_url, connect_secret or secret) if connect_url else None
        self.seed = seed
        self.retry_delays = retry_delays
        self.timeout = timeout
        self.faults = WebhookFaults()
        self.cond = threading.Condition()
        self._heap: list[tuple[float, int, dict]] = []
        self._seq = itertools.count()
        self._in_flight = 0
        self._held: list[dict] | None = None
        self._window: list[dict] = []
        self._events: dict[str, dict] = {}
        self.deliveries: list[dict] = []
        self._stopped = False
        self._thread = threading.Thread(target=self._run, name="stripe-fake-webhooks", daemon=True)
        self._thread.start()

    # ---- configuration --------------------------------------------------------------------

    def configure(self, spec: dict) -> dict:
        with self.cond:
            if "url" in spec or "secret" in spec:
                self.endpoint = Endpoint(spec.get("url", self.endpoint.url), spec.get("secret", self.endpoint.secret))
            if "connect_url" in spec:
                url = spec["connect_url"]
                secret = spec.get("connect_secret", self.endpoint.secret)
                self.connect_endpoint = Endpoint(url, secret) if url else None
            if "retry_delays" in spec:
                self.retry_delays = tuple(float(d) for d in spec["retry_delays"])
            return self.describe()

    def set_faults(self, spec: dict | None) -> dict:
        with self.cond:
            self.faults = WebhookFaults(**(spec or {}))
            return asdict(self.faults)

    def describe(self) -> dict:
        return {
            "url": self.endpoint.url,
            "connect_url": self.connect_endpoint.url if self.connect_endpoint else None,
            "retry_delays": list(self.retry_delays),
            "faults": asdict(self.faults),
            "holding": self._held is not None,
        }

    def reset(self) -> None:
        with self.cond:
            self._heap.clear()
            self._held = None
            self._window.clear()
            self._events.clear()
            self.deliveries.clear()
            self.faults = WebhookFaults()
            self.cond.notify_all()

    # ---- intake ---------------------------------------------------------------------------

    def enqueue(self, event: dict) -> None:
        with self.cond:
            self._events[event["id"]] = event
            if self._held is not None:
                self._held.append(event)
                return
            f = self.faults
            if f.reorder_window > 1:
                self._window.append(event)
                if len(self._window) >= f.reorder_window:
                    batch, self._window = self._window, []
                    random.Random(f"{self.seed}:window:{batch[0]['id']}").shuffle(batch)
                    for e in batch:
                        self._admit(e)
                return
            self._admit(event)

    def _admit(self, event: dict) -> None:
        f = self.faults
        rng = random.Random(f"{self.seed}:{event['id']}")
        if f.drop_rate and rng.random() < f.drop_rate:
            self.deliveries.append(self._record(event, 0, "dropped", None))
            return
        copies = 2 if f.duplicate_rate and rng.random() < f.duplicate_rate else 1
        for n in range(copies):
            delay = f.delay_ms + (rng.randint(0, f.jitter_ms) if f.jitter_ms else 0)
            self._schedule(event, delay / 1000, attempt=1, duplicate=n > 0)

    def _schedule(self, event: dict, delay: float, *, attempt: int, duplicate=False, replay=False) -> None:
        job = {"event": event, "attempt": attempt, "duplicate": duplicate, "replay": replay}
        heapq.heappush(self._heap, (time.monotonic() + delay, next(self._seq), job))
        self.cond.notify_all()

    def hold(self) -> None:
        with self.cond:
            if self._held is None:
                self._held = []

    def release(self, order: str = "reverse") -> int:
        with self.cond:
            held, self._held = self._held or [], None
            if order == "reverse":
                held.reverse()
            elif order == "shuffle":
                random.Random(f"{self.seed}:release:{len(held)}").shuffle(held)
            for i, event in enumerate(held):
                self._schedule(event, i * 0.001, attempt=1)
            return len(held)

    def replay(self, event_id: str, times: int = 1, delay_ms: int = 0, shuffle: bool = False) -> int:
        with self.cond:
            event = self._events.get(event_id)
            if event is None:
                raise KeyError(event_id)
            delays = [delay_ms / 1000 + i * 0.001 for i in range(times)]
            if shuffle:
                random.Random(f"{self.seed}:replay:{event_id}").shuffle(delays)
            for d in delays:
                self._schedule(event, d, attempt=1, duplicate=True, replay=True)
            return times

    def flush(self, timeout: float = 10.0) -> bool:
        """Wait until nothing is queued or in flight (held events excepted)."""
        deadline = time.monotonic() + timeout
        with self.cond:
            if self._window:
                batch, self._window = self._window, []
                for e in batch:
                    self._admit(e)
            while self._heap or self._in_flight:
                left = deadline - time.monotonic()
                if left <= 0:
                    return False
                self.cond.wait(left)
            return True

    def stop(self) -> None:
        with self.cond:
            self._stopped = True
            self.cond.notify_all()
        self._thread.join(timeout=5)

    # ---- delivery -------------------------------------------------------------------------

    def _run(self) -> None:
        while True:
            with self.cond:
                while not self._stopped and (not self._heap or self._heap[0][0] > time.monotonic()):
                    self.cond.wait(None if not self._heap else self._heap[0][0] - time.monotonic())
                if self._stopped:
                    return
                _, _, job = heapq.heappop(self._heap)
                endpoint = (
                    self.connect_endpoint if job["event"].get("account") and self.connect_endpoint else self.endpoint
                )
                self._in_flight += 1
            try:
                status, error = self._post(endpoint, job["event"])
            finally:
                with self.cond:
                    self._in_flight -= 1
                    outcome = "delivered" if status and 200 <= status < 300 else "failed"
                    self.deliveries.append(self._record(job["event"], job["attempt"], outcome, status, error, job))
                    if outcome == "failed" and endpoint.url and job["attempt"] <= len(self.retry_delays):
                        self._schedule(job["event"], self.retry_delays[job["attempt"] - 1], attempt=job["attempt"] + 1,
                                       duplicate=job["duplicate"], replay=job["replay"])  # fmt: skip
                    self.cond.notify_all()

    def _post(self, endpoint: Endpoint, event: dict) -> tuple[int | None, str | None]:
        if not endpoint.url:
            return None, "no webhook endpoint configured"
        payload = json.dumps(event, indent=2).encode()
        headers = {
            "Content-Type": "application/json; charset=utf-8",
            "User-Agent": "Stripe/1.0 (+https://stripe.com/docs/webhooks)",
            "Stripe-Signature": sign(payload, endpoint.secret, int(time.time())),
        }
        url = urllib.parse.urlsplit(endpoint.url)
        conn_cls = HTTPSConnection if url.scheme == "https" else HTTPConnection
        conn = conn_cls(url.hostname, url.port, timeout=self.timeout)
        try:
            conn.request("POST", url.path or "/", payload, headers)
            resp = conn.getresponse()
            resp.read()
            return resp.status, None
        except OSError as e:
            return None, f"{type(e).__name__}: {e}"
        finally:
            conn.close()

    @staticmethod
    def _record(event: dict, attempt: int, outcome: str, status, error=None, job=None) -> dict:
        return {
            "event_id": event["id"],
            "type": event["type"],
            "account": event.get("account"),
            "attempt": attempt,
            "outcome": outcome,
            "status": status,
            "error": error,
            "duplicate": bool(job and job["duplicate"]),
            "replay": bool(job and job["replay"]),
            "at": time.time(),
        }
