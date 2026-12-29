"""Mirror the Stripe lists recon needs into recon.* and remember what is mirrored.

Stripe balance transactions never change their amount, fee, currency or
available_on after creation, so a time range read once is never read again: the
range lives in recon.stripe_sync_cursors and the rows in recon.stripe_balance_txns.
Only the last hour is read again, because Stripe may list a transaction late.
Payouts do change status, so payouts still pending or in transit are re-read by id.

Reads are spread over threads (time slices of one list, or one connected account
each); the client's shared token bucket keeps the total under Stripe's limit.
"""

import logging
import threading
from collections.abc import Callable
from concurrent.futures import ThreadPoolExecutor
from dataclasses import dataclass
from datetime import UTC, datetime, timedelta

from psycopg_pool import ConnectionPool

from .stripe_client import StripeClient

log = logging.getLogger(__name__)

PLATFORM = "platform"
BALANCE_TXN_TYPES_WITH_PI = {"charge", "payment"}
OPEN_PAYOUT_STATUSES = ("pending", "in_transit")

# Stripe's clock may be behind ours, and a list may miss what was made a moment ago.
LATE_LISTING = timedelta(hours=1)

Range = tuple[datetime, datetime]


def gaps(want: Range, have: Range | None) -> list[Range]:
    """Parts of `want` not covered by `have`. Ranges are half-open [start, end)."""
    lo, hi = want
    if lo >= hi:
        return []
    if have is None:
        return [want]
    h_lo, h_hi = have
    out = []
    if lo < min(h_lo, hi):
        out.append((lo, min(h_lo, hi)))
    if hi > max(h_hi, lo):
        out.append((max(h_hi, lo), hi))
    return out


def covered_after(want: Range, have: Range | None) -> Range:
    """What is contiguously mirrored once the gaps of `want` are fetched."""
    if have is None or want[1] < have[0] or want[0] > have[1]:
        return want
    return (min(want[0], have[0]), max(want[1], have[1]))


def settled_part(r: Range, now: datetime) -> Range:
    """The part of a range just read that can be trusted to be complete."""
    return (r[0], max(r[0], min(r[1], now - LATE_LISTING)))


def slices(r: Range, parts: int) -> list[Range]:
    lo, hi = r
    step = (hi - lo) / max(1, parts)
    if step < timedelta(minutes=1):
        return [r]
    edges = [lo + step * k for k in range(parts)] + [hi]
    return [(edges[k], edges[k + 1]) for k in range(parts)]


def _ts(dt: datetime) -> str:
    return str(int(dt.timestamp()))


def _dt(unix: int | None) -> datetime | None:
    return None if unix is None else datetime.fromtimestamp(unix, UTC)


@dataclass
class SyncStats:
    requests: int = 0
    cache_hits: int = 0
    fetched_balance_txns: int = 0
    fetched_payouts: int = 0
    refreshed_payouts: int = 0


UPSERT_TXN_SQL = """
INSERT INTO recon.stripe_balance_txns
  (stripe_txn_id, type, source_id, payment_intent_id, amount, fee, net, currency, status,
   available_on, created, reporting_category, stripe_account, our_reference, mirrored_at)
VALUES (%s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, now())
ON CONFLICT (stripe_txn_id) DO UPDATE SET
  status = excluded.status, payment_intent_id = excluded.payment_intent_id,
  our_reference = excluded.our_reference, mirrored_at = now()
"""

UPSERT_PAYOUT_SQL = """
INSERT INTO recon.stripe_payouts
  (stripe_payout_id, stripe_account, amount, currency, status, arrival_date, created,
   failure_code, balance_transaction, mirrored_at)
VALUES (%s, %s, %s, %s, %s, %s, %s, %s, %s, now())
ON CONFLICT (stripe_payout_id) DO UPDATE SET
  status = excluded.status, arrival_date = excluded.arrival_date,
  failure_code = excluded.failure_code, balance_transaction = excluded.balance_transaction, mirrored_at = now()
"""

UPSERT_CURSOR_SQL = """
INSERT INTO recon.stripe_sync_cursors (stream, synced_from, synced_through, updated_at)
VALUES (%s, %s, %s, now())
ON CONFLICT (stream) DO UPDATE SET
  synced_from = excluded.synced_from, synced_through = excluded.synced_through, updated_at = now()
"""


def txn_row(t: dict, account: str) -> tuple:
    src = t.get("source")
    source_id, payment_intent, our_ref = src, None, None
    if isinstance(src, dict):
        source_id = src.get("id")
        payment_intent = src.get("payment_intent")
        if isinstance(payment_intent, dict):
            payment_intent = payment_intent.get("id")
        our_ref = (src.get("metadata") or {}).get("jwallet_attempt_id")
    return (
        t["id"],
        t["type"],
        source_id,
        payment_intent,
        t["amount"],
        t.get("fee", 0),
        t.get("net", t["amount"] - t.get("fee", 0)),
        t["currency"],
        t.get("status"),
        _dt(t.get("available_on")) or _dt(t["created"]),
        _dt(t["created"]),
        t.get("reporting_category"),
        account,
        our_ref,
    )


def payout_row(p: dict, account: str) -> tuple:
    return (
        p["id"],
        account,
        p["amount"],
        p["currency"],
        p["status"],
        _dt(p.get("arrival_date")),
        _dt(p["created"]),
        p.get("failure_code"),
        p.get("balance_transaction") if isinstance(p.get("balance_transaction"), str) else None,
    )


class Syncer:
    def __init__(self, pool: ConnectionPool, client: StripeClient, threads: int = 8):
        self.pool = pool
        self.client = client
        self.threads = threads
        self.stats = SyncStats()
        # `x += 1` is not atomic without the GIL either way; on 3.14t several reader
        # threads really do run at once, so counters shared between them take a lock.
        self._stats_lock = threading.Lock()

    def _add(self, name: str, n: int) -> None:
        with self._stats_lock:
            setattr(self.stats, name, getattr(self.stats, name) + n)

    def _coverage(self, stream: str) -> Range | None:
        with self.pool.connection() as conn:
            row = conn.execute(
                "SELECT synced_from, synced_through FROM recon.stripe_sync_cursors WHERE stream = %s", (stream,)
            ).fetchone()
        return (row[0], row[1]) if row else None

    def _sync_stream(self, stream: str, want: Range, fetch: Callable[[Range], int]) -> None:
        have = self._coverage(stream)
        todo = gaps(want, have)
        if not todo:
            self._add("cache_hits", 1)
            return
        parts = [s for g in todo for s in slices(g, self.threads)]
        with ThreadPoolExecutor(max_workers=self.threads, thread_name_prefix="stripe-read") as ex:
            list(ex.map(fetch, parts))
        new = settled_part(covered_after(want, have), datetime.now(UTC))
        with self.pool.connection() as conn:
            conn.execute(UPSERT_CURSOR_SQL, (stream, new[0], new[1]))

    def balance_transactions(self, want: Range, account: str = PLATFORM) -> None:
        def fetch(r: Range) -> int:
            params = [("created[gte]", _ts(r[0])), ("created[lt]", _ts(r[1])), ("expand[]", "data.source")]
            acct = None if account == PLATFORM else account
            rows = [txn_row(t, account) for t in self.client.list_all("/v1/balance_transactions", params, acct)]
            self._write(UPSERT_TXN_SQL, rows)
            self._add("fetched_balance_txns", len(rows))
            return len(rows)

        self._sync_stream(f"balance_transactions:{account}", want, fetch)

    def payouts(self, want: Range, accounts: list[str]) -> None:
        def one_account(account: str) -> None:
            def fetch(r: Range) -> int:
                params = [("created[gte]", _ts(r[0])), ("created[lt]", _ts(r[1]))]
                rows = [payout_row(p, account) for p in self.client.list_all("/v1/payouts", params, account)]
                self._write(UPSERT_PAYOUT_SQL, rows)
                self._add("fetched_payouts", len(rows))
                return len(rows)

            self._sync_stream(f"payouts:{account}", want, fetch)

        with ThreadPoolExecutor(max_workers=self.threads, thread_name_prefix="stripe-acct") as ex:
            list(ex.map(one_account, accounts))
        self._refresh_open_payouts(want)

    def _refresh_open_payouts(self, want: Range) -> None:
        with self.pool.connection() as conn:
            stale = conn.execute(
                "SELECT stripe_payout_id, stripe_account FROM recon.stripe_payouts "
                "WHERE status = ANY(%s) AND created >= %s AND created < %s "
                "AND mirrored_at < now() - INTERVAL '5 minutes'",
                (list(OPEN_PAYOUT_STATUSES), want[0], want[1]),
            ).fetchall()

        def refresh(row: tuple[str, str]) -> tuple:
            return payout_row(self.client.get(f"/v1/payouts/{row[0]}", account=row[1]), row[1])

        with ThreadPoolExecutor(max_workers=self.threads, thread_name_prefix="stripe-po") as ex:
            rows = list(ex.map(refresh, stale))
        self._write(UPSERT_PAYOUT_SQL, rows)
        self._add("refreshed_payouts", len(rows))

    def _write(self, sql: str, rows: list[tuple]) -> None:
        if not rows:
            return
        with self.pool.connection() as conn, conn.transaction(), conn.cursor() as cur:
            cur.executemany(sql, rows)

    def finish(self) -> dict:
        self.stats.requests = self.client.requests
        return dict(self.stats.__dict__)
