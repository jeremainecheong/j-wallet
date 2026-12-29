"""The screens and API calls people wait for, driven through edge_api.

Core scenarios (scenarios.py) say what the ledger can commit. These say what a
buyer or a merchant feels: the same GraphQL queries the web app sends and the
same REST calls its dashboard makes, timed over HTTP, one connection per
thread. Load is closed-loop, so compare runs at the same thread count.

Journeys that move money are reconciled afterwards like core scenarios: a run
whose ledger does not add up is VOID and its latencies do not count.
"""

import http.client
import json
import os
import random
import select
import socket
import threading
import time
import uuid
from collections import Counter
from collections.abc import Callable
from concurrent.futures import ThreadPoolExecutor
from dataclasses import dataclass, field
from pathlib import Path
from typing import TYPE_CHECKING
from urllib.parse import urlsplit

import psycopg
import psycopg.sql

from . import metrics, proto, verify
from .core import ORDERS, WALLET, Core

if TYPE_CHECKING:
    from .shops import Shops
    from .stores import Store
    from .subscriptions import Members

ACTIVITY = """entries { id kind amount { amountMinor currency } createdAt orderId orderReference merchantName
  counterpartyId counterpartyEmail cardBrand cardLast4 pending } nextCursor"""
# Kept in step with web/graphql/wallet.ts and checkout.ts.
WALLET_QUERY = f"""query Wallet($currency: String) {{ viewer {{ id email wallet(currency: $currency) {{
  id currency available {{ amountMinor currency }} activity(first: 5) {{ {ACTIVITY} }} }} }} }}"""
CHECKOUT_QUERY = """query Checkout($orderId: ID!) { viewer { id } checkout(orderId: $orderId) {
  order { id merchantReference merchantName status intent amount { amountMinor currency } }
  fundingOptions { kind walletId enabled disabledReason available { amountMinor currency }
    walletAmount { amountMinor currency } cardAmount { amountMinor currency } } } }"""
APPROVE = """mutation Approve($input: ApproveOrderInput!) { approveOrder(input: $input) {
  order { id status } payment { id } errors { code message } } }"""
SEND = """mutation SendMoney($input: SendMoneyInput!) { sendMoney(input: $input) {
  transferId wallet { id available { amountMinor currency } } errors { code message } } }"""
SIGN_IN = "mutation { demoSignIn(input: {}) { token viewer { id } } }"


def _hung_up(sock: socket.socket) -> bool:
    waiting = select.poll()  # not select(), which cannot watch more than 1,024 files
    waiting.register(sock, select.POLLIN)
    return bool(waiting.poll(0))


class Edge:
    """edge_api over plain HTTP, one keep-alive connection per thread."""

    def __init__(self, base_url: str, timeout: float = 15.0):
        parts = urlsplit(base_url)
        self.host, self.port, self.timeout = parts.hostname or "localhost", parts.port or 80, timeout
        self._local = threading.local()

    def request(self, method: str, path: str, headers: dict[str, str], body: object = None) -> tuple[int, dict]:
        """Returns (HTTP status, decoded body); status 0 when the connection failed."""
        conn = getattr(self._local, "conn", None)
        if conn is not None and conn.sock is not None and _hung_up(conn.sock):
            # The server hung up while the connection was idle. Every HTTP library reconnects here; the request
            # was never sent, so it is not a failed one.
            conn.close()
        if conn is None:
            conn = self._local.conn = http.client.HTTPConnection(self.host, self.port, timeout=self.timeout)
        data = None if body is None else json.dumps(body)
        try:
            conn.request(method, path, data, {"Content-Type": "application/json", **headers})
            response = conn.getresponse()
            return response.status, json.loads(response.read() or b"{}")
        except OSError, http.client.HTTPException, ValueError:
            conn.close()
            self._local.conn = None
            return 0, {}

    def graphql(self, query: str, variables: dict | None = None, token: str = "") -> tuple[int, dict]:
        headers = {"Authorization": f"Bearer {token}"} if token else {}
        status, body = self.request("POST", "/graphql", headers, {"query": query, "variables": variables or {}})
        # GraphQL reports a failed operation inside a 200.
        return (0 if status == 200 and body.get("errors") else status), body.get("data") or {}

    def rest(self, method: str, path: str, key: str, body: object = None) -> tuple[int, dict]:
        return self.request(
            method, path, {"Authorization": f"Bearer {key}", "Idempotency-Key": str(uuid.uuid4())}, body
        )


SELLERS = 4
# The file `jwallet-loadgen history` wrote. If set, journeys run on the shops and customers in it, which have
# years of business behind them, instead of new ones.
BOOKS = "LOADGEN_BOOKS"


@dataclass(slots=True)
class Buyer:
    id: str
    token: str
    wallet: str


@dataclass(slots=True)
class Merchant:
    id: str
    key: str


@dataclass(slots=True)
class World:
    """Buyers with funded wallets and some history, merchants with a page of orders."""

    actor: str
    buyers: list[Buyer]
    merchants: list[Merchant]
    open_orders: list[str] = field(default_factory=list)
    sellers: list[Merchant] = field(default_factory=list)  # their latest 100 orders are paid, a quarter refunded
    journeys: dict[str, Journey] = field(default_factory=lambda: JOURNEYS)
    shops: Shops | None = None  # built by the first journey that needs it (shops.py)
    members: Members | None = None  # likewise (subscriptions.py)
    stores: list[Store] | None = None  # likewise (stores.py)
    lock: threading.Lock = field(default_factory=threading.Lock)
    regular: bool = False  # whether one buyer has a long history (looking_back.py)
    books: dict = field(default_factory=dict)  # what history.py wrote, if this runs on it

    @classmethod
    def build(cls, core: Core, edge: Edge, buyers: int, merchants: int, orders_each: int, threads: int) -> World:
        if path := os.environ.get(BOOKS):
            return cls.from_books(core, json.loads(Path(path).read_text()), orders_each, threads)
        actor = f"loadgen-{uuid.uuid4()}"

        def buyer(_: int) -> Buyer:
            status, data = edge.graphql(SIGN_IN)
            if status != 200:
                raise RuntimeError(f"demoSignIn failed ({status}): is edge_api up with JWALLET_ALLOW_DEMO_SIGNIN=1?")
            token, owner = data["demoSignIn"]["token"], data["demoSignIn"]["viewer"]["id"]
            wallet = core.open_wallet(owner, "USD")
            core.fund_for_test(actor, str(uuid.uuid4()), wallet, proto.Money(1_000_000, "USD"))
            return Buyer(owner, token, wallet)

        def merchant(i: int) -> Merchant:
            merchant_id = core.create_merchant(actor, str(uuid.uuid4()), f"loadgen shop {i}", 290)
            return Merchant(merchant_id, core.create_api_key(merchant_id))

        with ThreadPoolExecutor(max_workers=threads) as ex:
            world = cls(actor, list(ex.map(buyer, range(buyers))), list(ex.map(merchant, range(merchants))))
            shops = [m for m in world.merchants for _ in range(orders_each)]
            world.open_orders = list(ex.map(lambda m: world.order(core, m), shops))
            # A few transfers each way, so the wallet page has something to list.
            ring = [(b.wallet, world.buyers[(i + 1) % buyers].wallet) for i, b in enumerate(world.buyers)] * 4
            list(ex.map(lambda pair: world.transfer(core, *pair), ring))
            # Shops of their own: other journeys would push unpaid orders to the top of the page.
            world.sellers = list(ex.map(merchant, range(SELLERS)))
            sales = [(m, i) for m in world.sellers for i in range(100)]
            list(ex.map(lambda sale: world._sell(core, *sale), sales))
        return world

    @classmethod
    def from_books(cls, core: Core, books: dict, orders_each: int, threads: int) -> World:
        """The shops and customers that `jwallet-loadgen history` gave years of business."""
        shops = [Merchant(shop["id"], shop["key"]) for shop in books["shops"]]
        buyers = [Buyer(buyer["id"], buyer["token"], buyer["wallet"]) for buyer in books["buyers"]]
        world = cls(f"loadgen-{uuid.uuid4()}", buyers, shops, sellers=shops[:SELLERS], books=books)
        with ThreadPoolExecutor(max_workers=threads) as ex:
            due = [shop for shop in shops for _ in range(orders_each)]
            world.open_orders = list(ex.map(lambda shop: world.order(core, shop), due))
        return world

    def _sell(self, core: Core, merchant: Merchant, i: int) -> None:
        order, buyer = self.order(core, merchant), self.buyers[i % len(self.buyers)]
        core._ok(ORDERS + "PayWithWallet", proto.pay_with_wallet(self.actor, str(uuid.uuid4()), order, buyer.wallet))
        if i % 4 == 0:
            core.refund_order(self.actor, str(uuid.uuid4()), order)

    def order(self, core: Core, merchant: Merchant, amount: int = 100) -> str:
        return core.create_order(self.actor, str(uuid.uuid4()), merchant.id, proto.Money(amount, "USD"), "loadgen")

    def transfer(self, core: Core, source: str, dest: str) -> None:
        payload = proto.transfer(self.actor, str(uuid.uuid4()), source, dest, proto.Money(100, "USD"))
        core._ok(WALLET + "Transfer", payload)


# A step prepares whatever the call needs (untimed) and returns the timed call,
# which answers (ok, id of the payment or transfer it made, if any), or None
# when there is nothing left to do.
Call = Callable[[], tuple[bool, str]]
Step = Callable[[World, Core, Edge, random.Random], Call | None]


def _wallet_page(world: World, core: Core, edge: Edge, rng: random.Random) -> Call:
    buyer = rng.choice(world.buyers)
    return lambda: (edge.graphql(WALLET_QUERY, {"currency": "USD"}, buyer.token)[0] == 200, "")


def _checkout_page(world: World, core: Core, edge: Edge, rng: random.Random) -> Call:
    buyer, order = rng.choice(world.buyers), rng.choice(world.open_orders)

    def call() -> tuple[bool, str]:
        status, data = edge.graphql(CHECKOUT_QUERY, {"orderId": order}, buyer.token)
        return status == 200 and data.get("checkout") is not None, ""

    return call


def _pay(world: World, core: Core, edge: Edge, rng: random.Random) -> Call:
    buyer = rng.choice(world.buyers)
    order = world.order(core, rng.choice(world.merchants))
    variables = {"input": {"orderId": order, "fundingKind": "WALLET", "idempotencyKey": str(uuid.uuid4())}}

    def call() -> tuple[bool, str]:
        status, data = edge.graphql(APPROVE, variables, buyer.token)
        payment = (data.get("approveOrder") or {}).get("payment")
        return status == 200 and payment is not None, payment["id"] if payment else ""

    return call


def _send_money(world: World, core: Core, edge: Edge, rng: random.Random) -> Call:
    source, dest = rng.sample(world.buyers, 2)
    key = str(uuid.uuid4())
    variables = {"input": {"amountMinor": "1", "currency": "USD", "idempotencyKey": key, "toBuyerId": dest.id}}

    def call() -> tuple[bool, str]:
        status, data = edge.graphql(SEND, variables, source.token)
        transfer = (data.get("sendMoney") or {}).get("transferId") or ""
        return status == 200 and bool(transfer), transfer

    return call


def _get(path: str) -> Step:
    def step(world: World, core: Core, edge: Edge, rng: random.Random) -> Call:
        key = rng.choice(world.merchants).key
        return lambda: (edge.rest("GET", path, key)[0] == 200, "")

    return step


def _orders_page(world: World, core: Core, edge: Edge, rng: random.Random) -> Call:
    key = rng.choice(world.sellers).key
    return lambda: (edge.rest("GET", "/v1/orders?limit=100", key)[0] == 200, "")


def _create_order(world: World, core: Core, edge: Edge, rng: random.Random) -> Call:
    key = rng.choice(world.merchants).key
    return lambda: (edge.rest("POST", "/v1/orders", key, {"amount": 1200, "currency": "usd"})[0] in (200, 201), "")


@dataclass(frozen=True, slots=True)
class Journey:
    description: str
    step: Step
    table: str = ""  # where each success leaves exactly one row


JOURNEYS: dict[str, Journey] = {
    "wallet-page": Journey("the wallet home screen", _wallet_page),
    "checkout-page": Journey("opening a checkout link while signed in", _checkout_page),
    "pay": Journey("paying an order from the wallet, many merchants", _pay, "payments.payments"),
    "send-money": Journey("sending money to another buyer", _send_money, "wallet.transfers"),
    "create-order": Journey("POST /v1/orders", _create_order),
    "orders-page": Journey("the dashboard's orders page, 100 sales", _orders_page),
    "balance": Journey("GET /v1/balance", _get("/v1/balance?currency=usd")),
    "payouts-page": Journey("the dashboard's payouts page", _get("/v1/payouts?limit=100")),
}


def run(
    core: Core, edge: Edge, world: World, name: str, db_url: str, threads: int, duration_s: float, seed: int = 1
) -> dict:
    """Runs one journey and returns a row for the report."""
    journey = world.journeys[name]
    journey.step(world, core, edge, random.Random(seed))  # builds what it needs, before the clock starts
    latencies: list[list[float]] = [[] for _ in range(threads)]
    effects: list[list[str]] = [[] for _ in range(threads)]
    failures: Counter = Counter()
    lock = threading.Lock()
    until = time.perf_counter() + duration_s

    def worker(i: int) -> None:
        rng = random.Random(seed * 10_007 + i)
        while time.perf_counter() < until:
            if (call := journey.step(world, core, edge, rng)) is None:
                break
            start = time.perf_counter()
            ok, effect = call()
            elapsed = time.perf_counter() - start
            if ok:
                latencies[i].append(elapsed)
                if effect:
                    effects[i].append(effect)
            else:
                with lock:
                    failures["failed"] += 1
        core.close_thread_channel()

    began = time.perf_counter()
    workers = [threading.Thread(target=worker, args=(i,)) for i in range(threads)]
    for w in workers:
        w.start()
    for w in workers:
        w.join()
    wall = time.perf_counter() - began
    merged = sorted(x for one in latencies for x in one)
    problems = _money_problems(db_url, journey.table, [e for one in effects for e in one]) if journey.table else []
    return {
        "journey": name,
        "description": journey.description,
        "status": "VOID" if problems else "VALID",
        "problems": problems[:20],
        "requests": len(merged),
        "failed": failures["failed"],
        "per_s": round(len(merged) / wall, 1),
        "latency_ms": latency_ms(merged),
    }


def latency_ms(sorted_seconds: list[float]) -> dict[str, float]:
    return {f"p{p}": round(metrics.percentile(sorted_seconds, p) * 1000, 1) for p in (50, 95, 99)}


def _money_problems(db_url: str, table: str, ids: list[str]) -> list[str]:
    """The ledger adds up, and every success left its own row."""
    with verify.connect(db_url) as conn:
        # Adding up years of books takes longer than a journey: `jwallet-loadgen books` does it once.
        problems = [] if os.environ.get(BOOKS) else verify.ledger_problems(conn)
        query = psycopg.sql.SQL("SELECT count(*) FROM {} WHERE id = ANY(%s::UUID[])").format(
            psycopg.sql.Identifier(*table.split("."))
        )
        (rows,) = conn.execute(query, (ids,)).fetchone()
    if rows != len(ids):
        problems.append(f"{len(ids)} successful answers but {rows} rows in {table}")
    return problems
