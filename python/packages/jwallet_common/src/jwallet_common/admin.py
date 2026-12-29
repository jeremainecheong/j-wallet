"""/metrics, /healthz and /readyz on a private port, like the Ruby services."""

import threading
from collections.abc import Callable
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer


def start(
    port: int,
    metrics: Callable[[], str],
    ready: Callable[[], bool] = lambda: True,
    live: Callable[[], bool] = lambda: True,
    host: str = "0.0.0.0",
) -> ThreadingHTTPServer:
    class Handler(BaseHTTPRequestHandler):
        disable_nagle_algorithm = True
        timeout = 5

        def do_GET(self) -> None:
            match self.path.split("?")[0]:
                case "/metrics":
                    self._answer(200, "text/plain; version=0.0.4", metrics())
                case "/healthz":
                    self._health(live())
                case "/readyz":
                    self._health(live() and ready())
                case _:
                    self._answer(404, "text/plain", "")

        def _health(self, ok: bool) -> None:
            self._answer(200 if ok else 503, "application/json", f'{{"status": "{"ok" if ok else "failing"}"}}')

        def _answer(self, status: int, content_type: str, body: str) -> None:
            data = body.encode()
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
