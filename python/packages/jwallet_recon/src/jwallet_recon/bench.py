"""Benchmark the matcher with 1, 2, 4 and 8 threads on synthetic data.

    uv run --python 3.14t jwallet-recon-bench --items 400000
    uv run --python 3.14  jwallet-recon-bench --items 400000

On the free-threaded build the shards run in parallel and the time drops with
threads; on the default build the GIL lets one thread run Python at a time, so
extra threads add overhead and little else. The first line says which you got.
"""

import argparse
import random
import time
from datetime import UTC, datetime, timedelta

from jwallet_common import runtime

from .matching import ExternalItem, InternalItem, Policy, match


def synthetic(n: int, seed: int = 7) -> tuple[list[InternalItem], list[ExternalItem], Policy]:
    rng = random.Random(seed)
    now = datetime(2026, 12, 6, tzinfo=UTC)
    start = now - timedelta(days=7)
    internal, external = [], []
    for k in range(n):
        at = start + timedelta(seconds=rng.randrange(6 * 86400))
        source = rng.choice(("capture", "capture", "capture", "refund", "transfer", "payout"))
        sid = f"{source[:2]}_{k:09d}"
        amount = rng.randrange(100, 500_000)
        sign = -1 if source in ("refund", "transfer") else 1
        roll = rng.random()
        if roll > 0.002:  # 0.2% exist only at Stripe
            internal.append(InternalItem(source, f"int-{k}", sid, amount, "usd", "succeeded", at))
        if roll < 0.998:  # 0.2% exist only with us
            drift = 1 if roll < 0.001 else 0  # 0.1% amount mismatch
            external.append(ExternalItem(source, sid, f"txn_{k}", sign * amount + drift, "usd", "succeeded", at))
    return internal, external, Policy(start, now, now)


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--items", type=int, default=200_000)
    ap.add_argument("--threads", default="1,2,4,8")
    ap.add_argument("--repeat", type=int, default=3)
    args = ap.parse_args()
    facts = runtime.report("recon-bench")
    print(f"python {facts['python']} free_threaded_build={facts['free_threaded_build']} gil={facts['gil_enabled']}")
    internal, external, policy = synthetic(args.items)
    base = None
    for threads in (int(t) for t in args.threads.split(",")):
        best = float("inf")
        for _ in range(args.repeat):
            t0 = time.perf_counter()
            result = match(internal, external, policy, threads=threads, shards=max(threads, 1) * 4)
            best = min(best, time.perf_counter() - t0)
        base = base or best
        rate = (len(internal) + len(external)) / best
        print(
            f"threads={threads:<2} best={best:.3f}s items/s={rate:,.0f} speedup={base / best:.2f}x "
            f"matched={result.counts['matched']} findings={len(result.findings)}"
        )


if __name__ == "__main__":
    main()
