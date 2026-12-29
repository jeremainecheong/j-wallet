"""Traffic at a fixed pace through edge_api, for questions a speed check cannot answer.

    How do we hold up for an hour? In a burst? With one shop taking most of the
    sales? How long are we away when a service dies, and is anything lost?

Load is open-loop: requests are due at fixed times whether or not earlier ones
have been answered, as with real people. A request's time runs from the moment
it was due, so when the system stalls, everyone who would have been waiting is
counted, not only the few requests that were in flight.

A request that fails is counted as failed, then sent again with the same
idempotency key until it gets a final answer, as a client library would. Every
payment and transfer someone was told had worked is looked up in the database
afterwards: that is the data-loss check.
"""

import os
import random
import subprocess
import threading
import time
import uuid
from collections import Counter
from concurrent.futures import ThreadPoolExecutor
from dataclasses import dataclass, field
from pathlib import Path

from . import metrics, verify
from .core import Core
from .edge import APPROVE, CHECKOUT_QUERY, SEND, WALLET_QUERY, Edge, World

# What people do, out of 100: mostly look, sometimes pay.
MIX = {
    "wallet-page": 25,
    "checkout-page": 20,
    "pay": 20,
    "send-money": 10,
    "create-order": 10,
    "orders-page": 5,
    "balance": 5,
    "payouts-page": 5,
}
MONEY = {"pay": "payments.payments", "send-money": "wallet.transfers"}
KEEP_TRYING_S = 120.0
BUSY = 503


@dataclass(slots=True)
class Request:
    due: float  # seconds after the start
    kind: str


@dataclass(slots=True)
class Done:
    due: float
    kind: str
    first_ok: bool  # the first try worked
    latency: float  # due to first answer, good or bad
    final_s: float  # due to the final answer, retries included
    ok: bool
    status: int  # of the first try


@dataclass(slots=True)
class Plan:
    rate: float
    duration_s: float
    burst: tuple[float, float, float] | None = None  # starts at, lasts, rate
    hot_share: float = 0.0  # part of the sales that go to one shop
    events: list[tuple[float, str]] = field(default_factory=list)  # (seconds, shell command)
    watch: Path | None = None  # directory of <service>.pid files

    def schedule(self, seed: int) -> list[Request]:
        """Random arrivals (a Poisson process): people do not take turns."""
        rng, out, t = random.Random(seed), [], 0.0
        kinds, weights = list(MIX), list(MIX.values())
        while True:
            rate = self.rate
            if self.burst and self.burst[0] <= t < self.burst[0] + self.burst[1]:
                rate = self.burst[2]
            t += rng.expovariate(rate)
            if t >= self.duration_s:
                return out
            out.append(Request(t, rng.choices(kinds, weights)[0]))


class Steady:
    def __init__(self, core: Core, edge: Edge, world: World, plan: Plan, threads: int, seed: int):
        self.core, self.edge, self.world, self.plan, self.threads = core, edge, world, plan, threads
        self.requests = plan.schedule(seed)
        self.seed = seed
        self.done: list[Done] = []
        self.told: dict[str, list[str]] = {kind: [] for kind in MONEY}  # ids we were told went through
        self.sizes: list[tuple[float, dict[str, dict[str, float]]]] = []
        self.events: list[dict] = []
        self.unpaid: list[str] = []
        self.late = 0  # requests we sent late ourselves, having no free thread

    def prepare(self) -> None:
        """One unpaid order for every payment due, made ahead so making them is not part of what is timed."""
        rng = random.Random(self.seed)
        shops = self.world.merchants
        wanted = [
            shops[0] if rng.random() < self.plan.hot_share else rng.choice(shops)
            for r in self.requests
            if r.kind == "pay"
        ]
        with ThreadPoolExecutor(max_workers=16) as ex:
            self.unpaid = list(ex.map(lambda m: self.world.order(self.core, m), wanted))

    # -- one request ------------------------------------------------------------

    def call(self, kind: str, rng: random.Random):
        """A function that makes the request once and returns (answered well, status, id of what it made)."""
        world, edge = self.world, self.edge
        buyer = rng.choice(world.buyers)
        shop = world.merchants[0] if rng.random() < self.plan.hot_share else rng.choice(world.merchants)
        key = str(uuid.uuid4())

        def graphql(query: str, variables: dict, read=lambda data: ""):
            def once() -> tuple[bool, int, str]:
                status, data = edge.graphql(query, variables, buyer.token)
                made = read(data) if status == 200 else ""
                return status == 200 and made is not None, status, made or ""

            return once

        def rest(method: str, path: str, body: object = None):
            def once() -> tuple[bool, int, str]:
                status, _ = edge.request(
                    method, path, {"Authorization": f"Bearer {shop.key}", "Idempotency-Key": key}, body
                )
                return status in (200, 201), status, ""

            return once

        match kind:
            case "wallet-page":
                return graphql(WALLET_QUERY, {"currency": "USD"})
            case "checkout-page":
                return graphql(CHECKOUT_QUERY, {"orderId": rng.choice(world.open_orders)}, lambda d: "" if d else None)
            case "pay":
                order = self.unpaid.pop()
                variables = {"input": {"orderId": order, "fundingKind": "WALLET", "idempotencyKey": key}}
                return graphql(
                    APPROVE, variables, lambda d: ((d.get("approveOrder") or {}).get("payment") or {}).get("id")
                )
            case "send-money":
                dest = rng.choice([b for b in world.buyers if b is not buyer])
                variables = {
                    "input": {"amountMinor": "1", "currency": "USD", "idempotencyKey": key, "toBuyerId": dest.id}
                }
                return graphql(SEND, variables, lambda d: (d.get("sendMoney") or {}).get("transferId"))
            case "create-order":
                return rest("POST", "/v1/orders", {"amount": 1200, "currency": "usd"})
            case "orders-page":
                return rest("GET", "/v1/orders?limit=100")
            case "balance":
                return rest("GET", "/v1/balance?currency=usd")
            case _:
                return rest("GET", "/v1/payouts?limit=100")

    def handle(self, request: Request, start: float, rng: random.Random) -> None:
        once = self.call(request.kind, rng)
        due = start + request.due
        self.late += time.perf_counter() - due > 0.1  # only racy by a request or two
        first_ok, status, made = once()
        turned_away = status == BUSY
        ok, latency, wait = first_ok, time.perf_counter() - due, 0.1
        while not ok and time.perf_counter() - due < KEEP_TRYING_S:
            # Told to come back later, wait as our client libraries do; cut off, try again at once.
            pause = max(1.0, wait * 5) if turned_away else wait
            time.sleep(rng.uniform(pause / 2, pause))
            wait = min(wait * 2, 2.0)
            ok, again, made = once()
            turned_away = again == BUSY
        self.done.append(Done(request.due, request.kind, first_ok, latency, time.perf_counter() - due, ok, status))
        if ok and request.kind in MONEY:
            self.told[request.kind].append(made)

    # -- the run ----------------------------------------------------------------

    def run(self) -> None:
        todo = iter(self.requests)
        lock = threading.Lock()
        start = time.perf_counter() + 0.5
        stop = threading.Event()

        def worker(i: int) -> None:
            rng = random.Random(self.seed * 7_919 + i)
            while True:
                with lock:
                    request = next(todo, None)
                if request is None:
                    return
                if (wait := start + request.due - time.perf_counter()) > 0:
                    time.sleep(wait)
                self.handle(request, start, rng)

        extras = [threading.Thread(target=self._watch, args=(start, stop))]
        extras += [threading.Thread(target=self._event, args=(start, at, cmd)) for at, cmd in self.plan.events]
        workers = [threading.Thread(target=worker, args=(i,)) for i in range(self.threads)]
        for t in [*extras, *workers]:
            t.start()
        for t in workers:
            t.join()
        stop.set()
        for t in extras:
            t.join()

    def _event(self, start: float, at: float, command: str) -> None:
        time.sleep(max(0.0, start + at - time.perf_counter()))
        began = time.perf_counter() - start
        code = subprocess.run(command, shell=True, check=False, capture_output=True).returncode
        self.events.append(
            {"at": round(began, 1), "ended": round(time.perf_counter() - start, 1), "command": command, "exit": code}
        )

    def _watch(self, start: float, stop: threading.Event) -> None:
        if not self.plan.watch:
            return
        while not stop.wait(10.0):
            now = {p.stem: size for p in self.plan.watch.glob("*.pid") if (size := process_size(p))}
            self.sizes.append((time.perf_counter() - start, now))

    def _trouble(self, done: list[Done]) -> list[dict]:
        events = sorted(self.events, key=lambda e: e["at"])
        ends = [*(e["at"] for e in events), self.plan.duration_s + 1][1:]
        return [e | trouble_after(done, e["at"], end) for e, end in zip(events, ends, strict=True)]

    # -- the report ----------------------------------------------------------------

    def report(self, db_url: str, window_s: float) -> dict:
        done = sorted(self.done, key=lambda d: d.due)
        failed = [d for d in done if not d.first_ok]
        with verify.connect(db_url) as conn:
            problems = verify.ledger_problems(conn)
            lost = {}
            for kind, table in MONEY.items():
                ids = self.told[kind]
                (rows,) = conn.execute(f"SELECT count(*) FROM {table} WHERE id = ANY(%s::UUID[])", (ids,)).fetchone()  # noqa: S608
                lost[kind] = len(ids) - rows
        never = sum(not d.ok for d in done)
        problems += [f"{n} {kind} we said had worked are not in the database" for kind, n in lost.items() if n]
        problems += [f"{never} requests never got a good answer in {KEEP_TRYING_S:.0f} s"] if never else []
        return {
            "requests": len(done),
            "failed_first_try": len(failed),
            "success_rate": round(1 - len(failed) / len(done), 6),
            "first_try_statuses": dict(Counter(str(d.status) for d in failed)),
            "never_answered": never,
            "confirmed_money_moves": sum(len(ids) for ids in self.told.values()),
            "lost_money_moves": sum(lost.values()),
            "latency_ms": latency([d.latency for d in done if d.first_ok]),
            "with_retries_ms": latency([d.final_s for d in done if d.ok]),
            "by_kind": {k: latency([d.latency for d in done if d.kind == k and d.first_ok]) for k in MIX},
            "windows": windows(done, window_s, self.plan.duration_s),
            "events": self._trouble(done),
            "sizes": growth(self.sizes),
            "sent_late": self.late,
            "problems": problems,
        }


def process_size(pidfile: Path) -> dict[str, float] | None:
    """Memory, open files and threads of a process, from /proc. None when it is not running."""
    try:
        pid = int(pidfile.read_text())
        status = dict(
            line.split(":", 1) for line in Path(f"/proc/{pid}/status").read_text().splitlines() if ":" in line
        )
        return {
            "mb": round(int(status["VmRSS"].split()[0]) / 1024, 1),
            "files": len(os.listdir(f"/proc/{pid}/fd")),
            "threads": int(status["Threads"]),
        }
    except OSError, ValueError, KeyError:
        return None


def latency(seconds: list[float]) -> dict[str, float]:
    ordered = sorted(seconds)
    return {f"p{p:g}": round(metrics.percentile(ordered, p) * 1000, 1) for p in (50, 95, 99, 99.9, 100)}


def windows(done: list[Done], size_s: float, duration_s: float) -> list[dict]:
    rows = []
    for i in range(int(-(-duration_s // size_s))):
        some = [d for d in done if i * size_s <= d.due < (i + 1) * size_s]
        good = latency([d.latency for d in some if d.first_ok])
        rows.append(
            {"from_s": round(i * size_s), "requests": len(some), "failed": sum(not d.first_ok for d in some)}
            | {k: good[k] for k in ("p50", "p99")}
        )
    return rows


def trouble_after(done: list[Done], at: float, until: float, settled_s: float = 5.0) -> dict:
    """How long things were bad after an event: from the first failed or slow (over a second) request to the last,
    as long as they come within settled_s of each other."""
    # A request due just before the event can still be caught by it.
    bad = [d.due for d in done if at - 1 <= d.due < until - 1 and (not d.first_ok or d.latency > 1.0)]
    if not bad:
        return {"trouble_s": 0.0, "failed": 0, "failed_or_slow": 0, "longest_wait_s": 0.0}
    end = bad[0]
    for due in bad:
        if due > end + settled_s:
            break
        end = due
    inside = [d for d in done if bad[0] <= d.due <= end]
    return {
        "trouble_s": round(end - bad[0], 1),
        "failed": sum(not d.first_ok for d in inside),
        "failed_or_slow": sum(not d.first_ok or d.latency > 1.0 for d in inside),
        "longest_wait_s": round(max(d.final_s for d in inside), 1),
    }


def growth(sizes: list[tuple[float, dict]]) -> dict[str, dict]:
    """Per service: size after warming up (a quarter in) and at the end, and the steady growth between."""
    warm = sizes[len(sizes) // 4 :]
    out: dict[str, dict] = {}
    for name in sorted({n for _, now in warm for n in now}):
        points = [(t, now[name]) for t, now in warm if name in now]
        if len(points) < 6:
            continue
        third = max(1, len(points) // 3)

        # The median of the first and the last third: garbage collection makes single readings jump.
        def middle(some, what):
            return sorted(p[1][what] for p in some)[len(some) // 2]

        hours = (points[-1][0] - points[0][0]) * (2 / 3) / 3600
        thirds = {"early": points[:third], "late": points[-third:]}
        row = {f"{w}_{when}": middle(some, w) for w in ("mb", "files", "threads") for when, some in thirds.items()}
        out[name] = row | {"mb_per_hour": round((row["mb_late"] - row["mb_early"]) / hours, 1)}
    return out


def run(core: Core, edge: Edge, db_url: str, plan: Plan, threads: int, buyers: int, merchants: int, seed: int) -> dict:
    world = World.build(core, edge, buyers, merchants, orders_each=100, threads=16)
    steady = Steady(core, edge, world, plan, threads, seed)
    steady.prepare()
    steady.run()
    return steady.report(db_url, window_s=max(5.0, plan.duration_s / 12))
