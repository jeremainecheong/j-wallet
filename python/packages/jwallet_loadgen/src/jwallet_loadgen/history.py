"""Years of books: millions of customers and tens of millions of payments, written straight into the tables.

Making 40 million payments through the API would take days. Here everything that happened is worked out first, as a
few arrays of numbers (commerce.py says how people shop), and CockroachDB then asks this process for the tables as
CSV (IMPORT INTO) and builds the indexes as it reads.

The books are as core would have left them. People top up by card, pay shops from their wallets or by card, and send
each other money. Some sales are refunded, some card payments disputed, stamp cards fill up and get used, and shops
are paid out every day they sold something. Every journal sums to zero, every balance is the sum of its postings,
and no wallet was below zero at any moment. `jwallet-loadgen books` confirms the first two afterwards.

A few shops and customers are made through the API first, so that somebody can sign in as them. They get the longest
histories.
"""

import json
import threading
import time
from collections.abc import Callable, Iterator
from concurrent.futures import ThreadPoolExecutor
from contextlib import suppress
from dataclasses import asdict, dataclass
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

import numpy as np
import psycopg

from . import commerce
from .columns import DAY, Calendar, chance, fixed, ids, line, mix, table, whole
from .core import Core
from .edge import Edge, World
from .shops import ORGS_PER_OWNER, open_shops

PARTS = 16  # files per table
ROWS = 100_000  # worked out at once
AT_ONCE = 2  # tables
# CockroachDB loads at a crawl so that customers do not notice. Here there are none yet. Put back afterwards.
IN_A_HURRY = {
    "bulkio.import.elastic_control.enabled": "false",
    "bulkio.ingest.sst_batcher_elastic_control.enabled": "false",
    "kvadmission.elastic_control_bulk_low_priority.enabled": "false",
    "bulkio.import.row_count_validation.mode": "'off'",
}
WALLET_BPS, CARD_BPS, CARD_FIXED = 150, 290, 30
BUSIEST = 0.05  # of all sales, at the first shop
KNOWN_SALES = 50  # at a busy shop, one sale in this many goes to someone we can sign in as
CARDS = 0.12  # of sales, where there is no stamp card
GUESTS = 0.5  # of card payments, by somebody without an account
DISPUTES = 0.004  # of card payments
DISPUTE_FEE = 1_500
PURPOSES = ("pending", "available", "payout_in_transit", "held", "rewards")
MAY_OWE = ("pending", "rewards")
PLATFORM = (
    "fee_revenue",
    "stripe_pending",
    "stripe_available",
    "connect_balances",
    "refund_in_transit",
    "disputes_outstanding",
)
HOUR = 3600
LOTS = 1 << 62
EXPIRY = 730  # days until stamps lapse


@dataclass(frozen=True)
class Size:
    buyers: int
    sales: int
    shops: int
    transfers: int
    days: int


@dataclass(frozen=True)
class Journals:
    """Many journals of one kind. `legs` says for some of them which account got how much."""

    kind: str
    about: str  # what they refer to
    ref: str  # and the kind of id that has
    numbers: np.ndarray | range
    at: np.ndarray
    legs: Callable[[slice], list[tuple[np.ndarray | int, np.ndarray]]]


class Books:
    """Everything that happened. `known` are the shops and customers made through the API."""

    def __init__(self, size: Size, known: dict, platform: dict[str, str], now: float):
        self.size, self.known, self.platform = size, known, platform
        self.busy, self.friends = len(known["shops"]), len(known["buyers"])
        self.now = int(now)
        self.start = self.now // DAY * DAY - size.days * DAY
        self.end = self.now - self.start
        self.calendar = Calendar(self.start, size.days + EXPIRY + 3)
        self.shops = commerce.Shops(size.shops, self.busy, size.sales, size.days, BUSIEST)
        self._accounts()
        self._sales()
        self._stamps()
        self._after_the_sale()
        self._transfers()
        self._top_ups()
        self._releases()
        self.journals = list(self._journals())
        self._balances()

    # -- who ---------------------------------------------------------------------------------

    def _accounts(self) -> None:
        """Ids as text for everybody, and one list of all ledger accounts: wallets, then shops by purpose, then ours."""
        shops, buyers = np.arange(self.size.shops), np.arange(self.size.buyers)
        known = self.known
        self.shop_id = _with(ids("shop", shops), [s["id"] for s in known["shops"]])
        self.buyer_id = _with(ids("buyer", buyers), [b["id"] for b in known["buyers"]])
        self.wallet_id = _with(ids("wallet", buyers), [b["wallet"] for b in known["buyers"]])
        wallets = _with(ids("money", buyers), [b["account"] for b in known["buyers"]])
        theirs = [_with(ids(p, shops), [s[p] for s in known["shops"]]) for p in PURPOSES]
        ours = fixed([self.platform[p] for p in PLATFORM])
        self.account_id = np.concatenate([wallets, *theirs, ours])

    def shop_account(self, shop: np.ndarray, purpose: str) -> np.ndarray:
        return self.size.buyers + PURPOSES.index(purpose) * self.size.shops + shop

    def ours(self, purpose: str) -> int:
        return self.size.buyers + len(PURPOSES) * self.size.shops + PLATFORM.index(purpose)

    # -- what they did -------------------------------------------------------------------------

    def _sales(self) -> None:
        shops, size = self.shops, self.size
        days = size.days + 1  # the last one is today
        # How much of each day has passed where the shop is; only the last two can be less than all of it.
        passed = np.clip((self.end - 60 - shops.offset[:, None] - np.arange(days) * DAY) / DAY, 0, 1).astype(np.float32)
        self.shop, when = commerce.moments(shops, commerce.pace(shops, self.start, days) * passed, passed)
        self.at = (when + shops.offset[self.shop]).astype(np.int32)
        n = len(self.shop)
        self.amount = np.empty(n, np.int32)
        self.buyer = np.empty(n, np.int32)
        for lo in range(0, n, 1_000_000):
            some = self.shop[lo : lo + 1_000_000]
            self.amount[lo : lo + len(some)] = commerce.prices(shops, some, lo)
            others = commerce.customers(shops, some, lo, size.buyers - self.friends)
            self.buyer[lo : lo + len(some)] = self.friends + others
        busy = np.arange(0, np.searchsorted(self.shop, self.busy), KNOWN_SALES)
        turn = np.arange(len(busy))
        # The first of them is out shopping every day: the longest history a page may have to show.
        self.buyer[busy] = np.where(turn % 10 == 0, 0, turn % self.friends)
        number = np.arange(n)
        self.card = (chance(number, "card") < CARDS) & ~shops.stamps[self.shop]
        self.card[busy] = False

    def _stamps(self) -> None:
        """Visits to shops with a stamp card: every tenth fills it, and the one after that uses the reward."""
        shops, n = self.shops, len(self.shop)
        self.used, self.earned = np.zeros(n, np.int32), np.zeros(n, np.int32)
        self.visits = np.flatnonzero(shops.stamps[self.shop])
        person = self.shop[self.visits].astype(np.int64) * self.size.buyers + self.buyer[self.visits]
        order = np.argsort(person, kind="stable")  # sales are in order of time already
        self.members, first, self.member_visits = np.unique(person[order], return_index=True, return_counts=True)
        member = np.repeat(np.arange(len(self.members)), self.member_visits)
        number = np.arange(len(order)) - np.repeat(first, self.member_visits) + 1
        self.member, self.visit = np.empty(len(order), np.int32), np.empty(len(order), np.int32)
        self.member[order], self.visit[order] = member, number
        self.last_visit = self.at[self.visits[order[first + self.member_visits - 1]]]
        self.first_visit = self.at[self.visits[order[first]]]
        reward = shops.reward[self.shop[self.visits]].astype(np.int32)
        self.earned[self.visits] = np.where(self.visit % commerce.STAMPS == 0, reward, 0)
        self.used[self.visits] = np.where((self.visit % commerce.STAMPS == 1) & (self.visit > 1), reward, 0)
        self.amount = np.where(self.used > 0, np.maximum(self.amount, self.used + commerce.LEAST), self.amount)

    def _after_the_sale(self) -> None:
        """Fees, refunds and disputes."""
        n = np.arange(len(self.shop))
        paid = (self.amount - self.used).astype(np.int64)
        by_card = np.minimum((paid * CARD_BPS + 5_000) // 10_000 + CARD_FIXED, paid)
        self.fee = np.where(self.card, by_card, (paid * WALLET_BPS + 5_000) // 10_000).astype(np.int32)

        stamped = self.shops.stamps[self.shop]
        rate = np.array([t.refunds for t in commerce.TRADES])[self.shops.trade[self.shop]]
        later = self.at + 600 + (-np.log(1 - chance(n, "refund when")) * 2.5 * DAY).astype(np.int64)
        # At a shop with a stamp card only part comes back, so that the visit still counts.
        left = paid - commerce.LEAST
        might = np.where(stamped, (left > 100) & (self.used == 0) & (self.earned == 0), True)
        self.refunds = np.flatnonzero((chance(n, "refund") < rate) & (later < self.end - 60) & might)
        some = chance(self.refunds, "refund part")
        whole_thing = paid[self.refunds]
        part = np.maximum((whole_thing * (0.15 + 0.7 * some)).astype(np.int64), 1)
        full = (chance(self.refunds, "refund all") < 0.7) & ~stamped[self.refunds]
        self.refund_amount = np.where(full, whole_thing, np.minimum(part, np.where(stamped, left, paid)[self.refunds]))
        self.refund_at = later[self.refunds]

        opened = self.at + ((4 + 56 * chance(n, "dispute when")) * DAY).astype(np.int64)
        disputed = self.card & (chance(n, "dispute") < DISPUTES) & (opened < self.end - DAY)
        disputed[self.refunds] = False
        self.disputes = np.flatnonzero(disputed)
        self.dispute_at = opened[self.disputes]
        self.closed_at = self.dispute_at + ((20 + 45 * chance(self.disputes, "dispute over")) * DAY).astype(np.int64)
        over = self.closed_at < self.end - DAY
        won = chance(self.disputes, "dispute won") < 0.35
        self.won, self.lost = np.flatnonzero(over & won), np.flatnonzero(over & ~won)
        self.dispute_open = np.flatnonzero(~over)

    def _transfers(self) -> None:
        n = np.arange(self.size.transfers)
        buyers = self.size.buyers
        self.source = (mix(n, "from") % np.uint64(buyers)).astype(np.int32)
        # Mostly to somebody of the same dozen or so.
        friend = mix(self.source.astype(np.int64) * 12 + (chance(n, "friend") * 12).astype(np.int64), "to")
        self.dest = ((self.source + 1 + (friend % np.uint64(buyers - 1)).astype(np.int64)) % buyers).astype(np.int32)
        usual = np.array([500, 1000, 1500, 2000, 2500, 4000, 5000, 7500, 10000, 20000])
        odd = 300 + (chance(n, "share of a bill") ** 2 * 6_000).astype(np.int64)
        round_sum = usual[(chance(n, "sum") ** 1.6 * len(usual)).astype(int)]
        self.sent = np.where(chance(n, "round") < 0.6, round_sum, odd)
        self.sent_at = (HOUR + chance(n, "sent") * (self.end - 2 * HOUR)).astype(np.int64)

    def _top_ups(self) -> None:
        """Whenever a wallet has too little for what comes next, its owner first adds money by card, as much as usual.

        Money that comes in from refunds and friends is left out of the reckoning, so nobody can be short of it."""
        wallet = np.flatnonzero(~self.card)
        who = np.concatenate([self.buyer[wallet], self.source]).astype(np.int64)
        spent = np.concatenate([(self.amount - self.used)[wallet].astype(np.int64), self.sent])
        order = np.argsort(who << 32 | np.concatenate([self.at[wallet], self.sent_at]), kind="stable")
        who, spent = who[order], spent[order]
        total = np.cumsum(spent)
        starts = np.flatnonzero(np.diff(who, prepend=-1))
        before = np.zeros(self.size.buyers, np.int64)
        before[who[starts]] = total[starts] - spent[starts]
        all_of_it = np.bincount(who, spent, self.size.buyers)
        sums = np.array([2_000, 5_000, 10_000, 20_000, 30_000, 50_000, 100_000])
        usual = sums[np.searchsorted(sums, all_of_it / 2).clip(max=len(sums) - 1)][who]
        needed = -((before[who] - total) // usual)  # rounded up
        had = np.where(np.diff(who, prepend=-1) != 0, 0, np.concatenate([[0], needed[:-1]]))
        more = np.flatnonzero(needed > had)
        self.topped = who[more].astype(np.int32)
        self.topup = (needed - had)[more] * usual[more]
        when = np.concatenate([self.at[wallet], self.sent_at])[order[more]]
        self.topup_at = np.maximum(when - 60 - (chance(more, "early") * 1_800).astype(np.int64), 60)

    def _releases(self) -> None:
        """What a shop took in a day is its own to pay out the next, unless it gave back more: then that waits."""
        shops, days = self.size.shops, self.size.days + 1
        net = np.zeros(shops * days, np.int64)
        for shop, at, amount in self._pending():
            net += np.bincount(shop.astype(np.int64) * days + at // DAY, amount, shops * days).astype(np.int64)
        net = net.reshape(shops, days)
        day_end = (np.arange(days) + 1) * DAY + 2 * HOUR
        held = np.zeros(shops, np.int64)
        released = np.zeros((shops, days), np.int64)
        for d in range(days):
            held += net[:, d]
            now = held > (0 if day_end[d] < self.end - 2 * DAY else LOTS)
            released[now, d] = held[now]
            held[now] = 0
        self.release_shop, self.release_day = np.nonzero(released)
        self.released = released[self.release_shop, self.release_day]
        self.release_at = day_end[self.release_day]
        self.paid_out = np.flatnonzero(self.release_at + 26 * HOUR < self.end)
        # Which release what happened at a shop on a day went into, or -1.
        last = np.cumsum(released > 0, axis=1)
        before = np.concatenate([[0], np.cumsum(last[:, -1])[:-1]])
        number = before[:, None] + last - (released > 0)
        self.release_of = np.where(number < (before + last[:, -1])[:, None], number, -1).ravel()

    def _pending(self) -> Iterator[tuple[np.ndarray, np.ndarray, np.ndarray]]:
        """All that a shop is owed or owes before it is released: (shop, when, how much)."""
        yield self.shop, self.at, self.amount - self.fee
        earned = np.flatnonzero(self.earned)
        yield self.shop[earned], self.at[earned], -self.earned[earned]
        yield self.shop[self.refunds], self.refund_at, -self.refund_amount
        shop, amount = self.shop[self.disputes], self.amount[self.disputes]
        yield shop, self.dispute_at, -amount - DISPUTE_FEE
        yield shop[self.won], self.closed_at[self.won], amount[self.won]

    def _release_for(self, shop: np.ndarray, at: np.ndarray) -> np.ndarray:
        return self.release_of[shop.astype(np.int64) * (self.size.days + 1) + at // DAY]

    # -- the ledger ------------------------------------------------------------------------------

    def _journals(self) -> Iterator[Journals]:
        """Every journal there is. Whatever touches a shop's pending account does so with its first leg."""
        acc, ours = self.shop_account, self.ours
        every = np.arange(len(self.shop))

        def sale(kind: str, which: np.ndarray, payer: Callable) -> Journals:
            def legs(s: slice) -> list:
                n = which[s]
                shop, paid = self.shop[n], self.amount[n] - self.used[n]
                return [
                    (acc(shop, "pending"), self.amount[n] - self.fee[n]),
                    (payer(n), -paid),
                    (ours("fee_revenue"), self.fee[n]),
                    (acc(shop, "rewards"), -self.used[n]),
                ]

            return Journals(kind, "payments.payment", "payment", which, self.at[which] + 9, legs)

        yield sale("wallet_payment", every[~self.card], lambda n: self.buyer[n])
        yield sale("card_capture", every[self.card], lambda n: ours("stripe_pending"))

        def simple(kind: str, about: str, ref: str, numbers, at, source, dest, amount) -> Journals:  # noqa: ANN001
            def legs(s: slice) -> list:
                return [(_some(source, s), -amount[s]), (_some(dest, s), amount[s])]

            return Journals(kind, about, ref, numbers, at, legs)

        n = np.flatnonzero(self.earned)
        shop = self.shop[n]
        yield simple(
            "reward_earned",
            "payments.payment",
            "payment",
            n,
            self.at[n] + 9,
            acc(shop, "pending"),
            acc(shop, "rewards"),
            self.earned[n],
        )

        card = self.card[self.refunds]
        for kind, which in ("wallet_refund", np.flatnonzero(~card)), ("card_refund_requested", np.flatnonzero(card)):
            n = self.refunds[which]
            back = self.buyer[n] if kind == "wallet_refund" else ours("refund_in_transit")
            yield simple(
                kind,
                "payments.refund",
                "refund",
                n,
                self.refund_at[which],
                acc(self.shop[n], "pending"),
                back,
                self.refund_amount[which],
            )
        self.card_refunds = which
        yield simple(
            "card_refund_succeeded",
            "payments.refund",
            "refund",
            n,
            self.refund_at[which] + 40,
            ours("refund_in_transit"),
            ours("stripe_pending"),
            self.refund_amount[which],
        )

        n, at = self.disputes, self.dispute_at
        shop, amount = self.shop[n], self.amount[n].astype(np.int64)
        fee = np.full(len(n), DISPUTE_FEE)
        won, lost, closed = self.won, self.lost, self.closed_at
        steps = [
            ("funds_hold", "funds.hold", "hold", slice(None), at, acc(shop, "pending"), acc(shop, "held"), amount),
            (
                "dispute_withdrawal",
                "cases.dispute",
                "dispute",
                slice(None),
                at,
                ours("disputes_outstanding"),
                ours("stripe_available"),
                amount,
            ),
            (
                "dispute_fee",
                "cases.dispute",
                "dispute",
                slice(None),
                at,
                acc(shop, "pending"),
                ours("stripe_available"),
                fee,
            ),
            (
                "dispute_reinstatement",
                "cases.dispute",
                "dispute",
                won,
                closed,
                ours("stripe_available"),
                ours("disputes_outstanding"),
                amount,
            ),
            (
                "dispute_loss",
                "funds.hold",
                "hold",
                lost,
                closed,
                acc(shop, "held"),
                ours("disputes_outstanding"),
                amount,
            ),
        ]
        for kind, about, ref, which, at, source, dest, amounts in steps:
            yield simple(
                kind, about, ref, n[which], at[which], _some(source, which), _some(dest, which), amounts[which]
            )

        back, held, sums = acc(shop[won], "pending"), acc(shop[won], "held"), amount[won]

        def given_back(s: slice) -> list:
            return [(back[s], sums[s]), (held[s], -sums[s])]

        yield Journals("funds_hold_release", "funds.hold", "hold", n[won], closed[won], given_back)

        n, shop, at = np.arange(len(self.released)), self.release_shop, self.release_at
        yield simple(
            "funds_release",
            "funds.release",
            "release",
            n,
            at,
            acc(shop, "pending"),
            acc(shop, "available"),
            self.released,
        )
        n = self.paid_out
        shop, at, amount = shop[n], at[n], self.released[n]
        yield simple(
            "payout_initiated",
            "funds.payout",
            "payout",
            n,
            at + HOUR,
            acc(shop, "available"),
            acc(shop, "payout_in_transit"),
            amount,
        )
        yield simple(
            "payout_transferred",
            "funds.payout",
            "payout",
            n,
            at + 2 * HOUR,
            ours("connect_balances"),
            ours("stripe_available"),
            amount,
        )
        yield simple(
            "payout_paid",
            "funds.payout",
            "payout",
            n,
            at + 25 * HOUR,
            acc(shop, "payout_in_transit"),
            ours("connect_balances"),
            amount,
        )
        yield simple(
            "p2p_transfer",
            "wallet.transfer",
            "transfer",
            np.arange(len(self.sent)),
            self.sent_at,
            self.source,
            self.dest,
            self.sent,
        )
        yield simple(
            "card_topup",
            "wallet.topup",
            "topup",
            np.arange(len(self.topup)),
            self.topup_at,
            ours("stripe_pending"),
            self.topped,
            self.topup,
        )

    def _balances(self) -> None:
        """Adds up all postings, account by account."""
        accounts = len(self.account_id)
        self.held = np.zeros(accounts, np.int64)
        self.entries = 0
        for some in self.journals:
            for lo in range(0, len(some.numbers), 5_000_000):
                for account, amount in some.legs(slice(lo, lo + 5_000_000)):
                    self.entries += int(np.count_nonzero(amount))
                    if isinstance(account, int):
                        self.held[account] += int(amount.sum(dtype=np.int64))
                    else:
                        self.held += np.bincount(account, amount, accounts).astype(np.int64)

    # -- the tables --------------------------------------------------------------------------------

    def rows(self, name: str, part: int) -> Iterator[bytes]:
        return getattr(self, TABLES[name][0])(part)

    def _stamp(self, seconds: np.ndarray, numbers: np.ndarray) -> np.ndarray:
        return self.calendar.stamp(seconds, numbers)

    def _long_ago(self, count: int) -> str:
        return bytes(self._stamp(np.zeros(1, int), np.zeros(1, int))[0]).decode()

    def merchants(self, part: int) -> Iterator[bytes]:
        names = self.shops.names()
        lines = []
        for s in _mine(np.arange(self.busy, self.size.shops), part):
            at = bytes(self._stamp(self.shops.opened[s : s + 1] * DAY, np.array([s]))[0]).decode()
            program = _text(ids("program", np.array([s]))) if self.shops.stamps[s] else r"\N"
            zone = commerce.ZONES[self.shops.zone[s]][0]
            lines.append(
                f"{_text(self.shop_id[s : s + 1])},{names[s]},{CARD_BPS},{CARD_FIXED},{WALLET_BPS},0,"
                f"{program},{zone},{at}\n"
            )
        yield "".join(lines).encode()

    def programs(self, part: int) -> Iterator[bytes]:
        n = _mine(np.flatnonzero(self.shops.stamps), part)
        at = self._stamp(self.shops.opened[n] * DAY, n)
        yield table(
            len(n),
            ids("program", n),
            self.shop_id[n],
            "STAMPS,USD",
            str(commerce.STAMPS),
            whole(self.shops.reward[n]),
            f"{commerce.LEAST},24,history",
            at,
        )

    def _opened(self) -> np.ndarray:
        """The accounts that are not there yet: wallets, and those of shops that need them."""
        shops = np.arange(self.busy, self.size.shops)
        disputed = np.unique(self.shop[self.disputes])
        need = {"held": disputed[disputed >= self.busy], "rewards": np.flatnonzero(self.shops.stamps)}
        theirs = [self.shop_account(need.get(p, shops), p) for p in PURPOSES]
        return np.concatenate([np.arange(self.friends, self.size.buyers), *theirs])

    def accounts(self, part: int) -> Iterator[bytes]:
        at = self._long_ago(1)
        n = _mine(self._opened(), part)
        for some in _chunks(n[n < self.size.buyers]):
            yield table(len(some), self.account_id[some], "wallet", self.wallet_id[some], "available,USD,true", at)
        theirs = n[n >= self.size.buyers]
        purpose, shop = np.divmod(theirs - self.size.buyers, self.size.shops)
        for p, name in enumerate(PURPOSES):
            of = purpose == p
            floor = "false" if name in MAY_OWE else "true"
            yield table(
                int(of.sum()),
                self.account_id[theirs[of]],
                "merchant",
                self.shop_id[shop[of]],
                f"{name},USD,{floor}",
                at,
            )

    def balances(self, part: int) -> Iterator[bytes]:
        for some in _chunks(_mine(self._opened(), part)):
            at = self._stamp(np.full(len(some), self.end), some)
            yield table(len(some), self.account_id[some], whole(self.held[some]), "1", at)

    def _new_buyers(self, part: int) -> Iterator[np.ndarray]:
        return _chunks(_mine(np.arange(self.friends, self.size.buyers), part))

    def wallets(self, part: int) -> Iterator[bytes]:
        at = self._long_ago(1)
        for b in self._new_buyers(part):
            yield table(len(b), self.wallet_id[b], self.buyer_id[b], "USD", self.account_id[b], "ACTIVE", at)

    def buyers(self, part: int) -> Iterator[bytes]:
        at = self._long_ago(1)
        for some in self._new_buyers(part):
            who = self.buyer_id[some].tobytes().decode()
            yield "".join(
                f"{who[i * 32 : i * 32 + 32]},{_email(b)},{at}\n" for i, b in enumerate(some.tolist())
            ).encode()

    def profiles(self, part: int) -> Iterator[bytes]:
        at = self._long_ago(1)
        for some in self._new_buyers(part):
            who = self.buyer_id[some].tobytes().decode()
            lines = []
            for i, b in enumerate(some.tolist()):
                first, last = _name(b)
                lines.append(f"{who[i * 32 : i * 32 + 32]},{first},{last},US,1,{at},{at}\n")
            yield "".join(lines).encode()

    def tiers(self, part: int) -> Iterator[bytes]:
        at = self._long_ago(1)
        for b in self._new_buyers(part):
            yield table(len(b), self.buyer_id[b], "BASIC", at)

    def orders(self, part: int) -> Iterator[bytes]:
        for n in _chunks(_part(len(self.shop), part)):
            made, done = self._stamp(self.at[n], n), self._stamp(self.at[n] + 9, n)
            yield table(
                len(n),
                ids("order", n),
                self.shop_id[self.shop[n]],
                "CAPTURE",
                whole(self.amount[n]),
                "USD,COMPLETED,",
                made,
                done,
            )

    def attempts(self, part: int) -> Iterator[bytes]:
        for n in _chunks(_part(len(self.shop), part)):
            n = n[self.card[n]]
            guest = chance(n, "guest") < GUESTS
            for some, who in (n[guest], r"\N"), (n[~guest], None):
                at, done = self._stamp(self.at[some], some), self._stamp(self.at[some] + 9, some)
                yield table(
                    len(some),
                    ids("attempt", some),
                    "ORDER",
                    ids("order", some),
                    r"\N",
                    whole(self.amount[some]),
                    _named("pm_", some),
                    _named("pi_", some),
                    at,
                    done,
                    who or self.buyer_id[self.buyer[some]],
                    "USD,automatic,CAPTURED",
                )
        for n in _chunks(_part(len(self.topup), part)):
            b = self.topped[n]
            at = self._stamp(self.topup_at[n], n)
            yield table(
                len(n),
                ids("topup attempt", n),
                r"TOPUP,\N",
                self.wallet_id[b],
                whole(self.topup[n]),
                _named("pm_", b),
                _named("pi_top", n),
                at,
                at,
                self.buyer_id[b],
                "USD,automatic,CAPTURED",
            )

    def payments(self, part: int) -> Iterator[bytes]:
        for n in _chunks(_part(len(self.shop), part)):
            for card in False, True:
                some = n[self.card[n] == card]
                kind = "card_capture" if card else "wallet_payment"
                by = (
                    [r"CARD,\N", ids("attempt", some), _named("pi_", some), _named("ch_", some)]
                    if card
                    else ["WALLET", self.wallet_id[self.buyer[some]], r"\N,\N,\N"]
                )
                yield table(
                    len(some),
                    ids("payment", some),
                    ids("order", some),
                    *by,
                    whole(self.amount[some]),
                    whole(self.fee[some]),
                    whole(self.used[some]),
                    "USD,SUCCEEDED",
                    ids(kind, some),
                    self._stamp(self.at[some] + 9, some),
                )

    def refund_rows(self, part: int) -> Iterator[bytes]:
        for i in _chunks(_part(len(self.refunds), part)):
            for card in False, True:
                some = i[self.card[self.refunds[i]] == card]
                n = self.refunds[some]
                at = self._stamp(self.refund_at[some], n)
                done = self._stamp(self.refund_at[some] + 40, n) if card else at
                more = [ids("card_refund_succeeded", n), _named("re_", n)] if card else [r"\N,\N"]
                kind = "card_refund_requested" if card else "wallet_refund"
                yield table(
                    len(n),
                    ids("refund", n),
                    ids("payment", n),
                    ids("order", n),
                    whole(self.refund_amount[some]),
                    "USD,SUCCEEDED,",
                    ids(kind, n),
                    *more,
                    at,
                    done,
                    self.shop_id[self.shop[n]],
                )

    def journal_rows(self, part: int) -> Iterator[bytes]:
        for some in self.journals:
            for s in _slices(len(some.numbers), part):
                n = some.numbers[s]
                yield table(
                    len(n), ids(some.kind, n), some.kind, some.about, ids(some.ref, n), self._stamp(some.at[s], n)
                )

    def postings(self, part: int) -> Iterator[bytes]:
        for some in self.journals:
            for s in _slices(len(some.numbers), part):
                n = some.numbers[s]
                journal, at = ids(some.kind, n), self._stamp(some.at[s], n)
                for leg, (account, amount) in enumerate(some.legs(s)):
                    real = np.flatnonzero(amount)
                    who = (
                        _text(self.account_id[account][None])
                        if isinstance(account, int)
                        else self.account_id[account[real]]
                    )
                    yield table(
                        len(real),
                        line(some.kind, leg, n[real]),
                        journal[real],
                        who,
                        whole(amount[real]),
                        "USD",
                        at[real],
                    )

    def transfers(self, part: int) -> Iterator[bytes]:
        for n in _chunks(_part(len(self.sent), part)):
            yield table(
                len(n),
                ids("transfer", n),
                self.wallet_id[self.source[n]],
                self.wallet_id[self.dest[n]],
                whole(self.sent[n]),
                "USD",
                ids("p2p_transfer", n),
                self._stamp(self.sent_at[n], n),
            )

    def topups(self, part: int) -> Iterator[bytes]:
        for n in _chunks(_part(len(self.topup), part)):
            at = self._stamp(self.topup_at[n], n)
            yield table(
                len(n),
                ids("topup", n),
                self.wallet_id[self.topped[n]],
                ids("topup attempt", n),
                whole(self.topup[n]),
                "USD,SUCCEEDED",
                ids("card_topup", n),
                at,
                at,
            )

    def member_rows(self, part: int) -> Iterator[bytes]:
        for n in _chunks(_part(len(self.members), part)):
            shop, buyer = np.divmod(self.members[n], self.size.buyers)
            stamps = self.member_visits[n] % commerce.STAMPS
            credit = np.where(stamps == 0, self.shops.reward[shop], 0)
            last = self._stamp(self.last_visit[n] + 9, n)
            yield table(
                len(n),
                ids("member", n),
                self.shop_id[shop],
                self.buyer_id[buyer],
                "USD",
                whole(stamps),
                whole(credit),
                whole(self.member_visits[n]),
                last,
                self._stamp(self.last_visit[n] + EXPIRY * DAY, n),
                self._stamp(self.first_visit[n], n),
            )

    def visit_rows(self, part: int) -> Iterator[bytes]:
        returned = np.zeros(len(self.shop), np.int32)
        returned[self.refunds] = self.refund_amount
        for i in _chunks(_part(len(self.visits), part)):
            n = self.visits[i]
            shop, paid = self.shop[n], self.amount[n] - self.used[n]
            yield table(
                len(n),
                ids("payment", n),
                ids("member", self.member[i]),
                self.shop_id[shop],
                ids("program", shop),
                whole(self.visit[i]),
                whole(paid),
                whole(returned[n]),
                whole(self.used[n]),
                "1",
                whole(self.earned[n]),
                self._stamp(self.at[n] + 9, n),
            )

    def releases(self, part: int) -> Iterator[bytes]:
        for n in _chunks(_part(len(self.released), part)):
            yield table(
                len(n),
                ids("release", n),
                self.shop_id[self.release_shop[n]],
                whole(self.released[n]),
                "0,USD",
                ids("funds_release", n),
                self._stamp(self.release_at[n], n),
            )

    def release_items(self, part: int) -> Iterator[bytes]:
        """Which lines of the shop's pending account each release was made of, and its own."""
        for some in self.journals:
            if some.kind == "funds_release":
                for n in _chunks(_part(len(self.released), part)):
                    yield table(len(n), line("funds_release", 0, n), ids("funds_release", n), ids("release", n))
            elif some.kind in PENDING_FIRST:
                for s in _slices(len(some.numbers), part):
                    n = some.numbers[s]
                    sale = (
                        self.at[n] if some.kind in ("wallet_payment", "card_capture", "reward_earned") else some.at[s]
                    )
                    release = self._release_for(self.shop[n], sale)
                    done = release >= 0
                    n = n[done]
                    yield table(len(n), line(some.kind, 0, n), ids(some.kind, n), ids("release", release[done]))

    def payouts(self, part: int) -> Iterator[bytes]:
        for n in _chunks(self.paid_out[_part(len(self.paid_out), part)]):
            at = self.release_at[n]
            begun, sent, landed = (self._stamp(at + h * HOUR, n) for h in (1, 2, 25))
            shop = self.release_shop[n]
            yield table(
                len(n),
                ids("payout", n),
                self.shop_id[shop],
                _named("acct_", shop),
                whole(self.released[n]),
                "USD,PAID,1",
                ids("payout_initiated", n),
                _named("tr_", n),
                ids("payout_transferred", n),
                sent,
                _named("po_", n),
                ids("payout_paid", n),
                landed,
                begun,
                landed,
            )

    def payout_items(self, part: int) -> Iterator[bytes]:
        for n in _chunks(self.paid_out[_part(len(self.paid_out), part)]):
            yield table(
                len(n), line("funds_release", 1, n), ids("payout", n), ids("funds_release", n), whole(self.released[n])
            )

    def holds(self, part: int) -> Iterator[bytes]:
        for i, status, end in self._dispute_ends(
            part, "ACTIVE", ("RELEASED", "funds_hold_release"), ("CONSUMED", "dispute_loss")
        ):
            n = self.disputes[i]
            amount = whole(self.amount[n])
            ended = [ids(end, n), self._stamp(self.closed_at[i], n)] if end else [r"\N,\N"]
            yield table(
                len(n),
                ids("hold", n),
                self.shop_id[self.shop[n]],
                "HOLD",
                amount,
                "USD,0",
                amount,
                "dispute,cases.dispute",
                ids("dispute", n),
                status,
                ids("funds_hold", n),
                *ended,
                self._stamp(self.dispute_at[i], n),
            )

    def _dispute_ends(self, part: int, still: str, won: tuple, lost: tuple) -> Iterator[tuple[np.ndarray, str, str]]:
        for which, end in (self.dispute_open, (still, "")), (self.won, won), (self.lost, lost):
            yield _mine(which, part), *end

    def dispute_rows(self, part: int) -> Iterator[bytes]:
        why = ("fraudulent", "product_not_received", "product_unacceptable", "duplicate", "unrecognized")
        for i, status, end in self._dispute_ends(part, "NEEDS_RESPONSE", ("WON", "WON"), ("LOST", "LOST")):
            reason = (chance(self.disputes[i], "why") ** 1.7 * len(why)).astype(int)
            for r, name in enumerate(why):
                mine = i[reason == r]
                n = self.disputes[mine]
                opened = self._stamp(self.dispute_at[mine], n)
                due = self.dispute_at[mine] + 14 * DAY  # those still open have a day left at least
                due = due if end else np.maximum(due, self.end + DAY)
                closed = self._stamp(self.closed_at[mine], n) if end else opened
                yield table(
                    len(n),
                    ids("dispute", n),
                    _named("dp_", n),
                    _named("ch_", n),
                    _named("pi_", n),
                    ids("payment", n),
                    self.shop_id[self.shop[n]],
                    whole(self.amount[n]),
                    f"USD,{name},{status}",
                    end or r"\N",
                    self._stamp(due, n),
                    opened,
                    closed if end else r"\N",
                    closed,
                )

    def dispute_movements(self, part: int) -> Iterator[bytes]:
        steps = {
            "funds_hold": "HOLD",
            "dispute_withdrawal": "WITHDRAWAL",
            "dispute_fee": "FEE",
            "dispute_reinstatement": "REINSTATEMENT",
            "funds_hold_release": "HOLD_RELEASE",
            "dispute_loss": "LOSS",
        }
        for some in self.journals:
            if some.kind in steps:
                s = _part(len(some.numbers), part)
                n = some.numbers[s]
                amount = np.full(len(n), DISPUTE_FEE) if some.kind == "dispute_fee" else self.amount[n]
                hold = ids("hold", n) if some.kind in ("funds_hold", "funds_hold_release", "dispute_loss") else r"\N"
                yield table(
                    len(n),
                    ids(f"{some.kind} row", n),
                    ids("dispute", n),
                    steps[some.kind],
                    whole(amount),
                    "USD",
                    ids(some.kind, n),
                    hold,
                    self._stamp(some.at[s], n),
                )

    def summary(self) -> dict:
        """What is in the books, so that nobody has to take the word 'realistic' on trust."""
        shops, sales = self.shops, len(self.shop)
        ranked = np.sort(np.bincount(self.shop, minlength=self.size.shops))[::-1]
        pairs, visits = np.unique(self.shop.astype(np.int64) * self.size.buyers + self.buyer, return_counts=True)
        day = np.bincount(self.at // DAY)[: self.size.days]
        local = (self.at - shops.offset[self.shop]) // HOUR % 24
        hour = np.bincount(local, minlength=24)
        paid = np.sort(self.amount[:: max(sales // 1_000_000, 1)])
        return {
            "payments": sales,
            "journals": sum(len(j.numbers) for j in self.journals),
            "ledger lines": self.entries,
            "customers": self.size.buyers,
            "shops": self.size.shops,
            "paid, dollars": int(self.amount.sum(dtype=np.int64)) // 100,
            "top-ups": len(self.topup),
            "transfers": len(self.sent),
            "refunds": len(self.refunds),
            "disputes": len(self.disputes),
            "stamp card visits": len(self.visits),
            "rewards used": int(np.count_nonzero(self.used)),
            "payouts": len(self.paid_out),
            "share of sales at the biggest 1% of shops": round(
                float(ranked[: max(self.size.shops // 100, 1)].sum() / sales), 3
            ),
            "sales of the shop in the middle": int(ranked[self.size.shops // 2]),
            "share of payments by somebody who had paid there before": round(1 - len(pairs) / sales, 3),
            "share of a shop's customers seen once": round(float(np.mean(visits == 1)), 3),
            "median and 99% payment, dollars": [round(float(paid[int(len(paid) * q)]) / 100, 2) for q in (0.5, 0.99)],
            "busiest day beside an average one": round(float(day.max() / day.mean()), 2),
            "busiest hour, its share of a day": [int(hour.argmax()), round(float(hour.max() / hour.sum()), 3)],
            "share of sales by trade": {
                t.name: round(float(np.mean(shops.trade[self.shop[::97]] == i)), 3)
                for i, t in enumerate(commerce.TRADES)
            },
        }


# The kinds of journal whose first leg is on the shop's pending account.
PENDING_FIRST = {
    "wallet_payment",
    "card_capture",
    "reward_earned",
    "wallet_refund",
    "card_refund_requested",
    "funds_hold",
    "dispute_fee",
    "funds_hold_release",
}


def _with(made: np.ndarray, known: list[str]) -> np.ndarray:
    made[: len(known)] = fixed(known)
    return made


def _some(value: np.ndarray | int, which: slice | np.ndarray) -> np.ndarray | int:
    return value if isinstance(value, int) else value[which]


def _text(digits: np.ndarray) -> str:
    return digits.tobytes().decode()


def _named(prefix: str, numbers: np.ndarray) -> np.ndarray:
    """Ids as Stripe writes them."""
    return np.hstack(
        [
            np.broadcast_to(np.frombuffer(prefix.encode(), np.uint8), (len(numbers), len(prefix))),
            ids(prefix, numbers)[:, :24],
        ]
    )


def _part(count: int, part: int) -> np.ndarray:
    return np.arange(count * part // PARTS, count * (part + 1) // PARTS)


def _slices(count: int, part: int) -> Iterator[slice]:
    lo, hi = count * part // PARTS, count * (part + 1) // PARTS
    return (slice(at, min(at + ROWS, hi)) for at in range(lo, hi, ROWS))


def _mine(which: np.ndarray, part: int) -> np.ndarray:
    return which[part::PARTS]


def _chunks(which: np.ndarray) -> Iterator[np.ndarray]:
    return (which[at : at + ROWS] for at in range(0, len(which), ROWS))


GIVEN = (
    "Aisha Alex Amara Ana Ben Carlos Chloe Daniel David Elena Emma Ethan Fatima Grace Hannah Hiro Ivan Jada James "
    "Jin Jonas Julia Kai Karen Kevin Laura Leah Liam Lucas Maria Maya Mei Michael Mina Nina Noah Nora Olivia Omar "
    "Priya Rachel Ravi Ryan Sam Sara Sofia Thomas Tom Wei Zoe"
).split()
FAMILY = (
    "Adams Ali Allen Baker Brown Chen Clark Cohen Cruz Davis Diaz Evans Flores Garcia Green Hall Harris Hill "
    "Jackson Johnson Jones Khan Kim King Lee Lewis Lopez Martin Miller Moore Nguyen Patel Perez Reed Rivera Scott "
    "Shah Silva Singh Smith Tan Taylor Thomas Tran Turner Walker White Williams Wong Young"
).split()


def _name(b: int) -> tuple[str, str]:
    return GIVEN[b * 7919 % 104_729 % len(GIVEN)], FAMILY[b * 104_729 % 1_299_709 % len(FAMILY)]


def _email(b: int) -> str:
    first, last = _name(b)
    return f"{first}.{last}{b}@history.example".lower()


TABLES = {
    "onboarding.merchants": (
        "merchants",
        "id, name, fee_bps, fee_fixed, wallet_fee_bps, wallet_fee_fixed, rewards_program_id, time_zone, created_at",
    ),
    "rewards.programs": (
        "programs",
        "id, merchant_id, kind, currency, every, reward_amount, min_purchase, expiry_months, created_by, created_at",
    ),
    "identity.buyer_accounts": ("buyers", "buyer_id, email, created_at"),
    "identity.buyer_profiles": (
        "profiles",
        "buyer_id, first_name, last_name, country, version, created_at, updated_at",
    ),
    "identity.buyer_tiers": ("tiers", "buyer_id, tier, decided_at"),
    "ledger.ledger_accounts": ("accounts", "id, owner_type, owner_id, purpose, currency, non_negative, created_at"),
    "ledger.balances": ("balances", "ledger_account_id, amount, version, updated_at"),
    "wallet.wallets": ("wallets", "id, owner_id, currency, ledger_account_id, status, created_at"),
    "ledger.journals": ("journal_rows", "id, kind, reference_type, reference_id, created_at"),
    "ledger.postings": ("postings", "id, journal_id, ledger_account_id, amount, currency, created_at"),
    "orders.orders": (
        "orders",
        "id, merchant_id, intent, amount, currency, status, merchant_reference, created_at, completed_at",
    ),
    "payments.payment_attempts": (
        "attempts",
        "id, kind, order_id, wallet_id, amount, stripe_payment_method_id, stripe_payment_intent_id, created_at, "
        "updated_at, buyer_id, currency, capture_method, status",
    ),
    "payments.payments": (
        "payments",
        "id, order_id, method, wallet_id, payment_attempt_id, stripe_payment_intent_id, stripe_charge_id, amount, fee, "
        "reward_amount, currency, status, journal_id, created_at",
    ),
    "payments.refunds": (
        "refund_rows",
        "id, payment_id, order_id, amount, currency, status, reason, journal_id, resolution_journal_id, "
        "stripe_refund_id, created_at, completed_at, merchant_id",
    ),
    "wallet.transfers": ("transfers", "id, from_wallet_id, to_wallet_id, amount, currency, journal_id, created_at"),
    "wallet.topups": (
        "topups",
        "id, wallet_id, payment_attempt_id, amount, currency, status, journal_id, created_at, completed_at",
    ),
    "rewards.members": (
        "member_rows",
        "id, merchant_id, buyer_id, currency, stamps, credit, visits, last_visit_at, expires_at, created_at",
    ),
    "rewards.visits": (
        "visit_rows",
        "payment_id, member_id, merchant_id, program_id, number, paid, refunded, used, stamps, earned, created_at",
    ),
    "funds.releases": ("releases", "id, merchant_id, amount, reserved, currency, journal_id, created_at"),
    "funds.release_items": ("release_items", "posting_id, journal_id, release_id"),
    "funds.payouts": (
        "payouts",
        "id, merchant_id, stripe_account_id, amount, currency, status, component_count, journal_id, "
        "stripe_transfer_id, transfer_journal_id, transferred_at, stripe_payout_id, settle_journal_id, paid_at, "
        "created_at, updated_at",
    ),
    "funds.payout_items": ("payout_items", "posting_id, payout_id, journal_id, amount"),
    "cases.disputes": (
        "dispute_rows",
        "id, stripe_dispute_id, stripe_charge_id, stripe_payment_intent_id, payment_id, merchant_id, amount, currency, "
        "reason, status, disposition, evidence_due_by, opened_at, closed_at, updated_at",
    ),
    "funds.holds": (
        "holds",
        "id, merchant_id, kind, amount, currency, from_available, from_pending, reason, reference_type, reference_id, "
        "status, place_journal_id, end_journal_id, ended_at, created_at",
    ),
    "cases.dispute_movements": (
        "dispute_movements",
        "id, dispute_id, kind, amount, currency, journal_id, hold_id, created_at",
    ),
}


def serve(books: Books, host: str) -> ThreadingHTTPServer:
    """Answers GET /<table>/<part>.csv, written as it is read."""

    class Handler(BaseHTTPRequestHandler):
        def do_GET(self) -> None:
            _, name, part = self.path.split("/")
            self.send_response(200)
            self.send_header("Content-Type", "text/csv")
            self.end_headers()
            with suppress(ConnectionError):  # the server first opens every file for a look, and hangs up
                for rows in books.rows(name, int(part.removesuffix(".csv"))):
                    self.wfile.write(rows)

        def log_message(self, *_: object) -> None:
            pass

    server = ThreadingHTTPServer((host, 0), Handler)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    return server


def write(db_url: str, books: Books, host: str) -> None:
    """IMPORT INTO looks at no foreign keys, so the order does not matter; two at a time keep all processors busy."""
    port = serve(books, host).server_address[1]

    def load(name: str) -> None:
        began = time.perf_counter()
        files = [f"http://{host}:{port}/{name}/{part}.csv" for part in range(PARTS)]
        with psycopg.connect(db_url, autocommit=True) as conn:
            job = conn.execute(
                f"IMPORT INTO {name} ({TABLES[name][1]}) CSV DATA ({', '.join(['%s'] * PARTS)}) WITH nullif = '\\N'",
                files,
            ).fetchone()
        print(f"{name}: {job[3]:,} rows in {time.perf_counter() - began:.0f} s", flush=True)

    def count(name: str) -> None:
        began = time.perf_counter()
        with psycopg.connect(db_url, autocommit=True) as conn:
            conn.execute(f"ANALYZE {name}")
        print(f"{name}: counted in {time.perf_counter() - began:.0f} s", flush=True)

    with psycopg.connect(db_url, autocommit=True) as conn:
        for setting, value in IN_A_HURRY.items():
            conn.execute(f"SET CLUSTER SETTING {setting} = {value}")
        try:
            with ThreadPoolExecutor(AT_ONCE) as pool:
                list(pool.map(load, TABLES))
        finally:
            for setting in IN_A_HURRY:
                conn.execute(f"RESET CLUSTER SETTING {setting}")
        _credit_the_known(conn, books)
    # Without its counts the database takes every table for empty, and reads all of it to find one row. Left to
    # itself it gets round to them within the hour.
    with ThreadPoolExecutor(AT_ONCE) as pool:
        list(pool.map(count, TABLES))


def _credit_the_known(conn: psycopg.Connection, books: Books) -> None:
    """The accounts that were there before get what their history brought."""
    known = [np.arange(books.friends), *(books.shop_account(np.arange(books.busy), p) for p in PURPOSES)]
    accounts = np.concatenate([*known, [books.ours(p) for p in PLATFORM]])
    changes = [(int(books.held[a]), _text(books.account_id[a])) for a in accounts if books.held[a]]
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


def run(core: Core, edge: Edge, db_url: str, size: Size, host: str, path: Path) -> None:
    with psycopg.connect(db_url, autocommit=True) as conn:
        known = make_known(core, edge, conn, buyers=100, shops=20)
        platform = platform_accounts(conn)
    began = time.perf_counter()
    books = Books(size, known, platform, time.time())
    print(f"worked out what happened in {time.perf_counter() - began:.0f} s", flush=True)
    summary = books.summary()
    print(json.dumps(summary, indent=1), flush=True)
    write(db_url, books, host)
    path.write_text(json.dumps({"size": asdict(size), "now": books.now, "summary": summary, **known}, indent=1))


def platform_accounts(conn: psycopg.Connection) -> dict[str, str]:
    return dict(
        conn.execute(
            "SELECT purpose, id::STRING FROM ledger.ledger_accounts WHERE owner_type = 'platform' AND currency = 'USD'"
        ).fetchall()
    )


def shop_accounts(conn: psycopg.Connection, shop: str) -> dict[str, str]:
    """A shop opens its accounts as it needs them; these need them now."""
    found = {}
    for purpose in PURPOSES:
        conn.execute(
            """WITH made AS (
                 INSERT INTO ledger.ledger_accounts (owner_type, owner_id, purpose, currency, non_negative)
                 VALUES ('merchant', %s, %s, 'USD', %s)
                 ON CONFLICT (owner_type, owner_id, purpose, currency) DO NOTHING RETURNING id)
               INSERT INTO ledger.balances (ledger_account_id) SELECT id FROM made""",
            (shop, purpose, purpose not in MAY_OWE),
        )
        (found[purpose],) = conn.execute(
            """SELECT id::STRING FROM ledger.ledger_accounts
                WHERE owner_type = 'merchant' AND owner_id = %s AND purpose = %s AND currency = 'USD'""",
            (shop, purpose),
        ).fetchone()
    return found


def load(path: Path) -> dict:
    return json.loads(path.read_text())
