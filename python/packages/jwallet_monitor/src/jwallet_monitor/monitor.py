"""Runs each check on its own schedule and keeps its latest samples."""

import logging
import threading
import time

from jwallet_common import runtime
from psycopg_pool import ConnectionPool

from .checks import CHECKS, HELP, Check
from .metrics import Sample, render

log = logging.getLogger("jwallet_monitor")

# Reads this far in the past take no locks and block nothing.
STALENESS = "-4s"
STATEMENT_TIMEOUT = "10s"


class Monitor:
    """One thread per check: a slow query delays only its own numbers.

    When a check fails, its last samples are dropped rather than repeated, so
    an old "all is well" is never mistaken for a new one; check_success = 0
    raises its own alert.
    """

    def __init__(self, pool: ConnectionPool, checks: tuple[Check, ...] = CHECKS) -> None:
        self._pool = pool
        self._checks = checks
        self._lock = threading.Lock()
        self._samples: dict[str, list[Sample]] = {}
        self._status: dict[str, list[Sample]] = {}
        self._last_success: dict[str, float] = {}

    def run_check(self, check: Check) -> None:
        started = time.monotonic()
        try:
            with self._pool.connection() as conn, conn.transaction():
                conn.execute(f"SET LOCAL statement_timeout = '{STATEMENT_TIMEOUT}'")
                conn.execute(f"SET TRANSACTION AS OF SYSTEM TIME '{STALENESS}'")
                samples = check.collect(conn)
            ok = True
        except Exception as error:  # one failing check must not stop the others
            log.warning("check %s failed: %s", check.name, type(error).__name__, exc_info=True)
            samples, ok = [], False
        labels = {"check": check.name}
        with self._lock:
            if ok:
                self._last_success[check.name] = time.time()
            self._samples[check.name] = samples
            self._status[check.name] = [
                Sample("jwallet_monitor_check_success", int(ok), labels),
                Sample("jwallet_monitor_check_duration_seconds", round(time.monotonic() - started, 4), labels),
            ]
            if last := self._last_success.get(check.name):
                self._status[check.name].append(
                    Sample("jwallet_monitor_check_last_success_timestamp_seconds", last, labels)
                )

    def start(self, stop: threading.Event) -> list[threading.Thread]:
        threads = [
            threading.Thread(target=self._loop, args=(check, stop), name=f"check-{check.name}", daemon=True)
            for check in self._checks
        ]
        for thread in threads:
            thread.start()
        return threads

    def _loop(self, check: Check, stop: threading.Event) -> None:
        while not stop.is_set():
            self.run_check(check)
            stop.wait(check.every_seconds)

    def render(self) -> str:
        with self._lock:
            samples = [s for group in (*self._samples.values(), *self._status.values()) for s in group]
        samples.append(Sample("jwallet_monitor_gil_enabled", int(runtime.gil_enabled())))
        return render(samples, HELP)

    def ready(self) -> bool:
        """Every check has run, and at least one of them reached the database."""
        with self._lock:
            return len(self._status) == len(self._checks) and bool(self._last_success)
