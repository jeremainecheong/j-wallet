"""The work nobody waits for, done until nothing is left of it: money released to every shop, sales counted for their
bills, and their reports made. Temporal starts it on a schedule; here it is timed. Right after `history` it has two
years to catch up with, and pages are only as fast as they are for a real shop once it has.
"""

import time

from . import proto
from .core import Core
from .grpc_h2 import UNAVAILABLE
from .shops import settle

BILLING = "/jwallet.core.v1.BillingService/"
REPORTS = "/jwallet.core.v1.ReportsService/"
AT_ONCE = 100  # shops


def run(core: Core, minutes: float) -> bool:
    """Prints how long each job took. False when one still had something to do after that many minutes."""
    jobs = {
        "release what shops may have": lambda: settle(core) or 0,
        "count sales for the bills": lambda: _done(core, BILLING + "RollUpUsage", {1: AT_ONCE}),
        "make the reports": lambda: _done(core, REPORTS + "BuildReports", {}),
    }
    finished = True
    for name, job in jobs.items():
        began = time.perf_counter()
        shops = 0
        while (did := job()) and time.perf_counter() - began < minutes * 60:
            shops += did
        finished &= not did
        notes = [f"{time.perf_counter() - began:,.0f} s", f"{shops:,} turns" * bool(shops), "not finished" * bool(did)]
        print(f"{name}: {', '.join(filter(None, notes))}", flush=True)
    return finished


def _done(core: Core, method: str, request: dict) -> int:
    for _ in range(5):
        reply = core.call(method, proto.encode(request), timeout=90.0)
        if reply.code != UNAVAILABLE:
            break  # core closes a connection after a minute, maybe in the middle of this
    if not reply.ok:
        raise RuntimeError(f"{method}: {reply.code_name}: {reply.message}")
    return proto.decode(reply.body).get(1, 0)
