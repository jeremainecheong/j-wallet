"""The patterns: what each one remembers, and when it speaks up.

Core already checks every payment by itself, against what the same customer,
browser, network and shop did before. What it cannot see is something spread
over many of them, each part of it harmless. That is all that belongs here.

No Flink in this file. A `Stage` says which key a thing belongs to and what to
do with it there; job.py runs stages in Flink, and `run` below runs the same
ones in plain Python for tests and for trying them on history.

Every step is written so that order and repeats do not matter: it keeps things
by id, and judges everything it knows each time. `KEPT` bounds what one key
can make us remember.
"""

import math
from collections import defaultdict
from collections.abc import Callable, Iterable, Iterator
from dataclasses import dataclass, field
from typing import NamedTuple

from .checks import Check

MINUTE = 60_000
HOUR = 60 * MINUTE
DAY = 24 * HOUR
KEPT = 200
SHOWN = 10  # how many of the checks behind a finding it names


class Finding(NamedTuple):
    pattern: str
    kind: str  # buyer, address, or guests: what `value` is
    value: str
    first_at: int
    seen_at: int
    expires_at: int
    evidence: dict


@dataclass(frozen=True)
class Stage:
    """keys: which keys a thing goes to, and what of it. step: what happens there. A thing says when it was (`at`)."""

    name: str
    keys: Callable[[object], Iterable[tuple[str, object]]]
    step: "Step"
    then: "Stage | None" = None  # who reads what the step gives; None when it gives findings
    settle: int = 0  # at most one output per key and slot in this many milliseconds (busy keys)

    def __iter__(self) -> Iterator["Stage"]:
        yield self
        if self.then:
            yield from self.then


class Step:
    """What is remembered for one key is a plain dict, {} to begin with."""

    keep: int  # how long after its time a thing still matters

    def add(self, memory: dict, thing) -> list:
        raise NotImplementedError

    def forget(self, memory: dict, before: int) -> None:
        raise NotImplementedError


class Kept(NamedTuple):
    at: int
    who: str
    amount: int
    check: str
    currency: str


def keep_newest(memory: dict, limit: int = KEPT) -> None:
    while len(memory) > limit:
        del memory[min(memory, key=lambda id: (memory[id][0], id))]


def drop_old(memory: dict, before: int) -> None:
    for id in [id for id, kept in memory.items() if kept[0] < before]:
        del memory[id]


# ---- Many people, one place ------------------------------------------------


@dataclass(frozen=True)
class Gathering(Step):
    """Several different people did the same doubtful thing around one key."""

    pattern: str
    kind: str
    people: int
    within: int
    total: int = 0  # and it came to at least this much together
    lasts: int = DAY

    @property
    def keep(self) -> int:
        return self.within

    def add(self, memory: dict, thing: tuple[str, Kept]) -> list[Finding]:
        value, kept = thing
        memory[kept.check] = kept
        keep_newest(memory)
        return [self.finding(value, seen) for seen in self.windows(memory, kept) if self.enough(seen)][-1:]

    def windows(self, memory: dict, new: Kept) -> Iterator[list[Kept]]:
        """Each stretch of time that has the new one in it."""
        rows = sorted(memory.values())
        for end in rows:
            if new.at <= end.at < new.at + self.within:
                yield [row for row in rows if end.at - self.within < row.at <= end.at]

    def enough(self, seen: list[Kept]) -> bool:
        return len({row.who for row in seen}) >= self.people and sum(row.amount for row in seen) >= self.total

    def finding(self, value: str, seen: list[Kept]) -> Finding:
        evidence = {
            "people": len({row.who for row in seen}),
            "amount": sum(row.amount for row in seen),
            "currency": seen[-1].currency,
            "checks": [row.check for row in seen[-SHOWN:]],
        }
        last = seen[-1].at
        return Finding(self.pattern, self.kind, value, seen[0].at, last, last + self.lasts, evidence)

    def forget(self, memory: dict, before: int) -> None:
        drop_old(memory, before)


def transfers(test: Callable[[Check], bool], key: str, who: str):
    """Transfers that happened and pass the test, by one person or place in them, counting another."""

    def keys(check: Check):
        value, person = getattr(check, key), getattr(check, who)
        if check.operation == "transfer" and check.happened and value and person and test(check):
            yield f"{check.currency}:{value}", (value, Kept(check.at, person, check.amount, check.id, check.currency))

    return keys


def carried_off(check: Check) -> bool:
    """How a stolen account looks: a browser its owner never used, money to somebody they never paid."""
    return bool(check.signals.get("new_device") and check.signals.get("new_recipient"))


def card_money(check: Check) -> bool:
    """A new account sends on what it has just added by card."""
    age = check.signals.get("account_age_days")
    return age is not None and age < 14 and check.signals.get("card_money_today", 0) * 2 >= check.amount


# ---- Money that does not stay ----------------------------------------------


class Moved(NamedTuple):
    at: int
    id: str
    sender: str
    recipient: str
    amount: int
    currency: str


class PassedOn(NamedTuple):
    """Somebody received a transfer and soon sent most of it to somebody else."""

    got: Moved
    sent: Moved

    @property
    def at(self) -> int:
        return self.sent.at


class PassOn(Step):
    """For one person: which transfer in went out again, and as which."""

    keep = HOUR

    def add(self, memory: dict, thing: tuple[str, Moved]) -> list[PassedOn]:
        way, moved = thing
        side = memory.setdefault(way, {})
        side[moved.id] = moved
        keep_newest(side)
        others = memory.get("out" if way == "in" else "in", {}).values()
        pairs = [PassedOn(moved, other) if way == "in" else PassedOn(other, moved) for other in others]
        return sorted(pair for pair in pairs if self.fits(pair))

    def fits(self, pair: PassedOn) -> bool:
        got, sent = pair
        # Paying the same person back is what honest people do.
        return (
            0 <= sent.at - got.at <= self.keep
            and got.amount * 0.7 <= sent.amount <= got.amount * 1.1
            and sent.recipient != got.sender
        )

    def forget(self, memory: dict, before: int) -> None:
        for way in list(memory):
            drop_old(memory[way], before)
            if not memory[way]:
                del memory[way]


class Chain(Step):
    """Two people passing money on, joined at the transfer between them, make a chain of three transfers."""

    keep = 2 * HOUR
    lasts = DAY

    def add(self, memory: dict, thing: tuple[str, PassedOn]) -> list[Finding]:
        side, pair = thing
        kept = memory.setdefault(side, {})
        kept[f"{pair.got.id}>{pair.sent.id}"] = (pair.sent.at, pair)
        keep_newest(kept)
        others = [other for _, other in memory.get("after" if side == "before" else "before", {}).values()]
        chains = [(pair, other) if side == "before" else (other, pair) for other in others]
        return [finding for first, second in sorted(chains) for finding in self.findings([*first, second.sent])]

    def findings(self, chain: list[Moved]) -> list[Finding]:
        """Everybody but the first, whose money it was."""
        last = chain[-1].at
        evidence = {
            "transfers": len(chain),
            "amount": chain[0].amount,
            "currency": chain[0].currency,
            "minutes": (last - chain[0].at) // MINUTE,
            "checks": [moved.id for moved in chain],
        }
        people = dict.fromkeys(moved.recipient for moved in chain if moved.recipient != chain[0].sender)
        return [Finding("passed_along", "buyer", who, chain[0].at, last, last + self.lasts, evidence) for who in people]

    def forget(self, memory: dict, before: int) -> None:
        PassOn.forget(self, memory, before)


# Friends pay each other back in small amounts, and to people they know.
WORTH_MOVING = 50_00


def by_person(check: Check):
    if (
        check.operation == "transfer"
        and check.happened
        and check.buyer
        and check.recipient
        and check.amount >= WORTH_MOVING
        and check.signals.get("new_recipient")
    ):
        moved = Moved(check.at, check.id, check.buyer, check.recipient, check.amount, check.currency)
        yield f"{check.currency}:{check.buyer}", ("out", moved)
        yield f"{check.currency}:{check.recipient}", ("in", moved)


def by_transfer(pair: PassedOn):
    # The transfer in the middle of a chain is one person's "sent" and the next one's "got".
    yield pair.sent.id, ("before", pair)
    yield pair.got.id, ("after", pair)


# ---- Stolen cards, one try at each shop --------------------------------------


class Tries(NamedTuple):
    """One shop's card payments by strangers in one minute, so far. Only ever grows."""

    currency: str
    shop: str
    minute: int
    tries: int
    declined: int
    most: int  # the largest amount declined
    newest: int  # when the last of them was

    @property
    def at(self) -> int:
        return self.minute * MINUTE


class ShopMinutes(Step):
    """Counts for one shop. A shop with a thousand customers says as much as one with two, once a second."""

    keep = MINUTE

    def add(self, memory: dict, thing: tuple[str, str, int, int, int]) -> list[Tries]:
        currency, shop, at, declined, amount, id = thing
        known = memory.get(id)
        # An older version of the row may come after the newer one.
        memory[id] = (at, declined or (known is not None and known[1]), amount)
        if memory[id] == known:
            return []
        keep_newest(memory, 500)
        minute = at // MINUTE
        rows = [row for row in memory.values() if row[0] // MINUTE == minute]
        lost = [amount for _, declined, amount in rows if declined]
        newest = max(row[0] for row in rows)
        return [Tries(currency, shop, minute, len(rows), len(lost), max(lost, default=0), newest)]

    def forget(self, memory: dict, before: int) -> None:
        drop_old(memory, before)


@dataclass(frozen=True)
class Wave(Step):
    """More shops than chance explains, where most of the strangers' cards are declined, all at once.

    A shop has one voice, however many cards were tried there: an attack on a
    single shop is core's to stop and must not close the others. `usual` is the
    share of shops where that happens on an ordinary day; a wave is `spread`
    standard deviations above it, and never fewer than `shops`.
    """

    shops: int = 8
    usual: float = 0.2
    spread: float = 4.0
    minutes: int = 10
    lasts: int = 15 * MINUTE

    @property
    def keep(self) -> int:
        return self.minutes * MINUTE

    def add(self, memory: dict, thing: Tries) -> list[Finding]:
        known = memory.get((thing.shop, thing.minute))
        counts = (thing.newest, thing.tries, thing.declined, thing.most)
        # Counts only grow, so the larger is the later, whichever came first.
        memory[thing.shop, thing.minute] = tuple(map(max, known, counts)) if known else counts
        for last in range(thing.minute + self.minutes - 1, thing.minute - 1, -1):
            if found := self.judge(memory, thing.currency, last):
                return [found]
        return []

    def judge(self, memory: dict, currency: str, last: int) -> Finding | None:
        voices = defaultdict(lambda: [0, 0, 0])
        times = []
        for (shop, minute), (newest, tries, declined, most) in memory.items():
            if last - self.minutes < minute <= last:
                voice = voices[shop]
                voice[0] += tries
                voice[1] += declined
                voice[2] = max(voice[2], most)
                times.append((minute, newest))
        hit = [voice for voice in voices.values() if voice[1] * 2 > voice[0]]
        if len(hit) < self.shops or max(times)[0] != last or len(hit) <= self.chance(len(voices)):
            return None
        evidence = {
            "shops": len(hit),
            "of_shops": len(voices),
            "tries": sum(voice[0] for voice in hit),
            "declined": sum(voice[1] for voice in hit),
            "amount": max(voice[2] for voice in hit),
        }
        first, seen = min(times)[0] * MINUTE, max(newest for _, newest in times)
        return Finding("testing_wave", "guests", currency, first, seen, seen + self.lasts, evidence)

    def chance(self, shops: int) -> float:
        return shops * self.usual + self.spread * math.sqrt(shops * self.usual * (1 - self.usual))

    def forget(self, memory: dict, before: int) -> None:
        drop_old(memory, before)


def by_shop(check: Check):
    # Only what reached the bank. If what core refused counted too, refusing
    # would be the reason to go on refusing. At the till the shop sees who pays.
    if check.operation == "card_payment" and check.signals.get("guest") and not check.stopped and not check.at_till:
        declined = check.outcome == "DECLINED"
        yield (
            f"{check.currency}:{check.merchant}",
            (check.currency, check.merchant, check.at, declined, check.amount, check.id),
        )


PATTERNS = (
    Stage("shop-minutes", by_shop, ShopMinutes(), settle=1000, then=Stage("testing-wave", lambda t: [(t.currency, t)], Wave())),
    Stage("pass-on", by_person, PassOn(), then=Stage("chain", by_transfer, Chain())),
    Stage(
        "takeovers-by-network",
        transfers(carried_off, key="address", who="buyer"),
        Gathering("takeover_spree", "address", people=4, within=HOUR, lasts=6 * HOUR),
    ),
    Stage(
        "takeovers-by-recipient",
        transfers(carried_off, key="recipient", who="buyer"),
        Gathering("takeover_spree", "buyer", people=3, within=DAY),
    ),
    Stage(
        "card-money-gathered",
        transfers(card_money, key="recipient", who="buyer"),
        Gathering("card_money_moved", "buyer", people=4, within=DAY, total=200_00),
    ),
    Stage(
        "card-money-spread",
        transfers(card_money, key="buyer", who="recipient"),
        Gathering("card_money_moved", "buyer", people=4, within=DAY, total=300_00),
    ),
)


@dataclass
class Memory:
    """Runs the patterns in plain Python: what Flink does, without its restarts, copies and clock."""

    patterns: tuple[Stage, ...] = PATTERNS
    kept: dict = field(default_factory=lambda: defaultdict(dict))

    def add(self, thing, stages: Iterable[Stage] | None = None) -> list[Finding]:
        found = []
        for stage in self.patterns if stages is None else stages:
            for key, part in stage.keys(thing):
                for output in stage.step.add(self.kept[stage.name, key], part):
                    found += self.add(output, [stage.then]) if stage.then else [output]
        return found


def run(checks: Iterable[Check]) -> list[Finding]:
    memory = Memory()
    return [finding for check in checks for finding in memory.add(check)]
