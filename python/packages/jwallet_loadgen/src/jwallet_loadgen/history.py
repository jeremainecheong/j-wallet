"""Years of books in under an hour: millions of customers and payments, written straight into the tables.

Making 20 million payments through the API would take a day and a half. Here every row is worked out from its number,
so any part of any table can be written at any time, by any thread, and nothing has to be kept in between.
CockroachDB asks this process for the tables as CSV (IMPORT INTO) and builds the indexes as it reads.

The books are as core would have left them: a sale takes from a wallet and gives to a shop and to us, some sales are
refunded, sales are released to the shop every week (every day at the busiest ones) and then paid out, and people send
each other money. Every journal sums to zero and every balance is the sum of its postings, which the
usual checks confirm afterwards (`jwallet-loadgen books`).

A few shops and customers are made through the API first, so that somebody can sign in as them. They get the longest
histories: the first shop has a tenth of all sales.
"""

import json
import threading
import time
from array import array
from collections import Counter
from collections.abc import Iterator
from concurrent.futures import ThreadPoolExecutor
from contextlib import suppress
from dataclasses import asdict, dataclass
from datetime import UTC, datetime
from functools import cached_property
from hashlib import blake2b
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from itertools import groupby
from pathlib import Path

import psycopg

from .core import Core
from .edge import Edge, World
from .shops import ORGS_PER_OWNER, open_shops

DAY = 86_400
PARTS = 16  # files per table
FEE_BPS = 150
BUSIEST = 0.10  # of all sales, at the first shop
KNOWN_SALES = 50  # at a busy shop, one sale in this many goes to someone we can sign in as
REFUNDS = 50  # one sale in this many is refunded


@dataclass(frozen=True)
class Size:
    buyers: int = 2_000_000
    sales: int = 20_000_000
    shops: int = 20_000
    transfers: int = 3_000_000
    days: int = 730


@dataclass(frozen=True, slots=True)
class Sale:
    ids: str  # 32 hex digits; the ids of all its rows are turns of these
    at: float
    amount: int
    fee: int
    buyer: int
    refund: str  # the same for its refund, or ""


@dataclass(frozen=True, slots=True)
class Batch:
    """The sales a shop is given on one day."""

    ids: str
    end: float
    sales: list[Sale]
    net: int
    released: bool
    paid_out: bool


def ids(kind: str, n: int | str) -> str:
    return blake2b(f"{kind}{n}".encode(), digest_size=16).hexdigest()


def turn(digits: str, by: int) -> str:
    return digits[by:] + digits[:by]


# Which turn of a sale's (refund's, batch's, transfer's) digits is the id of which row.
PAYMENT, JOURNAL, FROM, TO, FEE = 5, 9, 13, 17, 21
RELEASE, RELEASE_JOURNAL, PENDING_OUT, AVAILABLE_IN = 1, 3, 5, 7
PAYOUT, MADE, MADE_OUT, MADE_IN = 9, 11, 13, 15
SENT, SENT_OUT, SENT_IN, LANDED, LANDED_OUT, LANDED_IN = 17, 19, 21, 23, 25, 27


class Books:
    """What every row is. `known` are the shops and customers made through the API."""

    def __init__(self, size: Size, known: dict, platform: dict[str, str], now: float):
        self.size, self.known, self.platform = size, known, platform
        self.now = now
        self.start = now - size.days * DAY
        self.busy = len(known["shops"])
        self._days = [
            datetime.fromtimestamp(self.start // DAY * DAY + d * DAY, UTC).strftime("%Y-%m-%d")
            for d in range(size.days + 3)
        ]

    def stamp(self, at: float) -> str:
        day, rest = divmod(at - self.start // DAY * DAY, DAY)
        minutes, seconds = divmod(rest, 60)
        return f"{self._days[int(day)]} {int(minutes) // 60:02}:{int(minutes) % 60:02}:{seconds:09.6f}+00"

    # -- who ----------------------------------------------------------------------

    def shop(self, s: int) -> str:
        return self.known["shops"][s]["id"] if s < self.busy else ids("shop", s)

    def shop_account(self, s: int, purpose: str) -> str:
        return self.known["shops"][s][purpose] if s < self.busy else ids(purpose, s)

    def buyer(self, b: int) -> str:
        return self.known["buyers"][b]["id"] if b < len(self.known["buyers"]) else ids("buyer", b)

    def wallet(self, b: int) -> str:
        return self.known["buyers"][b]["wallet"] if b < len(self.known["buyers"]) else ids("wallet", b)

    def wallet_account(self, b: int) -> str:
        return self.known["buyers"][b]["account"] if b < len(self.known["buyers"]) else ids("money", b)

    # -- what they did -------------------------------------------------------------

    @cached_property
    def first_sale(self) -> list[int]:
        """The number of each shop's first sale, and one past the last. A few shops sell a lot, most a little."""
        weights = [1 / (s + 10) ** 0.8 for s in range(1, self.size.shops)]
        rest = self.size.sales - int(self.size.sales * BUSIEST)
        scale, starts, total = rest / sum(weights), [0, int(self.size.sales * BUSIEST)], 0.0
        for weight in weights:
            total += weight * scale
            starts.append(starts[1] + round(total))
        return starts

    def batches(self, s: int) -> Iterator[Batch]:
        first, last = self.first_sale[s], self.first_sale[s + 1]
        period = DAY if s < self.busy else 7 * DAY
        for number, group in groupby(self._sales(s, first, last), key=lambda sale: (sale.at - self.start) // period):
            sales, end = list(group), self.start + (number + 1) * period
            net = sum(x.amount - x.fee - (x.amount if x.refund else 0) for x in sales)
            released = net > 0 and end < self.now - 2 * DAY
            paid_out = released and end < self.now - 2 * DAY - period
            yield Batch(ids("batch", f"{s}/{int(number)}"), end, sales, net, released, paid_out)

    def _sales(self, s: int, first: int, last: int) -> Iterator[Sale]:
        count, known = last - first, len(self.known["buyers"])
        pace = (self.size.days * DAY - 3600) / max(count, 1)
        regulars, home = max(20, count // 12), known + s * 7919
        others = self.size.buyers - known
        for i in range(count):
            digits = ids("sale", first + i)
            n = int(digits[:14], 16)
            amount = 300 + n % 2700
            chance = (n >> 16 & 0xFFFF) / 0x10000
            if s < self.busy and i % KNOWN_SALES == 0:
                turn_of = i // KNOWN_SALES
                buyer = 0 if turn_of % 10 == 0 else turn_of % known  # the first of them is out shopping every day
            else:  # the most loyal customers come much more often than the rest
                buyer = known + (home + int(chance * chance * regulars)) % others
            refund = ids("refund", first + i) if n >> 32 & 0xFFFF < 0x10000 // REFUNDS else ""
            at = self.start + (i + (n >> 40) / 0x10000) * pace
            yield Sale(digits, at, amount, amount * FEE_BPS // 10_000, buyer, refund)

    def transfer(self, t: int) -> tuple[str, float, int, int, int]:
        """(digits, when, from, to, amount)"""
        digits = ids("transfer", t)
        n, buyers = int(digits, 16), self.size.buyers
        source = n % buyers
        dest = (source + 1 + (n >> 40) % (buyers - 1)) % buyers
        return (
            digits,
            self.start + (n >> 80 & 0xFFFFFF) / 0x1000000 * self.size.days * DAY,
            source,
            dest,
            100 + n % 1900,
        )

    # -- what everybody has ----------------------------------------------------------

    def add_up(self, threads: int) -> None:
        """Walks through all of it once for the balances."""
        nobody = array("q", bytes(8 * self.size.buyers))
        shares = [(array("q", nobody), array("q", nobody), {}, Counter()) for _ in range(threads)]

        def share(t: int) -> None:
            came, went, shops, ours = shares[t]
            for s in range(t, self.size.shops, threads):
                pending = available = 0
                for batch in self.batches(s):
                    for sale in batch.sales:
                        went[sale.buyer] += sale.amount
                        ours["fee_revenue"] += sale.fee
                        if sale.refund:
                            came[sale.buyer] += sale.amount
                    if not batch.released:
                        pending += batch.net
                    elif batch.paid_out:
                        ours["stripe_available"] += batch.net
                    else:
                        available += batch.net
                shops[s] = (pending, available)
            for i in range(t, self.size.transfers, threads):
                _, _, source, dest, amount = self.transfer(i)
                went[source] += amount
                came[dest] += amount

        with ThreadPoolExecutor(threads) as ex:
            list(ex.map(share, range(threads)))
        self.shops = {s: held for part in shares for s, held in part[2].items()}
        self.ours = sum((part[3] for part in shares), Counter())
        # Everybody was given enough for all they ever spent, plus something to keep.
        self.given = array("q", (sum(x) + 2_000 + b * 7919 % 20_000 for b, x in enumerate(_zip(shares, 1))))
        moved = zip(self.given, _zip(shares, 0), _zip(shares, 1), strict=True)
        self.held = array("q", (given + sum(into) - sum(out) for given, into, out in moved))
        self.ours["test_funding"] = -sum(self.given)

    # -- the tables --------------------------------------------------------------------

    def rows(self, table: str, part: int) -> Iterator[str]:
        return getattr(self, TABLES[table][0])(part)

    def _shops_in(self, part: int) -> range:
        return range(part, self.size.shops, PARTS)

    def _new_shops_in(self, part: int) -> Iterator[int]:
        return (s for s in self._shops_in(part) if s >= self.busy)

    def _new_buyers_in(self, part: int) -> Iterator[int]:
        return (b for b in range(part, self.size.buyers, PARTS) if b >= len(self.known["buyers"]))

    def merchants(self, part: int) -> Iterator[str]:
        for s in self._new_shops_in(part):
            yield f"{self.shop(s)},Shop {s},290,{self.stamp(self.start)},30,{FEE_BPS},0\n"

    def accounts(self, part: int) -> Iterator[str]:
        at = self.stamp(self.start)
        for s in self._new_shops_in(part):
            for purpose in ("pending", "available", "payout_in_transit"):
                floor = "false" if purpose == "pending" else "true"
                yield f"{self.shop_account(s, purpose)},merchant,{self.shop(s)},{purpose},USD,{floor},{at}\n"
        for b in self._new_buyers_in(part):
            yield f"{self.wallet_account(b)},wallet,{self.wallet(b)},available,USD,true,{at}\n"

    def balances(self, part: int) -> Iterator[str]:
        at = self.stamp(self.now)
        for s in self._new_shops_in(part):
            for purpose, amount in zip(("pending", "available", "payout_in_transit"), (*self.shops[s], 0), strict=True):
                yield f"{self.shop_account(s, purpose)},{amount},1,{at}\n"
        for b in self._new_buyers_in(part):
            yield f"{self.wallet_account(b)},{self.held[b]},1,{at}\n"

    def wallets(self, part: int) -> Iterator[str]:
        at = self.stamp(self.start)
        for b in self._new_buyers_in(part):
            yield f"{self.wallet(b)},{self.buyer(b)},USD,{self.wallet_account(b)},ACTIVE,{at}\n"

    def buyers(self, part: int) -> Iterator[str]:
        at = self.stamp(self.start)
        for b in self._new_buyers_in(part):
            yield f"{self.buyer(b)},customer{b}@history.example,{at}\n"

    def profiles(self, part: int) -> Iterator[str]:
        at = self.stamp(self.start)
        for b in self._new_buyers_in(part):
            yield f"{self.buyer(b)},Customer,Number {b},US,1,{at},{at}\n"

    def tiers(self, part: int) -> Iterator[str]:
        at = self.stamp(self.start)
        for b in self._new_buyers_in(part):
            yield f"{self.buyer(b)},BASIC,{at}\n"

    def orders(self, part: int) -> Iterator[str]:
        for s in self._shops_in(part):
            shop = self.shop(s)
            for batch in self.batches(s):
                for x in batch.sales:
                    made, done = self.stamp(x.at), self.stamp(x.at + 9)
                    yield f"{x.ids},{shop},CAPTURE,{x.amount},USD,COMPLETED,,{made},{done}\n"

    def payments(self, part: int) -> Iterator[str]:
        for s in self._shops_in(part):
            for batch in self.batches(s):
                for x in batch.sales:
                    yield (
                        f"{turn(x.ids, PAYMENT)},{x.ids},WALLET,{self.wallet(x.buyer)},{x.amount},{x.fee},"
                        f"USD,SUCCEEDED,{turn(x.ids, JOURNAL)},{self.stamp(x.at + 9)}\n"
                    )

    def refunds(self, part: int) -> Iterator[str]:
        for s in self._shops_in(part):
            shop = self.shop(s)
            for batch in self.batches(s):
                for x in batch.sales:
                    if x.refund:
                        at = self.stamp(x.at + 3600)
                        yield (
                            f"{x.refund},{turn(x.ids, PAYMENT)},{x.ids},{x.amount},USD,SUCCEEDED,,"
                            f"{turn(x.refund, JOURNAL)},{at},{at},{shop}\n"
                        )

    def journals(self, part: int) -> Iterator[str]:
        for s in self._shops_in(part):
            for batch in self.batches(s):
                for x in batch.sales:
                    paid = turn(x.ids, PAYMENT)
                    yield f"{turn(x.ids, JOURNAL)},wallet_payment,payments.payment,{paid},{self.stamp(x.at + 9)}\n"
                    if x.refund:
                        at = self.stamp(x.at + 3600)
                        yield f"{turn(x.refund, JOURNAL)},wallet_refund,payments.refund,{x.refund},{at}\n"
                d = batch.ids
                if batch.released:
                    at = self.stamp(batch.end + 7200)
                    yield f"{turn(d, RELEASE_JOURNAL)},funds_release,funds.release,{turn(d, RELEASE)},{at}\n"
                if batch.paid_out:
                    for by, kind, later in (MADE, "initiated", 3), (SENT, "transferred", 4), (LANDED, "paid", 27):
                        at = self.stamp(batch.end + later * 3600)
                        yield f"{turn(d, by)},payout_{kind},funds.payout,{turn(d, PAYOUT)},{at}\n"
        for t in range(part, self.size.transfers, PARTS):
            digits, at, *_ = self.transfer(t)
            yield f"{turn(digits, JOURNAL)},p2p_transfer,wallet.transfer,{digits},{self.stamp(at)}\n"
        at = self.stamp(self.start)
        for b in range(part, self.size.buyers, PARTS):
            digits = ids("given", b)
            yield f"{turn(digits, JOURNAL)},test_funding,wallet.fund_for_test,{digits},{at}\n"

    def postings(self, part: int) -> Iterator[str]:
        ours, wallet = self.platform, self.wallet_account
        for s in self._shops_in(part):
            pending, available, moving = (
                self.shop_account(s, purpose) for purpose in ("pending", "available", "payout_in_transit")
            )
            for batch in self.batches(s):
                for x in batch.sales:
                    d, at = x.ids, self.stamp(x.at + 9)
                    journal = turn(d, JOURNAL)
                    yield (
                        f"{turn(d, FROM)},{journal},{wallet(x.buyer)},{-x.amount},USD,{at}\n"
                        f"{turn(d, TO)},{journal},{pending},{x.amount - x.fee},USD,{at}\n"
                        f"{turn(d, FEE)},{journal},{ours['fee_revenue']},{x.fee},USD,{at}\n"
                    )
                    if x.refund:
                        d, at = x.refund, self.stamp(x.at + 3600)
                        yield (
                            f"{turn(d, FROM)},{turn(d, JOURNAL)},{pending},{-x.amount},USD,{at}\n"
                            f"{turn(d, TO)},{turn(d, JOURNAL)},{wallet(x.buyer)},{x.amount},USD,{at}\n"
                        )
                moves = [(RELEASE_JOURNAL, PENDING_OUT, pending, AVAILABLE_IN, available, 2)] if batch.released else []
                if batch.paid_out:
                    moves += [
                        (MADE, MADE_OUT, available, MADE_IN, moving, 3),
                        (SENT, SENT_OUT, ours["connect_balances"], SENT_IN, ours["stripe_available"], 4),
                        (LANDED, LANDED_OUT, moving, LANDED_IN, ours["connect_balances"], 27),
                    ]
                for journal, out, source, into, dest, later in moves:
                    d, at = batch.ids, self.stamp(batch.end + later * 3600)
                    yield (
                        f"{turn(d, out)},{turn(d, journal)},{source},{-batch.net},USD,{at}\n"
                        f"{turn(d, into)},{turn(d, journal)},{dest},{batch.net},USD,{at}\n"
                    )
        for t in range(part, self.size.transfers, PARTS):
            d, when, source, dest, amount = self.transfer(t)
            journal, at = turn(d, JOURNAL), self.stamp(when)
            yield (
                f"{turn(d, FROM)},{journal},{wallet(source)},{-amount},USD,{at}\n"
                f"{turn(d, TO)},{journal},{wallet(dest)},{amount},USD,{at}\n"
            )
        at = self.stamp(self.start)
        for b in range(part, self.size.buyers, PARTS):
            d = ids("given", b)
            yield (
                f"{turn(d, FROM)},{turn(d, JOURNAL)},{ours['test_funding']},{-self.given[b]},USD,{at}\n"
                f"{turn(d, TO)},{turn(d, JOURNAL)},{wallet(b)},{self.given[b]},USD,{at}\n"
            )

    def transfers(self, part: int) -> Iterator[str]:
        for t in range(part, self.size.transfers, PARTS):
            d, at, source, dest, amount = self.transfer(t)
            yield (f"{d},{self.wallet(source)},{self.wallet(dest)},{amount},USD,{turn(d, JOURNAL)},{self.stamp(at)}\n")

    def releases(self, part: int) -> Iterator[str]:
        for s in self._shops_in(part):
            for x in self.batches(s):
                if x.released:
                    at = self.stamp(x.end + 7200)
                    journal = turn(x.ids, RELEASE_JOURNAL)
                    yield f"{turn(x.ids, RELEASE)},{self.shop(s)},{x.net},0,USD,{journal},{at}\n"

    def release_items(self, part: int) -> Iterator[str]:
        for s in self._shops_in(part):
            for batch in self.batches(s):
                if batch.released:
                    release = turn(batch.ids, RELEASE)
                    yield f"{turn(batch.ids, PENDING_OUT)},{release}\n"
                    for x in batch.sales:
                        yield f"{turn(x.ids, TO)},{release}\n"
                        if x.refund:
                            yield f"{turn(x.refund, FROM)},{release}\n"

    def payouts(self, part: int) -> Iterator[str]:
        for s in self._shops_in(part):
            shop = self.shop(s)
            for x in self.batches(s):
                if x.paid_out:
                    d = x.ids
                    payout, landed = turn(d, PAYOUT), self.stamp(x.end + 27 * 3600)
                    yield (
                        f"{payout},{shop},acct_history_{s},{x.net},USD,PAID,1,{turn(d, MADE)},tr_{payout},"
                        f"{turn(d, SENT)},{self.stamp(x.end + 4 * 3600)},po_{payout},{turn(d, LANDED)},{landed},"
                        f"{self.stamp(x.end + 3 * 3600)},{landed}\n"
                    )

    def payout_items(self, part: int) -> Iterator[str]:
        for s in self._shops_in(part):
            for x in self.batches(s):
                if x.paid_out:
                    d = x.ids
                    yield f"{turn(d, AVAILABLE_IN)},{turn(d, PAYOUT)},{turn(d, RELEASE_JOURNAL)},{x.net}\n"


def _zip(shares: list, which: int) -> Iterator[tuple[int, ...]]:
    return zip(*(part[which] for part in shares), strict=True)


# In an order that never points at a row that is not there yet.
TABLES = {
    "onboarding.merchants": ("merchants", "id, name, fee_bps, created_at, fee_fixed, wallet_fee_bps, wallet_fee_fixed"),
    "identity.buyer_accounts": ("buyers", "buyer_id, email, created_at"),
    "identity.buyer_profiles": (
        "profiles",
        "buyer_id, first_name, last_name, country, version, created_at, updated_at",
    ),
    "identity.buyer_tiers": ("tiers", "buyer_id, tier, decided_at"),
    "ledger.ledger_accounts": ("accounts", "id, owner_type, owner_id, purpose, currency, non_negative, created_at"),
    "ledger.balances": ("balances", "ledger_account_id, amount, version, updated_at"),
    "wallet.wallets": ("wallets", "id, owner_id, currency, ledger_account_id, status, created_at"),
    "ledger.journals": ("journals", "id, kind, reference_type, reference_id, created_at"),
    "ledger.postings": ("postings", "id, journal_id, ledger_account_id, amount, currency, created_at"),
    "orders.orders": (
        "orders",
        "id, merchant_id, intent, amount, currency, status, merchant_reference, created_at, completed_at",
    ),
    "payments.payments": (
        "payments",
        "id, order_id, method, wallet_id, amount, fee, currency, status, journal_id, created_at",
    ),
    "payments.refunds": (
        "refunds",
        "id, payment_id, order_id, amount, currency, status, reason, journal_id, created_at, completed_at, merchant_id",
    ),
    "wallet.transfers": ("transfers", "id, from_wallet_id, to_wallet_id, amount, currency, journal_id, created_at"),
    "funds.releases": ("releases", "id, merchant_id, amount, reserved, currency, journal_id, created_at"),
    "funds.release_items": ("release_items", "posting_id, release_id"),
    "funds.payouts": (
        "payouts",
        "id, merchant_id, stripe_account_id, amount, currency, status, component_count, journal_id, "
        "stripe_transfer_id, transfer_journal_id, transferred_at, stripe_payout_id, settle_journal_id, paid_at, "
        "created_at, updated_at",
    ),
    "funds.payout_items": ("payout_items", "posting_id, payout_id, journal_id, amount"),
}


def serve(books: Books, host: str) -> ThreadingHTTPServer:
    """Answers GET /<table>/<part>.csv, written as it is read."""

    class Handler(BaseHTTPRequestHandler):
        def do_GET(self) -> None:
            _, table, part = self.path.split("/")
            self.send_response(200)
            self.send_header("Content-Type", "text/csv")
            self.end_headers()
            with suppress(ConnectionError):  # the server first opens every file for a look, and hangs up
                self._write(table, int(part.removesuffix(".csv")))

        def _write(self, table: str, part: int) -> None:
            lines: list[str] = []
            for row in books.rows(table, part):
                lines.append(row)
                if len(lines) == 5_000:
                    self.wfile.write("".join(lines).encode())
                    lines.clear()
            self.wfile.write("".join(lines).encode())

        def log_message(self, *_: object) -> None:
            pass

    server = ThreadingHTTPServer((host, 0), Handler)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    return server


def write(db_url: str, books: Books, host: str, threads: int) -> None:
    began = time.perf_counter()
    books.add_up(threads)
    print(f"worked out who has what in {time.perf_counter() - began:.0f} s", flush=True)
    port = serve(books, host).server_address[1]
    with psycopg.connect(db_url, autocommit=True) as conn:
        for table, (_, columns) in TABLES.items():
            began = time.perf_counter()
            files = [f"http://{host}:{port}/{table}/{part}.csv" for part in range(PARTS)]
            job = conn.execute(
                f"IMPORT INTO {table} ({columns}) CSV DATA ({', '.join(['%s'] * PARTS)}) WITH nullif = '\\N'", files
            ).fetchone()
            print(f"{table}: {job[3]:,} rows in {time.perf_counter() - began:.0f} s", flush=True)
        _credit_the_known(conn, books)


def _credit_the_known(conn: psycopg.Connection, books: Books) -> None:
    """The accounts that were there before get what their history brought."""
    changes = [(books.held[b], buyer["account"]) for b, buyer in enumerate(books.known["buyers"])]
    for s, shop in enumerate(books.known["shops"]):
        pending, available = books.shops[s]
        changes += [(pending, shop["pending"]), (available, shop["available"])]
    changes += [(amount, books.platform[purpose]) for purpose, amount in books.ours.items()]
    with conn.transaction(), conn.cursor() as cur:
        cur.executemany(
            "UPDATE ledger.balances SET amount = amount + %s, version = version + 1 WHERE ledger_account_id = %s",
            changes,
        )


def make_known(core: Core, edge: Edge, conn: psycopg.Connection, buyers: int, shops: int) -> dict:
    """The shops and customers somebody can sign in as, made the ordinary way."""
    world = World.build(core, edge, buyers, 0, 0, threads=16)
    owned = [shop for _ in range(-(-shops // ORGS_PER_OWNER)) for shop in open_shops(core, edge, world.actor)]
    people = []
    for buyer in world.buyers:
        (account,) = conn.execute(
            "SELECT ledger_account_id::STRING FROM wallet.wallets WHERE id = %s", (buyer.wallet,)
        ).fetchone()
        people.append({**asdict(buyer), "account": account})
    return {
        "buyers": people,
        "shops": [
            {**asdict(shop), "key": core.create_api_key(shop.id), **shop_accounts(conn, shop.id)}
            for shop in owned[:shops]
        ],
    }


def run(core: Core, edge: Edge, db_url: str, size: Size, host: str, threads: int, path: Path) -> None:
    with psycopg.connect(db_url, autocommit=True) as conn:
        known = make_known(core, edge, conn, buyers=100, shops=20)
        platform = platform_accounts(conn)
    books = Books(size, known, platform, time.time())
    write(db_url, books, host, threads)
    path.write_text(json.dumps({"size": asdict(size), "now": books.now, **known}, indent=1))


def platform_accounts(conn: psycopg.Connection) -> dict[str, str]:
    return dict(
        conn.execute(
            "SELECT purpose, id::STRING FROM ledger.ledger_accounts WHERE owner_type = 'platform' AND currency = 'USD'"
        ).fetchall()
    )


def shop_accounts(conn: psycopg.Connection, shop: str) -> dict[str, str]:
    """A shop opens its accounts as it needs them; these need them now."""
    found = {}
    for purpose in ("pending", "available", "payout_in_transit"):
        conn.execute(
            """WITH made AS (
                 INSERT INTO ledger.ledger_accounts (owner_type, owner_id, purpose, currency, non_negative)
                 VALUES ('merchant', %s, %s, 'USD', %s)
                 ON CONFLICT (owner_type, owner_id, purpose, currency) DO NOTHING RETURNING id)
               INSERT INTO ledger.balances (ledger_account_id) SELECT id FROM made""",
            (shop, purpose, purpose != "pending"),
        )
        (found[purpose],) = conn.execute(
            """SELECT id::STRING FROM ledger.ledger_accounts
                WHERE owner_type = 'merchant' AND owner_id = %s AND purpose = %s AND currency = 'USD'""",
            (shop, purpose),
        ).fetchone()
    return found


def load(path: Path) -> dict:
    return json.loads(path.read_text())
