from __future__ import annotations

import json
import threading
import time
from collections.abc import Iterator
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from typing import Any

import pytest

import jwallet
from jwallet import JWallet

ROOT = Path(__file__).parents[3]


class Api:
    """A stand-in API that answers with the given replies; the last one repeats."""

    def __init__(self) -> None:
        self.seen: list[dict[str, Any]] = []
        self.replies: list[dict[str, Any]] = [{}]
        api = self

        class Handler(BaseHTTPRequestHandler):
            def handle_any(self) -> None:
                body = self.rfile.read(int(self.headers.get("content-length") or 0))
                api.seen.append({"method": self.command, "url": self.path, "headers": self.headers, "body": body})
                reply = api.replies.pop(0) if len(api.replies) > 1 else api.replies[0]
                if reply.get("hang_up"):
                    self.close_connection = True
                    return
                raw = reply["raw"] if "raw" in reply else json.dumps(reply.get("body", {})).encode()
                self.send_response(reply.get("status", 200))
                for name, value in {"content-length": str(len(raw)), **reply.get("headers", {})}.items():
                    self.send_header(name, value)
                self.end_headers()
                self.wfile.write(raw)

            do_GET = do_POST = handle_any

            def log_message(self, *args: Any) -> None: ...

        self.server = ThreadingHTTPServer(("127.0.0.1", 0), Handler)
        self.url = f"http://127.0.0.1:{self.server.server_port}"
        threading.Thread(target=self.server.serve_forever, args=(0.01,), daemon=True).start()


@pytest.fixture
def api(monkeypatch: pytest.MonkeyPatch) -> Iterator[Api]:
    monkeypatch.setenv("NO_PROXY", "127.0.0.1")
    monkeypatch.setenv("no_proxy", "127.0.0.1")
    api = Api()
    yield api
    api.server.shutdown()


def client(api: Api, **options: Any) -> JWallet:
    return JWallet("sk_test_1", base_url=f"{api.url}/", **options)


def failure(status: int, code: str, type: str = "invalid_request_error", **headers: str) -> dict[str, Any]:
    body = {"error": {"type": type, "code": code, "message": "no", "param": "amount", "request_id": "req-1"}}
    return {"status": status, "body": body, "headers": headers}


def test_sends_the_key_version_and_only_the_given_parameters(api: Api) -> None:
    api.replies = [{"body": {"id": "o1"}}]
    order = client(api).orders.create(amount=4200, currency="usd", idempotency_key="inv-1")
    assert order["id"] == "o1"
    request = api.seen[0]
    assert (request["method"], request["url"]) == ("POST", "/v1/orders")
    assert json.loads(request["body"]) == {"amount": 4200, "currency": "usd"}
    assert request["headers"]["authorization"] == "Bearer sk_test_1"
    assert request["headers"]["jwallet-version"] == "2026-12-06"
    assert request["headers"]["idempotency-key"] == "inv-1"


def test_builds_queries_and_escapes_ids(api: Api) -> None:
    client(api).orders.list(limit=5)
    client(api).orders.retrieve("a/b?c")
    assert [r["url"] for r in api.seen] == ["/v1/orders?limit=5", "/v1/orders/a%2Fb%3Fc"]
    with pytest.raises(ValueError):
        client(api).orders.retrieve("")


def test_needs_an_api_key(monkeypatch: pytest.MonkeyPatch) -> None:
    monkeypatch.delenv("JWALLET_API_KEY", raising=False)
    with pytest.raises(jwallet.JWalletError):
        JWallet()


def test_repeats_a_lost_or_refused_post_with_the_same_key(api: Api) -> None:
    api.replies = [{"hang_up": True}, failure(503, "service_unavailable", "api_error"), {"body": {"id": "o1"}}]
    assert client(api).orders.create(amount=1, currency="usd")["id"] == "o1"
    assert len(api.seen) == 3
    assert len({r["headers"]["idempotency-key"] for r in api.seen}) == 1


def test_does_not_repeat_a_request_the_api_refused(api: Api) -> None:
    api.replies = [failure(409, "order_not_payable")]
    with pytest.raises(jwallet.ConflictError):
        client(api).orders.capture("o1")
    assert len(api.seen) == 1


def test_waits_as_long_as_retry_after_asks(api: Api) -> None:
    api.replies = [failure(429, "rate_limit", "rate_limit_error", **{"retry-after": "1"})]
    started = time.monotonic()
    with pytest.raises(jwallet.RateLimitError):
        client(api, max_retries=1).balance.retrieve()
    assert time.monotonic() - started >= 0.99
    assert len(api.seen) == 2


def test_reports_the_idempotency_key_when_no_answer_comes() -> None:
    offline = JWallet("k", base_url="http://127.0.0.1:1", max_retries=0)
    with pytest.raises(jwallet.ConnectionError) as caught:
        offline.orders.create(amount=1, currency="usd", idempotency_key="inv-9")
    assert caught.value.idempotency_key == "inv-9"


def test_never_follows_a_redirect(api: Api) -> None:
    api.replies = [{"status": 302, "headers": {"location": "/elsewhere"}}]
    with pytest.raises(jwallet.APIError):
        client(api).balance.retrieve()
    assert len(api.seen) == 1


@pytest.mark.parametrize(
    ("reply", "kind"),
    [
        (failure(400, "parameter_invalid"), jwallet.InvalidRequestError),
        (failure(401, "api_key_invalid", "authentication_error"), jwallet.AuthenticationError),
        (failure(404, "resource_missing"), jwallet.NotFoundError),
        (failure(400, "idempotency_key_reused", "idempotency_error"), jwallet.IdempotencyError),
    ],
)
def test_maps_errors_and_keeps_the_details(api: Api, reply: dict[str, Any], kind: type[jwallet.APIError]) -> None:
    api.replies = [reply]
    with pytest.raises(kind) as caught:
        client(api).orders.retrieve("x")
    assert (caught.value.param, caught.value.request_id) == ("amount", "req-1")


def test_copes_with_an_answer_that_is_not_json(api: Api) -> None:
    api.replies = [{"status": 404, "raw": b"<html>"}]
    with pytest.raises(jwallet.NotFoundError) as caught:
        client(api).orders.retrieve("x")
    assert caught.value.code == "http_404"


def test_walks_every_page(api: Api) -> None:
    api.replies = [
        {"body": {"data": [{"id": "a"}, {"id": "b"}], "has_more": True}},
        {"body": {"data": [{"id": "c"}], "has_more": False}},
    ]
    assert [order["id"] for order in client(api).orders.list_all(limit=2)] == ["a", "b", "c"]
    assert [r["url"] for r in api.seen] == ["/v1/orders?limit=2", "/v1/orders?limit=2&starting_after=b"]


VECTORS = json.loads((ROOT / "sdks/testdata/webhook_signatures.json").read_text())


@pytest.mark.parametrize("case", VECTORS["cases"], ids=lambda case: case["name"])
def test_webhook_signatures(case: dict[str, Any]) -> None:
    def check(secret: Any) -> Any:
        return jwallet.construct_event(case["body"].encode(), case["header"], secret, now=case["now"])

    if case["valid"]:
        assert check(VECTORS["secret"])["type"] == "order.completed"
        assert check(["old", VECTORS["secret"]])["object"] == "event"
    else:
        with pytest.raises(jwallet.SignatureVerificationError):
            check(VECTORS["secret"])


def test_signs_test_bodies_and_never_accepts_an_empty_secret() -> None:
    header = jwallet.generate_test_header('{"type":"order.created"}', "s")
    assert jwallet.construct_event('{"type":"order.created"}', header, "s")["type"] == "order.created"
    with pytest.raises(jwallet.SignatureVerificationError):
        jwallet.construct_event("{}", jwallet.generate_test_header("{}", "s"), "")


def test_has_a_method_for_every_operation() -> None:
    spec = json.loads((ROOT / "web/public/openapi.json").read_text())
    api = JWallet("k")
    for item in spec["paths"].values():
        for operation in item.values():
            call = operation["x-sdk"]
            assert callable(getattr(getattr(api, call["resource"]), call["method"], None)), call
