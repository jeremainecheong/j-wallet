"""The Stripe API surface J-Wallet uses, implemented against in-memory state.

Each handler runs under one lock with fake time; see store.py for why that is enough. Shapes follow
Stripe's documented objects closely enough for stripe-ruby to deserialise them, and only the fields
J-Wallet reads are kept up to date.
"""

import hashlib
import heapq
import json
import pickle
import re
import secrets
import threading
import time
import urllib.parse
from collections.abc import Callable
from dataclasses import dataclass, field
from datetime import datetime
from zoneinfo import ZoneInfo

from .banks import BANK_BEHAVIOUR, BankApi
from .billing import BillingApi
from .clock import Clock
from .errors import StripeError, invalid, missing
from .store import Store, render

DAY = 86_400


@dataclass
class Config:
    # None picks a fresh random seed at start and on every reset, so ids never repeat against a database that
    # outlives the fake. Set a seed for repeatable ids in tests.
    seed: str | None = None
    base_url: str = "http://localhost:12111"
    api_version: str = "2026-11-17.clover"
    settlement_days: int = 2  # card funds pending -> available, like a US account
    payout_days: int = 2  # payout created -> arrival_date
    instant_payout_seconds: int = 20  # Stripe says within 30 minutes; most take seconds
    fee_bps: int = 290  # 2.9% + 30
    fee_fixed: int = 30
    dispute_fee: int = 1500
    auth_expiry_days: int = 7  # uncaptured authorisations are cancelled after this
    idempotency_ttl_seconds: int = DAY
    search_lag_seconds: int = 0  # Search is eventually consistent in Stripe; set >0 to see that
    rate_limit_per_second: int | None = None  # all /v1 calls; the sandbox allows 25
    read_rate_limit_per_second: int | None = None  # GET /v1 calls only
    strict_params: bool = True  # unknown parameters are rejected, as Stripe does


@dataclass
class Request:
    method: str
    path: str
    params: dict
    account: str | None = None
    idempotency_key: str | None = None
    api_version: str | None = None
    request_id: str = ""
    now: int | None = None  # the time to run this request at, when a caller writes history (see Clock.pinned)
    extra_headers: dict = field(default_factory=dict)


@dataclass
class Response:
    status: int
    body: dict
    headers: dict = field(default_factory=dict)


# Stripe's test PaymentMethods: the same tokens work in the sandbox, so tests are portable.
CARD_BEHAVIOUR: dict[str, tuple[str, str, str | None]] = {
    "pm_card_visa": ("visa", "4242", None),
    "pm_card_visa_debit": ("visa", "5556", None),
    "pm_card_mastercard": ("mastercard", "4444", None),
    "pm_card_amex": ("amex", "8431", None),
    "pm_card_bypassPending": ("visa", "0077", "bypass_pending"),
    "pm_card_createDispute": ("visa", "0259", "dispute"),
    "pm_card_refundFail": ("visa", "5126", "refund_fail"),
    "pm_card_threeDSecure2Required": ("visa", "3220", "three_d_secure"),
    "pm_card_chargeDeclined": ("visa", "0002", "decline:card_declined:generic_decline"),
    "pm_card_chargeDeclinedInsufficientFunds": ("visa", "9995", "decline:card_declined:insufficient_funds"),
    "pm_card_chargeDeclinedFraudulent": ("visa", "0019", "decline:card_declined:fraudulent"),
    "pm_card_chargeDeclinedExpiredCard": ("visa", "0069", "decline:expired_card:expired_card"),
    "pm_card_chargeDeclinedIncorrectCvc": ("visa", "0127", "decline:incorrect_cvc:incorrect_cvc"),
    # Attaches like any card and is refused when charged.
    "pm_card_chargeCustomerFail": ("visa", "0341", "decline:card_declined:generic_decline"),
}
DECLINE_MESSAGES = {
    "generic_decline": "Your card was declined.",
    "insufficient_funds": "Your card has insufficient funds.",
    "authentication_required": "Your card was declined. This transaction requires authentication.",
    "fraudulent": "Your card was declined.",
    "expired_card": "Your card has expired.",
    "incorrect_cvc": "Your card's security code is incorrect.",
}
NEW_ACCOUNT_DUE = [
    "business_profile.mcc",
    "business_profile.url",
    "external_account",
    "individual.dob.day",
    "individual.dob.month",
    "individual.dob.year",
    "individual.first_name",
    "individual.last_name",
    "tos_acceptance.date",
    "tos_acceptance.ip",
]
# Instant payouts in USD: 0.50 to 9,999 each, ten a day per account, days starting at midnight US Central time.
INSTANT_MINIMUM, INSTANT_MAXIMUM, INSTANT_PER_DAY = 50, 999_900, 10
INSTANT_DAY = ZoneInfo("America/Chicago")
OPEN_DISPUTE = {"warning_needs_response", "warning_under_review", "needs_response", "under_review"}
COMMON = {"expand", "metadata"}


class StripeApi(BillingApi, BankApi):
    def __init__(self, config: Config | None = None, emit: Callable[[dict], None] | None = None) -> None:
        self.config = config or Config()
        self.emit = emit or (lambda event: None)
        self.lock = threading.Lock()
        self.reset()
        self.routes: list[tuple[str, re.Pattern, Callable]] = []
        r = self._route
        r("POST", r"/v1/payment_intents", self.create_payment_intent)
        r("GET", r"/v1/payment_intents", self.list_payment_intents)
        r("GET", r"/v1/payment_intents/search", self.search_payment_intents)
        r("GET", r"/v1/payment_intents/(pi_\w+)", self.get_payment_intent)
        r("POST", r"/v1/payment_intents/(pi_\w+)", self.update_payment_intent)
        r("POST", r"/v1/payment_intents/(pi_\w+)/confirm", self.confirm_payment_intent)
        r("POST", r"/v1/payment_intents/(pi_\w+)/capture", self.capture_payment_intent)
        r("POST", r"/v1/payment_intents/(pi_\w+)/cancel", self.cancel_payment_intent)
        r("GET", r"/v1/charges", self.list_charges)
        r("GET", r"/v1/charges/((?:ch|py)_\w+)", self.get_charge)
        r("POST", r"/v1/refunds", self.create_refund)
        r("GET", r"/v1/refunds", self.list_refunds)
        r("GET", r"/v1/refunds/(re_\w+)", self.get_refund)
        r("POST", r"/v1/accounts", self.create_account)
        r("GET", r"/v1/accounts", self.list_accounts)
        r("GET", r"/v1/accounts/(acct_\w+)", self.get_account)
        r("POST", r"/v1/accounts/(acct_\w+)", self.update_account)
        r("POST", r"/v1/account_links", self.create_account_link)
        r("GET", r"/v1/accounts/(acct_\w+)/external_accounts", self.list_external_accounts)
        r("POST", r"/v1/transfers", self.create_transfer)
        r("GET", r"/v1/transfers", self.list_transfers)
        r("GET", r"/v1/transfers/(tr_\w+)", self.get_transfer)
        r("POST", r"/v1/transfers/(tr_\w+)/reversals", self.create_transfer_reversal)
        r("GET", r"/v1/transfers/(tr_\w+)/reversals", self.list_transfer_reversals)
        r("POST", r"/v1/payouts", self.create_payout)
        r("GET", r"/v1/payouts", self.list_payouts)
        r("GET", r"/v1/payouts/(po_\w+)", self.get_payout)
        r("POST", r"/v1/payouts/(po_\w+)/cancel", self.cancel_payout)
        r("GET", r"/v1/disputes", self.list_disputes)
        r("GET", r"/v1/disputes/(du_\w+)", self.get_dispute)
        r("POST", r"/v1/disputes/(du_\w+)", self.update_dispute)
        r("POST", r"/v1/disputes/(du_\w+)/close", self.close_dispute)
        r("GET", r"/v1/balance", self.get_balance)
        r("GET", r"/v1/balance_transactions", self.list_balance_transactions)
        r("GET", r"/v1/balance_transactions/(txn_\w+)", self.get_balance_transaction)
        r("POST", r"/v1/identity/verification_sessions", self.create_verification_session)
        r("GET", r"/v1/identity/verification_sessions/(vs_\w+)", self.get_verification_session)
        r("POST", r"/v1/identity/verification_sessions/(vs_\w+)/cancel", self.cancel_verification_session)
        r("GET", r"/v1/events", self.list_events)
        r("GET", r"/v1/events/(evt_\w+)", self.get_event)
        r("POST", r"/v1/customers", self.create_customer)
        r("GET", r"/v1/customers/(cus_\w+)", self.get_customer)
        r("DELETE", r"/v1/customers/(cus_\w+)", self.delete_customer)
        r("GET", r"/v1/payment_methods", self.list_payment_methods)
        r("GET", r"/v1/payment_methods/(pm_\w+)", self.get_payment_method)
        r("POST", r"/v1/payment_methods/(pm_\w+)/attach", self.attach_payment_method)
        r("POST", r"/v1/payment_methods/(pm_\w+)/detach", self.detach_payment_method)
        self.billing_routes(r)
        self.bank_routes(r)

    def reset(self) -> None:
        self.clock = Clock()
        self.seed = self.config.seed or secrets.token_hex(8)
        self.store = Store(self.seed, self.clock)
        self.idempotency: dict[tuple[str | None, str], tuple[int, str, Response]] = {}
        self._pending_bts: list[tuple[int, str, dict]] = []  # heap by available_on
        self._rate_window: tuple[int, int, int] = (0, 0, 0)  # second, all calls, reads

    def dump(self) -> bytes:
        """Everything a restart would forget. Caller holds the lock."""
        return pickle.dumps(
            {
                "offset": self.clock.offset,
                "resting": self.clock.resting,
                "seed": self.seed,
                "store": self.store.dump(),
                "idempotency": {k: (at, fp, vars(r)) for k, (at, fp, r) in self.idempotency.items()},
                "pending_bts": self._pending_bts,
            }
        )

    def load(self, data: bytes) -> None:
        """Take over a dump() made by an earlier process. Caller holds the lock."""
        state = pickle.loads(data)
        clock = Clock()
        clock.offset, clock.resting = state["offset"], state["resting"]
        store = Store(state["seed"], clock)
        store.load(state["store"])
        self.idempotency = {k: (at, fp, Response(**r)) for k, (at, fp, r) in state["idempotency"].items()}
        self.clock, self.seed, self.store, self._pending_bts = clock, state["seed"], store, state["pending_bts"]

    def _route(self, method: str, pattern: str, fn: Callable) -> None:
        self.routes.append((method, re.compile(pattern + "$"), fn))

    # ---- dispatch --------------------------------------------------------------------------

    def handle(self, req: Request) -> Response:
        """Run one API request. Returns a Response whose body is already a private copy."""
        with self.lock, self.clock.pinned(req.now):
            self._current = None
            self._tick()
            if limited := self._rate_limited(req):
                return limited
            key = (req.account, req.idempotency_key) if req.idempotency_key and req.method == "POST" else None
            fingerprint = f"{req.method} {req.path} {json.dumps(req.params, sort_keys=True)}"
            if key and (hit := self.idempotency.get(key)):
                created, saved_fp, saved = hit
                if self.clock.now() - created < self.config.idempotency_ttl_seconds:
                    if saved_fp != fingerprint:
                        return self._error(
                            StripeError(
                                400,
                                "Keys for idempotent requests can only be used with the same parameters they were "
                                f"first used with. Try using a key other than '{req.idempotency_key}' if you meant "
                                "to execute a different request.",
                                type="idempotency_error",
                            )
                        )
                    return Response(saved.status, saved.body, {**saved.headers, "Idempotent-Replayed": "true"})
            self._current = req
            try:
                fn, groups = self._match(req)
                result = fn(req, *groups)
                status, body = result if isinstance(result, tuple) else (200, result)
                response = Response(status, self._expand(render(body), req.params.get("expand")))
            except StripeError as e:
                response = self._error(e)
            if key and (response.status < 400 or response.status == 402):
                # Stripe saves the result once the endpoint started executing, declines included.
                self.idempotency[key] = (self.clock.now(), fingerprint, response)
                self.store.effects[f"{req.account}:{req.idempotency_key}"] = (
                    self.store.effects.get(f"{req.account}:{req.idempotency_key}", 0) + 1
                )
            return response

    def _match(self, req: Request):
        allowed = False
        for method, pattern, fn in self.routes:
            m = pattern.match(req.path)
            if m:
                allowed = True
                if method == req.method:
                    return fn, m.groups()
        if allowed:
            raise StripeError(405, f"Unrecognized request URL ({req.method}: {req.path}).")
        raise StripeError(404, f"Unrecognized request URL ({req.method}: {req.path}).")

    def _error(self, e: StripeError) -> Response:
        return Response(e.status, render(e.body()), dict(e.headers))

    def _rate_limited(self, req: Request) -> Response | None:
        cfg = self.config
        if cfg.rate_limit_per_second is None and cfg.read_rate_limit_per_second is None:
            return None
        second = int(time.monotonic())
        window, total, reads = self._rate_window
        if window != second:
            total, reads = 0, 0
        total += 1
        reads += req.method == "GET"
        self._rate_window = (second, total, reads)
        over = (cfg.rate_limit_per_second is not None and total > cfg.rate_limit_per_second) or (
            req.method == "GET"
            and cfg.read_rate_limit_per_second is not None
            and reads > cfg.read_rate_limit_per_second
        )
        if not over:
            return None
        return self._error(
            StripeError(
                429,
                "Request rate limit exceeded. Learn more about rate limits here https://stripe.com/docs/rate-limits.",
                code="rate_limit",
                headers={"Stripe-Rate-Limited-Reason": "global-rate"},
            )
        )

    def _tick(self) -> None:
        if not self.clock.runs:
            return
        for name, args in self.store.due():
            getattr(self, name)(*args)
        now = self.clock.now()
        while self._pending_bts and self._pending_bts[0][0] <= now:
            heapq.heappop(self._pending_bts)[2]["status"] = "available"

    def _internal_request(self, params: dict) -> Request:
        """A request the fake makes to itself, for example to charge a renewal."""
        return Request("POST", "/internal", params)

    # ---- helpers ---------------------------------------------------------------------------

    def _params(self, req: Request, allowed: set[str]) -> dict:
        if self.config.strict_params:
            for name in req.params:
                if name not in allowed and name not in COMMON:
                    raise StripeError(400, f"Received unknown parameter: {name}", code="parameter_unknown", param=name)
        return req.params

    @staticmethod
    def _int(params: dict, name: str, *, required: bool = False, minimum: int | None = None) -> int | None:
        raw = params.get(name)
        if raw is None or raw == "":
            if required:
                raise StripeError(400, f"Missing required param: {name}.", code="parameter_missing", param=name)
            return None
        try:
            value = int(raw)
        except TypeError, ValueError:
            raise invalid(f"Invalid integer: {raw}", name, "parameter_invalid_integer") from None
        if minimum is not None and value < minimum:
            raise invalid(f"This value must be greater than or equal to {minimum}.", name, "parameter_invalid_integer")
        return value

    @staticmethod
    def _required(params: dict, name: str) -> str:
        value = params.get(name)
        if not value:
            raise StripeError(400, f"Missing required param: {name}.", code="parameter_missing", param=name)
        return value

    @staticmethod
    def _bool(params: dict, name: str, default: bool = False) -> bool:
        raw = params.get(name)
        return default if raw is None else str(raw).lower() == "true"

    @staticmethod
    def _metadata(params: dict, current: dict | None = None) -> dict:
        meta = dict(current or {})
        given = params.get("metadata")
        if given == "":
            return {}
        if isinstance(given, dict):
            for k, v in given.items():
                if v == "":
                    meta.pop(k, None)
                else:
                    meta[k] = v
        return meta

    def _get(self, req: Request, kind: str, ident: str, label: str) -> dict:
        obj = self.store.get(ident, kind)
        if obj is None or obj.get("_account") != req.account:
            raise missing(label, ident)
        return obj

    def _event(self, type_: str, obj: dict, account: str | None = None, previous: dict | None = None) -> dict:
        req = getattr(self, "_current", None)
        data = {"object": render(obj)}
        if previous:
            data["previous_attributes"] = previous
        event = {
            "id": self.store.new_id("evt"),
            "object": "event",
            "api_version": self.config.api_version,
            "created": self.clock.now(),
            "data": data,
            "livemode": False,
            "pending_webhooks": 1,
            "request": {
                "id": req.request_id if req else None,
                "idempotency_key": req.idempotency_key if req else None,
            },
            "type": type_,
            "_account": account,
        }
        if account:
            event["account"] = account
        self.store.add("event", event)
        self.emit(render(event))
        return event

    def _list(self, req: Request, items: list[dict], url: str, filters: dict[str, str] | None = None) -> dict:
        p = req.params
        items = [i for i in items if i.get("_account") == req.account]
        for param, fieldname in (filters or {}).items():
            if p.get(param) not in (None, ""):
                items = [i for i in items if str(i.get(fieldname)) == str(p[param])]
        created = p.get("created")
        if isinstance(created, dict):
            ops = {"gt": int.__gt__, "gte": int.__ge__, "lt": int.__lt__, "lte": int.__le__}
            for op, bound in created.items():
                if op in ops:
                    items = [i for i in items if ops[op](i["created"], int(bound))]
        elif created not in (None, ""):
            items = [i for i in items if i["created"] == int(created)]
        items = list(reversed(items))  # newest first, like Stripe
        limit = self._int(p, "limit", minimum=1) or 10
        if limit > 100:
            raise invalid("This value must be less than or equal to 100.", "limit")
        if after := p.get("starting_after"):
            ids = [i["id"] for i in items]
            if after not in ids:
                raise invalid(f"Invalid starting_after id: {after}", "starting_after")
            items = items[ids.index(after) + 1 :]
        elif before := p.get("ending_before"):
            ids = [i["id"] for i in items]
            if before not in ids:
                raise invalid(f"Invalid ending_before id: {before}", "ending_before")
            items = items[: ids.index(before)][-limit:]
        return {"object": "list", "data": items[:limit], "has_more": len(items) > limit, "url": url}

    def _expand(self, body, expand) -> dict:
        if not expand:
            return body
        paths = expand if isinstance(expand, list) else [expand]
        for path in paths:
            self._expand_path(body, path.split("."))
        return body

    def _expand_path(self, node, parts: list[str]) -> None:
        if not parts or not isinstance(node, dict):
            return
        head, rest = parts[0], parts[1:]
        if head == "data" and isinstance(node.get("data"), list):
            for item in node["data"]:
                self._expand_path(item, rest)
            return
        value = node.get(head)
        if isinstance(value, str) and (obj := self.store.objects.get(value)):
            node[head] = value = render(obj)
        self._expand_path(value, rest)

    def _bt(
        self,
        account: str | None,
        type_: str,
        amount: int,
        currency: str,
        source: str | None,
        *,
        fee: int = 0,
        available_on: int | None = None,
        category: str | None = None,
        description: str | None = None,
    ) -> dict:
        now = self.clock.now()
        available_on = now if available_on is None else available_on
        bt = {
            "id": self.store.new_id("txn"),
            "object": "balance_transaction",
            "amount": amount,
            "available_on": available_on,
            "created": now,
            "currency": currency,
            "description": description,
            "exchange_rate": None,
            "fee": fee,
            "fee_details": (
                [
                    {
                        "amount": fee,
                        "application": None,
                        "currency": currency,
                        "description": "Stripe processing fees",
                        "type": "stripe_fee",
                    }
                ]
                if fee
                else []
            ),
            "net": amount - fee,
            "reporting_category": category or type_,
            "source": source,
            "status": "available" if available_on <= now else "pending",
            "type": type_,
            "_account": account,
        }
        if bt["status"] == "pending":
            heapq.heappush(self._pending_bts, (available_on, bt["id"], bt))
        return self.store.add("balance_transaction", bt)

    def _available(self, account: str | None, currency: str) -> int:
        return sum(
            bt["net"]
            for bt in self.store.all("balance_transaction")
            if bt["_account"] == account and bt["currency"] == currency and bt["status"] == "available"
        )

    def _fee(self, amount: int) -> int:
        return (amount * self.config.fee_bps + 5_000) // 10_000 + self.config.fee_fixed

    # ---- payment intents -------------------------------------------------------------------

    PI_PARAMS = {
        "amount", "currency", "capture_method", "confirm", "customer", "description", "payment_method",
        "payment_method_types", "automatic_payment_methods", "transfer_group", "return_url", "off_session",
        "receipt_email", "statement_descriptor", "statement_descriptor_suffix", "setup_future_usage",
        "confirmation_method", "payment_method_options", "error_on_requires_action", "use_stripe_sdk",
        "mandate_data",
    }  # fmt: skip

    def create_payment_intent(self, req: Request):
        p = self._params(req, self.PI_PARAMS)
        if req.account:
            raise invalid("J-Wallet uses separate charges and transfers: create PaymentIntents on the platform.")
        amount = self._int(p, "amount", required=True, minimum=1)
        if amount < 50:
            raise invalid("Amount must be at least $0.50 usd", "amount", "amount_too_small")
        currency = self._required(p, "currency").lower()
        capture_method = p.get("capture_method", "automatic")
        if capture_method not in ("automatic", "automatic_async", "manual"):
            raise invalid(f"Invalid capture_method: {capture_method}", "capture_method")
        pi_id = self.store.new_id("pi")
        pi = self.store.add(
            "payment_intent",
            {
                "id": pi_id,
                "object": "payment_intent",
                "amount": amount,
                "amount_capturable": 0,
                "amount_received": 0,
                "application": None,
                "application_fee_amount": None,
                "canceled_at": None,
                "cancellation_reason": None,
                "capture_method": capture_method,
                "client_secret": f"{pi_id}_secret_fake",
                "confirmation_method": p.get("confirmation_method", "automatic"),
                "created": self.clock.now(),
                "currency": currency,
                "customer": p.get("customer") or None,
                "description": p.get("description"),
                "last_payment_error": None,
                "latest_charge": None,
                "livemode": False,
                "metadata": self._metadata(p),
                "next_action": None,
                "on_behalf_of": None,
                "payment_method": None,
                "payment_method_types": p.get("payment_method_types") or ["card"],
                "receipt_email": p.get("receipt_email"),
                "setup_future_usage": None,
                "statement_descriptor": p.get("statement_descriptor"),
                "status": "requires_payment_method",
                "transfer_data": None,
                "transfer_group": p.get("transfer_group"),
                "_account": None,
            },
        )
        if pm := p.get("payment_method"):
            self._known_payment_method(pm, pi["customer"])
            pi["payment_method"] = pm
            pi["status"] = "requires_confirmation"
        self._event("payment_intent.created", pi)
        if self._bool(p, "confirm"):
            self._confirm(pi, pi["payment_method"], off_session=self._bool(p, "off_session"))
        return pi

    def _known_payment_method(self, pm: str, customer: str | None = None) -> None:
        saved = self.store.get(pm, "payment_method")
        if saved is None and pm not in CARD_BEHAVIOUR and pm not in BANK_BEHAVIOUR:
            raise missing("PaymentMethod", pm, "payment_method")
        # Like Stripe: a PaymentMethod attached to a Customer is only usable
        # with that Customer.
        if saved is not None and saved["customer"] and saved["customer"] != customer:
            raise invalid(
                "The provided PaymentMethod belongs to a Customer; pass that Customer in the customer parameter.",
                "payment_method",
            )
        if saved is not None and saved["customer"] is None and saved.get("_detached"):
            raise invalid(
                "The provided PaymentMethod was detached from a Customer and cannot be used again.",
                "payment_method",
            )

    def _card(self, pm: str) -> tuple[str, str, str | None]:
        saved = self.store.get(pm, "payment_method")
        return CARD_BEHAVIOUR[saved["_template"] if saved else pm]

    def list_payment_intents(self, req: Request):
        return self._list(req, self.store.all("payment_intent"), "/v1/payment_intents", {"customer": "customer"})

    def get_payment_intent(self, req: Request, pi_id: str):
        return self._get(req, "payment_intent", pi_id, "payment_intent")

    def update_payment_intent(self, req: Request, pi_id: str):
        p = self._params(req, {"amount", "description", "payment_method", "receipt_email", "transfer_group"})
        pi = self._get(req, "payment_intent", pi_id, "payment_intent")
        if pi["status"] not in ("requires_payment_method", "requires_confirmation", "requires_action"):
            raise self._unexpected_state(pi, "update")
        if amount := self._int(p, "amount", minimum=50):
            pi["amount"] = amount
        if pm := p.get("payment_method"):
            self._known_payment_method(pm, pi["customer"])
            pi["payment_method"] = pm
            pi["status"] = "requires_confirmation"
        for name in ("description", "receipt_email", "transfer_group"):
            if name in p:
                pi[name] = p[name] or None
        pi["metadata"] = self._metadata(p, pi["metadata"])
        return pi

    def confirm_payment_intent(self, req: Request, pi_id: str):
        p = self._params(req, {"payment_method", "return_url", "off_session", "payment_method_options", "mandate_data"})
        pi = self._get(req, "payment_intent", pi_id, "payment_intent")
        if pi["status"] not in ("requires_payment_method", "requires_confirmation"):
            raise self._unexpected_state(pi, "confirm")
        pm = p.get("payment_method") or pi["payment_method"]
        if not pm:
            raise invalid(
                "You cannot confirm this PaymentIntent because it's missing a payment method.",
                "payment_method",
                "payment_intent_unexpected_state",
            )
        self._known_payment_method(pm, pi["customer"])
        self._confirm(pi, pm, off_session=self._bool(p, "off_session"))
        return pi

    def _unexpected_state(self, pi: dict, action: str) -> StripeError:
        return StripeError(
            400,
            f"This PaymentIntent's status is {pi['status']}, so you cannot {action} it.",
            code="payment_intent_unexpected_state",
            extra={"payment_intent": render(pi)},
        )

    def _confirm(self, pi: dict, pm: str, *, off_session: bool = False) -> None:
        pi["payment_method"] = pm
        pi["last_payment_error"] = None
        if self._bank(pm):
            self._debit(pi)
            return
        if "card" not in pi["payment_method_types"]:
            raise invalid("This PaymentIntent does not take cards.", "payment_method")
        behaviour = self._card(pm)[2]
        if behaviour == "three_d_secure" and off_session:
            # Nobody is there to confirm it, so the bank says no.
            self._authorise(pi, "decline:authentication_required:authentication_required")
        if behaviour == "three_d_secure":
            pi["status"] = "requires_action"
            pi["next_action"] = {
                "type": "use_stripe_sdk",
                "use_stripe_sdk": {
                    "type": "three_d_secure_redirect",
                    "stripe_js": f"{self.config.base_url}/_fake/3ds/{pi['id']}",
                },
            }
            self._event("payment_intent.requires_action", pi)
            return
        self._authorise(pi)

    def _authorise(self, pi: dict, verdict: str | None = None) -> None:
        pm = pi["payment_method"]
        brand, last4, behaviour = self._card(pm)
        behaviour = verdict or behaviour
        now = self.clock.now()
        declined = behaviour.split(":") if behaviour and behaviour.startswith("decline:") else None
        charge = self.store.add(
            "charge",
            {
                "id": self.store.new_id("ch"),
                "object": "charge",
                "amount": pi["amount"],
                "amount_captured": 0,
                "amount_refunded": 0,
                "balance_transaction": None,
                "captured": False,
                "created": now,
                "currency": pi["currency"],
                "customer": pi["customer"],
                "description": pi["description"],
                "disputed": False,
                "failure_code": declined[1] if declined else None,
                "failure_message": DECLINE_MESSAGES[declined[2]] if declined else None,
                "livemode": False,
                "metadata": dict(pi["metadata"]),
                "outcome": {
                    "network_status": "declined_by_network" if declined else "approved_by_network",
                    "reason": declined[2] if declined else None,
                    "risk_level": "normal",
                    "seller_message": "The bank did not return any further details with this decline."
                    if declined
                    else "Payment complete.",
                    "type": "issuer_declined" if declined else "authorized",
                },
                "paid": not declined,
                "payment_intent": pi["id"],
                "payment_method": pm,
                "payment_method_details": {
                    "type": "card",
                    "card": {
                        "brand": brand,
                        "last4": last4,
                        "exp_month": 12,
                        "exp_year": 2034,
                        "country": "US",
                        "funding": "credit",
                    },
                },
                "refunded": False,
                "status": "failed" if declined else "succeeded",
                "transfer_group": pi["transfer_group"],
                "_behaviour": behaviour,
                "_transferred": 0,
                "_account": None,
            },
        )
        pi["latest_charge"] = charge["id"]
        pi["next_action"] = None
        if declined:
            _, code, decline_code = declined
            error = {
                "charge": charge["id"],
                "code": code,
                "decline_code": decline_code,
                "message": DECLINE_MESSAGES[decline_code],
                "payment_method": {"id": pm, "object": "payment_method", "type": "card"},
                "type": "card_error",
            }
            pi["status"] = "requires_payment_method"
            pi["last_payment_error"] = error
            self._event("charge.failed", charge)
            self._event("payment_intent.payment_failed", pi)
            raise StripeError(
                402,
                error["message"],
                type="card_error",
                code=code,
                decline_code=decline_code,
                extra={"charge": charge["id"], "payment_intent": render(pi), "payment_method": error["payment_method"]},
            )
        self._event("charge.succeeded", charge)
        if pi["capture_method"] == "manual":
            pi["status"] = "requires_capture"
            pi["amount_capturable"] = pi["amount"]
            self._event("payment_intent.amount_capturable_updated", pi)
            self.store.at(now + self.config.auth_expiry_days * DAY, "_expire_authorisation", pi)
        else:
            self._capture(pi, charge, pi["amount"], manual=False)

    def _capture(self, pi: dict, charge: dict, amount: int, *, manual: bool) -> None:
        behaviour = charge["_behaviour"]
        settle = 0 if behaviour == "bypass_pending" else self.config.settlement_days * DAY
        bt = self._bt(
            None,
            "charge",
            amount,
            charge["currency"],
            charge["id"],
            fee=self._fee(amount),
            available_on=self.clock.now() + settle,
        )
        charge.update(captured=True, amount_captured=amount, balance_transaction=bt["id"])
        pi.update(status="succeeded", amount_received=amount, amount_capturable=0)
        if manual:
            self._event("charge.captured", charge)
        self._event("payment_intent.succeeded", pi)
        if behaviour == "dispute":
            self._open_dispute(charge, "fraudulent", amount)

    def _expire_authorisation(self, pi: dict) -> None:
        if pi["status"] != "requires_capture":
            return
        pi.update(status="canceled", cancellation_reason="automatic", canceled_at=self.clock.now(), amount_capturable=0)
        charge = self.store.objects[pi["latest_charge"]]
        charge.update(status="failed", refunded=True, amount_refunded=charge["amount"])
        self._current = None
        self._event("charge.expired", charge)
        self._event("payment_intent.canceled", pi)

    def capture_payment_intent(self, req: Request, pi_id: str):
        p = self._params(req, {"amount_to_capture", "application_fee_amount", "final_capture", "statement_descriptor"})
        pi = self._get(req, "payment_intent", pi_id, "payment_intent")
        if pi["status"] != "requires_capture":
            raise self._unexpected_state(pi, "capture")
        amount = self._int(p, "amount_to_capture", minimum=1) or pi["amount_capturable"]
        if amount > pi["amount_capturable"]:
            raise invalid(
                f"The amount to capture ({amount}) is greater than the amount capturable ({pi['amount_capturable']}).",
                "amount_to_capture",
                "amount_too_large",
            )
        self._capture(pi, self.store.objects[pi["latest_charge"]], amount, manual=True)
        return pi

    def cancel_payment_intent(self, req: Request, pi_id: str):
        p = self._params(req, {"cancellation_reason"})
        pi = self._get(req, "payment_intent", pi_id, "payment_intent")
        if pi["status"] not in (
            "requires_payment_method",
            "requires_confirmation",
            "requires_action",
            "requires_capture",
        ):
            raise self._unexpected_state(pi, "cancel")
        reason = p.get("cancellation_reason")
        if reason and reason not in ("duplicate", "fraudulent", "requested_by_customer", "abandoned"):
            raise invalid(f"Invalid cancellation_reason: {reason}", "cancellation_reason")
        if pi["status"] == "requires_capture":
            charge = self.store.objects[pi["latest_charge"]]
            charge.update(refunded=True, amount_refunded=charge["amount"])
        pi.update(
            status="canceled",
            cancellation_reason=reason,
            canceled_at=self.clock.now(),
            amount_capturable=0,
            next_action=None,
        )
        self._event("payment_intent.canceled", pi)
        return pi

    def finish_authentication(self, pi_id: str, succeed: bool) -> dict:
        """Test control: the buyer completes or fails 3D Secure."""
        pi = self.store.get(pi_id, "payment_intent")
        if pi is None:
            raise missing("payment_intent", pi_id)
        if pi["status"] != "requires_action":
            raise self._unexpected_state(pi, "authenticate")
        self._current = None
        if succeed:
            self._authorise(pi)
            return pi
        pi.update(
            status="requires_payment_method",
            next_action=None,
            last_payment_error={
                "code": "payment_intent_authentication_failure",
                "message": "We are unable to authenticate your payment method. Please choose a different payment "
                "method and try again.",
                "payment_method": {"id": pi["payment_method"], "object": "payment_method", "type": "card"},
                "type": "invalid_request_error",
            },
        )
        self._event("payment_intent.payment_failed", pi)
        return pi

    SEARCH_CLAUSE = re.compile(
        r"""^\s*(metadata\[['"](?P<key>[^'"]+)['"]\]|(?P<field>\w+))\s*:\s*['"](?P<value>[^'"]*)['"]\s*$"""
    )

    def search_payment_intents(self, req: Request):
        p = self._params(req, {"query", "limit", "page"})
        query = self._required(p, "query")
        clauses = []
        for part in re.split(r"\s+AND\s+", query, flags=re.IGNORECASE):
            m = self.SEARCH_CLAUSE.match(part)
            if not m:
                raise invalid(f"Invalid search query: {query}", "query", "search_query_invalid")
            clauses.append((m["key"], m["field"], m["value"]))
        cutoff = self.clock.now() - self.config.search_lag_seconds
        hits = []
        for pi in reversed(self.store.all("payment_intent")):
            if self.config.search_lag_seconds and pi["created"] > cutoff:
                continue
            ok = True
            for key, fieldname, value in clauses:
                actual = pi["metadata"].get(key) if key else pi.get(fieldname)
                ok &= str(actual) == value if actual is not None else False
            if ok:
                hits.append(pi)
        limit = self._int(p, "limit", minimum=1) or 10
        return {
            "object": "search_result",
            "data": hits[:limit],
            "has_more": len(hits) > limit,
            "next_page": None,
            "url": "/v1/payment_intents/search",
        }

    # ---- charges ---------------------------------------------------------------------------

    def list_charges(self, req: Request):
        return self._list(req, self.store.all("charge"), "/v1/charges", {"payment_intent": "payment_intent"})

    def get_charge(self, req: Request, ch_id: str):
        return self._get(req, "charge", ch_id, "charge")

    # ---- refunds ---------------------------------------------------------------------------

    def create_refund(self, req: Request):
        p = self._params(
            req, {"payment_intent", "charge", "amount", "reason", "refund_application_fee", "reverse_transfer"}
        )
        if p.get("payment_intent"):
            pi = self._get(req, "payment_intent", p["payment_intent"], "payment_intent")
            if pi["status"] != "succeeded":
                raise invalid(
                    f"This PaymentIntent ({pi['id']}) does not have a successful charge to refund.",
                    "payment_intent",
                    "charge_not_refundable" if pi["status"] == "canceled" else "payment_intent_unexpected_state",
                )
            charge = self.store.objects[pi["latest_charge"]]
        elif p.get("charge"):
            charge = self._get(req, "charge", p["charge"], "charge")
        else:
            raise invalid("One of the following params should be provided for this request: payment_intent or charge.")
        remaining = charge["amount_captured"] - charge["amount_refunded"]
        if remaining <= 0:
            raise invalid(f"Charge {charge['id']} has already been refunded.", code="charge_already_refunded")
        if charge["disputed"] and any(
            d["status"] in OPEN_DISPUTE for d in self.store.all("dispute") if d["charge"] == charge["id"]
        ):
            raise invalid(
                f"Charge {charge['id']} has been charged back; cannot issue a refund.", code="charge_disputed"
            )
        amount = self._int(p, "amount", minimum=1) or remaining
        if amount > remaining:
            raise invalid(
                f"Refund amount ({amount}) is greater than unrefunded amount on charge ({remaining})",
                "amount",
                "amount_too_large",
            )
        reason = p.get("reason")
        if reason and reason not in ("duplicate", "fraudulent", "requested_by_customer"):
            raise invalid(f"Invalid reason: {reason}", "reason")
        re_id = self.store.new_id("re")
        bt = self._bt(None, "refund", -amount, charge["currency"], re_id)
        refund = self.store.add(
            "refund",
            {
                "id": re_id,
                "object": "refund",
                "amount": amount,
                "balance_transaction": bt["id"],
                "charge": charge["id"],
                "created": self.clock.now(),
                "currency": charge["currency"],
                "failure_balance_transaction": None,
                "failure_reason": None,
                "metadata": self._metadata(p),
                "payment_intent": charge["payment_intent"],
                "reason": reason,
                "status": "succeeded",
                "_account": None,
            },
        )
        charge["amount_refunded"] += amount
        charge["refunded"] = charge["amount_refunded"] >= charge["amount_captured"]
        self._event("refund.created", refund)
        self._event("charge.refunded", charge)
        if charge["_behaviour"] == "refund_fail":
            self.store.at(self.clock.now(), "_fail_refund", refund, charge)
        return refund

    def _fail_refund(self, refund: dict, charge: dict) -> None:
        self._current = None
        bt = self._bt(None, "refund_failure", refund["amount"], refund["currency"], refund["id"])
        refund.update(status="failed", failure_reason="expired_or_canceled_card", failure_balance_transaction=bt["id"])
        charge["amount_refunded"] -= refund["amount"]
        charge["refunded"] = False
        self._event("refund.updated", refund, previous={"status": "succeeded"})
        self._event("refund.failed", refund)

    def list_refunds(self, req: Request):
        filters = {"payment_intent": "payment_intent", "charge": "charge"}
        return self._list(req, self.store.all("refund"), "/v1/refunds", filters)

    def get_refund(self, req: Request, re_id: str):
        return self._get(req, "refund", re_id, "refund")

    # ---- connected accounts ----------------------------------------------------------------

    ACCOUNT_PARAMS = {
        "type", "country", "email", "business_type", "business_profile", "capabilities", "controller", "settings",
        "individual", "company", "tos_acceptance", "default_currency", "external_account",
    }  # fmt: skip

    def create_account(self, req: Request):
        p = self._params(req, self.ACCOUNT_PARAMS)
        if req.account:
            raise StripeError(403, "Connected accounts cannot create other accounts.", type="invalid_request_error")
        acct_type = p.get("type") or (
            "custom" if (p.get("controller") or {}).get("requirement_collection") == "application" else "express"
        )
        if acct_type not in ("express", "custom", "standard"):
            raise invalid(f"Invalid type: {acct_type}", "type")
        capabilities = {
            name: "inactive"
            for name, req_ in (p.get("capabilities") or {}).items()
            if isinstance(req_, dict) and str(req_.get("requested")).lower() == "true"
        }
        payouts = ((p.get("settings") or {}).get("payouts") or {}).get("schedule") or {}
        account = self.store.add(
            "account",
            {
                "id": self.store.new_id("acct"),
                "object": "account",
                "business_profile": {"mcc": None, "name": None, "url": None, **(p.get("business_profile") or {})},
                "business_type": p.get("business_type"),
                "capabilities": capabilities,
                "charges_enabled": False,
                "controller": p.get("controller") or {"type": "application", "is_controller": True},
                "country": p.get("country", "US"),
                "created": self.clock.now(),
                "default_currency": p.get("default_currency", "usd"),
                "details_submitted": False,
                "email": p.get("email"),
                "external_accounts": {
                    "object": "list",
                    "data": [],
                    "has_more": False,
                    "url": "/v1/accounts/external_accounts",
                },
                "future_requirements": self._requirements([], None),
                "metadata": self._metadata(p),
                "payouts_enabled": False,
                "requirements": self._requirements(NEW_ACCOUNT_DUE, "requirements.past_due", past_due=NEW_ACCOUNT_DUE),
                "settings": {
                    "payouts": {
                        "debit_negative_balances": True,
                        "schedule": {"delay_days": 2, "interval": payouts.get("interval", "manual")},
                        "statement_descriptor": None,
                    }
                },
                "tos_acceptance": {"date": None, "ip": None},
                "type": acct_type,
                "_account": None,
                "_payout_failure": None,
            },
        )
        return account

    @staticmethod
    def _requirements(due: list[str], disabled_reason: str | None, past_due: list[str] | None = None) -> dict:
        return {
            "alternatives": [],
            "current_deadline": None,
            "currently_due": list(due),
            "disabled_reason": disabled_reason,
            "errors": [],
            "eventually_due": list(due),
            "past_due": list(past_due or []),
            "pending_verification": [],
        }

    def list_accounts(self, req: Request):
        return self._list(req, self.store.all("account"), "/v1/accounts")

    def get_account(self, req: Request, acct_id: str):
        account = self.store.get(acct_id, "account")
        if account is None or (req.account and req.account != acct_id):
            raise missing("account", acct_id, "account")
        return account

    def update_account(self, req: Request, acct_id: str):
        p = self._params(req, self.ACCOUNT_PARAMS - {"type", "country", "controller"})
        account = self.get_account(req, acct_id)
        previous: dict = {}
        if "metadata" in p:
            previous["metadata"] = dict(account["metadata"])
            account["metadata"] = self._metadata(p, account["metadata"])
        if bp := p.get("business_profile"):
            previous["business_profile"] = dict(account["business_profile"])
            account["business_profile"].update(bp)
        if interval := (((p.get("settings") or {}).get("payouts") or {}).get("schedule") or {}).get("interval"):
            account["settings"]["payouts"]["schedule"]["interval"] = interval
        for name, req_ in (p.get("capabilities") or {}).items():
            if (
                isinstance(req_, dict)
                and str(req_.get("requested")).lower() == "true"
                and name not in account["capabilities"]
            ):
                previous.setdefault("capabilities", dict(account["capabilities"]))
                account["capabilities"][name] = (
                    "active" if account["details_submitted"] and account["charges_enabled"] else "inactive"
                )
        for name in ("email", "business_type", "default_currency"):
            if name in p:
                previous[name] = account[name]
                account[name] = p[name]
        self._event("account.updated", account, account=account["id"], previous=previous or None)
        return account

    def create_account_link(self, req: Request):
        p = self._params(req, {"account", "refresh_url", "return_url", "type", "collect", "collection_options"})
        account = self.store.get(self._required(p, "account"), "account")
        if account is None:
            raise missing("account", p["account"], "account")
        now = self.clock.now()
        query = "?" + urllib.parse.urlencode({"return_url": p.get("return_url", "")})
        return {
            "object": "account_link",
            "created": now,
            "expires_at": now + 300,
            "url": f"{self.config.base_url}/_fake/onboard/{account['id']}{query}",
        }

    def set_account_status(self, acct_id: str, *, verified: bool, disabled_reason: str | None = None, past_due=None):
        """Test control: finish onboarding (verify) or restrict an account."""
        account = self.store.get(acct_id, "account")
        if account is None:
            raise missing("account", acct_id, "account")
        self._current = None
        previous = {
            "charges_enabled": account["charges_enabled"],
            "payouts_enabled": account["payouts_enabled"],
            "capabilities": dict(account["capabilities"]),
            "requirements": dict(account["requirements"]),
        }
        status = "active" if verified else "inactive"
        if verified:
            account["details_submitted"] = True
            account["requirements"] = self._requirements([], None)
            if not account["external_accounts"]["data"]:
                self._add_bank(account)
        else:
            due = list(past_due or ["individual.verification.document"])
            account["requirements"] = self._requirements(due, disabled_reason or "requirements.past_due", past_due=due)
        account["charges_enabled"] = account["payouts_enabled"] = verified
        account["capabilities"] = {name: status for name in account["capabilities"]}
        self._event("account.updated", account, account=acct_id, previous=previous)
        for name in account["capabilities"]:
            capability = {"id": name, "object": "capability", "account": acct_id, "requested": True, "status": status}
            self._event("capability.updated", capability, account=acct_id)
        return account

    def _add_bank(self, account: dict, name: str = "STRIPE TEST BANK", last4: str = "6789", instant: bool = True):
        """Makes this the account's only bank account, as replacing it in the Express dashboard does."""
        digest = hashlib.sha256(f"{account['id']}:{name}:{last4}".encode()).hexdigest()[:16]
        bank = {
            "id": self.store.new_id("ba"),
            "object": "bank_account",
            "account": account["id"],
            "account_holder_name": account["business_profile"].get("name"),
            "account_holder_type": "company",
            "available_payout_methods": ["standard", "instant"] if instant else ["standard"],
            "bank_name": name,
            "country": account["country"],
            "currency": account["default_currency"],
            "default_for_currency": True,
            "fingerprint": digest,
            "last4": last4,
            "metadata": {},
            "routing_number": "110000000",
            "status": "new",
        }
        account["external_accounts"]["data"] = [bank]
        return bank

    def set_bank(self, acct_id: str, **bank) -> dict:
        """Test control: the owner replaces the bank account they are paid on."""
        account = self.store.get(acct_id, "account")
        if account is None:
            raise missing("account", acct_id, "account")
        self._current = None
        previous = {"external_accounts": render(account["external_accounts"])}
        found = self._add_bank(account, **bank)
        self._event("account.external_account.created", found, account=acct_id)
        self._event("account.updated", account, account=acct_id, previous=previous)
        return found

    def list_external_accounts(self, req: Request, acct_id: str):
        items = self.get_account(req, acct_id)["external_accounts"]["data"]
        return self._list(
            Request("GET", req.path, req.params),
            items,
            f"/v1/accounts/{acct_id}/external_accounts",
            {"object": "object"},
        )

    # ---- identity ----------------------------------------------------------------------------

    VERIFICATION_SESSION_PARAMS = {
        "type", "metadata", "options", "return_url", "client_reference_id", "provided_details", "related_customer",
    }  # fmt: skip
    # Stripe Identity's last_error codes the fake can produce, with Stripe's wording.
    VERIFICATION_ERRORS = {
        "consent_declined": "The user declined to be verified by Stripe.",
        "document_expired": "The provided identity document has expired.",
        "document_type_not_supported": "The provided identity document isn't one of the session's allowed types.",
        "document_unverified_other": "Stripe couldn't verify the provided identity document.",
        "selfie_face_mismatch": "The captured face image doesn't match with the document's face.",
        "selfie_unverified_other": "Stripe couldn't verify the provided selfie.",
        "under_supported_age": "Stripe does not verify users under the age of majority.",
    }

    def create_verification_session(self, req: Request):
        """A Stripe Identity session. The fake keeps no documents: its hosted page
        (/_fake/identity/{id}) passes or fails the check on request."""
        p = self._params(req, self.VERIFICATION_SESSION_PARAMS)
        type_ = p.get("type", "document")
        if type_ not in ("document", "id_number"):
            raise invalid(f"Invalid type: {type_}", "type")
        vs_id = self.store.new_id("vs")
        session = self.store.add(
            "identity.verification_session",
            {
                "id": vs_id,
                "object": "identity.verification_session",
                "client_reference_id": p.get("client_reference_id"),
                "client_secret": f"{vs_id}_secret_{self.store.new_id('sec')[4:]}",
                "created": self.clock.now(),
                "last_error": None,
                "last_verification_report": None,
                "livemode": False,
                "metadata": self._metadata(p),
                "options": p.get("options") or {},
                "redaction": None,
                "return_url": p.get("return_url"),
                "status": "requires_input",
                "type": type_,
                "url": None,
                "verified_outputs": None,
                "_account": req.account,
            },
        )
        session["url"] = self._verification_url(session)
        self._event("identity.verification_session.created", session, account=req.account)
        return session

    def _verification_url(self, session: dict) -> str | None:
        if session["status"] != "requires_input":
            return None
        return f"{self.config.base_url}/_fake/identity/{session['id']}"

    def get_verification_session(self, req: Request, vs_id: str):
        return self._get(req, "identity.verification_session", vs_id, "identity.verification_session")

    def cancel_verification_session(self, req: Request, vs_id: str):
        session = self.get_verification_session(req, vs_id)
        if session["status"] != "requires_input":
            raise invalid(
                f"You can only cancel a VerificationSession with status requires_input; it is {session['status']}."
            )
        session["status"] = "canceled"
        session["url"] = None
        self._event("identity.verification_session.canceled", session, account=session["_account"])
        return session

    def finish_verification(self, vs_id: str, outcome: str = "verified") -> dict:
        """Test control: the person submits on the hosted page. "verified" passes;
        an error code from VERIFICATION_ERRORS fails and asks for input again."""
        session = self.store.get(vs_id, "identity.verification_session")
        if session is None:
            raise missing("identity.verification_session", vs_id)
        if outcome != "verified" and outcome not in self.VERIFICATION_ERRORS:
            raise invalid(f"outcome must be verified or one of {sorted(self.VERIFICATION_ERRORS)}", "outcome")
        if session["status"] != "requires_input":
            raise invalid(f"This VerificationSession is {session['status']}, not requires_input.")
        self._current = None
        account = session["_account"]
        session.update(status="processing", url=None, last_error=None)
        self._event("identity.verification_session.processing", session, account=account)
        if outcome == "verified":
            session["status"] = "verified"
            session["last_verification_report"] = self.store.new_id("vr")
            self._event("identity.verification_session.verified", session, account=account)
        else:
            session["status"] = "requires_input"
            session["last_error"] = {"code": outcome, "reason": self.VERIFICATION_ERRORS[outcome]}
            session["url"] = self._verification_url(session)
            self._event("identity.verification_session.requires_input", session, account=account)
        return session

    # ---- transfers -------------------------------------------------------------------------

    def create_transfer(self, req: Request):
        p = self._params(
            req, {"amount", "currency", "destination", "transfer_group", "source_transaction", "description"}
        )
        if req.account:
            raise invalid("Transfers are created on the platform account.")
        amount = self._int(p, "amount", required=True, minimum=1)
        currency = self._required(p, "currency").lower()
        dest = self.store.get(self._required(p, "destination"), "account")
        if dest is None:
            raise missing("account", p["destination"], "destination")
        if (
            dest["capabilities"].get("transfers") != "active"
            and dest["capabilities"].get("legacy_payments") != "active"
        ):
            raise invalid(
                "Your destination account needs to have at least one of the following capabilities enabled: "
                "transfers, crypto_transfers, legacy_payments",
                "destination",
                "insufficient_capabilities_for_transfer",
            )
        available_on = None
        source = None
        if p.get("source_transaction"):
            source = self.store.get(p["source_transaction"], "charge")
            if source is None or not source["captured"]:
                raise missing("charge", p["source_transaction"], "source_transaction")
            left = source["amount_captured"] - source["amount_refunded"] - source["_transferred"]
            if amount > left:
                raise invalid(
                    f"Insufficient funds from source transaction {source['id']}: {left} left.",
                    "amount",
                    "balance_insufficient",
                )
            source["_transferred"] += amount
            available_on = self.store.objects[source["balance_transaction"]]["available_on"]
        elif self._available(None, currency) < amount:
            raise invalid(
                "You have insufficient available funds in your Stripe account. Try adding funds directly to your "
                "available balance by creating Charges using the 4000000000000077 test card.",
                code="balance_insufficient",
            )
        tr_id = self.store.new_id("tr")
        bt = self._bt(None, "transfer", -amount, currency, tr_id)
        py_id = self.store.new_id("py")
        py_bt = self._bt(dest["id"], "payment", amount, currency, py_id, available_on=available_on, category="charge")
        self.store.add(
            "charge",
            {
                "id": py_id, "object": "charge", "amount": amount, "amount_captured": amount, "amount_refunded": 0,
                "balance_transaction": py_bt["id"], "captured": True, "created": self.clock.now(), "currency": currency,
                "metadata": {}, "paid": True, "refunded": False, "source_transfer": tr_id, "status": "succeeded",
                "_behaviour": None, "_transferred": 0, "_account": dest["id"], "disputed": False,
            },
        )  # fmt: skip
        transfer = self.store.add(
            "transfer",
            {
                "id": tr_id,
                "object": "transfer",
                "amount": amount,
                "amount_reversed": 0,
                "balance_transaction": bt["id"],
                "created": self.clock.now(),
                "currency": currency,
                "description": p.get("description"),
                "destination": dest["id"],
                "destination_payment": py_id,
                "livemode": False,
                "metadata": self._metadata(p),
                "reversals": {
                    "object": "list",
                    "data": [],
                    "has_more": False,
                    "total_count": 0,
                    "url": f"/v1/transfers/{tr_id}/reversals",
                },
                "reversed": False,
                "source_transaction": source["id"] if source else None,
                "source_type": "card",
                "transfer_group": p.get("transfer_group"),
                "_account": None,
            },
        )
        self._event("transfer.created", transfer)
        return transfer

    def list_transfers(self, req: Request):
        filters = {"destination": "destination", "transfer_group": "transfer_group"}
        return self._list(req, self.store.all("transfer"), "/v1/transfers", filters)

    def get_transfer(self, req: Request, tr_id: str):
        return self._get(req, "transfer", tr_id, "transfer")

    def create_transfer_reversal(self, req: Request, tr_id: str):
        p = self._params(req, {"amount", "description", "refund_application_fee"})
        transfer = self._get(req, "transfer", tr_id, "transfer")
        left = transfer["amount"] - transfer["amount_reversed"]
        amount = self._int(p, "amount", minimum=1) or left
        if amount > left:
            raise invalid(f"Transfer {tr_id} has only {left} left to reverse.", "amount", "amount_too_large")
        trr_id = self.store.new_id("trr")
        bt = self._bt(None, "transfer_refund", amount, transfer["currency"], trr_id, category="transfer_reversal")
        self._bt(
            transfer["destination"],
            "payment_refund",
            -amount,
            transfer["currency"],
            trr_id,
            category="transfer_reversal",
        )
        reversal = self.store.add(
            "transfer_reversal",
            {
                "id": trr_id,
                "object": "transfer_reversal",
                "amount": amount,
                "balance_transaction": bt["id"],
                "created": self.clock.now(),
                "currency": transfer["currency"],
                "metadata": self._metadata(p),
                "transfer": tr_id,
                "_account": None,
            },
        )
        transfer["amount_reversed"] += amount
        transfer["reversed"] = transfer["amount_reversed"] >= transfer["amount"]
        transfer["reversals"]["data"].insert(0, reversal)
        transfer["reversals"]["total_count"] += 1
        self._event("transfer.reversed", transfer)
        return reversal

    def list_transfer_reversals(self, req: Request, tr_id: str):
        transfer = self._get(req, "transfer", tr_id, "transfer")
        items = [r for r in self.store.all("transfer_reversal") if r["transfer"] == transfer["id"]]
        return self._list(req, items, f"/v1/transfers/{tr_id}/reversals")

    # ---- payouts ---------------------------------------------------------------------------

    def create_payout(self, req: Request):
        p = self._params(
            req, {"amount", "currency", "description", "method", "statement_descriptor", "source_type", "destination"}
        )
        amount = self._int(p, "amount", required=True, minimum=1)
        currency = self._required(p, "currency").lower()
        method = p.get("method", "standard")
        if method not in ("standard", "instant"):
            raise invalid(f"Invalid method: {method}", "method")
        account = None
        if req.account:
            account = self.store.get(req.account, "account")
            if account is None:
                raise StripeError(
                    403, f"The provided key does not have access to account '{req.account}'.", code="account_invalid"
                )
            if not account["payouts_enabled"]:
                raise invalid("Payouts are not enabled for this account.", code="payouts_not_allowed")
        available = self._available(req.account, currency)
        if available < amount:
            raise invalid(
                f"You have insufficient funds in your Stripe account for this transfer. Your card balance is too low. "
                f"You can use the /v1/balance endpoint to view your Stripe balance (available: {available}).",
                code="balance_insufficient",
            )
        destination = self._payout_destination(req.account, currency, p.get("destination"))
        if method == "instant":
            self._check_instant(req.account, amount, currency, destination)
        now = self.clock.now()
        wait = self.config.instant_payout_seconds if method == "instant" else self.config.payout_days * DAY
        po_id = self.store.new_id("po")
        bt = self._bt(req.account, "payout", -amount, currency, po_id)
        payout = self.store.add(
            "payout",
            {
                "id": po_id,
                "object": "payout",
                "amount": amount,
                "arrival_date": now + wait,
                "automatic": False,
                "balance_transaction": bt["id"],
                "created": now,
                "currency": currency,
                "description": p.get("description"),
                "destination": destination["id"] if destination else f"ba_fake_{req.account or 'platform'}",
                "failure_balance_transaction": None,
                "failure_code": None,
                "failure_message": None,
                "livemode": False,
                "metadata": self._metadata(p),
                "method": method,
                "reconciliation_status": "not_applicable",
                "source_type": "card",
                "statement_descriptor": p.get("statement_descriptor"),
                "status": "pending",
                "type": "bank_account",
                "_account": req.account,
                "_fail": account.get("_payout_failure") if method == "instant" and account else None,
            },
        )
        self._event("payout.created", payout, account=req.account)
        self.store.at(payout["arrival_date"], "_arrive", payout)
        return payout

    def _payout_destination(self, acct_id: str | None, currency: str, wanted: str | None) -> dict | None:
        account = self.store.get(acct_id, "account") if acct_id else None
        banks = account["external_accounts"]["data"] if account else []
        if wanted:
            found = next((b for b in banks if b["id"] == wanted), None)
            if found is None:
                raise invalid(f"No such external account: '{wanted}'", "destination", "resource_missing")
            return found
        return next((b for b in banks if b["currency"] == currency and b["default_for_currency"]), None)

    def _check_instant(self, acct_id: str | None, amount: int, currency: str, destination: dict | None) -> None:
        if destination is None or "instant" not in destination["available_payout_methods"]:
            raise invalid("This account cannot receive instant payouts.", "method", "instant_payouts_unsupported")
        if amount < INSTANT_MINIMUM:
            raise invalid("The amount is below the minimum for instant payouts.", "amount", "amount_too_small")
        if amount > INSTANT_MAXIMUM:
            raise invalid("The amount is over the maximum for instant payouts.", "amount", "amount_too_large")
        today = datetime.fromtimestamp(self.clock.now(), INSTANT_DAY).date()
        made = [
            p
            for p in self.store.all("payout")
            if p["_account"] == acct_id
            and p["method"] == "instant"
            and datetime.fromtimestamp(p["created"], INSTANT_DAY).date() == today
        ]
        if len(made) >= INSTANT_PER_DAY:
            raise invalid(
                "You have reached the daily limit for instant payouts.", "method", "instant_payouts_limit_exceeded"
            )

    def fail_instant_payouts(self, acct_id: str, code: str | None) -> dict:
        """Test control: the account's bank turns down every instant payout from now on (None: takes them again)."""
        account = self.store.get(acct_id, "account")
        if account is None:
            raise missing("account", acct_id, "account")
        account["_payout_failure"] = code
        return account

    def _arrive(self, payout: dict) -> None:
        if payout["status"] not in ("pending", "in_transit"):
            return
        self._current = None
        if payout["_fail"]:
            self._fail_payout(payout, payout["_fail"])
            return
        payout["status"] = "paid"
        self._event("payout.updated", payout, account=payout["_account"], previous={"status": "pending"})
        self._event("payout.paid", payout, account=payout["_account"])

    def _fail_payout(self, payout: dict, code: str) -> None:
        previous = payout["status"]
        bt = self._bt(
            payout["_account"],
            "payout_failure",
            payout["amount"],
            payout["currency"],
            payout["id"],
            category="payout_reversal",
        )
        payout.update(
            status="failed",
            failure_code=code,
            failure_message="The bank account has been closed."
            if code == "account_closed"
            else f"Payout failed: {code}",
            failure_balance_transaction=bt["id"],
        )
        self._event("payout.updated", payout, account=payout["_account"], previous={"status": previous})
        self._event("payout.failed", payout, account=payout["_account"])

    def fail_payout(self, po_id: str, code: str) -> dict:
        """Test control: the bank rejects a payout, before or after it was marked paid."""
        payout = self.store.get(po_id, "payout")
        if payout is None:
            raise missing("payout", po_id)
        if payout["status"] in ("failed", "canceled"):
            raise invalid(f"Payout {po_id} is already {payout['status']}.")
        if payout["status"] == "paid":
            self._current = None
            self._fail_payout(payout, code)
        else:
            payout["_fail"] = code
        return payout

    def list_payouts(self, req: Request):
        return self._list(req, self.store.all("payout"), "/v1/payouts", {"status": "status"})

    def get_payout(self, req: Request, po_id: str):
        return self._get(req, "payout", po_id, "payout")

    def cancel_payout(self, req: Request, po_id: str):
        self._params(req, set())
        payout = self._get(req, "payout", po_id, "payout")
        if payout["status"] != "pending":
            raise invalid(f"Payout {po_id} cannot be canceled: it is {payout['status']}.", code="payout_not_cancelable")
        self._bt(
            payout["_account"], "payout_cancel", payout["amount"], payout["currency"], po_id, category="payout_reversal"
        )
        payout["status"] = "canceled"
        self._event("payout.canceled", payout, account=payout["_account"])
        return payout

    # ---- disputes --------------------------------------------------------------------------

    EVIDENCE_FIELDS = (
        "access_activity_log", "billing_address", "cancellation_policy", "customer_communication",
        "customer_email_address", "customer_name", "customer_purchase_ip", "product_description", "receipt",
        "refund_policy", "service_date", "shipping_address", "shipping_carrier", "shipping_date",
        "shipping_tracking_number", "uncategorized_text",
    )  # fmt: skip

    def _open_dispute(self, charge: dict, reason: str, amount: int) -> dict:
        now = self.clock.now()
        du_id = self.store.new_id("du")
        bt = self._bt(
            None, "adjustment", -amount, charge["currency"], du_id, fee=self.config.dispute_fee, category="dispute"
        )
        dispute = self.store.add(
            "dispute",
            {
                "id": du_id,
                "object": "dispute",
                "amount": amount,
                "balance_transactions": [render(bt)],
                "charge": charge["id"],
                "created": now,
                "currency": charge["currency"],
                "evidence": dict.fromkeys(self.EVIDENCE_FIELDS),
                "evidence_details": {
                    "due_by": now + 7 * DAY,
                    "has_evidence": False,
                    "past_due": False,
                    "submission_count": 0,
                },
                "is_charge_refundable": False,
                "livemode": False,
                "metadata": {},
                "payment_intent": charge["payment_intent"],
                "reason": reason,
                "status": "needs_response",
                "_account": None,
            },
        )
        charge["disputed"] = True
        self._event("charge.dispute.created", dispute)
        self._event("charge.dispute.funds_withdrawn", dispute)
        self.store.at(now + 7 * DAY, "_dispute_deadline", dispute)
        return dispute

    def _dispute_deadline(self, dispute: dict) -> None:
        if dispute["status"] in ("needs_response", "warning_needs_response"):
            dispute["evidence_details"]["past_due"] = True
            self.resolve_dispute(dispute["id"], won=False)

    def open_dispute(self, ch_id: str, reason: str = "fraudulent", amount: int | None = None) -> dict:
        """Test control: the cardholder disputes a captured charge."""
        charge = self.store.get(ch_id, "charge")
        if charge is None or not charge["captured"]:
            raise missing("charge", ch_id)
        self._current = None
        return self._open_dispute(charge, reason, amount or charge["amount_captured"])

    def resolve_dispute(self, du_id: str, won: bool) -> dict:
        """Test control: the issuer decides."""
        dispute = self.store.get(du_id, "dispute")
        if dispute is None:
            raise missing("dispute", du_id)
        if dispute["status"] not in OPEN_DISPUTE:
            raise invalid(f"Dispute {du_id} is already closed ({dispute['status']}).")
        self._current = None
        if won:
            bt = self._bt(
                None, "adjustment", dispute["amount"], dispute["currency"], du_id, category="dispute_reversal"
            )
            dispute["balance_transactions"].append(render(bt))
            dispute["status"] = "won"
            self._event("charge.dispute.funds_reinstated", dispute)
        else:
            dispute["status"] = "lost"
        self._event("charge.dispute.closed", dispute)
        return dispute

    def list_disputes(self, req: Request):
        filters = {"charge": "charge", "payment_intent": "payment_intent"}
        return self._list(req, self.store.all("dispute"), "/v1/disputes", filters)

    def get_dispute(self, req: Request, du_id: str):
        return self._get(req, "dispute", du_id, "dispute")

    def update_dispute(self, req: Request, du_id: str):
        p = self._params(req, {"evidence", "submit"})
        dispute = self._get(req, "dispute", du_id, "dispute")
        if dispute["status"] not in ("needs_response", "warning_needs_response"):
            raise invalid(
                f"This dispute is {dispute['status']} and its evidence can no longer be updated.",
                code="dispute_already_submitted" if dispute["status"] in OPEN_DISPUTE else "charge_dispute_closed",
            )
        previous = {"evidence": dict(dispute["evidence"]), "status": dispute["status"]}
        for name, value in (p.get("evidence") or {}).items():
            if name not in self.EVIDENCE_FIELDS:
                raise StripeError(
                    400,
                    f"Received unknown parameter: evidence[{name}]",
                    code="parameter_unknown",
                    param=f"evidence[{name}]",
                )
            dispute["evidence"][name] = value or None
        dispute["evidence_details"]["has_evidence"] = any(dispute["evidence"].values())
        dispute["metadata"] = self._metadata(p, dispute["metadata"])
        if self._bool(p, "submit", default=True):
            dispute["status"] = "under_review"
            dispute["evidence_details"]["submission_count"] += 1
        self._event("charge.dispute.updated", dispute, previous=previous)
        # The sandbox's magic evidence strings decide the outcome, so the same test works in both.
        text = dispute["evidence"].get("uncategorized_text")
        if dispute["status"] == "under_review" and text in ("winning_evidence", "losing_evidence"):
            self.store.at(self.clock.now(), "resolve_dispute", du_id, text == "winning_evidence")
        return dispute

    def close_dispute(self, req: Request, du_id: str):
        self._params(req, set())
        dispute = self._get(req, "dispute", du_id, "dispute")
        if dispute["status"] not in OPEN_DISPUTE:
            raise invalid(f"Dispute {du_id} is already closed.", code="charge_dispute_closed")
        dispute["status"] = "lost"
        self._event("charge.dispute.closed", dispute)
        return dispute

    # ---- balance and events ----------------------------------------------------------------

    def get_balance(self, req: Request):
        self._params(req, set())
        sums: dict[str, dict[str, int]] = {}
        for bt in self.store.all("balance_transaction"):
            if bt["_account"] == req.account:
                bucket = sums.setdefault(bt["currency"], {"available": 0, "pending": 0})
                bucket[bt["status"]] += bt["net"]
        currencies = sums or {"usd": {"available": 0, "pending": 0}}
        return {
            "object": "balance",
            "available": [
                {"amount": v["available"], "currency": c, "source_types": {"card": v["available"]}}
                for c, v in currencies.items()
            ],
            "pending": [
                {"amount": v["pending"], "currency": c, "source_types": {"card": v["pending"]}}
                for c, v in currencies.items()
            ],
            "instant_available": [
                {"amount": max(v["available"], 0), "currency": c, "source_types": {"card": max(v["available"], 0)}}
                for c, v in currencies.items()
            ],
            "livemode": False,
        }

    def list_balance_transactions(self, req: Request):
        filters = {"type": "type", "source": "source", "currency": "currency"}
        return self._list(req, self.store.all("balance_transaction"), "/v1/balance_transactions", filters)

    def get_balance_transaction(self, req: Request, txn_id: str):
        return self._get(req, "balance_transaction", txn_id, "balance transaction")

    def list_events(self, req: Request):
        events = self.store.all("event")
        if types := req.params.get("types"):
            events = [e for e in events if e["type"] in types]
        return self._list(req, events, "/v1/events", {"type": "type"})

    def get_event(self, req: Request, evt_id: str):
        return self._get(req, "event", evt_id, "event")

    # ---- customers and saved payment methods ----------------------------------------------

    def create_customer(self, req: Request):
        p = self._params(req, {"email", "name", "description", "metadata"})
        if req.account:
            raise invalid("J-Wallet keeps buyers' Customers on the platform.")
        customer = self.store.add(
            "customer",
            {
                "id": self.store.new_id("cus"),
                "object": "customer",
                "balance": 0,
                "created": self.clock.now(),
                "description": p.get("description"),
                "email": p.get("email"),
                "invoice_settings": {"default_payment_method": None},
                "livemode": False,
                "metadata": self._metadata(p),
                "name": p.get("name"),
                "_account": None,
            },
        )
        self._event("customer.created", customer)
        return customer

    def get_customer(self, req: Request, cus_id: str):
        return self._get(req, "customer", cus_id, "customer")

    def delete_customer(self, req: Request, cus_id: str):
        """Stripe keeps answering a GET with {deleted: true}; here the customer is just gone."""
        customer = self._get(req, "customer", cus_id, "customer")
        for saved in self.store.all("payment_method"):
            if saved["customer"] == cus_id:
                saved["customer"] = None
                saved["_detached"] = True
        self._event("customer.deleted", customer)
        customer["_hidden"] = True
        return {"id": cus_id, "object": "customer", "deleted": True}

    def _payment_method_object(self, pm_id: str, template: str, customer: str | None) -> dict:
        brand, last4, _ = CARD_BEHAVIOUR[template]
        expired = template == "pm_card_chargeDeclinedExpiredCard"
        return {
            "id": pm_id,
            "object": "payment_method",
            "billing_details": {"address": None, "email": None, "name": None, "phone": None},
            "card": {
                "brand": brand,
                "country": "US",
                "exp_month": 12,
                "exp_year": 2024 if expired else 2034,
                "funding": "debit" if template == "pm_card_visa_debit" else "credit",
                "last4": last4,
                "wallet": None,
            },
            "created": self.clock.now(),
            "customer": customer,
            "livemode": False,
            "metadata": {},
            "type": "card",
            "_template": template,
            "_account": None,
        }

    def get_payment_method(self, req: Request, pm_id: str):
        if saved := self.store.get(pm_id, "payment_method"):
            return saved
        if pm_id in CARD_BEHAVIOUR:
            return self._payment_method_object(pm_id, pm_id, None)
        if pm_id in BANK_BEHAVIOUR:
            return self._bank_payment_method(pm_id, pm_id, None)
        raise missing("payment_method", pm_id)

    def attach_payment_method(self, req: Request, pm_id: str):
        p = self._params(req, {"customer"})
        customer_id = self._required(p, "customer")
        customer = self._get(req, "customer", customer_id, "customer")
        saved = self.store.get(pm_id, "payment_method")
        if self._bank(pm_id) and (saved is None or not saved["customer"]):
            raise invalid("A bank account is attached by confirming a SetupIntent with it.", "payment_method")
        if saved is None:
            if pm_id not in CARD_BEHAVIOUR:
                raise missing("payment_method", pm_id)
            if pm_id == "pm_card_chargeDeclinedExpiredCard":
                raise StripeError(
                    402, "Your card has expired.", type="card_error", code="expired_card", param="exp_year"
                )
            # Like Stripe's test tokens: attaching pm_card_visa creates a new
            # PaymentMethod each time.
            saved = self.store.add(
                "payment_method", self._payment_method_object(self.store.new_id("pm"), pm_id, customer["id"])
            )
        elif saved["customer"] == customer["id"]:
            return saved
        elif saved["customer"] or saved.get("_detached"):
            raise invalid(
                "This PaymentMethod is already attached to a Customer or was detached from one.", "payment_method"
            )
        else:
            saved["customer"] = customer["id"]
        self._event("payment_method.attached", saved)
        return saved

    def detach_payment_method(self, req: Request, pm_id: str):
        self._params(req, set())
        saved = self.store.get(pm_id, "payment_method")
        if saved is None or not saved["customer"]:
            raise invalid("The payment method you provided is not attached to a customer so detachment is impossible.")
        previous = {"customer": saved["customer"]}
        saved["customer"] = None
        saved["_detached"] = True
        self._event("payment_method.detached", saved, previous=previous)
        return saved

    def list_payment_methods(self, req: Request):
        customer = req.params.get("customer")
        if not customer:
            raise invalid("Missing required param: customer.", "customer", "parameter_missing")
        items = [pm for pm in self.store.all("payment_method") if pm["customer"] == customer]
        return self._list(req, items, "/v1/payment_methods", {"type": "type"})

    # ---- reconciliation faults -------------------------------------------------------------

    def add_balance_transaction(self, spec: dict) -> dict:
        """Test control: a balance transaction J-Wallet never asked for (or a test top-up)."""
        type_ = spec.get("type", "topup")
        return self._bt(
            spec.get("account"),
            type_,
            int(spec["amount"]),
            spec.get("currency", "usd"),
            spec.get("source"),
            fee=int(spec.get("fee", 0)),
            category=spec.get("reporting_category", type_),
            description=spec.get("description"),
        )

    def tamper_balance_transaction(self, txn_id: str, spec: dict | None) -> dict:
        """Test control: change a transaction's amount or fee, or hide it (spec None)."""
        bt = self.store.get(txn_id, "balance_transaction")
        if bt is None:
            raise missing("balance transaction", txn_id)
        if spec is None:
            bt["_hidden"] = True
            return bt
        for name in ("amount", "fee"):
            if name in spec:
                bt[name] = int(spec[name])
        bt["net"] = bt["amount"] - bt["fee"]
        return bt
