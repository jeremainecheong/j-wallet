"""The database user and password of this process, from Vault, where VAULT_ADDR is set (Kubernetes).

They are made for this process alone and last an hour. Halfway through, a thread here fetches the next ones, and
pools replace the connections made with the old ones as soon as nobody is using them. While Vault is away, the
process keeps the login it has and goes on asking.

ruby/gems/jwallet-shared/lib/jwallet/shared/db_login.rb does the same and explains more.
"""

import atexit
import base64
import json
import logging
import os
import random
import threading
import time
import urllib.request
import weakref
from dataclasses import dataclass, field
from pathlib import Path
from typing import Self

import psycopg
from psycopg import sql
from psycopg_pool import ConnectionPool

log = logging.getLogger(__name__)

POD_TOKEN = "/var/run/secrets/vault/token"
# Replaced after this share of its life. The spread keeps processes that started together apart.
REPLACE_AFTER = (0.45, 0.55)
# What the database says to a user that was dropped, or is about to be.
REFUSED = ("password authentication failed", "does not have login privilege")
# Seconds between tries while Vault does not answer.
FIRST_WAIT, LONGEST_WAIT = 1.0, 5.0


class Outdated(psycopg.OperationalError):
    """This connection was made with an earlier login. The pool closes it and takes another."""


@dataclass(frozen=True)
class Login:
    user: str
    password: str = field(repr=False)
    token: str = field(repr=False)
    replace_at: float
    expires_at: float


class DbLogin:
    def __init__(self, address: str, token_file: str | None = None) -> None:
        self._address = address.rstrip("/")
        self._token_file = Path(token_file or os.environ.get("VAULT_TOKEN_FILE", POD_TOKEN))
        self._lock = threading.Lock()
        self._stop = threading.Event()
        self._login: Login | None = None
        self._earlier: Login | None = None
        self._failed_at = 0.0
        self._pools: weakref.WeakSet[ConnectionPool] = weakref.WeakSet()
        self.failures = 0

    def current(self) -> Login:
        """The newest login. Only the first call waits for Vault."""
        with self._lock:
            if self._login is None:
                self._login = self._fetch()
                threading.Thread(target=self._replace_forever, name="db-login", daemon=True).start()
            return self._login

    def watch(self, pool: ConnectionPool) -> ConnectionPool:
        """The pool gets new connections with each new login."""
        with self._lock:
            self._pools.add(pool)
        return pool

    def is_current(self, user: str) -> bool:
        return self._login is None or self._login.user == user

    def refused(self, user: str) -> None:
        """The database refused this user, which happens when Vault was away for longer than the login lasted."""
        with self._lock:
            if self.is_current(user) and time.time() - self._failed_at > FIRST_WAIT:
                self._replace()

    def give_back(self) -> None:
        """At the end of the process: the database drops the users now rather than within the hour."""
        self._stop.set()
        for login in filter(None, (self._login, self._earlier)):
            try:
                self._call("auth/token/revoke-self", token=login.token, body={})
            except OSError, ValueError:
                return  # they run out by themselves

    def metrics(self) -> str:
        expires = self._login.expires_at if self._login else 0
        return (
            "# TYPE jwallet_db_login_expires_timestamp_seconds gauge\n"
            f"jwallet_db_login_expires_timestamp_seconds {expires:.0f}\n"
            "# TYPE jwallet_db_login_failures_total counter\n"
            f"jwallet_db_login_failures_total {self.failures}\n"
        )

    def _replace_forever(self) -> None:
        wait = FIRST_WAIT
        while not self._stop.is_set():
            login = self._login
            if self._stop.wait(max(login.replace_at - time.time(), 0)):
                return
            with self._lock:
                replaced = self._login is not login or self._replace()
            if replaced:
                wait = FIRST_WAIT
            else:
                # More often as the end comes near.
                longest = max(min(LONGEST_WAIT, (login.expires_at - time.time()) / 4), FIRST_WAIT)
                self._stop.wait(min(wait, longest) * random.uniform(0.5, 1))
                wait *= 2

    def _replace(self) -> bool:
        """The old login is left to run out: transactions may still be using it."""
        try:
            login = self._fetch()
        except (OSError, ValueError, KeyError) as error:
            self.failures += 1
            self._failed_at = time.time()
            log.warning("no new database login from Vault: %s", error)
            return False
        self._earlier, self._login = self._login, login
        # Without this, whoever next takes an old connection waits a second: that is how long the pool pauses after a
        # connection that fails its check.
        for pool in self._pools:
            pool.drain()
        return True

    def _fetch(self) -> Login:
        asked_at = time.time()
        jwt = self._token_file.read_text().strip()
        service = service_of(jwt)
        token = self._call("auth/kubernetes/login", body={"role": service, "jwt": jwt})["auth"]["client_token"]
        made = self._call(f"database/creds/{service}", token=token)
        lasts = made["lease_duration"]
        login = Login(
            made["data"]["username"],
            made["data"]["password"],
            token,
            asked_at + lasts * random.uniform(*REPLACE_AFTER),
            asked_at + lasts,
        )
        log.info("new database login %s for %s seconds", login.user, lasts)
        return login

    def _call(self, path: str, body: dict | None = None, token: str | None = None) -> dict:
        request = urllib.request.Request(
            f"{self._address}/v1/{path}",
            data=None if body is None else json.dumps(body).encode(),
            headers={"X-Vault-Token": token} if token else {},
        )
        with urllib.request.urlopen(request, timeout=15) as answer:
            return json.loads(answer.read() or b"{}")


def service_of(jwt: str) -> str:
    """Each service has a role in Vault named after its service account, as the token says. Vault checks it."""
    payload = jwt.split(".")[1]
    claims = json.loads(base64.urlsafe_b64decode(payload + "=" * (-len(payload) % 4)))
    return claims["kubernetes.io"]["serviceaccount"]["name"]


_of_process: DbLogin | None = None
_making = threading.Lock()


def of_process() -> DbLogin | None:
    """The login of this process, or None where there is no Vault."""
    global _of_process
    if not os.environ.get("VAULT_ADDR"):
        return None
    with _making:
        if _of_process is None:
            _of_process = DbLogin(os.environ["VAULT_ADDR"])
            atexit.register(_of_process.give_back)
        return _of_process


def metrics() -> str:
    login = of_process()
    return login.metrics() if login else ""


class Connection(psycopg.Connection):
    """Logs in with what Vault gave this process; the user in the URL is not used. Without a Vault, as usual."""

    @classmethod
    def connect(cls, conninfo: str = "", **kwargs: object) -> Self:
        login = of_process()
        if login is None:
            return super().connect(conninfo, **kwargs)
        now = login.current()
        try:
            conn = super().connect(conninfo, **kwargs, user=now.user, password=now.password)
        except psycopg.OperationalError as error:
            if any(refusal in str(error).lower() for refusal in REFUSED):
                login.refused(now.user)
            raise
        take_role(conn)
        return conn


def take_role(conn: psycopg.Connection) -> None:
    """Works as the database role from then on, not as the user, who did not exist a moment ago: a query of the past
    (AS OF SYSTEM TIME) would fail."""
    found = conn.execute("SELECT role_name FROM [SHOW GRANTS ON ROLE FOR CURRENT_USER]").fetchone()
    if found:
        conn.execute(sql.SQL("SET ROLE {}").format(sql.Identifier(found[0])))
    if not conn.autocommit:
        conn.commit()


def check(conn: psycopg.Connection) -> None:
    """For ConnectionPool(check=): turns away connections of an earlier login, and those that are gone."""
    login = of_process()
    if login and not login.is_current(conn.info.user):
        conn.close()
        raise Outdated("the login was replaced")
    if login is None:
        return ConnectionPool.check_connection(conn)
    try:
        conn.execute("SELECT 1")
        conn.rollback()
    except psycopg.errors.UndefinedObject:
        # Somebody ended the login. A session that was just working outlives its user, but can do nothing.
        user = conn.info.user
        conn.close()
        login.refused(user)
        raise
