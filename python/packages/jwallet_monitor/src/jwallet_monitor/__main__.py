"""Run with: uv run jwallet-monitor  (metrics on METRICS_PORT, default 9394)."""

import os
import signal
import threading

from jwallet_common import admin, db, db_login, logs, runtime

from .checks import CHECKS
from .database_profile import DatabaseProfile
from .monitor import Monitor


def main() -> None:
    logs.setup("monitor")
    runtime.report("monitor")
    pool = db.pool(os.environ["MONITOR_DATABASE_URL"], max_size=len(CHECKS))
    monitor = Monitor(pool)
    stop = threading.Event()
    for received in (signal.SIGTERM, signal.SIGINT):
        signal.signal(received, lambda *_: stop.set())
    login, console = db_login.of_process(), os.environ.get("DATABASE_CONSOLE_URL")
    files = {"/debug/pprof/profile": DatabaseProfile(console, login).read} if login and console else None
    admin.start(
        int(os.environ.get("METRICS_PORT", "9394")),
        metrics=lambda: monitor.render() + db_login.metrics(),
        ready=monitor.ready,
        files=files,
    )
    monitor.start(stop)
    stop.wait()
    pool.close()


if __name__ == "__main__":
    main()
