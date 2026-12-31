"""How people really shop: which shops are big, when they are busy, what things cost, and who comes back.

The numbers are our own judgement of what is ordinary for each trade. They are not taken from any company's data.
Everything follows from the seed in the names given to `mix` and `chance`, so the same sizes make the same shops.
"""

from dataclasses import dataclass

import numpy as np

from .columns import DAY, chance, mix

# Local time is the shop's own. Hours before midnight in UTC, how much of the country lives there.
ZONES = [
    ("America/New_York", 5, 0.48),
    ("America/Chicago", 6, 0.28),
    ("America/Denver", 7, 0.07),
    ("America/Los_Angeles", 8, 0.17),
]


@dataclass(frozen=True)
class Trade:
    name: str
    names: tuple[str, ...]  # what such shops are called
    share: float  # of all shops
    volume: float  # sales of such a shop beside the average one's
    prices: tuple[int, ...]  # what is on the shelf, in cents, the best sellers first
    lines: float  # things bought at once
    hours: tuple[tuple[float, float, float], ...]  # the rushes: (hour, how long, how big)
    week: tuple[float, ...]  # Monday to Sunday
    year: tuple[float, ...]  # January to December
    visits: float  # payments per customer over the two years
    refunds: float  # share of sales
    stamps: float  # share of shops with a stamp card


_FLAT = (1.0,) * 12
_GIFTS = (0.8, 0.8, 0.9, 0.95, 1.0, 1.0, 0.95, 1.0, 0.95, 1.05, 1.35, 1.9)

TRADES = (
    Trade("groceries", ("Market", "Grocers", "Pantry", "Foods"), 0.08, 3.2,
          (349, 499, 249, 599, 799, 199, 1099, 449, 1499, 899, 329, 2199), 5.5,
          ((11, 2.2, 1.0), (17.6, 1.6, 1.8)), (0.9, 0.85, 0.9, 0.95, 1.1, 1.3, 1.2),
          (0.95, 0.95, 1, 1, 1, 1, 1, 1, 1, 1, 1.15, 1.2), 22, 0.004, 0.15),
    Trade("coffee and tea", ("Coffee", "Roasters", "Tea House", "Espresso Bar"), 0.14, 2.0,
          (450, 525, 395, 575, 350, 650, 425, 295, 725, 1650), 1.5,
          ((8.2, 1.1, 2.2), (12.6, 1.3, 1.0), (15.5, 1.4, 0.8)), (1.05, 1.05, 1.05, 1.05, 1.1, 1.0, 0.8),
          (1, 1, 1, 1, 1, 0.95, 0.9, 0.9, 1, 1.05, 1.05, 1.1), 14, 0.003, 0.65),
    Trade("restaurants", ("Kitchen", "Table", "Noodles", "Grill", "Bistro"), 0.18, 1.3,
          (1450, 1695, 1250, 1895, 650, 400, 995, 2400, 1150, 3200), 2.6,
          ((12.4, 0.9, 1.2), (19.0, 1.3, 1.9)), (0.7, 0.8, 0.9, 1.0, 1.35, 1.45, 0.95),
          (0.9, 1.0, 1, 1, 1.05, 1.05, 1.05, 1, 0.95, 1, 1, 1.15), 6, 0.006, 0.3),
    Trade("hair and beauty", ("Salon", "Barbers", "Nails", "Studio"), 0.12, 0.45,
          (3500, 2800, 6500, 4500, 1800, 9500, 12000), 1.15,
          ((11, 2.0, 1.0), (16, 2.4, 1.3)), (0.0, 0.9, 1.0, 1.1, 1.4, 1.6, 0.4),
          (0.85, 0.95, 1, 1.05, 1.1, 1.05, 1, 1, 0.95, 1, 1.05, 1.35), 8, 0.004, 0.4),
    Trade("clothing", ("Clothing", "Threads", "Outfitters", "Shoes"), 0.12, 0.6,
          (2499, 3999, 1999, 5999, 7999, 1299, 8999, 14900), 1.6,
          ((13, 2.0, 1.2), (17, 2.0, 1.3)), (0.75, 0.75, 0.8, 0.9, 1.15, 1.6, 1.2), _GIFTS, 2.6, 0.085, 0.08),
    Trade("books and gifts", ("Books", "Gifts", "Paper", "Toys"), 0.09, 0.55,
          (1599, 1899, 499, 2499, 995, 650, 2999, 4500), 1.5,
          ((12.5, 2.0, 1.0), (16.5, 1.8, 1.1)), (0.7, 0.8, 0.85, 0.9, 1.1, 1.6, 1.3), _GIFTS, 3.2, 0.03, 0.15),
    Trade("pets", ("Pets", "Pet Supply", "Grooming"), 0.05, 0.6,
          (1899, 5499, 1299, 799, 6999, 3499, 2499), 1.6,
          ((11, 2.0, 1.0), (17.5, 1.6, 1.2)), (0.9, 0.9, 0.9, 0.95, 1.05, 1.4, 1.1), _FLAT, 7, 0.02, 0.3),
    Trade("hardware and garden", ("Hardware", "Garden Center", "Tools"), 0.06, 0.8,
          (899, 1299, 499, 2499, 1799, 3999, 349, 7999, 12900), 2.4,
          ((9.0, 1.4, 1.3), (14, 2.2, 1.0)), (1.0, 0.95, 0.95, 0.95, 1.05, 1.5, 1.0),
          (0.6, 0.7, 1.0, 1.4, 1.6, 1.4, 1.1, 1.0, 0.95, 0.95, 0.8, 0.8), 3.5, 0.045, 0.05),
    Trade("flowers", ("Flowers", "Florist", "Blooms"), 0.04, 0.35,
          (4500, 6500, 2500, 8500, 1500, 12000), 1.1,
          ((10.5, 1.6, 1.3), (16, 1.6, 1.0)), (0.8, 0.8, 0.9, 1.1, 1.5, 1.3, 0.5),
          (0.7, 2.2, 0.9, 1.1, 2.4, 1.0, 0.8, 0.8, 0.8, 0.8, 0.9, 1.4), 2.2, 0.008, 0.05),
    Trade("fitness", ("Fitness", "Yoga", "Climbing", "Pilates"), 0.05, 0.5,
          (2200, 1800, 3000, 9900, 500, 14900), 1.05,
          ((6.8, 0.9, 1.4), (12.2, 0.7, 0.6), (18.2, 1.1, 2.0)), (1.3, 1.25, 1.2, 1.1, 0.85, 0.75, 0.6),
          (1.7, 1.25, 1.1, 1, 1, 0.9, 0.85, 0.85, 1.05, 1, 0.9, 0.75), 12, 0.01, 0.2),
    Trade("electronics", ("Electronics", "Phone Repair", "Audio"), 0.07, 0.35,
          (2499, 4999, 1499, 8900, 12900, 1999, 19900, 39900), 1.2,
          ((13, 2.2, 1.0), (17.5, 1.7, 1.2)), (0.9, 0.9, 0.9, 0.95, 1.1, 1.4, 1.0), _GIFTS, 1.8, 0.055, 0.02),
)  # fmt: skip

# The biggest shops are chains and supermarkets; the first of them is what `make perf` calls the busy shop.
BIGGEST = ("groceries", "coffee and tea", "groceries", "restaurants", "hardware and garden", "clothing")
FIRST = ("Alder", "Bright", "Cedar", "Corner", "Eastside", "Elm", "Fifth Street", "Golden", "Harbor", "Hillside",
         "Iris", "Juniper", "Kin", "Lakeview", "Little", "Lucky", "Maple", "Marigold", "Mission", "North", "Oak",
         "Old Town", "Orchard", "Park", "Pearl", "Pine", "Quarter", "River", "Rosa's", "Sam's", "Second Avenue",
         "South", "Station", "Sunny", "Union", "Uptown", "Village", "Willow", "Wild", "York")  # fmt: skip
STAMPS = 10  # visits to a full card
PASSING = 0.15  # of sales, to somebody from anywhere who most likely never comes back
LEAST = 300  # cents; nobody sells for less


def _trade(field: str) -> np.ndarray:
    return np.array([getattr(t, field) for t in TRADES], float)


class Shops:
    """Who sells, and how much. The first `known` shops are the biggest, and do not have a stamp card of their own."""

    def __init__(self, count: int, known: int, sales: int, days: int, biggest: float):
        n = np.arange(count)
        self.count = count
        self.trade = np.searchsorted(np.cumsum(_trade("share")), chance(n, "trade")).clip(max=len(TRADES) - 1)
        names = [t.name for t in TRADES]
        self.trade[:known] = [names.index(BIGGEST[s % len(BIGGEST)]) for s in range(min(known, count))]
        self.zone = np.searchsorted(np.cumsum([z[2] for z in ZONES]), chance(n, "zone")).clip(max=len(ZONES) - 1)
        self.offset = np.array([z[1] for z in ZONES])[self.zone] * 3600
        # Two in three were there from the start. Of the others one opens every now and then, and a few have closed.
        self.opened = np.where(chance(n, "new") < 0.35, (chance(n, "opened") * days * 0.95).astype(int), 0)
        self.closed = np.where(
            chance(n, "gone") < 0.06, self.opened + 30 + (chance(n, "closed") * days).astype(int), days
        )
        self.opened[:known], self.closed[:known] = 0, days
        # The next in line sells a little less than the one before it, as in every ranking of shops (Zipf's law), and
        # luck and trade put them out of order.
        size = (n + 6.0) ** -1.05 * np.exp(0.5 * _normal(n, "size")) * _trade("volume")[self.trade]
        size[:known] = (n[:known] + 6.0) ** -1.05
        size *= (np.minimum(self.closed, days) - self.opened) / days
        size[0] = 0
        self.sales = np.diff(np.rint(np.cumsum(size / size.sum()) * (sales - int(sales * biggest))), prepend=0)
        self.sales = self.sales.astype(np.int64)
        self.sales[0] = int(sales * biggest)
        self.level = np.exp(0.18 * _normal(n, "level"))  # some are dearer than others
        self.stamps = chance(n, "stamps") < _trade("stamps")[self.trade]
        self.stamps[:known] = False
        # About the price of the thing most people come for, for a full card.
        usual = np.array([t.prices[0] for t in TRADES])[self.trade] * self.level
        self.reward = (np.clip(usual, 300, 2_500) // 50 * 50).astype(np.int64)
        self.customers = np.maximum(1, self.sales / _trade("visits")[self.trade]).astype(np.int64)

    def names(self) -> list[str]:
        first = (mix(np.arange(self.count), "name") % np.uint64(len(FIRST))).astype(int)
        last = (chance(np.arange(self.count), "kind of name") * 1000).astype(int)
        return [
            f"{FIRST[f]} {(k := TRADES[t].names)[x % len(k)]}" for f, x, t in zip(first, last, self.trade, strict=True)
        ]


def _normal(n: np.ndarray, salt: str) -> np.ndarray:
    return np.sqrt(-2 * np.log(1 - chance(n, salt))) * np.cos(2 * np.pi * chance(n, salt + "'"))


def pace(shops: Shops, start: int, days: int) -> np.ndarray:
    """How busy each shop is on each day: its trade's week and year, growth, holidays and luck."""
    dates = np.datetime64(start, "s").astype("datetime64[D]") + np.arange(days).astype("timedelta64[D]")
    month = dates.astype("datetime64[M]")
    week = _trade("week")[:, (dates.astype(int) + 3) % 7]
    year = _trade("year")
    # From the middle of one month to the middle of the next, so that no month begins with a jump.
    middle = (dates - month).astype(int) / 30 - 0.5
    here, near = month.astype(int) % 12, (month.astype(int) + np.where(middle < 0, -1, 1)) % 12
    season = year[:, here] * (1 - np.abs(middle)) + year[:, near] * np.abs(middle)
    growth = 1 + 0.5 * np.arange(days) / days
    text = np.datetime_as_string(dates)
    special = np.ones((len(TRADES), days))
    names = [t.name for t in TRADES]
    for d, date in enumerate(text):
        day = date[5:]
        if day in ("12-25", "01-01"):
            special[:, d] = 0.12
        elif day in ("12-21", "12-22", "12-23", "12-24"):
            special[:, d] = 1.35
        elif day in ("02-13", "02-14"):
            special[names.index("flowers"), d] = 5.0
            special[names.index("restaurants"), d] = 1.5
        elif day[:2] == "11" and 23 <= int(day[3:]) <= 29 and (int(dates[d].astype(int)) + 3) % 7 == 4:
            special[:, d] = 1.7  # the day after Thanksgiving
    usual = (week * season * special * growth)[shops.trade].astype(np.float32)
    grid = np.arange(shops.count * days).reshape(shops.count, days)
    usual *= np.exp(0.22 * _normal(grid, "a good day")).astype(np.float32)
    d = np.arange(days)
    usual[(d < shops.opened[:, None]) | (d >= shops.closed[:, None])] = 0
    return usual


def moments(shops: Shops, usual: np.ndarray, passed: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
    """Every sale in the order of its shop and time: (which shop, seconds since the first day in its own time).

    `passed` is how much of each day is over, for each shop."""
    count, days = usual.shape
    cells = []
    for s in range(0, count, 2_000):
        part = np.cumsum(usual[s : s + 2_000], axis=1, dtype=np.float64)
        part *= (shops.sales[s : s + 2_000] / np.maximum(part[:, -1], 1e-9))[:, None]
        cells.append(np.diff(np.rint(part).astype(np.int64), axis=1, prepend=0).astype(np.int32))
    each = np.concatenate(cells).ravel()
    cell = np.repeat(np.arange(count * days, dtype=np.int64), each)
    luck = chance(np.arange(len(cell)), "hour")
    second = _day_shape()[np.repeat(np.repeat(shops.trade, days), each), (luck * 4096).astype(np.int32)]
    second = second + (luck * 4096 % 1 * 60).astype(np.int64)
    begun = np.flatnonzero(cell % days >= days - 2)
    second[begun] = second[begun] * passed.ravel()[cell[begun]]
    when = cell * DAY + second
    when.sort()
    shop, when = np.divmod(when, days * DAY)
    return shop.astype(np.int32), when.astype(np.int64)


def _day_shape() -> np.ndarray:
    """For each trade the second of the day by which 0/4096, 1/4096, ... of its sales are made."""
    minutes = np.arange(1440) / 60
    shape = []
    for trade in TRADES:
        busy = sum(size / wide * np.exp(-((minutes - hour) ** 2) / (2 * wide**2)) for hour, wide, size in trade.hours)
        busy[(minutes < 5.5) | (minutes > 23)] = 0
        total = np.cumsum(busy)
        shape.append(np.searchsorted(total, (np.arange(4096) + 0.5) / 4096 * total[-1]) * 60)
    return np.array(shape, np.int64)


def prices(shops: Shops, shop: np.ndarray, first: int) -> np.ndarray:
    """What each sale came to: a few things off the shelf, the best sellers most often."""
    n = np.arange(first, first + len(shop))
    trade = shops.trade[shop]
    shelf = np.zeros((len(TRADES), max(len(t.prices) for t in TRADES)), np.int64)
    for t, one in enumerate(TRADES):
        shelf[t, : len(one.prices)] = one.prices
    sizes = np.array([len(t.prices) for t in TRADES])[trade]
    more = 1 - 1 / _trade("lines")[trade]
    total = np.zeros(len(n))
    going = np.ones(len(n), bool)
    for line in range(24):
        at = np.flatnonzero(going)
        pick = (chance(n[at], f"thing {line}") ** 1.8 * sizes[at]).astype(np.int64)
        # Each shop has its own prices, ending in 5 or 9 as they do.
        price = np.rint(shelf[trade[at], pick] * shops.level[shop[at]] / 5) * 5
        total[at] += price - (price % 100 == 0) * (shelf[trade[at], pick] % 10 == 9)
        going[at] = chance(n[at], f"another {line}") < more[at]
    return np.maximum(total.astype(np.int64), LEAST)


def customers(shops: Shops, shop: np.ndarray, first: int, people: int) -> np.ndarray:
    """Who bought: a few come all the time, and most come once. Shops near each other share their customers."""
    n = np.arange(first, first + len(shop))
    base = shops.customers[shop]
    rank = (chance(n, "regular") ** 2.4 * base).astype(np.int64)
    town = (mix(shop, "town") % np.uint64(max(people // 8_000, 1))).astype(np.int64) * 8_000
    around = np.minimum(np.maximum(base * 4, 8_000), people)
    who = (mix(shop.astype(np.int64) << 32 | rank, "customer") % around.astype(np.uint64)).astype(np.int64)
    passing = chance(n, "passing by") < PASSING
    return np.where(passing, (mix(n, "passer-by") % np.uint64(people)).astype(np.int64), (town + who) % people)
