"""Pages that add up or search somebody's past, so the ones that could slow down as the years go by.

With LOADGEN_BOOKS set (edge.py), that past is years long: the first customer has thousands of payments and the first
shop millions. Without it, one customer gets a few hundred transfers first.
"""

import random
from concurrent.futures import ThreadPoolExecutor

from .core import Core
from .edge import Buyer, Call, Edge, Journey, World
from .shops import counters

TRANSFERS = 600
MONEY = "{ amountMinor currency }"

# Kept in step with web/graphql/statements.ts, spending.ts and wallet.ts.
ACTIVITY = f"""entries {{ id kind amount {MONEY} createdAt orderId orderReference merchantName counterpartyId
  counterpartyEmail cardBrand cardLast4 bankName bankLast4 pending note planned potName reward {MONEY} }} nextCursor"""
FIND = f"""query FindActivity($search: String) {{ viewer {{ id wallet(currency: "USD") {{ id
  activity(first: 50, search: $search) {{ {ACTIVITY} }} }} }} }}"""
STATEMENTS = f"""query Statements {{ viewer {{ id email wallet(currency: "USD") {{ id
  statements(timeZone: "Asia/Singapore") {{ month startsAt endsAt opening {MONEY} closing {MONEY} moneyIn {MONEY}
  moneyOut {MONEY} saved {MONEY} }} }} }} }}"""
SPENDING = f"""query Spending {{ viewer {{ id wallet(currency: "USD") {{ id spending(timeZone: "Asia/Singapore") {{
  months {{ month amount {MONEY} purchases shops {{ merchantId merchantName amount {MONEY} purchases }} }}
  budgets {{ merchantId merchantName amount {MONEY} spent {MONEY} }} }} }} }} }}"""


def _regular(world: World, core: Core) -> Buyer:
    """The customer with the longest history."""
    buyer, other = world.buyers[0], world.buyers[1]
    with world.lock:
        if not world.books and not world.regular:
            with ThreadPoolExecutor(max_workers=8) as ex:
                pairs = [(buyer.wallet, other.wallet), (other.wallet, buyer.wallet)] * (TRANSFERS // 2)
                list(ex.map(lambda pair: world.transfer(core, *pair), pairs))
            world.regular = True
    return buyer


def _asks(query: str, variables: dict | None = None):  # noqa: ANN202 - a Step
    def step(world: World, core: Core, edge: Edge, rng: random.Random) -> Call:
        buyer = _regular(world, core)
        return lambda: (edge.graphql(query, variables, buyer.token)[0] == 200, "")

    return step


def _customers_desk(query: str):  # noqa: ANN202 - a Step
    def step(world: World, core: Core, edge: Edge, rng: random.Random) -> Call:
        shop = counters(world, core, edge)[0]
        path = f"/app/organisations/{shop.organisation}/customers?merchant_id={shop.id}{query}"
        return lambda: (edge.request("GET", path, shop.headers())[0] == 200, "")

    return step


JOURNEYS: dict[str, Journey] = {
    # Nothing is called that, so it looks as far back as one request may.
    "history-search": Journey("searching the longest history", _asks(FIND, {"search": "zebra"})),
    "statements": Journey("the last twelve monthly statements", _asks(STATEMENTS)),
    "spending": Journey("spending by month and shop", _asks(SPENDING)),
    "customers-desk": Journey("a shop's customers page", _customers_desk("")),
    "customers-search": Journey("finding one customer of a shop", _customers_desk("&q=customer77")),
}
