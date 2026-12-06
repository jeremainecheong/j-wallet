"""Counters and latencies, kept per thread and merged once at the end.

Nothing here is shared between worker threads while they run, so the
measurement itself adds no locks and cannot serialise the threads it measures.
"""

import time
from collections import Counter
from dataclasses import dataclass, field

from . import grpc_h2
from .core import Attempted, Outcome


@dataclass(slots=True)
class ThreadStats:
    committed: int = 0
    declined: int = 0
    failed: int = 0
    unknown: int = 0  # still unknown when the run ended; resolved afterwards
    retries: int = 0  # extra attempts beyond the first, across all requests
    latencies_s: list[float] = field(default_factory=list)  # committed requests only
    error_codes: Counter = field(default_factory=Counter)  # every non-OK attempt, by status name
    cpu_s: float = 0.0  # this thread's own CPU time while it ran
    wall_s: float = 0.0

    def record(self, attempted: Attempted) -> None:
        self.retries += attempted.attempts - 1
        for code in attempted.codes:
            if code != grpc_h2.OK:
                self.error_codes[grpc_h2.CODE_NAMES.get(code, str(code))] += 1
        match attempted.outcome:
            case Outcome.COMMITTED:
                self.committed += 1
                self.latencies_s.append(attempted.latency_s)
            case Outcome.DECLINED:
                self.declined += 1
            case Outcome.FAILED:
                self.failed += 1
            case Outcome.UNKNOWN:
                self.unknown += 1


class CpuClock:
    """time.thread_time() measures CPU used by the calling thread only. Summed over
    all workers and divided by wall time, it says how many cores the workers kept
    busy at once: never above 1.0 with the GIL, up to the thread count without it."""

    def __enter__(self) -> CpuClock:
        self.cpu0, self.wall0 = time.thread_time(), time.perf_counter()
        return self

    def __exit__(self, *exc: object) -> None:
        self.cpu_s = time.thread_time() - self.cpu0
        self.wall_s = time.perf_counter() - self.wall0


def percentile(sorted_values: list[float], p: float) -> float:
    """Nearest-rank percentile of an already sorted list."""
    if not sorted_values:
        return 0.0
    rank = max(1, -(-len(sorted_values) * p // 100))  # ceil(n * p / 100)
    return sorted_values[int(rank) - 1]


def merge(stats: list[ThreadStats], wall_s: float) -> dict[str, object]:
    latencies = sorted(x for s in stats for x in s.latencies_s)
    errors: Counter = Counter()
    for s in stats:
        errors.update(s.error_codes)
    committed = sum(s.committed for s in stats)
    cpu = sum(s.cpu_s for s in stats)
    return {
        "threads": len(stats),
        "wall_s": round(wall_s, 3),
        "committed": committed,
        "committed_per_s": round(committed / wall_s, 1) if wall_s else 0.0,
        "declined": sum(s.declined for s in stats),
        "technical_errors": sum(s.failed for s in stats),
        "unknown_at_end": sum(s.unknown for s in stats),
        "retries": sum(s.retries for s in stats),
        "error_codes": dict(errors.most_common()),
        "latency_ms": {
            name: round(percentile(latencies, p) * 1000, 2)
            for name, p in (("p50", 50), ("p95", 95), ("p99", 99), ("max", 100))
        },
        "client_cpu_s": round(cpu, 3),
        # Average number of cores the worker threads used at the same time.
        "client_parallelism": round(cpu / wall_s, 2) if wall_s else 0.0,
    }
