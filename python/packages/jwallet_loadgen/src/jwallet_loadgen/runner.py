"""Runs one scenario: setup, a timed closed-loop phase on N threads, then
resolving every unknown outcome and checking the ledger.

Each worker thread owns its connection, random generator and stats, so the
only things threads share are the scenario's read-only wallet list and two
lists they append to. On 3.14t those appends take a per-list lock for a few
nanoseconds; nothing else serialises the workers.
"""

import random
import threading
import time
import uuid
from dataclasses import dataclass, field

from jwallet_common import runtime

from . import metrics, verify
from .core import Core, Outcome
from .grpc_h2 import Reply
from .scenarios import SCENARIOS, Op, Scenario


@dataclass(slots=True)
class RunResult:
    scenario: str
    description: str
    actor: str
    metrics: dict
    resolved_after_run: dict
    problems: list[str] = field(default_factory=list)
    skipped: str = ""

    @property
    def valid(self) -> bool:
        return not self.problems and not self.skipped


def run_scenario(
    core: Core,
    name: str,
    db_url: str | None,
    threads: int = 16,
    duration_s: float = 10.0,
    wallets: int = 200,
    seed: int = 1,
    orders: int = 0,
    loading: threading.Event | None = None,
) -> RunResult:
    """loading is set once the setup is over and the load itself has begun."""
    actor = f"loadgen-{uuid.uuid4()}"
    scenario: Scenario = SCENARIOS[name](actor, wallets=wallets)
    scenario.orders = orders
    missing = [m for m in scenario.required_methods() if not core.implements(m)]
    if missing:
        return RunResult(name, scenario.description, actor, {}, {}, skipped=f"core does not implement {missing}")

    scenario.setup(core, threads)

    stats = [metrics.ThreadStats() for _ in range(threads)]
    committed: list[tuple[Op, Reply]] = []
    unknown: list[Op] = []
    stop = threading.Event()
    start = threading.Barrier(threads + 1)

    def worker(i: int) -> None:
        rng = random.Random(seed * 10_007 + i)
        mine = stats[i]
        start.wait()
        with metrics.CpuClock() as clock:
            while not stop.is_set():
                op = scenario.next_op(core, rng)
                attempted = core.submit(op.method, op.payload)
                mine.record(attempted)
                if attempted.outcome is Outcome.COMMITTED:
                    committed.append((op, attempted.reply))
                elif attempted.outcome is Outcome.UNKNOWN:
                    unknown.append(op)
        mine.cpu_s, mine.wall_s = clock.cpu_s, clock.wall_s
        core.close_thread_channel()

    workers = [threading.Thread(target=worker, args=(i,), name=f"load-{i}") for i in range(threads)]
    for w in workers:
        w.start()
    start.wait()
    t0 = time.perf_counter()
    if loading:
        loading.set()
    time.sleep(duration_s)
    stop.set()
    for w in workers:
        w.join()
    wall = time.perf_counter() - t0
    result_metrics = metrics.merge(stats, wall)

    # Every request whose outcome we never learned is asked again with its key
    # until core gives a definite answer. Only then is the model complete.
    resolved = {"unknown": len(unknown), "committed": 0, "declined": 0, "failed": 0, "still_unknown": 0}
    for op in unknown:
        attempted = core.submit(op.method, op.payload, give_up_after_s=60)
        resolved[attempted.outcome.value if attempted.outcome is not Outcome.UNKNOWN else "still_unknown"] += 1
        if attempted.outcome is Outcome.COMMITTED:
            committed.append((op, attempted.reply))
    core.close_thread_channel()

    result = RunResult(name, scenario.description, actor, result_metrics, resolved)
    if resolved["still_unknown"]:
        result.problems.append(f"{resolved['still_unknown']} requests never reached a definite outcome")
    if db_url:
        with verify.connect(db_url) as conn:
            expected = scenario.expected(committed)
            result.problems += verify.ledger_problems(conn)
            result.problems += verify.run_problems(conn, actor, scenario.all_wallets(), expected)
    else:
        result.problems.append("no database URL, so the ledger was not reconciled: the run cannot count")
    return result


def environment() -> dict[str, object]:
    facts = runtime.report("jwallet-loadgen")
    return {k: v for k, v in facts.items() if k != "service"}
