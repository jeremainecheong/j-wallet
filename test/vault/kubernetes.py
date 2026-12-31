"""As much of Kubernetes as Vault talks to: is this token real, and whose is it?

kubernetes.py serve PORT          answers Vault, with the key in KEY
kubernetes.py token NAME [KEY]    a token for the service account NAME; signed with another key, a forged one
"""

import base64
import hashlib
import hmac
import json
import os
import sys
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

KEY = os.environ.get("KEY", "drill")


def part(data: bytes) -> str:
    return base64.urlsafe_b64encode(data).decode().rstrip("=")


def token(name: str, key: str = KEY) -> str:
    claims = {
        "aud": ["vault"],
        "nbf": int(time.time()) - 5,
        "iat": int(time.time()) - 5,
        "exp": int(time.time()) + 3600,
        "iss": "drill",
        "sub": f"system:serviceaccount:jwallet:{name}",
        "kubernetes.io": {"namespace": "jwallet", "serviceaccount": {"name": name, "uid": name}},
    }
    # Vault accepts only what Kubernetes uses, and leaves checking the signature to us.
    body = f"{part(b'{"alg":"RS256"}')}.{part(json.dumps(claims).encode())}"
    return f"{body}.{part(hmac.digest(key.encode(), body.encode(), hashlib.sha256))}"


class Kubernetes(BaseHTTPRequestHandler):
    def do_POST(self) -> None:
        asked = json.loads(self.rfile.read(int(self.headers["content-length"])))
        body, _, _ = asked["spec"]["token"].rpartition(".")
        claims = json.loads(base64.urlsafe_b64decode(body.split(".")[1] + "=="))
        name = claims["kubernetes.io"]["serviceaccount"]["name"]
        real = hmac.compare_digest(
            part(hmac.digest(KEY.encode(), body.encode(), hashlib.sha256)), asked["spec"]["token"].rpartition(".")[2]
        )
        status = (
            {"authenticated": True, "audiences": ["vault"], "user": {"username": claims["sub"], "uid": name}}
            if real
            else {"authenticated": False, "error": "forged"}
        )
        answer = json.dumps({**asked, "status": status}).encode()
        self.send_response(201)
        self.send_header("content-type", "application/json")
        self.send_header("content-length", str(len(answer)))
        self.end_headers()
        self.wfile.write(answer)

    def log_message(self, *_: object) -> None:
        pass


if __name__ == "__main__":
    if sys.argv[1] == "serve":
        ThreadingHTTPServer(("0.0.0.0", int(sys.argv[2])), Kubernetes).serve_forever()
    print(token(*sys.argv[2:]))
