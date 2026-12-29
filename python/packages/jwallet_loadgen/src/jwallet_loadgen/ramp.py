"""How much can jwallet take, what runs out first, and what happens past that?

Offers everyday traffic (steady.MIX) at one pace after another, each higher
than the last, and does not stop when things go wrong: the paces beyond the
ceiling show whether jwallet slows politely or falls over. Per pace:

- held:   how many got what they asked for within a second, on the first try
- paid:   the same for payments and transfers alone. Under too much load these
          should be the last to suffer
- told to wait: turned away at once with 503, which clients send again
- failed: anything else, which should never happen

The highest load is the last pace at which at least 99% held.
"""

import os
import threading
import time
from collections import Counter
from dataclasses import dataclass
from pathlib import Path

from .core import Core
from .edge import Edge, World
from .steady import BUSY, MONEY, Done, Plan, Steady, latency

GOOD_WITHIN_S = 1.0
HOLDS = 0.99
# A word in a process's command line -> what we call it. The first match counts.
PROCESSES = {
    "jwallet-loadgen": "the load itself",
    "bin/core": "core",
    "puma": "edge_api",
    "cockroach": "CockroachDB",
    "haproxy": "load balancer",
    "next": "web",
    "kafka": "Kafka",
    "redis": "Redis",
    "temporal": "Temporal",
}


@dataclass(slots=True)
class Cpu:
    """Processor time used per part of the system, for parts on this machine."""

    seconds: Counter
    at: float

    @classmethod
    def now(cls) -> Cpu:
        used: Counter = Counter()
        tick = os.sysconf("SC_CLK_TCK")
        for stat in Path("/proc").glob("[0-9]*/stat"):
            try:
                command = (stat.parent / "cmdline").read_bytes().replace(b"\0", b" ").decode(errors="replace")
                fields = stat.read_text().rpartition(")")[2].split()
            except OSError:
                continue  # it ended while we looked
            if command:
                name = next((name for word, name in PROCESSES.items() if word in command), "everything else")
                used[name] += (int(fields[11]) + int(fields[12])) / tick
        return cls(used, time.perf_counter())

    def since(self, before: Cpu) -> dict[str, float]:
        wall = self.at - before.at
        busy = {name: round((self.seconds[name] - before.seconds[name]) / wall, 2) for name in self.seconds}
        return {name: cores for name, cores in sorted(busy.items(), key=lambda b: -b[1]) if cores >= 0.05}


def step(steady: Steady, rate: float, seconds: float) -> dict:
    steady.prepare()
    measured: list[Cpu] = []

    def measure() -> None:
        # Leaves out the start, and the wait for the last answers.
        time.sleep(1.0)
        measured.append(Cpu.now())
        time.sleep(seconds - 1.5)
        measured.append(Cpu.now())

    meter = threading.Thread(target=measure)
    meter.start()
    steady.run()
    meter.join()
    before, after = measured
    return {"offered_per_s": rate, "cores": after.since(before), "sent_late": steady.late} | summary(
        steady.done, seconds
    )


def summary(done: list[Done], seconds: float) -> dict:
    money = [d for d in done if d.kind in MONEY]
    failed = Counter(str(d.status or "no answer") for d in done if not d.first_ok and d.status != BUSY)
    return {
        "requests": len(done),
        "held": share(done),
        "paid": share(money),
        # Work finished while the pace lasted, however many tries it took.
        "done_per_s": round(sum(d.ok and d.due + d.final_s <= seconds for d in done) / seconds, 1),
        "told_to_wait": round(sum(d.status == BUSY for d in done) / max(1, len(done)), 4),
        "failed": dict(failed),
        "never_answered": sum(not d.ok for d in done),
        "answered_ms": latency([d.latency for d in done]),
        "money_final_ms": latency([d.final_s for d in money if d.ok]),
    }


def good(done: Done) -> bool:
    return done.first_ok and done.latency <= GOOD_WITHIN_S


def share(done: list[Done]) -> float:
    return round(sum(map(good, done)) / max(1, len(done)), 4)


def highest(rows: list[dict]) -> float | None:
    """The last pace that held before the first that did not."""
    best = None
    for row in rows:
        if row["held"] < HOLDS:
            break
        best = row["offered_per_s"]
    return best


def run(
    core: Core, edge: Edge, db_url: str, rates: list[float], seconds: float, threads: int, buyers: int, merchants: int
) -> dict:
    world = World.build(core, edge, buyers, merchants, orders_each=100, threads=16)
    rows, problems = [], []
    for i, rate in enumerate(rates):
        steady = Steady(core, edge, world, Plan(rate, seconds), threads, seed=i + 1)
        rows.append(step(steady, rate, seconds))
        problems += steady.report(db_url, window_s=seconds)["problems"]
    return {"processors": os.cpu_count(), "steps": rows, "highest_per_s": highest(rows), "problems": problems}


def markdown(result: dict) -> str:
    lines = [
        "| offered per s | held | payments held | finished per s | told to wait | failed | answered: p50, p99 ms "
        "| payment done, p99 ms | processors busy |",
        "|---:|---:|---:|---:|---:|---|---|---:|---|",
    ]
    for r in result["steps"]:
        answered = r["answered_ms"]
        cores = ", ".join(f"{name} {n:.1f}" for name, n in list(r["cores"].items())[:4])
        failed = ", ".join(f"{n} x {status}" for status, n in r["failed"].items()) or "0"
        lines.append(
            f"| {r['offered_per_s']:.0f} | {r['held']:.1%} | {r['paid']:.1%} | {r['done_per_s']} "
            f"| {r['told_to_wait']:.1%} | {failed} | {answered['p50']:.0f}, {answered['p99']:.0f} "
            f"| {r['money_final_ms']['p99']:.0f} | {cores} |"
        )
    top = result["highest_per_s"]
    lines += ["", f"Highest load held: {f'{top:.0f} requests a second' if top else 'below the first pace'}."]
    if late := [r for r in result["steps"] if r["sent_late"] > r["requests"] / 100]:
        paces = ", ".join(f"{r['offered_per_s']:.0f}" for r in late)
        lines.append(f"The load generator itself fell behind at {paces} a second: do not trust those times.")
    lines += [f"- **WRONG**: {p}" for p in result["problems"]]
    return "\n".join(lines) + "\n"
