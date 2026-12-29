"""What shop owners, cashiers and regulars wait for: payouts, the till, rewards.

These need more than an API key: a signed-in team, money that has settled, and
a shop that gives rewards. World.build leaves all of that out, and the first
journey here that runs builds it once (`Shops.build`).
"""

import os
import random
import time
import uuid
from collections import deque
from concurrent.futures import ThreadPoolExecutor
from dataclasses import dataclass, field
from datetime import UTC, datetime, timedelta
from urllib.parse import urlencode

from . import proto
from .core import FUNDS, ONBOARDING, ORDERS, Core
from .edge import APPROVE, SELLERS, Call, Edge, Journey, Merchant, World
from .grpc_h2 import UNAVAILABLE

PAYOUTS = "/jwallet.core.v1.PayoutsService/"
ORGS_PER_OWNER = 10  # core lets one person own this many businesses
PAYOUT_SALES = 1000  # sales behind the payout whose page is timed
BUSY_DAY = 600  # sales the reports shop made today
INSTANT = 2  # PayoutMethod
TILL_PRICE = 450

# Kept in step with web/graphql/rewards.ts, tillSales.ts and checkout.ts.
SHOP_REWARD = """merchantId merchantName stamps visits expiresAt credit { amountMinor currency }
  program { kind every percentBps expiryMonths rewardAmount { amountMinor currency }
  minPurchase { amountMinor currency } }"""
REWARDS_QUERY = f"query Rewards {{ viewer {{ id rewards {{ {SHOP_REWARD} }} }} }}"
TILL_SALE_QUERY = """query TillSale($code: String!) { tillSale(code: $code) {
  code merchantName status tips confirmation orderId expiresAt paidAt paidWith
  lines { name quantity price { amountMinor currency } } subtotal { amountMinor currency }
  tip { amountMinor currency } total { amountMinor currency } } }"""
OPEN_TILL_ORDER = """mutation OpenTillOrder($input: OpenTillOrderInput!) { openTillOrder(input: $input) {
  order { id status } errors { code message } } }"""


@dataclass(slots=True)
class Shop:
    """One business and the session of its owner."""

    id: str
    organisation: str
    token: str
    staff: str = ""  # what the person at the till got for their PIN

    def headers(self, key: str = "") -> dict[str, str]:
        named = {"Authorization": f"Bearer {self.token}", "JWallet-Merchant": self.id}
        if self.staff:
            named["JWallet-Staff"] = self.staff
        return named | ({"Idempotency-Key": key} if key else {})


@dataclass(slots=True)
class Shops:
    counters: list[Shop]  # with cash back for regulars, and somebody clocked in at a till
    busy: Shop  # has sold BUSY_DAY times today
    payout: tuple[Merchant, str] = field(default_factory=lambda: (Merchant("", ""), ""))
    ready: deque[tuple[Shop, int]] = field(default_factory=deque)  # may pay out instantly, once each

    @classmethod
    def build(cls, core: Core, edge: Edge, world: World, payout_shops: int = 120) -> Shops:
        with ThreadPoolExecutor(max_workers=16) as ex:
            old = [Shop(s["id"], s["organisation"], s["token"]) for s in world.books.get("shops", [])[:SELLERS]]
            old = old[:1] + old  # with books, the busiest shop has a till as well
            owners = -(-(1 + SELLERS + payout_shops - len(old)) // ORGS_PER_OWNER)
            new = [shop for few in ex.map(lambda _: open_shops(core, edge, world.actor), range(owners)) for shop in few]
            shops = old + new
            busy, counters, paying = shops[0], shops[1 : SELLERS + 1], shops[SELLERS + 1 :]
            for shop in counters:
                terms = {"kind": "cashback", "currency": "usd", "percent_bps": 500, "expiry_months": 6}
                _good(edge.request("PUT", f"/app/organisations/{shop.organisation}/rewards", shop.headers(), terms))
            list(ex.map(lambda shop: _staff_up(edge, shop), counters))

            big = world.merchants[0]
            settled = [big.id] * PAYOUT_SALES + [busy.id] * BUSY_DAY + [shop.id for shop in paying]
            list(ex.map(lambda sale: _sell(core, world, *sale), enumerate(settled)))
            _settle(core)
            payout = _pay_out(core, world, big.id)
            # An instant payout needs an ordinary one that has landed, and then something new to pay out.
            list(ex.map(lambda shop: _land(core, _pay_out(core, world, shop.id)), paying))
            list(ex.map(lambda sale: _sell(core, world, *sale), enumerate(shop.id for shop in paying)))
            _settle(core)
            options = ex.map(lambda s: _good(edge.request("GET", "/app/payouts/options", s.headers())), paying)
            ready = deque((shop, found["payable"]) for shop, found in zip(paying, options, strict=True))
        return cls(counters, busy, (big, payout), ready)


def _good(answer: tuple[int, dict]) -> dict:
    status, body = answer
    if status not in (200, 201):
        raise RuntimeError(f"setting up shops: edge_api answered {status}: {body}")
    return body


def _sign_in(edge: Edge) -> str:
    started = _good(edge.request("POST", "/app/sign_in", {}, {"email": f"{uuid.uuid4()}@loadgen.example"}))
    code = {"sign_in_id": started["sign_in_id"], "code": started["dev_code"]}
    return _good(edge.request("POST", "/app/sign_in/verify", {}, code))["token"]


def open_shops(core: Core, edge: Edge, actor: str) -> list[Shop]:
    """One new owner's businesses, one after another: they contend for the owner's row."""
    token, shops = _sign_in(edge), []
    for _ in range(ORGS_PER_OWNER):
        headers = {"Authorization": f"Bearer {token}", "Idempotency-Key": str(uuid.uuid4())}
        made = _good(edge.request("POST", "/app/organisations", headers, {"name": "loadgen counter"}))
        shop = made["test_merchant"]
        core._ok(ONBOARDING + "VerifyForTest", proto.verify_merchant_for_test(actor, str(uuid.uuid4()), shop))
        shops.append(Shop(shop, made["id"], token))
    return shops


def _staff_up(edge: Edge, shop: Shop) -> None:
    """A location, which comes with a till, and somebody at work there, so the till is timed as a busy shop uses it."""
    home, headers = f"/app/organisations/{shop.organisation}", shop.headers()
    # The busy shop of the books has them from an earlier run. With a second one, staff would have to choose a till.
    places = _good(edge.request("GET", f"{home}/locations", shop.headers()))["data"]
    place = (places or [_good(edge.request("POST", f"{home}/locations", headers, {"name": "High Street"}))])[0]["id"]
    sam = {"name": f"Sam {uuid.uuid4().hex[:6]}", "pin": f"{random.randrange(10_000):04}", "locations": [place]}
    person = _good(edge.request("POST", f"{home}/staff", headers, sam))
    _good(edge.request("PATCH", f"{home}/staff_settings", headers, {"clock": True, "share_tips": True}))
    shop.staff = _good(edge.request("POST", "/till/person", headers, {"id": person["id"], "pin": sam["pin"]}))["token"]
    _good(edge.request("POST", "/till/clock", shop.headers(), {"working": True}))


def _sell(core: Core, world: World, i: int, merchant_id: str) -> None:
    order = world.order(core, Merchant(merchant_id, ""), 1200)
    wallet = world.buyers[i % len(world.buyers)].wallet
    core._ok(ORDERS + "PayWithWallet", proto.pay_with_wallet(world.actor, str(uuid.uuid4()), order, wallet))


def _settle(core: Core) -> None:
    """Turns everything sold so far into money that can be paid out, some shops at a time, as the schedule does."""
    after, lost, more = "", 0, True
    while more:
        reply = core.call(FUNDS + "RunReleases", proto.encode({1: "USD", 2: 0, 3: after, 4: 20}), timeout=60.0)
        if reply.code == UNAVAILABLE and (lost := lost + 1) < 5:
            continue  # core closes a connection after a minute, maybe in the middle of this
        if not reply.ok:
            raise RuntimeError(f"RunReleases: {reply.code_name}: {reply.message}")
        done = proto.decode(reply.body)
        more, after = 5 in done, proto.text(done, 6)


def _pay_out(core: Core, world: World, merchant_id: str) -> str:
    request = {1: proto.idempotency(world.actor, str(uuid.uuid4())), 2: merchant_id, 3: "USD", 4: 1}
    reply = core._ok(PAYOUTS + "CreatePayout", proto.encode(request))
    if 1 not in reply:
        raise RuntimeError(f"no payout for {merchant_id}: {proto.text(reply, 2)}")
    return proto.text(proto.decode(reply[1]), 1)


def _land(core: Core, payout: str) -> None:
    """What the payout workflow records on the way to the bank, so as the workflow's service."""
    token = os.environ.get("CORE_TOKEN_ORCHESTRATOR", "local-only-orchestrator-caller-token").split(",")[0]
    workflow = Core(core.target, timeout=core.timeout, token=token)
    sent = f"po_loadgen_{payout}"
    workflow._ok(PAYOUTS + "RecordPayoutTransfer", proto.encode({1: payout, 2: f"tr_loadgen_{payout}"}))
    workflow._ok(PAYOUTS + "RecordPayoutSent", proto.encode({1: payout, 2: sent, 3: int(time.time())}))
    workflow._ok(PAYOUTS + "MarkPayoutPaid", proto.encode({1: payout, 2: sent}))
    workflow.close_thread_channel()


def _shops(world: World, core: Core, edge: Edge) -> Shops:
    with world.lock:
        if world.shops is None:
            world.shops = Shops.build(core, edge, world)
    return world.shops


def counters(world: World, core: Core, edge: Edge) -> list[Shop]:
    return _shops(world, core, edge).counters


# -- the journeys ----------------------------------------------------------------


def _payout_page(world: World, core: Core, edge: Edge, rng: random.Random) -> Call:
    shop, payout = _shops(world, core, edge).payout
    path = f"/v1/payouts/{payout}"

    def call() -> tuple[bool, str]:
        page = edge.rest("GET", path, shop.key)[0] == 200
        return page and edge.rest("GET", f"{path}/transactions?limit=100", shop.key)[0] == 200, ""

    return call


def _instant_payout(world: World, core: Core, edge: Edge, rng: random.Random) -> Call | None:
    try:
        shop, payable = _shops(world, core, edge).ready.popleft()
    except IndexError:
        return None  # each shop may do this once
    fee = max((payable * 150 + 5_000) // 10_000, 50)
    wanted = {"amount": payable, "fee": fee, "method": "instant", "currency": "usd"}

    def call() -> tuple[bool, str]:
        status, body = edge.request("POST", "/app/payouts", shop.headers(str(uuid.uuid4())), wanted)
        return status == 201 and body.get("method") == "instant", body.get("id", "")

    return call


def _ring_up(edge: Edge, shop: Shop) -> tuple[int, dict]:
    sale = {"lines": [{"name": "Coffee", "price": TILL_PRICE, "quantity": 1}], "amount": TILL_PRICE}
    return edge.request("POST", "/till/sales", shop.headers(str(uuid.uuid4())), sale)


def _till_sale(world: World, core: Core, edge: Edge, rng: random.Random) -> Call:
    shop = rng.choice(_shops(world, core, edge).counters)
    return lambda: (_ring_up(edge, shop)[0] in (200, 201), "")


def _till_watch(world: World, core: Core, edge: Edge, rng: random.Random) -> Call:
    shop = rng.choice(_shops(world, core, edge).counters)
    sale = _good(_ring_up(edge, shop))["id"]
    return lambda: (edge.request("GET", f"/till/sales/{sale}", shop.headers())[0] == 200, "")


def _till_open(world: World, core: Core, edge: Edge, rng: random.Random) -> Call:
    shop, buyer = rng.choice(_shops(world, core, edge).counters), rng.choice(world.buyers)
    code = _good(_ring_up(edge, shop))["url"].rsplit("/", 1)[-1]

    def call() -> tuple[bool, str]:
        status, data = edge.graphql(TILL_SALE_QUERY, {"code": code}, buyer.token)
        return status == 200 and data.get("tillSale") is not None, ""

    return call


def _till_pay(world: World, core: Core, edge: Edge, rng: random.Random) -> Call:
    shop, buyer = rng.choice(_shops(world, core, edge).counters), rng.choice(world.buyers)
    code = _good(_ring_up(edge, shop))["url"].rsplit("/", 1)[-1]
    amounts = {"tipMinor": "0", "totalMinor": str(TILL_PRICE)}

    def call() -> tuple[bool, str]:
        _, data = edge.graphql(OPEN_TILL_ORDER, {"input": {"code": code, **amounts}}, buyer.token)
        order = (data.get("openTillOrder") or {}).get("order")
        return pay(edge, order["id"], buyer.token) if order else (False, "")

    return call


def _till_totals(world: World, core: Core, edge: Edge, rng: random.Random) -> Call:
    shop = rng.choice(_shops(world, core, edge).counters)
    return lambda: (edge.request("GET", "/till/closings/now", shop.headers())[0] == 200, "")


def _staff_hours(world: World, core: Core, edge: Edge, rng: random.Random) -> Call:
    shop, now = rng.choice(_shops(world, core, edge).counters), int(time.time())
    path = f"/app/organisations/{shop.organisation}/staff_report?from={now - 30 * 86_400}&to={now + 60}"
    return lambda: (edge.request("GET", path, shop.headers())[0] == 200, "")


def _reward_pay(world: World, core: Core, edge: Edge, rng: random.Random) -> Call:
    shop, buyer = rng.choice(_shops(world, core, edge).counters), rng.choice(world.buyers)
    order = world.order(core, Merchant(shop.id, ""), 1200)
    return lambda: pay(edge, order, buyer.token)


def _rewards_page(world: World, core: Core, edge: Edge, rng: random.Random) -> Call:
    _shops(world, core, edge)
    buyer = rng.choice(world.buyers)
    return lambda: (edge.graphql(REWARDS_QUERY, {}, buyer.token)[0] == 200, "")


def _rewards_desk(world: World, core: Core, edge: Edge, rng: random.Random) -> Call:
    shop = rng.choice(_shops(world, core, edge).counters)
    path = f"/app/organisations/{shop.organisation}/rewards"
    return lambda: (edge.request("GET", path, shop.headers())[0] == 200, "")


def _reports(world: World, core: Core, edge: Edge, rng: random.Random) -> Call:
    """A month beside the one before, at the end of a busy day: today is the part worked out while they wait."""
    shop = _shops(world, core, edge).busy
    today = datetime.now(UTC).date()
    asked = {"merchant_id": shop.id, "from": today - timedelta(29), "to": today, "items": 10}
    asked |= {"compare_from": today - timedelta(59), "compare_to": today - timedelta(30)}
    path = f"/app/organisations/{shop.organisation}/reports/sales?{urlencode(asked)}"
    return lambda: (edge.request("GET", path, shop.headers())[0] == 200, "")


def pay(edge: Edge, order: str, token: str) -> tuple[bool, str]:
    payment = {"orderId": order, "fundingKind": "WALLET", "idempotencyKey": str(uuid.uuid4())}
    status, data = edge.graphql(APPROVE, {"input": payment}, token)
    made = (data.get("approveOrder") or {}).get("payment")
    return status == 200 and made is not None, made["id"] if made else ""


JOURNEYS: dict[str, Journey] = {
    "payout-page": Journey(f"one payout of {PAYOUT_SALES:,} sales, both of its calls", _payout_page),
    "instant-payout": Journey("a shop pays itself out at once", _instant_payout, "funds.payouts"),
    "till-sale": Journey("a cashier rings up a sale", _till_sale),
    "till-watch": Journey("the till asking whether a sale is paid", _till_watch),
    "till-open": Journey("a customer opening the code at the till", _till_open),
    "till-pay": Journey("a customer paying at the till, both of its calls", _till_pay, "payments.payments"),
    "till-totals": Journey("what a till took since it was last closed", _till_totals),
    "staff-hours": Journey("a month of hours, sales and shared tips per person", _staff_hours),
    "reward-pay": Journey("paying a shop that gives cash back", _reward_pay, "payments.payments"),
    "rewards-page": Journey("a buyer's rewards", _rewards_page),
    "rewards-desk": Journey("a shop's own rewards page", _rewards_desk),
    "reports": Journey(f"a month's sales report after a day of {BUSY_DAY} sales", _reports),
}
