"""Runs the engine beside the real ledger, and holds the two against each other.

It takes every balance of the ledger as of one moment, and from then on follows what the database commits. All
journals of one transaction go to the engine as one group, because that is what they were. About once a second the
database says "you have seen everything up to here", and then every balance that changed has to be the same in both,
to the cent.

Nothing depends on it. If it stops, or the engine is wrong, payments do not notice; it can only read.
"""

import json
import logging
import os
import time
from collections import defaultdict
from collections.abc import Iterator
from hashlib import sha256
from pathlib import Path
from uuid import UUID

import psycopg

from . import wire
from .client import Client

logger = logging.getLogger("jwallet_engine")

FEED = """
CREATE CHANGEFEED FOR TABLE ledger.journals, TABLE ledger.postings
  WITH updated, diff, resolved = '1s', min_checkpoint_frequency = '1s', initial_scan = 'no', cursor = '{}'
"""
ACCOUNTS = "SELECT id, currency, non_negative FROM ledger.ledger_accounts AS OF SYSTEM TIME '{}'"
BALANCES = """
SELECT ledger_account_id, sum(amount)::INT8 FROM (
  SELECT ledger_account_id, amount FROM ledger.balances {0}
   UNION ALL SELECT ledger_account_id, amount FROM ledger.balance_shards {0})
    AS OF SYSTEM TIME '{1}' GROUP BY ledger_account_id
"""
ONLY = "WHERE ledger_account_id = ANY(%(ids)s)"
ROWS = 2_000


class Different(Exception):
    """The engine and the ledger do not say the same."""


class Mirror:
    def __init__(self, url: str, client: Client, state: Path, everything_every: float = 600):
        self.url = url
        self.client = client
        self.state = state  # up to where the engine has seen everything
        self.everything_every = everything_every
        self.known: set[bytes] = set()
        self.journals = 0
        self.compared = 0

    def run(self, seconds: float | None = None) -> None:
        with psycopg.connect(self.url, autocommit=True) as db, psycopg.connect(self.url, autocommit=True) as feed:
            self.db = db
            cursor = self._resume() or self._begin()
            end = time.monotonic() + seconds if seconds else None
            everything = time.monotonic() + self.everything_every
            for moment, commits in self._moments(feed, cursor):
                changed = self._post(commits, moment)
                self._compare(moment, changed)
                self._save(moment)
                if time.monotonic() > everything or (end and time.monotonic() > end):
                    self._compare(moment, None)
                    everything = time.monotonic() + self.everything_every
                    if end and time.monotonic() > end:
                        return

    def _resume(self) -> str | None:
        if not self.state.exists():
            return None
        moment = json.loads(self.state.read_text())["moment"]
        self.known = {row[0].bytes for row in self.db.execute(ACCOUNTS.format(moment))}
        return moment

    def _save(self, moment: str) -> None:
        # If this is lost, the same journals come again, and the engine knows them by their ids.
        new = self.state.with_suffix(".new")
        new.write_text(json.dumps({"moment": moment}))
        os.replace(new, self.state)

    def _begin(self) -> str:
        """The balances as of now, as one journal for each account, against an account that stands for the past."""
        (moment,) = self.db.execute("SELECT cluster_logical_timestamp()::STRING").fetchone()
        self._open(moment)
        currencies = {id.bytes: currency for id, currency, _ in self.db.execute(ACCOUNTS.format(moment))}
        past = {it: _id("before", it) for it in sorted(set(currencies.values()))}
        _all_applied(self.client.open([wire.account(id, currency.encode(), False) for currency, id in past.items()]))
        journals = []
        for id, balance in self._balances(moment, None).items():
            if balance:
                currency = currencies[id]
                lines = [(past[currency], -balance), (id, balance)]
                journals.append(wire.journal(_id(moment, id.hex()), currency.encode(), lines))
        for at in range(0, len(journals), ROWS):
            _all_applied(self.client.post(journals[at : at + ROWS]))
        self._compare(moment, None)
        self._save(moment)
        logger.info("began at %s with %d accounts, %d of them not empty", moment, len(self.known), len(journals))
        return moment

    def _open(self, moment: str) -> None:
        """Accounts the engine does not know yet."""
        rows = [
            wire.account(id.bytes, currency.encode(), floor)
            for id, currency, floor in self.db.execute(ACCOUNTS.format(moment))
            if id.bytes not in self.known
        ]
        for at in range(0, len(rows), ROWS):
            _all_applied(self.client.open(rows[at : at + ROWS]))
        self.known.update(row[:16] for row in rows)

    def _moments(self, feed: psycopg.Connection, cursor: str) -> Iterator[tuple[str, dict]]:
        """Yields (moment, {commit time: {journal id: (journal, its lines)}}): everything committed up to the moment."""
        seen = cursor
        waiting: dict[str, dict] = defaultdict(lambda: defaultdict(lambda: [None, {}]))
        for table, key, value in feed.cursor().stream(FEED.format(cursor)):
            message = json.loads(value)
            if "resolved" in message:
                moment = message["resolved"]
                done = sorted((it for it in waiting if _time(it) <= _time(moment)), key=_time)
                yield moment, {it: waiting.pop(it) for it in done}
                seen = moment
                continue
            row, before = message["after"], message["before"]
            if before:
                # The demo and the tests give journals another date afterwards. Anything else would be another past.
                if row is None or any(row[it] != before[it] for it in row if it != "created_at"):
                    raise Different(f"{table} {json.loads(key)} was changed or deleted: another past")
                continue
            if _time(message["updated"]) <= _time(seen):
                continue  # the feed may repeat itself
            commit = waiting[message["updated"]]
            if table == "journals":
                commit[row["id"]][0] = row
            else:
                commit[row["journal_id"]][1][row["id"]] = row

    def _post(self, commits: dict, moment: str) -> set[bytes]:
        changed = set()
        requests = []
        for journals in commits.values():
            group = []
            for id, (journal, lines) in sorted(journals.items()):
                if journal is None or not lines:
                    raise Different(f"journal {id} was written in parts: a journal and its lines belong together")
                rows = [(UUID(line["ledger_account_id"]).bytes, line["amount"]) for _, line in sorted(lines.items())]
                changed.update(account for account, _ in rows)
                currency = next(iter(lines.values()))["currency"].encode()
                reference = UUID(journal["reference_id"]).bytes
                group.append((UUID(id).bytes, currency, rows, reference))
            last = len(group) - 1
            requests.append(b"".join([wire.journal(*it, more=at < last) for at, it in enumerate(group)]))
            self.journals += len(group)
        if changed - self.known:
            self._open(moment)
        for at in range(0, len(requests), 200):
            _all_applied(self.client.post(requests[at : at + 200]))
        return changed

    def _balances(self, moment: str, ids: set[bytes] | None) -> dict[bytes, int]:
        only = {"ids": [UUID(bytes=it) for it in ids]} if ids is not None else None
        rows = self.db.execute(BALANCES.format("" if ids is None else ONLY, moment), only)
        return {id.bytes: amount for id, amount in rows}

    def _compare(self, moment: str, ids: set[bytes] | None) -> None:
        if ids is not None and not ids:
            return
        ledger = self._balances(moment, ids)
        asked = list(ledger)
        ours = []
        for at in range(0, len(asked), 50_000):
            ours += self.client.balances(asked[at : at + 50_000])
        for id, mine in zip(asked, ours, strict=True):
            if mine != ledger[id]:
                raise Different(
                    f"account {UUID(bytes=id)} holds {ledger[id]} in the ledger and {mine} in the engine at {moment}"
                )
        self.compared += len(asked)
        if ids is None:
            logger.info("all %d balances are the same; %d journals so far", len(asked), self.journals)


def _all_applied(answers: list[int]) -> None:
    wrong = [wire.NAMES[it & 0xFF] for it in answers if it]
    if wrong:
        raise Different(f"the engine refused what the ledger accepted: {wrong[0]} ({len(wrong)} in all)")


def _time(moment: str) -> tuple[int, int]:
    whole, _, logical = moment.partition(".")
    return int(whole), int(logical or 0)


def _id(*what: str) -> bytes:
    return sha256(" ".join(what).encode()).digest()[:16]
