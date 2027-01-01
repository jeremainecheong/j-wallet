"""The profile of a database that asks who is there. The console here is made up."""

import json
import threading
import urllib.error
import urllib.parse
import urllib.request
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from types import SimpleNamespace

import pytest
from jwallet_common import admin
from jwallet_monitor.database_profile import DatabaseProfile


class Console:
    def __init__(self):
        self.sessions, self.asked = {}, []
        console = self

        class Handler(BaseHTTPRequestHandler):
            def do_POST(self):
                form = dict(urllib.parse.parse_qsl(self.rfile.read(int(self.headers["content-length"])).decode()))
                if form["password"] != "right":
                    return self.answer(401, b"")
                session = f"s{len(console.asked)}-{form['username']}"
                console.asked.append(form["username"])
                console.sessions[f"session={session}"] = form["username"]
                self.answer(200, json.dumps({"session": session}).encode())

            def do_GET(self):
                user = console.sessions.get(self.headers["cookie"])
                self.answer(200, f"{self.path} for {user}".encode()) if user else self.answer(401, b"")

            def answer(self, status, body):
                self.send_response(status)
                self.end_headers()
                self.wfile.write(body)

            def log_message(self, *args):
                pass

        self.server = ThreadingHTTPServer(("127.0.0.1", 0), Handler)
        threading.Thread(target=self.server.serve_forever, daemon=True).start()
        self.url = f"http://127.0.0.1:{self.server.server_port}"


@pytest.fixture
def console():
    console = Console()
    yield console
    console.server.shutdown()


def login(user="monitor-1", password="right"):
    now = SimpleNamespace(user=user, password=password)
    return SimpleNamespace(current=lambda: now, now=now)


def test_signs_in_once_and_again_with_each_new_login(console):
    vault = login()
    profile = DatabaseProfile(console.url, vault)
    assert profile.read({"seconds": "14"}) == b"/debug/pprof/profile?seconds=14 for monitor-1"
    profile.read({})
    vault.now.user = "monitor-2"
    assert profile.read({}).endswith(b"for monitor-2")
    assert console.asked == ["monitor-1", "monitor-2"]


def test_signs_in_again_when_the_database_ended_the_session(console):
    profile = DatabaseProfile(console.url, login())
    profile.read({})
    console.sessions.clear()
    assert profile.read({}).endswith(b"for monitor-1")


def test_never_asks_for_longer_than_half_a_minute(console):
    assert b"seconds=30 " in DatabaseProfile(console.url, login()).read({"seconds": "9999"})


def test_a_refusal_is_no_profile_and_harms_nothing_else(console):
    read = DatabaseProfile(console.url, login(password="wrong")).read
    server = admin.start(0, metrics=lambda: "up 1\n", host="127.0.0.1", files={"/debug/pprof/profile": read})
    url = f"http://127.0.0.1:{server.server_port}"
    with pytest.raises(urllib.error.HTTPError, match="502"):
        urllib.request.urlopen(f"{url}/debug/pprof/profile?seconds=1")
    assert urllib.request.urlopen(f"{url}/metrics").read() == b"up 1\n"
    server.shutdown()
