"""The database login from Vault, with a Vault made here. The real ones are in test/vault/run.sh (make login-drill)."""

import base64
import json
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

import psycopg
import pytest
from jwallet_common import db, db_login


class Vault:
    """Hands out recon-1, recon-2, ..."""

    def __init__(self) -> None:
        self.users, self.away, self.given_back, self.lasts = 0, False, [], 3600
        vault = self

        class Handler(BaseHTTPRequestHandler):
            def answer(self) -> None:
                body = self.rfile.read(int(self.headers.get("Content-Length", 0)))
                status, value = (503, {}) if vault.away else (200, vault.answer(self.path, self.headers, body))
                out = json.dumps(value).encode()
                self.send_response(status)
                self.send_header("Content-Length", str(len(out)))
                self.end_headers()
                self.wfile.write(out)

            do_GET = do_POST = answer

            def log_message(self, *_: object) -> None:
                pass

        self.server = ThreadingHTTPServer(("127.0.0.1", 0), Handler)
        threading.Thread(target=self.server.serve_forever, daemon=True).start()
        self.address = f"http://127.0.0.1:{self.server.server_port}"

    def answer(self, path: str, headers, body: bytes) -> dict:
        if path == "/v1/auth/kubernetes/login":
            assert json.loads(body)["role"] == "recon"
            return {"auth": {"client_token": f"token-{self.users + 1}"}}
        if path == "/v1/database/creds/recon":
            self.users += 1
            name = f"recon-{self.users}"
            return {"lease_duration": self.lasts, "data": {"username": name, "password": f"secret-{self.users}"}}
        self.given_back.append(headers["X-Vault-Token"])
        return {}


@pytest.fixture
def vault():
    vault = Vault()
    yield vault
    vault.server.shutdown()


@pytest.fixture
def login(vault, tmp_path):
    claims = json.dumps({"kubernetes.io": {"serviceaccount": {"name": "recon"}}}).encode()
    token = tmp_path / "token"
    token.write_text(f"e30.{base64.urlsafe_b64encode(claims).decode().rstrip('=')}.x\n")
    login = db_login.DbLogin(vault.address, str(token))
    yield login
    login.give_back()


def until(true) -> None:
    deadline = time.time() + 5
    while not true() and time.time() < deadline:
        time.sleep(0.01)
    assert true()


def test_a_login_is_asked_for_once_and_its_password_is_never_printed(vault, login):
    found = []
    threads = [threading.Thread(target=lambda: found.append(login.current().user)) for _ in range(8)]
    for thread in threads:
        thread.start()
    for thread in threads:
        thread.join()
    assert found == ["recon-1"] * 8 and vault.users == 1
    now = login.current()
    assert "secret-1" not in repr(now) and "token-1" not in repr(now)
    assert 0.44 * 3600 < now.replace_at - time.time() < 0.56 * 3600


def test_it_is_replaced_by_itself_and_kept_while_vault_is_away(vault, login):
    vault.lasts = 1
    assert login.current().user == "recon-1"
    until(lambda: login.current().user == "recon-2")
    vault.away = True
    until(lambda: login.failures > 0)
    kept = login.current().user
    vault.away = False
    until(lambda: login.current().user != kept)
    assert f"jwallet_db_login_failures_total {login.failures}\n" in login.metrics()


def test_a_refused_user_is_replaced_at_once_but_an_earlier_one_is_not(vault, login):
    login.current()
    login.refused("recon-0")
    assert vault.users == 1
    login.refused("recon-1")
    assert login.current().user == "recon-2"


def test_both_logins_are_given_back_at_the_end(vault, login):
    login.current()
    login.refused("recon-1")
    login.give_back()
    assert sorted(vault.given_back) == ["token-1", "token-2"]


class FakePool:
    drained = 0

    def drain(self) -> None:
        self.drained += 1


def test_pools_get_new_connections_with_each_new_login(login):
    pool = login.watch(FakePool())
    login.current()
    assert pool.drained == 0
    login.refused("recon-1")
    assert pool.drained == 1


def test_connections_use_the_login_and_a_refusal_brings_a_new_one(monkeypatch, vault, login):
    monkeypatch.setattr(db_login, "of_process", lambda: login)
    asked = []

    def connect(cls, conninfo: str = "", **kwargs: object):
        asked.append(kwargs["user"])
        raise psycopg.OperationalError("password authentication failed for user")

    monkeypatch.setattr(psycopg.Connection, "connect", classmethod(connect))
    for _ in range(2):
        with pytest.raises(psycopg.OperationalError):
            db_login.Connection.connect("postgresql://nobody@db/jwallet")
    assert asked == ["recon-1", "recon-2"]


class FakeConnection:
    def __init__(self, user: str, error: Exception | None = None) -> None:
        self.info, self.error, self.closed = type("Info", (), {"user": user}), error, False

    def execute(self, _sql: str) -> None:
        if self.error:
            raise self.error

    def rollback(self) -> None:
        pass

    def close(self) -> None:
        self.closed = True


def test_the_pool_turns_away_connections_of_an_earlier_login_and_of_one_that_was_ended(monkeypatch, login):
    monkeypatch.setattr(db_login, "of_process", lambda: login)
    login.current()
    db_login.check(FakeConnection("recon-1"))
    old = FakeConnection("recon-0")
    with pytest.raises(db_login.Outdated):
        db_login.check(old)
    ended = FakeConnection("recon-1", psycopg.errors.UndefinedObject("role recon-1 was concurrently dropped"))
    with pytest.raises(psycopg.errors.UndefinedObject):
        db_login.check(ended)
    assert old.closed and ended.closed and login.current().user == "recon-2"


def test_a_connection_works_as_the_role_of_its_user(monkeypatch, login):
    monkeypatch.setattr(db_login, "of_process", lambda: login)
    done = []

    class Made:
        autocommit = False

        def execute(self, statement):
            done.append(statement if isinstance(statement, str) else statement.as_string())
            return self

        def fetchone(self):
            return ("python_recon",)

        def commit(self):
            done.append("commit")

    monkeypatch.setattr(psycopg.Connection, "connect", classmethod(lambda *_args, **_kwargs: Made()))
    db_login.Connection.connect("postgresql://nobody@db/jwallet")
    assert done[1:] == ['SET ROLE "python_recon"', "commit"]


def test_without_a_vault_nothing_changes(monkeypatch):
    monkeypatch.delenv("VAULT_ADDR", raising=False)
    assert db_login.of_process() is None and db_login.metrics() == ""
    with db.pool("postgresql://nobody@127.0.0.1:1/none") as pool:
        assert pool.connection_class is psycopg.Connection
