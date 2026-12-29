"""What people wait for around an online store: its page, ordering ahead, following an order, the staff's queue."""

import random
import uuid
from concurrent.futures import ThreadPoolExecutor
from dataclasses import dataclass

from .core import Core
from .edge import SELLERS, Buyer, Call, Edge, Journey, World
from .shops import Shop, _good, open_shops, pay

ITEMS = 24
QUEUE = 40  # paid orders waiting at each shop
PRICE = 450
ALWAYS_OPEN = [{"day": day, "opens": 0, "closes": 1440} for day in ("mon", "tue", "wed", "thu", "fri", "sat", "sun")]
MILK = {
    "name": "Milk",
    "kind": "one",
    "choices": [{"name": name, "price": price} for name, price in (("Whole", 0), ("Oat", 60), ("Almond", 60))],
}

# Kept in step with web/graphql/store.ts.
MONEY = "{ amountMinor currency }"
STORE = f"""query Store($slug: String!) {{ store(slug: $slug) {{
  slug merchantName about address pickupNote photoId timeZone taxInclusive pausedUntil closesAt opensAt soonest
  hours {{ day opens closes }} days {{ date times }}
  items {{ id name description category photoId stock price {MONEY}
    options {{ id name one choices {{ id name priceMinor soldOut }} }} taxRate {{ id name percentPpm }} }} }} }}"""
PLACE = """mutation PlaceStoreOrder($input: PlaceStoreOrderInput!) { placeStoreOrder(input: $input) {
  storeOrder { code number orderId } errors { code message } } }"""
FOLLOW = f"""query StoreOrder($code: String!) {{ storeOrder(code: $code) {{
  code number state merchantName storeSlug customer note asap readyBy createdAt paidAt startedAt readyAt closedAt
  cancelledBy orderId address pickupNote timeZone taxAdded lines {{ name detail quantity price {MONEY} }}
  total {MONEY} refunded {MONEY} discount {{ code amount {MONEY} }} }} }}"""


@dataclass(slots=True)
class Store:
    shop: Shop
    slug: str
    items: list[tuple[str, str]]  # each item and its first milk
    codes: list[str]

    @classmethod
    def open(cls, edge: Edge, world: World, shop: Shop) -> Store:
        def item(i: int) -> tuple[str, str]:
            made = {"name": f"Coffee {i}", "price": PRICE, "category": f"Menu {i % 4}", "online": True}
            made |= {"stock": 1_000_000, "options": [MILK]}
            saved = _good(edge.request("POST", "/till/items", shop.headers(str(uuid.uuid4())), made))
            return saved["id"], saved["options"][0]["choices"][0]["id"]

        items = [item(i) for i in range(ITEMS)]
        settings = {"slug": f"loadgen-{uuid.uuid4().hex[:12]}", "address": "1 Test Street", "hours": ALWAYS_OPEN}
        settings |= {"days_ahead": 2, "published": True}
        slug = _good(edge.request("POST", "/till/store", shop.headers(str(uuid.uuid4())), settings))["store"]["slug"]
        store = cls(shop, slug, items, [])
        for i in range(QUEUE):
            store.codes.append(store.sell(edge, world.buyers[i % len(world.buyers)], random.Random(i)))
        return store

    def order(self, edge: Edge, buyer: Buyer, rng: random.Random) -> dict:
        lines = [{"itemId": item, "choices": [milk], "quantity": 1} for item, milk in rng.sample(self.items, 2)]
        order = {
            "slug": self.slug,
            "lines": lines,
            "totalMinor": str(2 * PRICE),
            "customer": "Load",
            "note": "",
            "email": "",
        }
        _, data = edge.graphql(PLACE, {"input": order | {"idempotencyKey": str(uuid.uuid4())}}, buyer.token)
        return (data.get("placeStoreOrder") or {}).get("storeOrder") or {}

    def sell(self, edge: Edge, buyer: Buyer, rng: random.Random) -> str:
        placed = self.order(edge, buyer, rng)
        if not placed or not pay(edge, placed["orderId"], buyer.token)[0]:
            raise RuntimeError(f"setting up stores: no paid order at {self.slug}")
        return placed["code"]


def _stores(world: World, core: Core, edge: Edge) -> list[Store]:
    with world.lock:
        if world.stores is None:
            shops = open_shops(core, edge, world.actor)[:SELLERS]
            with ThreadPoolExecutor(max_workers=SELLERS) as ex:
                world.stores = list(ex.map(lambda shop: Store.open(edge, world, shop), shops))
    return world.stores


def _store_page(world: World, core: Core, edge: Edge, rng: random.Random) -> Call:
    slug = rng.choice(_stores(world, core, edge)).slug

    def call() -> tuple[bool, str]:
        status, data = edge.graphql(STORE, {"slug": slug})
        return status == 200 and len((data.get("store") or {}).get("items", [])) == ITEMS, ""

    return call


def _store_order(world: World, core: Core, edge: Edge, rng: random.Random) -> Call:
    store, buyer = rng.choice(_stores(world, core, edge)), rng.choice(world.buyers)
    return lambda: (bool(store.order(edge, buyer, rng)), "")


def _store_follow(world: World, core: Core, edge: Edge, rng: random.Random) -> Call:
    code = rng.choice(rng.choice(_stores(world, core, edge)).codes)

    def call() -> tuple[bool, str]:
        status, data = edge.graphql(FOLLOW, {"code": code})
        return status == 200 and data.get("storeOrder") is not None, ""

    return call


def _store_queue(world: World, core: Core, edge: Edge, rng: random.Random) -> Call:
    shop = rng.choice(_stores(world, core, edge)).shop

    def call() -> tuple[bool, str]:
        status, body = edge.request("GET", "/till/orders", shop.headers())
        return status == 200 and len(body["orders"]) >= QUEUE, ""

    return call


JOURNEYS: dict[str, Journey] = {
    "store-page": Journey(f"a customer opening a store with {ITEMS} items", _store_page),
    "store-order": Journey("ordering two things ahead, up to paying", _store_order),
    "store-follow": Journey("a customer's page asking how the order is doing", _store_follow),
    "store-queue": Journey(f"the staff's screen asking for the orders, {QUEUE} waiting", _store_queue),
}
