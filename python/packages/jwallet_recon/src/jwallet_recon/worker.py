"""recon worker: claim queued runs and execute them.

Run with: uv run jwallet-recon
"""

import logging
import os
import signal
import socket
import threading

from jwallet_common import db, jobs, runtime

from . import ledger_integrity, stripe_match

log = logging.getLogger("jwallet_recon")

HANDLERS = {
    "ledger_integrity": ledger_integrity.run,
    "stripe_match": stripe_match.run,
}


def main() -> None:
    logging.basicConfig(level=os.environ.get("LOG_LEVEL", "INFO"))
    runtime.report("recon")
    pool = db.pool()
    worker_id = f"{socket.gethostname()}:{os.getpid()}"
    stop = threading.Event()
    signal.signal(signal.SIGTERM, lambda *_: stop.set())
    signal.signal(signal.SIGINT, lambda *_: stop.set())

    while not stop.is_set():
        with pool.connection() as conn:
            claimed = jobs.claim(conn, worker_id, list(HANDLERS))
        if claimed is None:
            stop.wait(2.0)
            continue
        log.info("claimed run %s (%s)", claimed.id, claimed.run_type)
        try:
            found = HANDLERS[claimed.run_type](pool, claimed.id)
            log.info("run %s done, %d exceptions", claimed.id, found)
            error = None
        except Exception as exc:  # recorded on the run, never swallowed silently
            log.exception("run %s failed", claimed.id)
            error = repr(exc)
        with pool.connection() as conn:
            jobs.finish(conn, claimed.id, error)


if __name__ == "__main__":
    main()
