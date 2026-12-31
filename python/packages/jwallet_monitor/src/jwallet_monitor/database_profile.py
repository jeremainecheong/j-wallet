"""What CockroachDB is busy with, for Alloy, which brings it to Pyroscope.

A database that asks who is there (Kubernetes, deploy/k8s/components/vault) shows its profile only to somebody signed in
to its console. Alloy cannot sign in with a login that changes every half hour. The monitor has one, so Alloy asks here.
"""

import json
import ssl
import threading
import urllib.error
import urllib.parse
import urllib.request

from jwallet_common.db_login import DbLogin

LONGEST_SECONDS = 30


class DatabaseProfile:
    def __init__(self, console: str, login: DbLogin) -> None:
        self._console = console.rstrip("/")
        self._login = login
        self._lock = threading.Lock()
        self._session: tuple[str, str] | None = None  # user, session
        # The mesh has already made sure that this is the database, and encrypts the way there.
        self._tls = ssl.create_default_context()
        self._tls.check_hostname = False
        self._tls.verify_mode = ssl.CERT_NONE

    def read(self, query: dict[str, str]) -> bytes:
        """The processor profile of the next seconds, each sample with the statement it worked on."""
        seconds = min(max(int(query.get("seconds", "10")), 1), LONGEST_SECONDS)
        try:
            return self._profile(seconds)
        except urllib.error.HTTPError as error:
            if error.code != 401:
                raise
            # The database ended the session, for example because it was restored from a backup.
            self._session = None
            return self._profile(seconds)

    def _profile(self, seconds: int) -> bytes:
        return self._ask(f"/debug/pprof/profile?seconds={seconds}", seconds, {"Cookie": f"session={self._sign_in()}"})

    def _sign_in(self) -> str:
        login = self._login.current()
        with self._lock:
            if self._session is None or self._session[0] != login.user:
                form = urllib.parse.urlencode({"username": login.user, "password": login.password}).encode()
                self._session = login.user, json.loads(self._ask("/api/v2/login/", 0, {}, form))["session"]
            return self._session[1]

    def _ask(self, path: str, seconds: int, headers: dict[str, str], form: bytes | None = None) -> bytes:
        request = urllib.request.Request(self._console + path, data=form, headers=headers)
        with urllib.request.urlopen(request, timeout=seconds + 10, context=self._tls) as answer:
            return answer.read()
