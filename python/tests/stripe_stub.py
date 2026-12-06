"""A tiny in-process stand-in for Stripe's list endpoints, for recon tests.

The full Stripe fake (python/packages/stripe_fake) is built separately; this
stub only serves what recon reads, with paging, created filters, the
Stripe-Account header and scripted 429s.
"""

import json
import threading
import urllib.parse
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer


class StripeStub:
    def __init__(self):
        self.balance_txns: dict[str, list[dict]] = {"platform": []}
        self.payouts: dict[str, list[dict]] = {}
        self.fail_next = 0  # respond 429 to this many requests first
        self.requests: list[tuple[str, str | None]] = []
        self.lock = threading.Lock()
        stub = self

        class Handler(BaseHTTPRequestHandler):
            def log_message(self, *args):
                pass

            def do_GET(self):
                url = urllib.parse.urlparse(self.path)
                q = urllib.parse.parse_qs(url.query)
                account = self.headers.get("Stripe-Account")
                with stub.lock:
                    stub.requests.append((url.path, account))
                    if stub.fail_next > 0:
                        stub.fail_next -= 1
                        return self._send(429, {"error": {"type": "rate_limit_error"}})
                if not self.headers.get("Authorization", "").startswith("Bearer sk_test_"):
                    return self._send(401, {"error": {"type": "authentication_error"}})
                if url.path == "/v1/balance_transactions":
                    return self._list(stub.balance_txns.get(account or "platform", []), q)
                if url.path == "/v1/payouts":
                    return self._list(stub.payouts.get(account, []), q)
                if url.path.startswith("/v1/payouts/"):
                    po = url.path.rsplit("/", 1)[1]
                    for p in stub.payouts.get(account, []):
                        if p["id"] == po:
                            return self._send(200, p)
                return self._send(404, {"error": {"type": "invalid_request_error"}})

            def _list(self, objects, q):
                gte = int(q.get("created[gte]", ["0"])[0])
                lt = int(q.get("created[lt]", [str(2**62)])[0])
                limit = int(q.get("limit", ["10"])[0])
                rows = sorted((o for o in objects if gte <= o["created"] < lt), key=lambda o: (-o["created"], o["id"]))
                if "starting_after" in q:
                    ids = [o["id"] for o in rows]
                    rows = rows[ids.index(q["starting_after"][0]) + 1 :]
                self._send(200, {"object": "list", "data": rows[:limit], "has_more": len(rows) > limit})

            def _send(self, status, body):
                data = json.dumps(body).encode()
                self.send_response(status)
                self.send_header("Content-Type", "application/json")
                self.send_header("Content-Length", str(len(data)))
                self.end_headers()
                self.wfile.write(data)

        self.server = ThreadingHTTPServer(("127.0.0.1", 0), Handler)
        self.base = f"http://127.0.0.1:{self.server.server_address[1]}"
        threading.Thread(target=self.server.serve_forever, daemon=True).start()

    def close(self):
        self.server.shutdown()
