"""A small, read-only Stripe client built on the standard library.

Why not the stripe package: recon only needs two list endpoints, and the
standard library keeps the free-threaded build free of C extensions that could
switch the GIL back on. The client is safe to share between threads: one token
bucket paces every request, because Stripe's sandbox allows 25 requests per
second for the whole account and a small monthly read allocation.
"""

import json
import logging
import os
import random
import threading
import time
import urllib.error
import urllib.parse
import urllib.request
from collections.abc import Callable, Iterator
from typing import Any

log = logging.getLogger(__name__)

RETRYABLE_STATUS = {409, 429, 500, 502, 503, 504}


class StripeError(Exception):
    def __init__(self, status: int, body: str):
        super().__init__(f"Stripe HTTP {status}: {body[:300]}")
        self.status = status


class RateLimiter:
    """Token bucket shared by all threads. acquire() blocks until a token is free."""

    def __init__(self, rate_per_second: float, burst: int | None = None, clock: Callable[[], float] = time.monotonic):
        self.rate = rate_per_second
        self.capacity = burst or max(1, int(rate_per_second))
        self._tokens = float(self.capacity)
        self._clock = clock
        self._last = clock()
        self._lock = threading.Lock()

    def acquire(self) -> None:
        while True:
            with self._lock:
                now = self._clock()
                self._tokens = min(self.capacity, self._tokens + (now - self._last) * self.rate)
                self._last = now
                if self._tokens >= 1:
                    self._tokens -= 1
                    return
                wait = (1 - self._tokens) / self.rate
            time.sleep(wait)  # outside the lock, so other threads can refill and check


class StripeClient:
    def __init__(
        self,
        api_key: str,
        api_base: str = "https://api.stripe.com",
        requests_per_second: float = 5.0,
        max_retries: int = 5,
        timeout: float = 30.0,
    ):
        if not api_key.startswith(("sk_test_", "rk_test_")):
            # J-Wallet only ever talks to Stripe's sandbox; no real money (ADR 0006).
            raise ValueError("recon only accepts Stripe test-mode keys (sk_test_ or rk_test_)")
        self.api_key = api_key
        self.api_base = api_base.rstrip("/")
        self.limiter = RateLimiter(requests_per_second)
        self.max_retries = max_retries
        self.timeout = timeout
        self._count_lock = threading.Lock()
        self.requests = 0

    @classmethod
    def from_env(cls) -> StripeClient:
        return cls(
            api_key=os.environ.get("RECON_STRIPE_KEY") or os.environ["STRIPE_SECRET_KEY"],
            api_base=os.environ.get("STRIPE_API_BASE", "https://api.stripe.com"),
            requests_per_second=float(os.environ.get("RECON_STRIPE_RPS", "5")),
        )

    def get(self, path: str, params: list[tuple[str, str]] | None = None, account: str | None = None) -> dict:
        url = f"{self.api_base}{path}"
        if params:
            url += "?" + urllib.parse.urlencode(params)
        headers = {"Authorization": f"Bearer {self.api_key}", "Accept": "application/json"}
        if account:
            headers["Stripe-Account"] = account
        for attempt in range(self.max_retries + 1):
            self.limiter.acquire()
            with self._count_lock:
                self.requests += 1
            try:
                with urllib.request.urlopen(urllib.request.Request(url, headers=headers), timeout=self.timeout) as resp:
                    return json.loads(resp.read())
            except urllib.error.HTTPError as exc:
                body = exc.read().decode(errors="replace")
                should_retry = exc.headers.get("Stripe-Should-Retry")
                retry = exc.code in RETRYABLE_STATUS if should_retry is None else should_retry == "true"
                if not retry or attempt == self.max_retries:
                    raise StripeError(exc.code, body) from exc
                log.info("stripe %s on %s, retry %d", exc.code, path, attempt + 1)
            except urllib.error.URLError, TimeoutError, ConnectionError:
                if attempt == self.max_retries:
                    raise
                log.info("network error on %s, retry %d", path, attempt + 1)
            time.sleep(min(8.0, 0.25 * 2**attempt) * (0.5 + random.random()))
        raise AssertionError("unreachable")

    def list_all(
        self,
        path: str,
        params: list[tuple[str, str]] | None = None,
        account: str | None = None,
        page_size: int = 100,
    ) -> Iterator[dict[str, Any]]:
        """Yield every object of a list endpoint, following starting_after cursors."""
        base = list(params or []) + [("limit", str(page_size))]
        after: str | None = None
        while True:
            page = self.get(path, base + ([("starting_after", after)] if after else []), account=account)
            data = page.get("data", [])
            yield from data
            if not page.get("has_more") or not data:
                return
            after = data[-1]["id"]
