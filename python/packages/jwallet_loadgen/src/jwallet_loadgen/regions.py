"""Loses whole regions while customers pay (test/regions/README.md).

Customers arrive at random moments and do not wait for each other. Each has the addresses of all three regions, as an
app would: it asks the first that is not known to be in trouble, and whoever does not answer in time is asked again
elsewhere, with the same key. Afterwards every answer that a customer got is held against the books.

Regions are containers that share a network (deploy/compose/docker-compose.regions.yml), so everything here needs
only Docker, apart from the clocks and one-way cuts of torture, which need root.
"""

import contextlib
import random
import threading
import time
import uuid
from collections import Counter
from collections.abc import Callable
from concurrent.futures import ThreadPoolExecutor
from dataclasses import dataclass

import psycopg

from . import proto, verify
from .core import Core, Outcome, classify
from .grpc_h2 import DEADLINE_EXCEEDED, UNAVAILABLE, Reply
from .nemesis import Nemesis, sh
from .scenarios import Expected, HotMerchant, Op, ReadyOrders
from .steady import latency

PROJECT = "jwallet-regions"


@dataclass(frozen=True, slots=True)
class Region:
    name: str
    short: str
    address: str
    target: str  # its core, as customers reach it

    @property
    def cables(self) -> str:
        return f"{PROJECT}-{self.name}-1"

    @property
    def servers(self) -> list[str]:
        return [f"{PROJECT}-{self.short}-{n}-1" for n in (1, 2)]

    @property
    def core(self) -> str:
        return f"{PROJECT}-core-{self.short}-1"

    def cut(self) -> None:
        """No other region hears it or is heard by it. Its own customers still reach it."""
        sh("docker", "kill", "--signal", "USR1", self.cables)

    def mend(self) -> None:
        sh("docker", "kill", "--signal", "USR2", self.cables)

    def lose(self) -> None:
        """Gone without a word: first silent, so that the others cannot notice connections being closed, then dead."""
        self.cut()
        sh("docker", "kill", *self.servers)
        sh("docker", "kill", self.core, check=False)  # it may just be starting again by itself

    def bring_back(self) -> None:
        self.mend()
        sh("docker", "start", *self.servers, self.core)


REGIONS = (
    Region("singapore", "sg", "10.90.0.1", "127.0.0.1:50161"),
    Region("kuala-lumpur", "kl", "10.90.0.2", "127.0.0.1:50162"),
    Region("jakarta", "jkt", "10.90.0.3", "127.0.0.1:50163"),
)
SINGAPORE, KUALA_LUMPUR, JAKARTA = REGIONS

# name -> (what happens, break it, put it right)
CASES: dict[str, tuple[str, Callable[[], object], Callable[[], object]]] = {
    "jakarta": ("Jakarta lost", JAKARTA.lose, JAKARTA.bring_back),
    "kuala-lumpur": ("Kuala Lumpur lost", KUALA_LUMPUR.lose, KUALA_LUMPUR.bring_back),
    "singapore": ("Singapore lost", SINGAPORE.lose, SINGAPORE.bring_back),
    "cut": ("Singapore cut off from the others, still reachable for customers", SINGAPORE.cut, SINGAPORE.mend),
    "two": (
        "Singapore and Kuala Lumpur lost",
        lambda: [r.lose() for r in (SINGAPORE, KUALA_LUMPUR)],
        lambda: [r.bring_back() for r in (SINGAPORE, KUALA_LUMPUR)],
    ),
}


DOWN, FAR, NEAR = range(3)


class Front:
    """Decides which region to ask, as a load balancer between regions does: it asks each one every second how it is.

    People stay where they are while that region is well. They go where the ledger is led from (near_data.rb in
    core) once some region says that it is there, and elsewhere at once when their own does not answer.
    """

    # Seconds until a customer's request is sent again elsewhere. Whoever has asked everywhere waits longer: a region
    # that has just come back would otherwise be busy with requests nobody is waiting for anymore.
    PATIENCE = (2.0, 2.0, 5.0)
    EVERY = 1.0
    NEAR_DATA = proto.encode({1: "jwallet.core.v1.near"})

    def __init__(self, cores: list[Core]):
        self.cores = cores
        self.state = [FAR] * len(cores)
        self.current = 0
        self.stop = threading.Event()
        self.moves: list[tuple[float, int]] = []  # (when, to which region)

    def watch(self, i: int) -> None:
        late = 0
        while not self.stop.is_set():
            reply = self.cores[i].call("/grpc.health.v1.Health/Check", self.NEAR_DATA, timeout=1.0)
            late = late + 1 if reply.code == DEADLINE_EXCEEDED else 0
            if reply.ok:
                self.state[i] = NEAR if proto.decode(reply.body).get(1) == 1 else FAR
            elif late == 0 or late >= 3:  # one late answer may be a busy moment
                self.state[i] = DOWN
            self.settle()
            self.stop.wait(self.EVERY)

    def settle(self) -> None:
        best = max(range(len(self.cores)), key=lambda i: (self.state[i], i == self.current, -i))
        if best != self.current:
            self.current = best
            self.moves.append((time.monotonic(), best))

    def choose(self, tried: set[int]) -> int:
        if self.current not in tried:
            return self.current
        fresh = [i for i in range(len(self.cores)) if i not in tried]
        return max(fresh, key=lambda i: (self.state[i], -i))

    def ask(self, op: Op, give_up_after: float) -> tuple[Reply, int, int]:
        """(the final answer, which region gave it, how many tries came to nothing)"""
        began, tried, failed = time.monotonic(), set(), 0
        while True:
            i = self.choose(tried)
            reply = self.cores[i].call(op.method, op.payload, timeout=self.PATIENCE[min(failed, 2)])
            if classify(reply) is not Outcome.UNKNOWN or time.monotonic() - began > give_up_after:
                return reply, i, failed
            failed += 1
            if reply.code in (UNAVAILABLE, DEADLINE_EXCEEDED):
                tried = tried | {i} if len(tried) < len(self.cores) - 1 else set()
            time.sleep(random.uniform(0, min(2.0, 0.05 * 2**failed)))


@dataclass(slots=True)
class Answer:
    due: float
    at: float
    kind: str
    region: int
    failed: int  # tries that came to nothing
    outcome: Outcome


class Customers(ReadyOrders):
    """Two of three pay an order that is waiting for them, the others send money to a friend."""

    shops = 20

    def next_op(self, core: Core, rng: random.Random) -> Op:
        if rng.random() < 2 / 3:
            return self.payment(core, rng, "")
        return self.transfer(*rng.sample(self.wallets, 2), rng.randint(1, 400))

    def apply(self, exp: Expected, op: Op, reply: Reply) -> None:
        (super() if op.kind == "payment" else super(HotMerchant, self)).apply(exp, op, reply)


def run(case: str, db_urls: list[str], check: str, rate: float, before: float, away: float, after: float, seed: int,
        threads: int = 400) -> dict:  # fmt: skip
    what, break_it, put_right = CASES[case]
    wait_until_whole(db_urls, check)
    cores = [Core(r.target) for r in REGIONS]
    scenario = Customers(f"regions-{uuid.uuid4()}", wallets=100)
    rng, due, t = random.Random(seed), [], 0.0
    while (t := t + rng.expovariate(rate)) < before + away + after:
        due.append(t)
    scenario.orders = len(due)
    scenario.setup(cores[0], 16)
    todo = [(at, scenario.next_op(cores[0], rng)) for at in due]

    front, answers, committed, events = Front(cores), [], [], []
    start = time.monotonic() + 0.5
    now = lambda: time.monotonic() - start  # noqa: E731

    def customer(at: float, op: Op) -> None:
        reply, region, failed = front.ask(op, give_up_after=away + 90)
        outcome = classify(reply)
        answers.append(Answer(at, now(), op.kind, region, failed, outcome))
        if outcome is Outcome.COMMITTED:
            committed.append((op, reply))

    def trouble() -> None:
        for at, act in ((before, break_it), (before + away, put_right)):
            time.sleep(max(0, at - now()))
            began = now()
            act()
            events.append((began, now()))

    breaking = threading.Thread(target=trouble)
    watching = [threading.Thread(target=front.watch, args=(i,)) for i in range(len(cores))]
    for thread in (*watching, breaking):
        thread.start()
    with ThreadPoolExecutor(threads) as crowd:
        waiting = []
        for at, op in todo:
            time.sleep(max(0, at - now()))
            waiting.append(crowd.submit(customer, at, op))
        breaking.join()
        for one in waiting:
            one.result()
    front.stop.set()
    wait_until_whole(db_urls, check)
    whole = now()

    with connect_somewhere(db_urls) as conn:
        problems = verify.run_problems(conn, scenario.actor, scenario.all_wallets(), scenario.expected(committed))
        problems += verify.ledger_problems(conn)
    problems += [f"{n} requests ended {o}" for o, n in Counter(a.outcome for a in answers).items()
                 if o in (Outcome.UNKNOWN, Outcome.FAILED)]  # fmt: skip
    return summary(case, what, answers, events, before + away + after) | {
        "whole_again_s": round(whole - events[1][1], 1),
        "moves": [(round(at - start - events[0][0], 1), REGIONS[to].name) for at, to in front.moves],
        "rate": rate,
        "problems": problems,
        "timeline": timeline(answers, events[0][0]),
    }


def timeline(answers: list[Answer], lost: float) -> list[tuple[int, int, int]]:
    """Every confirmed request, in ms from when the region was lost: asked, confirmed, and by which region."""
    return sorted((round((a.due - lost) * 1000), round((a.at - lost) * 1000), a.region)
                  for a in answers if a.outcome is Outcome.COMMITTED)  # fmt: skip


def summary(case: str, what: str, answers: list[Answer], events: list[tuple[float, float]], until: float) -> dict:
    lost, back = events[0][0], events[1][0]
    slow = [a.due for a in answers if lost - 1 <= a.due < back and a.at - a.due > 1.0]
    settled = max(slow) + 1 if slow else lost  # from here on nobody waited for more than a second
    parts = {"before": (0, lost - 1), "without it": (settled, back), "after": (back, until)}

    def paying(since: float, to: float) -> dict[str, float] | None:
        some = [a.at - a.due for a in answers if a.kind == "payment" and since <= a.due < to]
        return latency(some) if some else None

    times = sorted([lost, *(a.at for a in answers if a.outcome is Outcome.COMMITTED and a.at > lost)])
    hit = [a for a in answers if a.failed]
    return {
        "case": case,
        "what": what,
        "answers": len(answers),
        "confirmed": sum(a.outcome is Outcome.COMMITTED for a in answers),
        "silence_s": round(max((b - a for a, b in zip(times, times[1:], strict=False)), default=0), 1),
        "waited_over_1s": len(slow),
        "trouble_s": round(max(slow) - lost, 1) if slow else 0.0,
        "longest_wait_s": round(max(a.at - a.due for a in answers), 1),
        "sent_again": len(hit),
        "latency_ms": {name: paying(*part) for name, part in parts.items()},
        "answered_by": {
            name: dict(Counter(REGIONS[a.region].name for a in answers if a1 <= a.due < a2))
            for name, (a1, a2) in parts.items()
        },
    }


def wait_until_whole(db_urls: list[str], check: str) -> None:
    """Until any region could be lost again, and the first one leads (db/regions_check.sql)."""
    until = time.monotonic() + 600
    while time.monotonic() < until:
        with contextlib.suppress(psycopg.Error), connect_somewhere(db_urls) as conn:
            if conn.execute(check).fetchone() == (0, 0):
                return
        time.sleep(2)
    raise TimeoutError("the copies are not back where they belong after ten minutes")


def connect_somewhere(db_urls: list[str]):
    """Any region has all of the books."""
    until, i = time.monotonic() + 60, 0
    while True:
        try:
            conn = verify.connect(db_urls[i % len(db_urls)])
            conn.execute("SELECT count(*) FROM ledger.ledger_accounts")
            return conn
        except Exception:
            i += 1
            if time.monotonic() > until:
                raise
            time.sleep(1)


def markdown(rows: list[dict]) -> str:
    lines = [
        "| what happened | longest time without a confirmed payment | waited over 1 s | longest wait | sent again |"
        " payment before, without it (p50 / p99 ms) | confirmed | wrong |",
        "| --- | ---: | ---: | ---: | ---: | --- | ---: | ---: |",
    ]
    for r in rows:
        times = " → ".join(
            f"{t['p50']:.0f} / {t['p99']:.0f}" if (t := r["latency_ms"][part]) else "none"
            for part in ("before", "without it")
        )
        lines.append(
            f"| {r['what']} | {r['silence_s']} s | {r['waited_over_1s']} | {r['longest_wait_s']} s |"
            f" {r['sent_again']} | {times} | {r['confirmed']} of {r['answers']} | {len(r['problems'])} |"
        )
    lines += [f"- WRONG ({r['case']}): {p}" for r in rows for p in r["problems"][:20]]
    return "\n".join(lines)


class RegionNemesis(Nemesis):
    """What nemesis.py does to three servers in one place, done to three regions of two."""

    servers = {i: name for i, name in enumerate((s for r in REGIONS for s in r.servers), 1)}  # noqa: RUF012
    KINDS = ("lose_region", "cut_region", "kill_core", "freeze_core", "kill_database", "freeze_database",
             "deaf_to_region", "bend_clock", "break_clock")  # fmt: skip
    LASTS = (8, 18)  # long enough for the leaders to have moved, mostly

    def lose_region(self) -> tuple[str, Callable[[], None]]:
        region = self.rng.choice(REGIONS)
        region.lose()
        return f"{region.name} lost", region.bring_back

    def cut_region(self) -> tuple[str, Callable[[], None]]:
        region = self.rng.choice(REGIONS)
        region.cut()
        return f"{region.name} cut off", region.mend

    def kill_core(self) -> tuple[str, Callable[[], None]]:
        region = self.rng.choice(REGIONS)
        sh("docker", "kill", region.core)
        return f"core in {region.name} killed", lambda: sh("docker", "start", region.core)

    def freeze_core(self) -> tuple[str, Callable[[], None]]:
        region = self.rng.choice(REGIONS)
        sh("docker", "pause", region.core)
        return f"core in {region.name} frozen", lambda: sh("docker", "unpause", region.core)

    def deaf_to_region(self) -> tuple[str, Callable[[], None]]:
        """One region does not hear a second one, which still hears it."""
        region, other = self.rng.sample(REGIONS, 2)
        inside = ("nsenter", "-t", str(self.pid(region.cables)), "-n", "iptables")
        sh(*inside, "-A", "INPUT", "-s", other.address, "-j", "DROP")
        return f"{region.name} deaf to {other.name}", lambda: sh(*inside, "-F", "INPUT")

    def heal(self) -> None:
        for region in REGIONS:
            sh("docker", "unpause", region.core, *region.servers, check=False)
            sh("nsenter", "-t", str(self.pid(region.cables)), "-n", "iptables", "-F", "INPUT")
            region.bring_back()
        self.right_clocks()
