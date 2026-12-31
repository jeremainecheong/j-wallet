"""What the lake remembers in CockroachDB: who is loading, and which snapshots belong together."""

import json
import os
import socket
import threading
import uuid
from collections.abc import Iterator
from contextlib import contextmanager
from dataclasses import dataclass
from decimal import Decimal

import psycopg

from . import login

LEASE_SECONDS = int(os.environ.get("LAKE_LEASE_SECONDS") or 60)
# Longer than any transaction of core may take (its connections close after a minute).
LONGEST_TRANSACTION = "1 hour"


class Lost(RuntimeError):
    """Somebody else is loading."""


@dataclass(frozen=True)
class Cut:
    """The lake has everything committed up to `at`, when its tables are read at these snapshots."""

    at: Decimal
    snapshots: dict[str, int]


class Store:
    def __init__(self, url: str):
        self.url = url

    def connect(self) -> psycopg.Connection:
        return login.connect(self.url, autocommit=True, connect_timeout=10, application_name="jwallet-lake")

    def ask(self, sql: str, params: tuple = ()) -> list[tuple]:
        with self.connect() as conn:
            return conn.execute(sql, params).fetchall()

    def newest(self) -> Cut | None:
        found = self.ask("SELECT cut, snapshots FROM lake.cuts ORDER BY cut DESC LIMIT 1")
        return Cut(found[0][0], found[0][1]) if found else None

    def publish(self, cut: Cut, added: dict[str, int], lease: "Lease") -> None:
        with self.connect() as conn, conn.transaction():
            held = conn.execute("SELECT 1 FROM lake.lease WHERE holder = %s AND until > now()", (lease.holder,)).fetchone()
            if not held:
                raise Lost("the lease ran out before this load was finished")
            conn.execute(
                "INSERT INTO lake.cuts (cut, snapshots, rows_added) VALUES (%s, %s, %s)",
                (cut.at, json.dumps(cut.snapshots), json.dumps(added)),
            )

    def start_over(self) -> None:
        self.ask("UPDATE lake.beginning SET began = gen_random_uuid() WHERE id = 1 RETURNING id")

    def beginning(self) -> uuid.UUID | None:
        """Set when what the lake has is of another life of the database."""
        found = self.ask("SELECT began FROM lake.beginning WHERE made IS DISTINCT FROM began")
        return found[0][0] if found else None

    def forget_tables(self) -> None:
        """Iceberg's catalog. Not with DROP TABLE, which wants to read files that may be gone."""
        if self.ask("SELECT to_regclass('lake.iceberg_tables')")[0][0]:
            self.ask("DELETE FROM lake.iceberg_tables WHERE true RETURNING table_name")

    def begun(self, began: uuid.UUID) -> None:
        self.ask("DELETE FROM lake.cuts WHERE true RETURNING cut")
        self.ask("UPDATE lake.beginning SET made = %s WHERE id = 1 RETURNING id", (began,))

    def replace_snapshots(self, cut: Cut, lease: "Lease") -> None:
        """After tidying up: the same rows, in other files."""
        with self.connect() as conn, conn.transaction():
            if not conn.execute("SELECT 1 FROM lake.lease WHERE holder = %s AND until > now()", (lease.holder,)).fetchone():
                raise Lost("the lease ran out while tidying up")
            conn.execute("UPDATE lake.cuts SET snapshots = %s WHERE cut = %s", (json.dumps(cut.snapshots), cut.at))

    def forget_old_cuts(self, days: float) -> None:
        self.ask("DELETE FROM lake.cuts WHERE published_at < now() - %s * INTERVAL '1 day' "
                 "AND cut < (SELECT max(cut) FROM lake.cuts) RETURNING cut", (days,))  # fmt: skip

    def gone(self, at: Decimal, since: Decimal | None = None) -> set[str]:
        """The ids of everybody who had left by then; only those who left lately when `since` is given."""
        when, params = "", ()
        if since is not None:
            when, params = f" WHERE deleted_at > to_timestamp(%s) - INTERVAL '{LONGEST_TRANSACTION}'", (float(since / 10**9),)
        return {str(person) for (person,) in self.ask(f"SELECT person FROM lake.gone AS OF SYSTEM TIME {at}{when}", params)}

    @contextmanager
    def lease(self) -> Iterator["Lease"]:
        lease = Lease(self)
        lease.take()
        try:
            yield lease
        finally:
            lease.give_back()


class Lease:
    """One loader at a time. Renewed in the background; `check` before anything that cannot be taken back."""

    def __init__(self, store: Store):
        self.store = store
        self.holder = f"{socket.gethostname()}:{uuid.uuid4()}"
        self._over = threading.Event()

    def _hold(self) -> bool:
        return bool(
            self.store.ask(
                f"""INSERT INTO lake.lease AS l (id, holder, until) VALUES (1, %s, now() + '{LEASE_SECONDS} seconds')
                    ON CONFLICT (id) DO UPDATE SET holder = excluded.holder, until = excluded.until
                    WHERE l.holder = excluded.holder OR l.until < now() RETURNING id""",
                (self.holder,),
            )
        )

    def take(self) -> None:
        if not self._hold():
            raise Lost("another load is running")
        threading.Thread(target=self._renew, name="lease", daemon=True).start()

    def _renew(self) -> None:
        while not self._over.wait(LEASE_SECONDS / 4):
            try:
                self._hold()
            except psycopg.Error:
                continue  # check() notices when it lasts

    def check(self) -> None:
        if not self._hold():
            raise Lost("another load took over")

    def give_back(self) -> None:
        self._over.set()
        try:
            self.store.ask("DELETE FROM lake.lease WHERE holder = %s RETURNING id", (self.holder,))
        except psycopg.Error:
            pass  # it runs out by itself
