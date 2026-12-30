"""Typed calls to core, and how loadgen reads each outcome.

Every mutating call carries an idempotency key, so any outcome the client is
unsure of can be retried with the same key: core either replays the first
answer or does the work for the first time. Never both.
"""

import enum
import itertools
import random
import threading
import time
from dataclasses import dataclass, field

from . import grpc_h2, proto
from .grpc_h2 import Reply

WALLET = "/jwallet.core.v1.WalletService/"
SAVINGS = "/jwallet.core.v1.SavingsService/"
ORDERS = "/jwallet.core.v1.OrdersService/"
MERCHANTS = "/jwallet.core.v1.MerchantsService/"
CARDS = "/jwallet.core.v1.CardPaymentsService/"
REFUNDS = "/jwallet.core.v1.RefundsService/"
ONBOARDING = "/jwallet.core.v1.OnboardingService/"
IDENTITY = "/jwallet.core.v1.IdentityService/"
FUNDS = "/jwallet.core.v1.FundsService/"


class Outcome(enum.StrEnum):
    COMMITTED = "committed"  # the effect happened, once
    DECLINED = "declined"  # an expected business answer (insufficient funds); nothing happened
    UNKNOWN = "unknown"  # transport or contention failure; retry with the same key to find out
    FAILED = "failed"  # a technical error that retrying will not fix; nothing happened


RETRYABLE = {grpc_h2.ABORTED, grpc_h2.UNAVAILABLE, grpc_h2.DEADLINE_EXCEEDED, grpc_h2.RESOURCE_EXHAUSTED}


def classify(reply: Reply) -> Outcome:
    if reply.ok:
        return Outcome.COMMITTED
    if reply.code == grpc_h2.FAILED_PRECONDITION:
        return Outcome.DECLINED
    if reply.code in RETRYABLE:
        return Outcome.UNKNOWN
    return Outcome.FAILED


class CoreError(RuntimeError):
    def __init__(self, method: str, reply: Reply):
        super().__init__(f"{method}: {reply.code_name}: {reply.message}")
        self.reply = reply


@dataclass(slots=True)
class Attempted:
    """The final answer to one logical request, after retries with its key."""

    outcome: Outcome
    reply: Reply
    attempts: int
    latency_s: float  # first send to final answer, retries and backoff included
    codes: list[int] = field(default_factory=list)  # every attempt's status, for the error breakdown


class Core:
    """Thread-safe facade: each thread gets its own Channel (connection)."""

    def __init__(self, target: str, timeout: float = 5.0, token: str | None = None):
        self.target = target
        self._targets = itertools.cycle(target.split(","))  # several copies of core: connections take turns
        self._turn = threading.Lock()
        self.token = token  # which service to call as; loadgen itself when None
        self.timeout = timeout
        self._local = threading.local()

    def channel(self) -> grpc_h2.Channel:
        ch = getattr(self._local, "channel", None)
        if ch is None:
            with self._turn:
                target = next(self._targets)
            ch = self._local.channel = grpc_h2.Channel(target, token=self.token)
        return ch

    def close_thread_channel(self) -> None:
        ch = getattr(self._local, "channel", None)
        if ch is not None:
            ch.close()
            self._local.channel = None

    def call(self, method: str, payload: bytes, timeout: float | None = None) -> Reply:
        return self.channel().unary(method, payload, timeout or self.timeout)

    def submit(
        self,
        method: str,
        payload: bytes,
        max_attempts: int = 8,
        backoff_s: float = 0.01,
        max_backoff_s: float = 1.0,
        give_up_after_s: float | None = None,
    ) -> Attempted:
        """Sends a keyed request and retries the same bytes (same key) while the outcome is unknown."""
        start = time.perf_counter()
        codes: list[int] = []
        attempt = 0
        while True:
            attempt += 1
            reply = self.call(method, payload)
            codes.append(reply.code)
            outcome = classify(reply)
            elapsed = time.perf_counter() - start
            out_of_time = give_up_after_s is not None and elapsed >= give_up_after_s
            if outcome is not Outcome.UNKNOWN or (attempt >= max_attempts and give_up_after_s is None) or out_of_time:
                return Attempted(outcome, reply, attempt, time.perf_counter() - start, codes)
            # Full jitter, so retries from many threads do not arrive together.
            time.sleep(random.uniform(0, min(max_backoff_s, backoff_s * 2 ** (attempt - 1))))

    def _ok(self, method: str, payload: bytes) -> dict[int, object]:
        # Setup calls keep retrying for a while: under load core sheds work
        # with RESOURCE_EXHAUSTED, and after a database restart answers
        # UNAVAILABLE until its pool reconnects.
        attempted = self.submit(method, payload, give_up_after_s=60)
        if attempted.outcome is not Outcome.COMMITTED:
            raise CoreError(method, attempted.reply)
        return proto.decode(attempted.reply.body)

    # -- setup helpers (not measured) ----------------------------------------

    def open_wallet(self, owner_id: str, currency: str, verify: bool = True) -> str:
        """Opens the owner's wallet. Buyers must verify their identity before
        they may send money or hold much, so by default the owner is verified
        first with core's sandbox-only shortcut (JWALLET_ALLOW_TEST_VERIFICATION=1)."""
        if verify:
            key = f"loadgen-verify-{owner_id}"
            self._ok(IDENTITY + "VerifyBuyerForTest", proto.verify_buyer_for_test("loadgen", key, owner_id))
        return proto.text(self._ok(WALLET + "OpenWallet", proto.open_wallet(owner_id, currency)), 1)

    def fund_for_test(self, actor: str, key: str, wallet_id: str, amount: proto.Money) -> str:
        return proto.text(self._ok(WALLET + "FundForTest", proto.fund_for_test(actor, key, wallet_id, amount)), 1)

    def balance(self, wallet_id: str) -> proto.Money:
        fields = self._ok(WALLET + "GetBalance", proto.get_balance(wallet_id))
        return proto.Money.parse(fields.get(1, b""))

    def create_merchant(self, actor: str, key: str, name: str, fee_bps: int, verify: bool = True) -> str:
        """Creates a merchant. Merchants must finish Stripe onboarding before
        they take payments, so by default it is verified with core's
        sandbox-only shortcut (JWALLET_ALLOW_TEST_ONBOARDING=1)."""
        created = self._ok(MERCHANTS + "CreateMerchant", proto.create_merchant(actor, key, name, fee_bps))
        merchant_id = proto.text(created, 1)
        if verify:
            self._ok(ONBOARDING + "VerifyForTest", proto.verify_merchant_for_test(actor, key, merchant_id))
        return merchant_id

    def create_api_key(self, merchant_id: str) -> str:
        return proto.text(self._ok(MERCHANTS + "CreateApiKey", proto.encode({1: merchant_id})), 2)

    def create_order(self, actor: str, key: str, merchant_id: str, amount: proto.Money, reference: str = "") -> str:
        fields = self._ok(ORDERS + "CreateOrder", proto.create_order(actor, key, merchant_id, amount, reference))
        return proto.text(proto.decode(fields.get(1, b"")), 1)

    def create_order_with_intent(self, actor: str, key: str, merchant_id: str, amount: proto.Money, intent: int) -> str:
        payload = proto.encode({1: proto.idempotency(actor, key), 2: merchant_id, 3: intent, 4: amount.wire()})
        fields = self._ok(ORDERS + "CreateOrder", payload)
        return proto.text(proto.decode(fields.get(1, b"")), 1)

    def start_card_payment(self, actor: str, key: str, order_id: str, payment_method: str) -> dict[str, object]:
        fields = self._ok(CARDS + "StartCardPayment", proto.start_card_payment(actor, key, order_id, payment_method))
        return proto.card_attempt(fields.get(1, b""))

    def card_payment(self, attempt_id: str) -> dict[str, object]:
        fields = self._ok(CARDS + "GetCardPayment", proto.get_card_payment(attempt_id))
        return proto.card_attempt(fields.get(1, b""))

    def refund_order(self, actor: str, key: str, order_id: str) -> str:
        """Refunds an order in full; returns the refund's id."""
        fields = self._ok(REFUNDS + "CreateRefund", proto.refund_order(actor, key, order_id))
        return proto.text(proto.decode(fields.get(1, b"")), 1)

    def implements(self, method: str) -> bool:
        """False when core answers UNIMPLEMENTED (the service has not landed yet)."""
        return self.call(method, b"").code != grpc_h2.UNIMPLEMENTED
