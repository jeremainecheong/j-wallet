"""HTTP front end: the Stripe API under /v1 and test controls under /_fake.

``ThreadingHTTPServer`` gives each connection its own thread. On a free-threaded build (3.14t) those
threads parse, encode and sign in parallel; only state changes take the API lock.
"""

import base64
import json
import logging
import secrets
import socket
import sys
import sysconfig
import threading
import time
import urllib.parse
import uuid
from dataclasses import fields
from functools import partial
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

from . import billing_pages, forms, hosted
from .api import Config, Request, Response, StripeApi
from .clock import PIN_HEADER
from .errors import StripeError
from .faults import Faults
from .store import render
from .webhooks import WebhookSender

log = logging.getLogger("stripe_fake")


def runtime_facts() -> dict:
    check = getattr(sys, "_is_gil_enabled", None)
    return {
        "python": sys.version.split()[0],
        "free_threaded_build": bool(sysconfig.get_config_var("Py_GIL_DISABLED")),
        "gil_enabled": True if check is None else check(),
    }


class FakeStripe:
    """The whole fake: API state, webhook sender, fault rules and the HTTP server.

    >>> fake = FakeStripe(port=0, webhook_url="http://localhost:4010/stripe/webhooks").start()
    >>> fake.url  # point STRIPE_API_BASE here
    """

    def __init__(
        self,
        *,
        host: str = "127.0.0.1",
        port: int = 12111,
        config: Config | None = None,
        webhook_url: str | None = None,
        webhook_secret: str = "whsec_jwallet_fake",
        connect_webhook_url: str | None = None,
        retry_delays: tuple[float, ...] = (1.0, 5.0, 30.0),
        state_file: Path | None = None,
    ) -> None:
        self.config = config or Config()
        self.webhooks = WebhookSender(
            webhook_url,
            webhook_secret,
            connect_url=connect_webhook_url,
            seed=self.config.seed or secrets.token_hex(8),
            retry_delays=retry_delays,
        )
        self.api = StripeApi(self.config, emit=self.webhooks.enqueue)
        self.state_file = state_file
        self._saved = b""
        self.restored = self._load()
        self.faults = Faults(self.config.seed or secrets.token_hex(8))
        self.httpd = _Server((host, port), _Handler)
        self.httpd.fake = self
        self.host, self.port = self.httpd.server_address[:2]
        if self.config.base_url.endswith(":12111") and self.port != 12111:
            self.config.base_url = f"http://{host}:{self.port}"
        self._thread: threading.Thread | None = None

    @property
    def url(self) -> str:
        return f"http://{self.host}:{self.port}"

    def start(self) -> FakeStripe:
        self._thread = threading.Thread(
            target=self.httpd.serve_forever, args=(0.05,), name="stripe-fake-http", daemon=True
        )
        self._thread.start()
        return self

    def serve_forever(self) -> None:
        threading.Thread(target=self._keep_time, name="stripe-fake-clock", daemon=True).start()
        self.httpd.serve_forever()

    def _keep_time(self) -> None:
        """Let due work (a refund the bank returns, funds that settle) happen while nobody calls."""
        next_save = 0.0
        while True:
            time.sleep(1)
            try:
                with self.api.lock:
                    self.api._current = None
                    self.api._tick()
                if (started := time.monotonic()) >= next_save:
                    self.save()
                    # A large state takes longer to copy, so copy it less often.
                    next_save = started + 20 * (time.monotonic() - started)
            except Exception:
                log.exception("clock tick failed")

    def _load(self) -> bool:
        if self.state_file is None or not self.state_file.exists():
            return False
        try:
            with self.api.lock:
                self.api.load(self.state_file.read_bytes())
            return True
        except Exception:
            log.exception("cannot read %s; starting empty", self.state_file)
            self.state_file.replace(self.state_file.with_suffix(".unreadable"))
            return False

    def save(self) -> None:
        if self.state_file is None:
            return
        with self.api.lock:
            data = self.api.dump()
        if data == self._saved:
            return
        new = self.state_file.with_suffix(".new")
        new.write_bytes(data)
        new.replace(self.state_file)
        self._saved = data

    def stop(self) -> None:
        self.httpd.shutdown()
        self.httpd.server_close()
        self.webhooks.stop()

    def __enter__(self) -> FakeStripe:
        return self.start()

    def __exit__(self, *exc) -> None:
        self.stop()

    def reset(self) -> None:
        with self.api.lock:
            self.api.reset()
        self.faults.remove()
        self.webhooks.reset()

    def control(
        self, method: str, parts: list[str], body: dict, query: dict, now: int | None = None
    ) -> tuple[int, dict, dict]:
        """Handle /_fake/<parts>. Returns (status, body, extra headers). ``now`` pins the fake clock for this call."""
        api = self.api
        locked = partial(self._locked, now=now)
        match method, parts:
            case "GET", ["state"]:
                with api.lock:
                    counts = {k: len(api.store.all(k)) for k in api.store.order}
                    now = api.clock.now()
                return (
                    200,
                    {
                        "runtime": runtime_facts(),
                        "seed": api.seed,
                        "clock": now,
                        "objects": counts,
                        "webhooks": self.webhooks.describe(),
                    },
                    {},
                )
            case "POST", ["reset"]:
                self.reset()
                return 200, {"reset": True}, {}
            case "GET", ["config"]:
                return 200, {f.name: getattr(api.config, f.name) for f in fields(Config)}, {}
            case "POST", ["config"]:
                names = {f.name for f in fields(Config)}
                with api.lock:
                    for k, v in body.items():
                        if k not in names:
                            raise StripeError(400, f"unknown config field {k}")
                        setattr(api.config, k, v)
                return 200, {f.name: getattr(api.config, f.name) for f in fields(Config)}, {}
            case "GET", ["faults"]:
                return 200, {"rules": self.faults.describe()}, {}
            case "POST", ["faults"]:
                try:
                    rules = [self.faults.add(spec) for spec in body.get("rules", [body])]
                except ValueError as e:
                    raise StripeError(400, str(e)) from None
                return 200, {"id": rules[0].id, "ids": [r.id for r in rules]}, {}
            case "DELETE", ["faults"]:
                return 200, {"removed": self.faults.remove()}, {}
            case "DELETE", ["faults", rule_id]:
                return 200, {"removed": self.faults.remove(rule_id)}, {}
            case "GET", ["clock"]:
                return 200, {"now": api.clock.now(), "offset": api.clock.offset}, {}
            case "POST", ["clock", "rest"]:
                with api.lock:
                    api.clock.resting = bool(body.get("resting", True))
                return 200, {"resting": api.clock.resting}, {}
            case "POST", ["clock", "advance"]:
                seconds = int(body.get("seconds", 0)) + int(body.get("days", 0)) * 86_400
                with api.lock:
                    api.clock.advance(seconds)
                    api._current = None
                    api._tick()
                    return 200, {"now": api.clock.now(), "offset": api.clock.offset}, {}
            case "GET", ["webhooks", "deliveries"]:
                with self.webhooks.cond:
                    return 200, {"deliveries": list(self.webhooks.deliveries)}, {}
            case "POST", ["webhooks", "config"]:
                return 200, self.webhooks.configure(body), {}
            case "POST", ["webhooks", "faults"]:
                try:
                    return 200, self.webhooks.set_faults(body), {}
                except TypeError as e:
                    raise StripeError(400, str(e)) from None
            case "POST", ["webhooks", "hold"]:
                self.webhooks.hold()
                return 200, {"holding": True}, {}
            case "POST", ["webhooks", "release"]:
                return 200, {"released": self.webhooks.release(body.get("order", "reverse"))}, {}
            case "POST", ["webhooks", "replay"]:
                try:
                    n = self.webhooks.replay(
                        body["event_id"],
                        int(body.get("times", 1)),
                        int(body.get("delay_ms", 0)),
                        bool(body.get("shuffle")),
                    )
                except KeyError:
                    raise StripeError(404, f"no such event {body.get('event_id')}") from None
                return 200, {"scheduled": n}, {}
            case "POST", ["webhooks", "flush"]:
                return 200, {"drained": self.webhooks.flush(float(body.get("timeout", 10)))}, {}
            case "GET", ["onboard", acct_id]:
                locked(api.set_account_status, acct_id, verified=True)
                target = (query.get("return_url") or "").strip()
                if target:
                    return 302, {"redirect": target}, {"Location": target}
                return 200, {"onboarded": acct_id}, {}
            case "GET", ["identity", vs_id]:
                # The hosted verification page: submits at once with ?outcome=
                # (default verified), then returns to the session's return_url.
                outcome = query.get("outcome") or "verified"
                session = locked(api.finish_verification, vs_id, outcome)
                target = (session.get("return_url") or "").strip()
                if target:
                    return 302, {"redirect": target}, {"Location": target}
                return 200, session, {}
            case "POST", ["identity", vs_id, "finish"]:
                return 200, locked(api.finish_verification, vs_id, body.get("outcome", "verified")), {}
            case "POST", ["checkout", cs_id, "complete"]:
                card = body.get("payment_method", "pm_card_visa")
                return 200, locked(api.complete_checkout, cs_id, card), {}
            case "POST", ["portal", bps_id, "card"]:
                card = body.get("payment_method", "pm_card_visa")
                return 200, locked(api.replace_card, bps_id, card), {}
            case "POST", ["accounts", acct_id, "verify"]:
                return 200, locked(api.set_account_status, acct_id, verified=True), {}
            case "POST", ["accounts", acct_id, "restrict"]:
                result = locked(
                    api.set_account_status, acct_id, verified=False,
                    disabled_reason=body.get("disabled_reason"), past_due=body.get("past_due"),
                )  # fmt: skip
                return 200, result, {}
            case "POST", ["accounts", acct_id, "bank"]:
                bank = {
                    "name": str(body.get("bank_name", "STRIPE TEST BANK")),
                    "last4": str(body.get("last4", "4321")),
                    "instant": bool(body.get("instant", True)),
                }
                return 200, locked(api.set_bank, acct_id, **bank), {}
            case "POST", ["accounts", acct_id, "instant_payouts"]:
                return 200, locked(api.fail_instant_payouts, acct_id, body.get("failure_code")), {}
            case "POST", ["payment_intents", pi_id, "authenticate"]:
                succeed = body.get("outcome", "succeed") in ("succeed", "success", "succeeded")
                try:
                    return 200, locked(api.finish_authentication, pi_id, succeed), {}
                except StripeError as e:
                    if e.status == 402:  # a 3DS-passed card can still decline; the PI says so
                        return 200, e.extra["payment_intent"], {}
                    raise
            case "POST", ["charges", ch_id, "dispute"]:
                amount = int(body["amount"]) if body.get("amount") else None
                return 200, locked(api.open_dispute, ch_id, body.get("reason", "fraudulent"), amount), {}
            case "POST", ["payment_intents", pi_id, "settle"]:
                return 200, locked(api.finish_debit, pi_id, None), {}
            case "POST", ["payment_intents", pi_id, "return"]:
                return 200, locked(api.finish_debit, pi_id, body.get("code", "insufficient_funds")), {}
            case "POST", ["disputes", du_id, "resolve"]:
                outcome = body.get("outcome")
                if outcome not in ("won", "lost"):
                    raise StripeError(400, "outcome must be won or lost")
                return 200, locked(api.resolve_dispute, du_id, outcome == "won"), {}
            case "POST", ["payouts", po_id, "fail"]:
                return 200, locked(api.fail_payout, po_id, body.get("failure_code", "account_closed")), {}
            case "POST", ["balance_transactions"]:
                return 200, locked(api.add_balance_transaction, body), {}
            case "POST", ["balance_transactions", txn_id]:
                return 200, locked(api.tamper_balance_transaction, txn_id, body), {}
            case "DELETE", ["balance_transactions", txn_id]:
                return 200, locked(api.tamper_balance_transaction, txn_id, None), {}
            case "GET", ["objects", kind, ident]:
                with api.lock:
                    obj = api.store.get(ident, kind)
                    if obj is None:
                        raise StripeError(404, f"no {kind} {ident}")
                    return 200, render(obj), {}
            case "GET", ["effects"]:
                key = query.get("idempotency_key")
                if not key:
                    raise StripeError(400, "idempotency_key is required")
                with api.lock:
                    applied = api.store.effects.get(f"{query.get('account') or None}:{key}", 0)
                return 200, {"idempotency_key": key, "applied": applied}, {}
        raise StripeError(404, f"no fake control {method} /_fake/{'/'.join(parts)}")

    def _locked(self, fn, *args, now: int | None = None, **kwargs) -> dict:
        with self.api.lock, self.api.clock.pinned(now):
            self.api._current = None
            self.api._tick()
            return render(fn(*args, **kwargs))


class _Server(ThreadingHTTPServer):
    daemon_threads = True
    allow_reuse_address = True
    request_queue_size = 256
    fake: FakeStripe


class _Handler(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"
    # Headers and body go out in two writes; without TCP_NODELAY each response waits ~40 ms for a delayed ACK.
    disable_nagle_algorithm = True
    server: _Server
    server_version = "stripe-fake/0.1"

    def log_message(self, format, *args) -> None:
        log.debug("%s %s", self.address_string(), format % args)

    def do_GET(self) -> None:
        self._dispatch("GET")

    def do_POST(self) -> None:
        self._dispatch("POST")

    def do_DELETE(self) -> None:
        self._dispatch("DELETE")

    def _dispatch(self, method: str) -> None:
        fake = self.server.fake
        url = urllib.parse.urlsplit(self.path)
        length = int(self.headers.get("Content-Length") or 0)
        raw = self.rfile.read(length).decode() if length else ""
        try:
            if url.path == "/healthz":
                return self._send(200, {"ok": True, **runtime_facts()})
            if url.path.startswith("/_fake/"):
                form = dict(urllib.parse.parse_qsl(raw)) if "form" in (self.headers.get("Content-Type") or "") else {}
                if page := billing_pages.handle(fake, method, url.path.split("/")[2:], form):
                    return self._send_page(*page)
                body = json.loads(raw) if raw.strip() else {}
                query = dict(urllib.parse.parse_qsl(url.query))
                if (page := self._hosted_page(method, url.path.split("/")[2:], query)) is not None:
                    return self._send_page(200, page.encode(), {"Content-Type": "text/html; charset=utf-8"})
                status, out, headers = fake.control(method, url.path.split("/")[2:], body, query, self._pinned_now())
                return self._send(status, out, headers)
            if url.path.startswith("/v1/"):
                return self._api(method, url, raw)
            return self._send(
                404,
                {
                    "error": {
                        "type": "invalid_request_error",
                        "message": f"Unrecognized request URL ({method}: {url.path}).",
                    }
                },
            )
        except StripeError as e:
            return self._send(e.status, e.body(), e.headers)
        except (ValueError, KeyError, TypeError) as e:
            return self._send(400, {"error": {"type": "invalid_request_error", "message": f"{type(e).__name__}: {e}"}})

    def _hosted_page(self, method: str, parts: list[str], query: dict) -> str | None:
        """The page a person sees on a hosted link. Scripts, which do not ask for HTML, and the page's
        own buttons, which carry ?outcome=, go straight to the control instead."""
        if method != "GET" or "outcome" in query or "text/html" not in self.headers.get("Accept", ""):
            return None
        store = self.server.fake.api.store
        with self.server.fake.api.lock:
            match parts:
                case ["onboard", acct_id] if account := store.get(acct_id, "account"):
                    return hosted.onboarding(account, query.get("return_url") or "")
                case ["identity", vs_id] if session := store.get(vs_id, "identity.verification_session"):
                    return hosted.identity(session)
        return None

    def _api(self, method: str, url, raw: str) -> None:
        fake = self.server.fake
        if (problem := self._auth_problem()) is not None:
            return self._send(401, {"error": {"type": "invalid_request_error", "message": problem}})
        params = forms.decode(url.query) if method == "GET" else forms.decode(raw)
        req = Request(
            method=method,
            path=url.path.rstrip("/"),
            params=params,
            account=self.headers.get("Stripe-Account") or None,
            idempotency_key=self.headers.get("Idempotency-Key") or None,
            api_version=self.headers.get("Stripe-Version"),
            request_id=f"req_{uuid.uuid4().hex[:14]}",
            now=self._pinned_now(),
        )
        rule = fake.faults.pick(method, req.path)
        if rule and rule.action == "delay":
            time.sleep(rule.delay_ms / 1000)
        elif rule and rule.action == "drop_before_commit":
            return self._drop()
        elif rule and rule.action == "fail_before_commit":
            return self._send(*self._injected_error(rule.status), req=req)
        response = fake.api.handle(req)
        if rule and rule.action == "commit_then_drop":
            time.sleep(rule.delay_ms / 1000)
            return self._drop()
        self._send(response.status, response.body, response.headers, req=req)

    @staticmethod
    def _injected_error(status: int) -> tuple[int, dict, dict]:
        if status == 429:
            e = StripeError(429, "Request rate limit exceeded.", code="rate_limit")
        elif status == 409:
            e = StripeError(409, "This object cannot be accessed right now because another API request or Stripe "
                            "process is currently accessing it.", code="lock_timeout")  # fmt: skip
        else:
            e = StripeError(status, "An unknown error occurred (injected by stripe_fake).", type="api_error")
        return status, e.body(), {"Stripe-Should-Retry": "true"}

    def _pinned_now(self) -> int | None:
        raw = self.headers.get(PIN_HEADER)
        return int(raw) if raw else None

    def _auth_problem(self) -> str | None:
        header = self.headers.get("Authorization", "")
        key = ""
        if header.startswith("Bearer "):
            key = header[7:].strip()
        elif header.startswith("Basic "):
            try:
                key = base64.b64decode(header[6:]).decode().split(":", 1)[0]
            except ValueError:
                key = ""
        if not key:
            return "You did not provide an API key. You need to provide your API key in the Authorization header."
        if not (key.startswith("sk_test_") or key.startswith("rk_test_")):
            return f"Invalid API Key provided: {key[:8]}****. The fake only accepts test-mode keys."
        return None

    def _drop(self) -> None:
        self.close_connection = True
        try:
            self.connection.shutdown(socket.SHUT_RDWR)
        except OSError:
            pass

    def _send_page(self, status: int, data: bytes, headers: dict) -> None:
        self.send_response(status)
        self.send_header("Content-Length", str(len(data)))
        self.send_header("Cache-Control", "no-store")
        for k, v in headers.items():
            self.send_header(k, v)
        self.end_headers()
        self.wfile.write(data)

    def _send(self, status: int, body: dict, headers: dict | None = None, req: Request | None = None) -> None:
        data = json.dumps(body, indent=2).encode()
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(data)))
        if req is not None:
            self.send_header("Request-Id", req.request_id)
            self.send_header("Stripe-Version", req.api_version or self.server.fake.config.api_version)
            if req.idempotency_key:
                self.send_header("Idempotency-Key", req.idempotency_key)
            if req.account:
                self.send_header("Stripe-Account", req.account)
        for k, v in (headers or {}).items():
            self.send_header(k, v)
        self.end_headers()
        self.wfile.write(data)


__all__ = ["FakeStripe", "Response", "runtime_facts"]
