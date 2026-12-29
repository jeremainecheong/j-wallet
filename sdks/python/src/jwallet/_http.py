"""Requests, retries and paging. Standard library only."""

from __future__ import annotations

import http.client
import json
import os
import random
import time
import urllib.error
import urllib.parse
import urllib.request
import uuid
from collections.abc import Callable, Iterator, Mapping
from email.message import Message
from typing import Any

from ._errors import ConnectionError, JWalletError, api_error

API_VERSION = "2026-12-06"
LIBRARY_VERSION = "0.1.0"
_MAX_DELAY = 8.0


class _NoRedirects(urllib.request.HTTPRedirectHandler):
    """The API never redirects; following one could hand the key to another host."""

    def redirect_request(self, *args: Any, **kwargs: Any) -> None:
        return None


class HttpClient:
    def __init__(
        self,
        api_key: str | None,
        base_url: str | None,
        api_version: str | None,
        max_retries: int,
        timeout: float,
    ) -> None:
        key = api_key or os.environ.get("JWALLET_API_KEY")
        if not key:
            raise JWalletError("No API key. Pass api_key or set JWALLET_API_KEY.")
        self._api_key = key
        self._base_url = (base_url or os.environ.get("JWALLET_BASE_URL") or "http://localhost:3001").rstrip("/")
        self._api_version = api_version or API_VERSION
        self._max_retries = max_retries
        self._timeout = timeout
        self._opener = urllib.request.build_opener(_NoRedirects)

    def get(self, path: str, query: Mapping[str, Any] | None = None) -> Any:
        given = {name: value for name, value in (query or {}).items() if value is not None}
        return self._request("GET", f"{path}?{urllib.parse.urlencode(given)}" if given else path, None, None)

    def post(self, path: str, body: Mapping[str, Any] | None = None, idempotency_key: str | None = None) -> Any:
        given = {name: value for name, value in (body or {}).items() if value is not None}
        return self._request("POST", path, json.dumps(given).encode(), idempotency_key or str(uuid.uuid4()))

    def _request(self, method: str, path: str, body: bytes | None, idempotency_key: str | None) -> Any:
        headers = {
            "Accept": "application/json",
            "Authorization": f"Bearer {self._api_key}",
            "JWallet-Version": self._api_version,
            "User-Agent": f"jwallet-python/{LIBRARY_VERSION}",
        }
        if body is not None:
            headers["Content-Type"] = "application/json"
        if idempotency_key:
            headers["Idempotency-Key"] = idempotency_key

        attempt = 0
        while True:
            last = attempt >= self._max_retries
            request = urllib.request.Request(self._base_url + path, data=body, headers=headers, method=method)
            try:
                status, answer_headers, raw = self._send(request)
            except (OSError, http.client.HTTPException) as error:
                if last:
                    message = f"No answer from J-Wallet at {self._base_url}"
                    raise ConnectionError(message, idempotency_key) from error
                time.sleep(_delay(attempt))
                attempt += 1
                continue

            answer = _parse(raw)
            if 200 <= status < 300 and answer is not None:
                return answer
            detail = (answer or {}).get("error")
            detail = detail if isinstance(detail, dict) else {}
            if last or not _retryable(status, detail.get("code")):
                raise api_error(status, detail, answer_headers.get("x-request-id"))
            time.sleep(_delay(attempt, answer_headers.get("retry-after")))
            attempt += 1

    def _send(self, request: urllib.request.Request) -> tuple[int, Mapping[str, str], bytes]:
        try:
            with self._opener.open(request, timeout=self._timeout) as response:
                return response.status, _lower(response.headers), response.read()
        except urllib.error.HTTPError as error:
            with error:
                return error.code, _lower(error.headers), error.read()


def _lower(headers: Message) -> dict[str, str]:
    return {name.lower(): value for name, value in headers.items()}


def _retryable(status: int, code: str | None) -> bool:
    return status == 429 or status >= 500 or (status == 409 and code == "contention")


def _delay(attempt: int, retry_after: str | None = None) -> float:
    """Half a second, doubling, with jitter; Retry-After when the server asks for longer."""
    backoff = min(0.5 * 2**attempt, _MAX_DELAY) * random.uniform(0.5, 1)
    asked = float(retry_after) if retry_after and retry_after.isdecimal() else 0.0
    return max(backoff, min(asked, _MAX_DELAY))


def _parse(raw: bytes) -> dict[str, Any] | None:
    try:
        value = json.loads(raw)
    except ValueError:
        return None
    return value if isinstance(value, dict) else None


def segment(id: str) -> str:
    """Ids go into the path, so an empty one would silently call a different endpoint."""
    if not id:
        raise ValueError("An id is required")
    return urllib.parse.quote(id, safe="")


def pages(fetch: Callable[[str | None], Any], cursor: str = "id") -> Iterator[Any]:
    """Follows a list page by page. cursor names the field the next page starts after."""
    after: str | None = None
    while True:
        page = fetch(after)
        yield from page["data"]
        if not page["has_more"] or not page["data"]:
            return
        after = page["data"][-1][cursor]
