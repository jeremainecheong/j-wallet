"""Throughput of the fake under parallel clients: ``python -m stripe_fake.bench``.

Run it on both builds to see what free threading buys (ADR 0003)::

    uv run --python 3.14t python -m stripe_fake.bench
    uv run --python 3.14  python -m stripe_fake.bench

Clients and server share one process, so the GIL (or its absence) affects both.
"""

import argparse
import json
import threading
import time

from .client import FakeClient
from .server import FakeStripe, runtime_facts


def run(threads: int, per_thread: int) -> float:
    with FakeStripe(port=0, webhook_url=None) as fake:
        barrier = threading.Barrier(threads + 1)

        def worker(n: int) -> None:
            client = FakeClient(fake.url)
            params = {"amount": 1000, "currency": "usd", "payment_method": "pm_card_visa", "confirm": True}
            barrier.wait()
            for i in range(per_thread):
                status, _ = client.stripe("POST", "/v1/payment_intents", params, idempotency_key=f"{n}:{i}")
                assert status == 200, status
            client.close()

        pool = [threading.Thread(target=worker, args=(n,)) for n in range(threads)]
        for t in pool:
            t.start()
        barrier.wait()
        started = time.perf_counter()
        for t in pool:
            t.join()
        return threads * per_thread / (time.perf_counter() - started)


def main() -> None:
    p = argparse.ArgumentParser(prog="stripe_fake.bench")
    p.add_argument("--threads", default="1,2,4,8,16")
    p.add_argument("--requests", type=int, default=4000, help="total requests per run")
    args = p.parse_args()
    facts = runtime_facts()
    results = {}
    for n in (int(x) for x in args.threads.split(",")):
        results[n] = round(run(n, max(1, args.requests // n)))
        print(f"{n:>3} client threads: {results[n]:>6} confirmed PaymentIntents/s", flush=True)
    print(json.dumps({**facts, "per_second": results}))


if __name__ == "__main__":
    main()
