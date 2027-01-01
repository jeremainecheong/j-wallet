"""The database user and password of this process, from Vault, where VAULT_ADDR is set (Kubernetes).

They last an hour. Whoever connects after half of it gets the next ones, and the old ones go on working until they run out,
for Spark, which keeps its connections. python/packages/jwallet_common/db_login.py does the same with a thread, for pools, and
needs a newer Python than Spark has. Why: docs/architecture/0039-database-logins-that-expire.md
"""

import atexit
import base64
import json
import logging
import os
import threading
import time
import urllib.request
from dataclasses import dataclass, field
from pathlib import Path

import psycopg
from psycopg import sql

log = logging.getLogger(__name__)
REFUSED = ("password authentication failed", "does not have login privilege")
# Seconds until Vault is asked again after it did not answer.
PAUSE = 5


@dataclass(frozen=True)
class Login:
    user: str
    password: str = field(repr=False)
    token: str = field(repr=False)
    replace_at: float
    expires_at: float


class Logins:
    def __init__(self, address: str) -> None:
        self._address = address.rstrip("/")
        self._token_file = Path(os.environ.get("VAULT_TOKEN_FILE") or "/var/run/secrets/vault/token")
        self._lock = threading.Lock()
        self._logins: list[Login] = []  # the newest, and the one before
        self._ask_again_at = 0.0
        self.failures = 0

    def current(self) -> Login:
        with self._lock:
            if not self._logins or max(self._logins[0].replace_at, self._ask_again_at) < time.time():
                self._replace()
            return self._logins[0]

    def refused(self, login: Login) -> None:
        """The database does not know this user any more: somebody ended its logins, or Vault was away for too long."""
        with self._lock:
            if self._logins[0] is login and self._ask_again_at < time.time():
                self._replace()

    def _replace(self) -> None:
        try:
            self._logins = [self._fetch(), *self._logins[:1]]
        except (OSError, ValueError, KeyError) as error:
            self.failures += 1
            self._ask_again_at = time.time() + PAUSE
            if not self._logins:
                raise
            log.warning("no new database login from Vault: %s", error)

    def _fetch(self) -> Login:
        asked_at = time.time()
        jwt = self._token_file.read_text().strip()
        payload = jwt.split(".")[1]
        claims = json.loads(base64.urlsafe_b64decode(payload + "=" * (-len(payload) % 4)))
        service = claims["kubernetes.io"]["serviceaccount"]["name"]
        token = self._call("auth/kubernetes/login", body={"role": service, "jwt": jwt})["auth"]["client_token"]
        made = self._call(f"database/creds/{service}", token=token)
        data, lasts = made["data"], made["lease_duration"]
        log.info("new database login %s for %s seconds", data["username"], lasts)
        return Login(data["username"], data["password"], token, asked_at + lasts * 0.45, asked_at + lasts)

    def _call(self, path: str, body: dict | None = None, token: str | None = None) -> dict:
        request = urllib.request.Request(
            f"{self._address}/v1/{path}",
            data=None if body is None else json.dumps(body).encode(),
            headers={"X-Vault-Token": token} if token else {},
        )
        with urllib.request.urlopen(request, timeout=15) as answer:
            return json.loads(answer.read() or b"{}")

    def give_back(self) -> None:
        """At the end of the process: the database drops the users now rather than within the hour."""
        for login in self._logins:
            try:
                self._call("auth/token/revoke-self", token=login.token, body={})
            except (OSError, ValueError):
                return  # they run out by themselves


_logins: Logins | None = None
_making = threading.Lock()


def of_process() -> Logins | None:
    """None where there is no Vault."""
    global _logins
    if not os.environ.get("VAULT_ADDR"):
        return None
    with _making:
        if _logins is None:
            _logins = Logins(os.environ["VAULT_ADDR"])
            atexit.register(_logins.give_back)
        return _logins


def connect(url: str, **options) -> psycopg.Connection:
    logins = of_process()
    if logins is None:
        return psycopg.connect(url, **options)
    login = logins.current()
    try:
        conn = psycopg.connect(url, **options, user=login.user, password=login.password)
    except psycopg.OperationalError as error:
        if any(refusal in str(error).lower() for refusal in REFUSED):
            logins.refused(login)
        raise
    # As the role, not as a user who did not exist a moment ago: it could not read the past, and a changefeed would end with it.
    (role,) = conn.execute("SELECT role_name FROM [SHOW GRANTS ON ROLE FOR CURRENT_USER]").fetchone()
    conn.execute(sql.SQL("SET ROLE {}").format(sql.Identifier(role)))
    if not conn.autocommit:
        conn.commit()
    return conn


def metrics() -> str:
    logins = of_process()
    if logins is None or not logins._logins:
        return ""
    return (
        "# TYPE jwallet_db_login_expires_timestamp_seconds gauge\n"
        f"jwallet_db_login_expires_timestamp_seconds {logins._logins[0].expires_at:.0f}\n"
        "# TYPE jwallet_db_login_failures_total counter\n"
        f"jwallet_db_login_failures_total {logins.failures}\n"
    )
