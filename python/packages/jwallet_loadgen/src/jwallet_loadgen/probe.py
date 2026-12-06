"""Does this interpreter run Python threads in parallel? Measure, don't assume.

Runs the same pure-Python work on 1 thread and on N threads. With the GIL,
N threads take about N times as long as one (they take turns). On a
free-threaded build with the GIL really off, they take about as long as one.
"""

import os
import threading
import time

from jwallet_common import runtime


def _work(iterations: int) -> int:
    # Integer arithmetic in a Python loop: no C call that could drop the GIL.
    acc = 0
    for i in range(iterations):
        acc = (acc * 31 + i) % 1_000_003
    return acc


def _timed(threads: int, iterations: int) -> float:
    barrier = threading.Barrier(threads + 1)

    def run() -> None:
        barrier.wait()
        _work(iterations)

    workers = [threading.Thread(target=run, name=f"probe-{i}") for i in range(threads)]
    for w in workers:
        w.start()
    start = time.perf_counter()
    barrier.wait()
    for w in workers:
        w.join()
    return time.perf_counter() - start


def run(threads: int | None = None, iterations: int = 5_000_000, repeats: int = 3) -> dict[str, object]:
    threads = threads or min(8, os.cpu_count() or 1)
    # Best of a few tries: shared CI machines have noisy neighbours, and the
    # fastest run is the one least disturbed by them.
    one = min(_timed(1, iterations) for _ in range(repeats))
    many = min(_timed(threads, iterations) for _ in range(repeats))
    # Ideal parallel speedup is `threads`; with the GIL it is about 1.
    speedup = threads * one / many if many else 0.0
    return {
        "threads": threads,
        "cpus": os.cpu_count(),
        "one_thread_s": round(one, 3),
        "n_threads_s": round(many, 3),
        "speedup": round(speedup, 2),
        "efficiency": round(speedup / threads, 2),
        "gil_enabled": runtime.gil_enabled(),
    }
