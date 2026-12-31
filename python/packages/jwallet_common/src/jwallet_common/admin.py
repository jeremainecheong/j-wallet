"""/metrics, /healthz and /readyz on a private port, like the Ruby services."""

import logging
import threading
import urllib.parse
from collections.abc import Callable, Mapping
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

log = logging.getLogger("jwallet_common")


def start(
    port: int,
    metrics: Callable[[], str],
    ready: Callable[[], bool] = lambda: True,
    live: Callable[[], bool] = lambda: True,
    host: str = "0.0.0.0",
    files: Mapping[str, Callable[[dict[str, str]], bytes]] | None = None,  # path: gets the query, answers the bytes
) -> ThreadingHTTPServer:
    class Handler(BaseHTTPRequestHandler):
        disable_nagle_algorithm = True
        timeout = 5

        def do_GET(self) -> None:
            path, _, query = self.path.partition("?")
            match path:
                case "/metrics":
                    self._answer(200, "text/plain; version=0.0.4", metrics())
                case "/healthz":
                    self._health(live())
                case "/readyz":
                    self._health(live() and ready())
                case _ if files and path in files:
                    self._file(files[path], dict(urllib.parse.parse_qsl(query)))
                case _:
                    self._answer(404, "text/plain", "")

        def _health(self, ok: bool) -> None:
            self._answer(200 if ok else 503, "application/json", f'{{"status": "{"ok" if ok else "failing"}"}}')

        def _file(self, read: Callable[[dict[str, str]], bytes], query: dict[str, str]) -> None:
            try:
                self._answer(200, "application/octet-stream", read(query))
            except (OSError, ValueError, KeyError) as error:
                log.warning("%s: %s", self.path, error)
                self._answer(502, "text/plain", "")

        def _answer(self, status: int, content_type: str, body: str | bytes) -> None:
            data = body.encode() if isinstance(body, str) else body
            self.send_response(status)
            self.send_header("content-type", content_type)
            self.send_header("content-length", str(len(data)))
            self.end_headers()
            self.wfile.write(data)

        def log_message(self, *args) -> None:
            """A scrape every few seconds is not worth a log line."""

    server = ThreadingHTTPServer((host, port), Handler)
    threading.Thread(target=server.serve_forever, name="admin", daemon=True).start()
    return server
