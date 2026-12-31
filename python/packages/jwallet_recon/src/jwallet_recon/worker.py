"""recon worker: claim queued runs and execute them.

Each kind of run has its own lane (a thread with its own claim loop), so a
long stripe_match never holds up the ledger integrity check queued behind it.
While a run executes, a heartbeat renews its lease (see jwallet_common.jobs).

Run with: uv run jwallet-recon
"""

import logging
import os
import signal
import socket
import threading

from jwallet_common import admin, db, db_login, jobs, logs, runtime

from . import ledger_integrity, ledger_log, stripe_match

log = logging.getLogger("jwallet_recon")

HANDLERS = {
    "ledger_integrity": ledger_integrity.run,
    "ledger_log": ledger_log.run,
    "stripe_match": stripe_match.run,
}
HEARTBEAT_SECONDS = 60


def _heartbeat(pool, run_id: str, worker_id: str, done: threading.Event) -> None:
    while not done.wait(HEARTBEAT_SECONDS):
        try:
            with pool.connection() as conn:
                if not jobs.heartbeat(conn, run_id, worker_id):
                    log.warning("run %s: lease lost to another worker", run_id)
                    return
        except Exception:  # a missed beat is retried; the lease outlasts several
            log.exception("run %s: heartbeat failed", run_id)


def run_one(pool, worker_id: str, run_types: list[str]) -> bool:
    """Claims and executes one run; False when nothing was queued."""
    with pool.connection() as conn:
        claimed = jobs.claim(conn, worker_id, run_types)
    if claimed is None:
        return False
    log.info("claimed run %s (%s)", claimed.id, claimed.run_type)
    done = threading.Event()
    beat = threading.Thread(target=_heartbeat, args=(pool, claimed.id, worker_id, done), daemon=True)
    beat.start()
    try:
        found = HANDLERS[claimed.run_type](pool, claimed.id)
        log.info("run %s done, %d exceptions", claimed.id, found)
        error = None
    except Exception as exc:  # recorded on the run, never swallowed silently
        log.exception("run %s failed", claimed.id)
        error = repr(exc)
    finally:
        done.set()
        beat.join()
    with pool.connection() as conn:
        if not jobs.finish(conn, claimed.id, worker_id, error):
            log.warning("run %s finished after its lease was taken over; result not recorded", claimed.id)
    return True


def _lane(pool, worker_id: str, run_types: list[str], stop: threading.Event) -> None:
    while not stop.is_set():
        try:
            if not run_one(pool, worker_id, run_types):
                stop.wait(2.0)
        except Exception:  # e.g. the database is briefly unreachable
            log.exception("lane %s: claim loop error", run_types)
            stop.wait(5.0)


def main() -> None:
    logs.setup("recon")
    facts = runtime.report("recon")
    pool = db.pool()
    worker_id = f"{socket.gethostname()}:{os.getpid()}"
    stop = threading.Event()
    signal.signal(signal.SIGTERM, lambda *_: stop.set())
    signal.signal(signal.SIGINT, lambda *_: stop.set())

    lanes = [
        threading.Thread(target=_lane, args=(pool, worker_id, [run_type], stop), name=f"lane-{run_type}")
        for run_type in HANDLERS
    ]
    for lane in lanes:
        lane.start()
    if port := os.environ.get("METRICS_PORT"):
        gil = f"# TYPE jwallet_recon_gil_enabled gauge\njwallet_recon_gil_enabled {int(facts['gil_enabled'])}\n"
        # What runs found is in the database, where jwallet_monitor reads it.
        admin.start(
            int(port), metrics=lambda: gil + db_login.metrics(), live=lambda: all(lane.is_alive() for lane in lanes)
        )
    for lane in lanes:
        lane.join()


if __name__ == "__main__":
    main()
