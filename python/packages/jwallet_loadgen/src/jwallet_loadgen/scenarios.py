"""Load shapes. Each scenario sets up its own wallets, produces keyed requests,
and says what the ledger must look like given the requests that committed.

To add one (for example refunds once that PR lands): subclass Scenario,
implement setup, next_op and expected, then register it in SCENARIOS.
"""

import random
import uuid
from collections import defaultdict
from concurrent.futures import ThreadPoolExecutor
from dataclasses import dataclass, field

from . import proto
from .core import MERCHANTS, ORDERS, WALLET, Core
from .grpc_h2 import Reply


@dataclass(frozen=True, slots=True)
class Op:
    """One logical request: retried with the same bytes (and so the same key) until definite."""

    kind: str  # "transfer" or "payment"; counted per idempotency operation in verify
    method: str
    payload: bytes
    key: str
    meta: dict = field(default_factory=dict)


@dataclass(slots=True)
class Expected:
    """What the ledger must say after the run, derived only from committed requests."""

    wallet_balances: dict[str, int]
    # idempotency operation -> number of DONE records for this run's actor
    done_by_operation: dict[str, int]
    transfers: int = 0
    payments: int = 0
    merchant_net: dict[str, int] = field(default_factory=dict)  # merchant_id -> amount less fees


class Scenario:
    name = "base"
    description = ""
    operation_names = {"transfer": "wallet.transfer", "payment": "payments.wallet"}

    def __init__(self, actor: str, currency: str = "USD", wallets: int = 200, funding_minor: int = 20_000):
        self.actor = actor
        self.currency = currency
        self.wallet_count = wallets
        self.funding_minor = funding_minor
        self.wallets: list[str] = []
        self.orders = 0  # to make before the clock starts, where a scenario does that

    def key(self) -> str:
        return str(uuid.uuid4())

    def money(self, amount: int) -> proto.Money:
        return proto.Money(amount, self.currency)

    def required_methods(self) -> list[str]:
        return [WALLET + "Transfer"]

    def _open_and_fund(self, core: Core, count: int, funding_minor: int, threads: int) -> list[str]:
        def one(_: int) -> str:
            wallet_id = core.open_wallet(str(uuid.uuid4()), self.currency)
            if funding_minor:
                core.fund_for_test(self.actor, self.key(), wallet_id, self.money(funding_minor))
            return wallet_id

        with ThreadPoolExecutor(max_workers=threads, thread_name_prefix="setup") as ex:
            return list(ex.map(one, range(count)))

    def setup(self, core: Core, threads: int) -> None:
        self.wallets = self._open_and_fund(core, self.wallet_count, self.funding_minor, threads)

    def all_wallets(self) -> list[str]:
        return self.wallets

    def funded_wallets(self) -> int:
        return len(self.wallets)

    def next_op(self, core: Core, rng: random.Random) -> Op:
        raise NotImplementedError

    def expected(self, committed: list[tuple[Op, Reply]]) -> Expected:
        balances = {w: self.funding_minor for w in self.wallets}
        done: dict[str, int] = defaultdict(int)
        done["wallet.fund_for_test"] = self.funded_wallets() if self.funding_minor else 0
        exp = Expected(balances, done)
        for op, reply in committed:
            done[self.operation_names[op.kind]] += 1
            self.apply(exp, op, reply)
        return exp

    def apply(self, exp: Expected, op: Op, reply: Reply) -> None:
        if op.kind == "transfer":
            exp.transfers += 1
            exp.wallet_balances[op.meta["from"]] -= op.meta["amount"]
            exp.wallet_balances[op.meta["to"]] = exp.wallet_balances.get(op.meta["to"], 0) + op.meta["amount"]

    def transfer(self, source: str, dest: str, amount: int) -> Op:
        key = self.key()
        payload = proto.transfer(self.actor, key, source, dest, self.money(amount))
        return Op("transfer", WALLET + "Transfer", payload, key, {"from": source, "to": dest, "amount": amount})


class Spread(Scenario):
    name = "spread"
    description = "P2P transfers between random pairs of many wallets: little contention, the throughput ceiling."

    def next_op(self, core: Core, rng: random.Random) -> Op:
        source, dest = rng.sample(self.wallets, 2)
        # Sizes chosen so that some wallets run dry: insufficient funds is an
        # expected decline, and it must be counted apart from errors.
        return self.transfer(source, dest, rng.randint(1, 4_000))


class HotWallet(Scenario):
    name = "hot-wallet"
    description = "Every transfer pays one hot wallet: all writers queue on one balance row."

    def setup(self, core: Core, threads: int) -> None:
        super().setup(core, threads)
        self.hot = self._open_and_fund(core, 1, 0, 1)[0]

    def next_op(self, core: Core, rng: random.Random) -> Op:
        return self.transfer(rng.choice(self.wallets), self.hot, rng.randint(1, 400))

    def expected(self, committed: list[tuple[Op, Reply]]) -> Expected:
        exp = super().expected(committed)
        exp.wallet_balances.setdefault(self.hot, 0)
        return exp

    def all_wallets(self) -> list[str]:
        return [*self.wallets, self.hot]


class HotMerchant(Scenario):
    name = "hot-merchant"
    description = "Many buyers pay orders of one merchant from their wallets (needs OrdersService, PR 3)."
    fee_bps = 290

    def required_methods(self) -> list[str]:
        return [ORDERS + "PayWithWallet", MERCHANTS + "CreateMerchant"]

    def setup(self, core: Core, threads: int) -> None:
        super().setup(core, threads)
        self.merchant = core.create_merchant(self.actor, self.key(), f"loadgen-{self.actor[:8]}", self.fee_bps)

    def next_op(self, core: Core, rng: random.Random) -> Op:
        return self.payment(core, rng, self.merchant)

    def payment(self, core: Core, rng: random.Random, merchant: str) -> Op:
        order_id, merchant, amount = self.order(core, rng, merchant)
        key = self.key()
        wallet = rng.choice(self.wallets)
        payload = proto.pay_with_wallet(self.actor, key, order_id, wallet)
        meta = {"wallet": wallet, "order": order_id, "amount": amount, "merchant": merchant}
        return Op("payment", ORDERS + "PayWithWallet", payload, key, meta)

    def order(self, core: Core, rng: random.Random, merchant: str) -> tuple[str, str, int]:
        amount = rng.randint(100, 2_500)
        return core.create_order(self.actor, self.key(), merchant, self.money(amount)), merchant, amount

    def apply(self, exp: Expected, op: Op, reply: Reply) -> None:
        fee = proto.Money.parse(proto.decode(reply.body).get(3, b"")).amount_minor
        exp.payments += 1
        exp.wallet_balances[op.meta["wallet"]] -= op.meta["amount"]
        merchant = op.meta["merchant"]
        exp.merchant_net[merchant] = exp.merchant_net.get(merchant, 0) + op.meta["amount"] - fee


class ManyShops(HotMerchant):
    name = "many-shops"
    description = "Buyers pay orders at 200 shops from their wallets: an ordinary day, for as long as you like."
    shops = 200

    def setup(self, core: Core, threads: int) -> None:
        self.funding_minor = 100_000_000  # nobody runs dry, however long it goes on
        Scenario.setup(self, core, threads)
        names = [f"loadgen-{self.actor[:8]}-{n}" for n in range(self.shops)]
        with ThreadPoolExecutor(max_workers=threads, thread_name_prefix="setup") as ex:
            made = ex.map(lambda name: core.create_merchant(self.actor, self.key(), name, self.fee_bps), names)
            self.merchants = list(made)

    def next_op(self, core: Core, rng: random.Random) -> Op:
        return self.payment(core, rng, rng.choice(self.merchants))


class ReadyOrders(ManyShops):
    name = "ready-orders"
    description = "Many shops, with the orders made before the clock starts: how fast payments alone go."

    def setup(self, core: Core, threads: int) -> None:
        super().setup(core, threads)
        rng = random.Random(self.actor)

        def one(_: int) -> tuple[str, str, int]:
            merchant, amount = rng.choice(self.merchants), rng.randint(100, 2_500)
            return core.create_order(self.actor, self.key(), merchant, self.money(amount)), merchant, amount

        with ThreadPoolExecutor(max_workers=max(threads, 64), thread_name_prefix="setup") as ex:
            self.ready = list(ex.map(one, range(self.orders)))

    def order(self, core: Core, rng: random.Random, merchant: str) -> tuple[str, str, int]:
        # list.pop is atomic. Once they run out, orders are made on the way and the figure is too low.
        return self.ready.pop() if self.ready else super().order(core, rng, merchant)


SCENARIOS: dict[str, type[Scenario]] = {s.name: s for s in (Spread, HotWallet, HotMerchant, ManyShops, ReadyOrders)}
