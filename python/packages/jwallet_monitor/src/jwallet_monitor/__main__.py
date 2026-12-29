"""Run with: uv run jwallet-monitor  (metrics on METRICS_PORT, default 9394)."""

import os
import signal
import threading

from jwallet_common import admin, db, logs, runtime

from .checks import CHECKS
from .monitor import Monitor


def main() -> None:
    logs.setup("monitor")
    runtime.report("monitor")
    pool = db.pool(os.environ["MONITOR_DATABASE_URL"], max_size=len(CHECKS))
    monitor = Monitor(pool)
    stop = threading.Event()
    for received in (signal.SIGTERM, signal.SIGINT):
        signal.signal(received, lambda *_: stop.set())
    admin.start(int(os.environ.get("METRICS_PORT", "9394")), metrics=monitor.render, ready=monitor.ready)
    monitor.start(stop)
    stop.wait()
    pool.close()


if __name__ == "__main__":
    main()
