"""The service: a load every few minutes, and once a day a tidy-up and a comparison with the database.

One failure is no reason to stop: a load can always be repeated, and readers keep the last one that was finished.
What does not go away by itself shows in the metrics, and observability/prometheus/rules says when somebody is called.
"""

import logging
import os
import threading
import time
from datetime import UTC, datetime, timedelta
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

from pyspark.sql import SparkSession

from . import engine, login
from .audit import compare
from .feeds import Feeds
from .landing import Landing
from .load import Unbalanced, load
from .store import Lost, Store
from .tidy import tidy

log = logging.getLogger(__name__)
# Seconds until the next look, when the database has not sent enough for a load yet.
WAITING = 5

HELP = {
    "lake_cut_timestamp_seconds": "Everything the database committed up to this moment is in the lake.",
    "lake_loads_total": "Loads since the start, by how they ended.",
    "lake_load_seconds": "How long the last load took.",
    "lake_rows_added_total": "Rows brought in since the start.",
    "lake_fields_left_out_total": "Fields of events left out because their shape does not name them.",
    "lake_check_differences": "Days on which the lake and the database did not agree, at the last comparison.",
    "lake_check_timestamp_seconds": "When the lake was last compared with the database.",
}


class Figures:
    def __init__(self) -> None:
        self._values: dict[str, float] = {}
        self._lock = threading.Lock()

    def set(self, name: str, value: float) -> None:
        with self._lock:
            self._values[name] = value

    def add(self, name: str, value: float) -> None:
        with self._lock:
            self._values[name] = self._values.get(name, 0) + value

    def text(self) -> str:
        with self._lock:
            values = sorted(self._values.items())
        lines, before = [], None
        for name, value in values:
            family = name.split("{")[0]
            if family != before:
                kind = "counter" if family.endswith("_total") else "gauge"
                lines += [f"# HELP {family} {HELP[family]}", f"# TYPE {family} {kind}"]
            lines.append(f"{name} {value!r}")
            before = family
        return "\n".join(lines) + "\n"


def serve(port: int, figures: Figures) -> None:
    class Handler(BaseHTTPRequestHandler):
        timeout = 5

        def do_GET(self) -> None:
            body = {"/metrics": figures.text() + login.metrics(), "/readyz": "ok\n", "/healthz": "ok\n"}.get(self.path)
            self.send_response(200 if body else 404)
            self.send_header("content-type", "text/plain; version=0.0.4")
            self.end_headers()
            self.wfile.write((body or "").encode())

        def log_message(self, *args) -> None:
            """A scrape every few seconds is not worth a log line."""

    server = ThreadingHTTPServer(("0.0.0.0", port), Handler)
    threading.Thread(target=server.serve_forever, name="metrics", daemon=True).start()


def follow(spark: SparkSession, store: Store, feeds: Feeds, landing: Landing, every: float, keep_days: float) -> None:
    figures = Figures()
    for ending in ("done", "failed", "refused"):
        figures.set(f'lake_loads_total{{result="{ending}"}}', 0)
    serve(int(os.environ.get("METRICS_PORT") or 9394), figures)
    while True:
        began, pause = time.monotonic(), every
        try:
            done = _once(spark, store, feeds, landing, figures, keep_days)
            if not done:
                pause = min(every, WAITING)
        except Lost as reason:
            log.info("not loading now: %s", reason)
        except Unbalanced as reason:
            log.error("refused what arrived, readers keep the last good load: %s", reason)
            figures.add('lake_loads_total{result="refused"}', 1)
        except Exception:
            if spark.sparkContext._jsc.sc().isStopped():
                raise  # nothing works without it; whoever started us starts us again
            log.exception("a load failed and will be repeated")
            figures.add('lake_loads_total{result="failed"}', 1)
        time.sleep(max(1.0, pause - (time.monotonic() - began)))


def _once(spark: SparkSession, store: Store, feeds: Feeds, landing: Landing, figures: Figures, keep_days: float) -> bool:
    if cut := store.newest():
        figures.set("lake_cut_timestamp_seconds", float(cut.at / 10**9))
    done = load(spark, store, feeds, landing)
    if done:
        log.info("loaded %s", done.report())
        figures.add('lake_loads_total{result="done"}', 1)
        figures.set("lake_load_seconds", done.seconds)
        figures.add("lake_rows_added_total", sum(done.added.values()))
        figures.add("lake_fields_left_out_total", done.left_out)
    cut = store.newest()
    if cut is None:
        return False
    figures.set("lake_cut_timestamp_seconds", float(cut.at / 10**9))
    last = store.ask("SELECT checked_at, jsonb_array_length(differences) FROM lake.checks ORDER BY checked_at DESC LIMIT 1")
    if done and (not last or last[0][0] < datetime.now(UTC) - timedelta(days=1)):
        spark = engine.logged_in(spark)
        log.info("tidied up: %s", tidy(spark, store, keep_days))
        spark = engine.logged_in(spark)
        engine.open_views(spark, cut := store.newest() or cut)
        rows, differences = compare(spark, store, cut)
        log.log(logging.ERROR if differences else logging.INFO, "compared %s rows, %s differences", rows, len(differences))
        last = [(datetime.now(UTC), len(differences))]
    if last:
        figures.set("lake_check_timestamp_seconds", last[0][0].timestamp())
        figures.set("lake_check_differences", last[0][1])
    return bool(done)
