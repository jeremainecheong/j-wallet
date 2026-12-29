"""What people wait for around subscriptions: the join page, joining, running one, and the shop's own page.

A buyer can join each plan once, so there are plenty of plans. Members need an email address, so they are signed in by
code instead of the shortcut other journeys use.
"""

import random
import sys
import uuid
from collections import deque
from concurrent.futures import ThreadPoolExecutor
from dataclasses import dataclass

from . import proto
from .core import Core
from .edge import Buyer, Call, Edge, Journey, World
from .shops import Shop, _good, open_shops

PRICE = 200
MEMBERS = 100
PLANS_EACH = 5  # per shop

# Kept in step with web/graphql/subscriptions.ts.
MONEY = "{ amountMinor currency }"
PLAN = f"id code name description periodUnit periodCount trialDays price {MONEY}"
SUBSCRIPTION = f"""id merchantName status payWith cardId ends pauses stoppedBy cancelReason failureCode paymentUnderWay
  periodEnd createdAt resumesAt canceledAt nextTryAt retryUntil plan {{ {PLAN} }}"""
VIEWER = f"viewer {{ id email wallet(currency: $currency) {{ available {MONEY} }} }}"
OFFER = f"""query SubscriptionOffer($code: String!, $currency: String!) {{ subscriptionOffer(code: $code) {{
  merchantName joinable trial firstChargeAt nextChargeAt subscriptionId dueToday {MONEY}
  plan {{ {PLAN} }} }} {VIEWER} }}"""
DETAILS = f"""query Subscription($id: ID!, $currency: String!) {{ subscription(id: $id) {{
  subscription {{ {SUBSCRIPTION} }} payments {{ id orderId paid at periodStart periodEnd amount {MONEY} }}
  paymentAttempt {{ id status }} }} {VIEWER} }}"""
START = f"""mutation StartSubscription($input: StartSubscriptionInput!) {{ startSubscription(input: $input) {{
  subscription {{ {SUBSCRIPTION} }} paymentAttempt {{ id status }} errors {{ code message }} }} }}"""


START_SIGN_IN = "mutation($i: StartSignInInput!) { startSignIn(input: $i) { signInId devCode } }"
VERIFY = "mutation($i: VerifySignInInput!) { verifySignIn(input: $i) { token viewer { id } } }"


@dataclass(slots=True)
class Members:
    shops: list[Shop]
    buyers: list[Buyer]
    plans: list[tuple[str, str]]  # id, code
    running: list[tuple[Buyer, str]]  # who, and their subscription
    free: deque[tuple[Buyer, str]]  # who has not joined which plan yet

    @classmethod
    def build(cls, core: Core, edge: Edge, world: World) -> Members:
        shops = open_shops(core, edge, world.actor)
        terms = {"name": "Coffee pass", "description": "One a day.", "amount": PRICE, "currency": "usd"}

        def plan(shop: Shop) -> tuple[str, str]:
            made = _good(edge.request("POST", "/v1/subscription_plans", shop.headers(str(uuid.uuid4())), terms))
            return made["id"], made["url"].rsplit("/", 1)[-1]

        with ThreadPoolExecutor(max_workers=8) as ex:
            plans = list(ex.map(plan, shops * PLANS_EACH))
            buyers = list(ex.map(lambda _: _sign_up(core, edge, world), range(MEMBERS)))
            free = [(buyer, plan_id) for plan_id, _ in plans for buyer in buyers]
            first = len(shops) * MEMBERS  # every shop's first plan is full of members

            def member(pair: tuple[Buyer, str]) -> tuple[Buyer, str]:
                joined = _join(edge, *pair)
                if not joined:
                    raise RuntimeError("setting up subscriptions: joining was refused")
                return pair[0], joined

            running = list(ex.map(member, free[:first]))
        rest = free[first:]
        random.Random(1).shuffle(rest)
        return cls(shops, buyers, plans, running, deque(rest))


def _sign_up(core: Core, edge: Edge, world: World) -> Buyer:
    _, sent = edge.graphql(START_SIGN_IN, {"i": {"email": f"{uuid.uuid4()}@loadgen.example"}})
    code = {"signInId": sent["startSignIn"]["signInId"], "code": sent["startSignIn"]["devCode"]}
    signed_in = edge.graphql(VERIFY, {"i": code})[1]["verifySignIn"]
    wallet = core.open_wallet(signed_in["viewer"]["id"], "USD")
    core.fund_for_test(world.actor, str(uuid.uuid4()), wallet, proto.Money(PRICE * 100, "USD"))
    return Buyer(signed_in["viewer"]["id"], signed_in["token"], wallet)


def _join(edge: Edge, buyer: Buyer, plan: str) -> str:
    terms = {"planId": plan, "dueTodayMinor": str(PRICE), "payWith": "WALLET", "idempotencyKey": str(uuid.uuid4())}
    _, data = edge.graphql(START, {"input": terms}, buyer.token)
    started = data.get("startSubscription") or {}
    if started.get("errors"):
        print(started, file=sys.stderr)
    return (started.get("subscription") or {}).get("id", "")


def _members(world: World, core: Core, edge: Edge) -> Members:
    with world.lock:
        if world.members is None:
            world.members = Members.build(core, edge, world)
    return world.members


# -- the journeys ----------------------------------------------------------------


def _join_page(world: World, core: Core, edge: Edge, rng: random.Random) -> Call:
    members = _members(world, core, edge)
    (_, code), buyer = rng.choice(members.plans), rng.choice(members.buyers)

    def call() -> tuple[bool, str]:
        status, data = edge.graphql(OFFER, {"code": code, "currency": "USD"}, buyer.token)
        return status == 200 and data.get("subscriptionOffer") is not None, ""

    return call


def _subscribe(world: World, core: Core, edge: Edge, rng: random.Random) -> Call | None:
    try:
        buyer, plan = _members(world, core, edge).free.popleft()
    except IndexError:
        return None  # each buyer joins each plan once
    return lambda: (_join(edge, buyer, plan) != "", "")


def _subscription_page(world: World, core: Core, edge: Edge, rng: random.Random) -> Call:
    buyer, subscription = rng.choice(_members(world, core, edge).running)

    def call() -> tuple[bool, str]:
        status, data = edge.graphql(DETAILS, {"id": subscription, "currency": "USD"}, buyer.token)
        return status == 200 and data.get("subscription") is not None, ""

    return call


def _subscriptions_desk(world: World, core: Core, edge: Edge, rng: random.Random) -> Call:
    shop = rng.choice(_members(world, core, edge).shops)
    paths = (
        f"/app/organisations/{shop.organisation}/subscriptions?merchant_id={shop.id}",
        "/v1/subscription_plans?limit=100",
        "/v1/subscriptions?status=past_due&limit=20",
        "/v1/subscriptions?limit=10",
    )
    return lambda: (all(edge.request("GET", path, shop.headers())[0] == 200 for path in paths), "")


JOURNEYS: dict[str, Journey] = {
    "join-page": Journey("a buyer opening a plan's link", _join_page),
    "subscribe": Journey("joining a plan and paying the first month", _subscribe),
    "subscription-page": Journey("a buyer's own subscription", _subscription_page),
    "subscriptions-desk": Journey("a shop's subscriptions page, its four calls", _subscriptions_desk),
}
