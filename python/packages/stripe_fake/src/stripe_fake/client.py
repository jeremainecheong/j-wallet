"""A small stdlib client for tests: Stripe calls plus the /_fake controls."""

import json
from http.client import HTTPConnection
from urllib.parse import urlsplit

from . import forms


class FakeClient:
    def __init__(self, base_url: str, api_key: str = "sk_test_jwallet", timeout: float = 10.0) -> None:
        url = urlsplit(base_url)
        self.host, self.port = url.hostname, url.port or 80
        self.api_key = api_key
        self.timeout = timeout
        self._conn: HTTPConnection | None = None

    def _connection(self) -> HTTPConnection:
        if self._conn is None:
            self._conn = HTTPConnection(self.host, self.port, timeout=self.timeout)
        return self._conn

    def close(self) -> None:
        if self._conn is not None:
            self._conn.close()
            self._conn = None

    def raw(self, method: str, path: str, body: bytes | None, headers: dict) -> tuple[int, dict, dict]:
        conn = self._connection()
        try:
            conn.request(method, path, body, headers)
            resp = conn.getresponse()
            data = resp.read()
        except ConnectionError, OSError:
            self.close()
            raise
        if resp.getheader("Connection", "").lower() == "close":
            self.close()
        return resp.status, json.loads(data) if data else {}, dict(resp.getheaders())

    def stripe(
        self,
        method: str,
        path: str,
        params: dict | None = None,
        *,
        idempotency_key: str | None = None,
        account: str | None = None,
    ) -> tuple[int, dict]:
        """Call /v1 like a Stripe SDK would: form-encoded, Bearer key. Returns (status, body)."""
        status, body, _ = self.stripe_full(method, path, params, idempotency_key=idempotency_key, account=account)
        return status, body

    def stripe_full(self, method, path, params=None, *, idempotency_key=None, account=None):
        headers = {"Authorization": f"Bearer {self.api_key}"}
        if idempotency_key:
            headers["Idempotency-Key"] = idempotency_key
        if account:
            headers["Stripe-Account"] = account
        encoded = forms.encode(params or {})
        if method == "GET":
            return self.raw(method, f"{path}?{encoded}" if encoded else path, None, headers)
        headers["Content-Type"] = "application/x-www-form-urlencoded"
        return self.raw(method, path, encoded.encode(), headers)

    def control(self, method: str, path: str, body: dict | None = None) -> dict:
        """Call a /_fake control; raises on errors."""
        data = json.dumps(body).encode() if body is not None else None
        status, out, _ = self.raw(method, f"/_fake/{path.lstrip('/')}", data, {"Content-Type": "application/json"})
        if status >= 400:
            raise RuntimeError(f"/_fake/{path} -> {status}: {out}")
        return out
