"""stripe_match runs: external reconciliation of J-Wallet against Stripe.

1. Mirror Stripe's balance transactions (platform) and payouts (each connected
   account) for the window plus slack into recon.*; already mirrored ranges are
   not read again.
2. Load our captures, refunds, transfers and payouts for the same range.
3. Match them in parallel shards (matching.py).
4. Record matches, open or refresh one exception per unexplained item, and close
   exceptions whose counterpart has since appeared ('matched_later').

This is distinct from ledger_integrity, which checks our books against
themselves. Nothing here changes money; findings are for a person to own.
"""

import json
import logging
import os
import time
from dataclasses import replace
from datetime import UTC, datetime, timedelta

import psycopg
from jwallet_common import runtime
from psycopg_pool import ConnectionPool

from . import sources
from .matching import ExternalItem, Policy, Result, match
from .stripe_client import StripeClient
from .stripe_sync import PLATFORM, Syncer

log = logging.getLogger(__name__)

THREADS = int(os.environ.get("RECON_THREADS", "8"))
SLACK = timedelta(seconds=int(os.environ.get("RECON_SLACK_SECONDS", str(3 * 86400))))
GRACE = timedelta(seconds=int(os.environ.get("RECON_GRACE_SECONDS", "3600")))
DEFAULT_WINDOW = timedelta(days=7)

TXN_SOURCE = {
    "charge": "capture",
    "payment": "capture",
    "payment_failure_refund": "capture",
    "refund": "refund",
    "payment_refund": "refund",
    "refund_failure": "refund",
    "payment_refund_failure": "refund",
    "transfer": "transfer",
    "transfer_refund": "transfer_reversal",
}

# Disputes arrive as adjustments; only the reporting category tells them apart.
DISPUTE_CATEGORIES = {"dispute", "dispute_reversal"}

REFUND_FAILURES = {"refund_failure", "payment_refund_failure"}

BANK_FAILURE = "payment_failure_refund"

PAYOUT_STATUS = {"paid": "succeeded", "failed": "failed", "canceled": "failed"}


def external_from_txn(txn_id, type_, source_id, payment_intent, amount, currency, created, account, category=None):
    source = category if category in DISPUTE_CATEGORIES else TXN_SOURCE.get(type_, "other")
    if source == "capture":
        ref = payment_intent or source_id
    elif source == "other":
        ref = txn_id
    else:
        ref = source_id
    ref = ref or txn_id
    return ExternalItem(source, ref, txn_id, int(amount), currency.lower(), "succeeded", created, type_, account)


def fail_returned_refunds(items: list[ExternalItem]) -> list[ExternalItem]:
    """A refund the buyer's bank sent back has two transactions, out and back.
    Together they mean the refund failed, so mark both sides of it failed."""
    returned = {i.stripe_id for i in items if i.type in REFUND_FAILURES}
    return [replace(i, status="failed") if i.source == "refund" and i.stripe_id in returned else i for i in items]


def settle_bank_payments(items: list[ExternalItem], available_on: dict[str, datetime], now: datetime):
    """A bank payment (type "payment") is listed the day it is made and decided days later: it counts once its
    money is available, or as failed when a second transaction undoes it."""
    undone = {i.stripe_id: i.occurred_at for i in items if i.type == BANK_FAILURE}
    out = []
    for i in items:
        if i.type == BANK_FAILURE or (i.type == "payment" and i.stripe_id in undone):
            i = replace(i, status="failed", settled_at=undone[i.stripe_id])
        elif i.type == "payment":
            due = available_on[i.object_id]
            i = replace(i, status="pending" if due > now else "succeeded", settled_at=due)
        out.append(i)
    return out


def load_external(
    conn: psycopg.Connection, lo: datetime, hi: datetime, accounts: list[str], now: datetime
) -> list[ExternalItem]:
    rows = conn.execute(
        "SELECT stripe_txn_id, type, source_id, payment_intent_id, amount, currency, created, stripe_account, "
        "reporting_category, available_on "
        "FROM recon.stripe_balance_txns WHERE stripe_account = %s AND created >= %s AND created < %s",
        (PLATFORM, lo, hi),
    ).fetchall()
    items = [external_from_txn(*row[:-1]) for row in rows]
    items = settle_bank_payments(fail_returned_refunds(items), {row[0]: row[-1] for row in rows}, now)
    if accounts:
        for po_id, account, amount, currency, status, created in conn.execute(
            "SELECT stripe_payout_id, stripe_account, amount, currency, status, created FROM recon.stripe_payouts "
            "WHERE stripe_account = ANY(%s) AND created >= %s AND created < %s",
            (accounts, lo, hi),
        ).fetchall():
            items.append(
                ExternalItem(
                    "payout",
                    po_id,
                    po_id,
                    int(amount),
                    currency.lower(),
                    PAYOUT_STATUS.get(status, "pending"),
                    created,
                    "payout",
                    account,
                )
            )
    return items


OPEN_SQL = """
SELECT id::STRING, source, reference FROM recon.exceptions
 WHERE resolved_at IS NULL AND source IS NOT NULL AND reference = ANY(%s)
"""

INSERT_SQL = """
INSERT INTO recon.exceptions
  (run_id, kind, reference, source, internal_id, stripe_id, amount_minor, currency, detail,
   last_seen_run_id, last_seen_at)
VALUES (%s, %s, %s, %s, %s, %s, %s, %s, %s::JSONB, %s, now())
"""

REFRESH_SQL = """
UPDATE recon.exceptions
   SET kind = %s, internal_id = %s, stripe_id = %s, amount_minor = %s, currency = %s, detail = %s::JSONB,
       last_seen_run_id = %s, last_seen_at = now()
 WHERE id = %s AND resolved_at IS NULL
"""

CLOSE_SQL = """
UPDATE recon.exceptions
   SET resolved_at = now(), resolution = 'matched_later', resolved_by = 'recon', last_seen_run_id = %s
 WHERE resolved_at IS NULL AND source = %s AND (reference = %s OR internal_id = %s)
"""

MATCH_SQL = """
INSERT INTO recon.matches (run_id, journal_id, stripe_txn_id, result, source, internal_id, stripe_id)
VALUES (%s, %s, %s, 'matched', %s, %s, %s)
"""


def _with_retry(pool: ConnectionPool, fn, attempts: int = 5):
    """CockroachDB runs SERIALIZABLE and asks clients to retry on 40001."""
    for attempt in range(attempts):
        try:
            with pool.connection() as conn, conn.transaction():
                return fn(conn)
        except psycopg.errors.SerializationFailure:
            if attempt == attempts - 1:
                raise
            time.sleep(0.05 * 2**attempt)


def persist(pool: ConnectionPool, run_id: str, result: Result) -> dict[str, int]:
    def write(conn: psycopg.Connection) -> dict[str, int]:
        found = result.findings
        open_rows = {}
        if found:
            rows = conn.execute(OPEN_SQL, (sorted({f.reference for f in found}),)).fetchall()
            open_rows = {(src, ref): eid for eid, src, ref in rows}
        opened = refreshed = closed = 0
        with conn.cursor() as cur:
            for f in found:
                detail = json.dumps({"amount": f.amount, "currency": f.currency, **f.detail}, default=str)
                eid = open_rows.get((f.source, f.reference))
                fields = (f.internal_id, f.stripe_id, f.amount, f.currency, detail)
                if eid:
                    cur.execute(REFRESH_SQL, (f.kind, *fields, run_id, eid))
                    refreshed += 1
                else:
                    cur.execute(INSERT_SQL, (run_id, f.kind, f.reference, f.source, *fields, run_id))
                    opened += 1
            for m in result.matches:
                cur.execute(CLOSE_SQL, (run_id, m.source, f"{m.source}:{m.stripe_id}", m.internal_id))
                closed += cur.rowcount
                txn = m.object_id if m.object_id.startswith("txn_") else None
                cur.execute(MATCH_SQL, (run_id, m.journal_id, txn, m.source, m.internal_id, m.stripe_id))
        return {"exceptions_opened": opened, "exceptions_refreshed": refreshed, "exceptions_closed": closed}

    return _with_retry(pool, write)


def window_of(pool: ConnectionPool, run_id: str, now: datetime) -> tuple[datetime, datetime]:
    with pool.connection() as conn:
        start, end = conn.execute("SELECT window_start, window_end FROM recon.runs WHERE id = %s", (run_id,)).fetchone()
    end = min(end or now, now)
    return (start or end - DEFAULT_WINDOW), end


def run(pool: ConnectionPool, run_id: str, client: StripeClient | None = None, now: datetime | None = None) -> int:
    """Handler for run_type 'stripe_match'; returns the number of open findings."""
    started = time.perf_counter()
    now = now or datetime.now(UTC)
    client = client or StripeClient.from_env()
    start, end = window_of(pool, run_id, now)
    lo, hi = start - SLACK, min(end + SLACK, now)

    with pool.connection() as conn:
        ready, skipped = sources.available(conn)
        internal = sources.load(conn, ready, lo, hi)
    accounts = sources.payout_accounts(internal)

    syncer = Syncer(pool, client, THREADS)
    syncer.balance_transactions((lo, hi))
    if accounts:
        syncer.payouts((lo, hi), accounts)
    with pool.connection() as conn:
        external = load_external(conn, lo, hi, accounts, now)

    t_match = time.perf_counter()
    result = match(internal, external, Policy(start, end, now, grace=GRACE), threads=THREADS)
    match_seconds = time.perf_counter() - t_match
    written = persist(pool, run_id, result)

    stats = {
        "window": [start.isoformat(), end.isoformat()],
        "internal": len(internal),
        "external": len(external),
        "sources_ready": list(dict.fromkeys(s.name for s in ready)),
        "sources_skipped": list(dict.fromkeys(skipped)),
        **dict(result.counts),
        **written,
        **syncer.finish(),
        "threads": THREADS,
        "free_threaded_build": runtime.free_threaded_build(),
        "gil_enabled": runtime.gil_enabled(),
        "match_seconds": round(match_seconds, 4),
        "seconds": round(time.perf_counter() - started, 3),
    }
    with pool.connection() as conn:
        conn.execute("UPDATE recon.runs SET stats = %s::JSONB WHERE id = %s", (json.dumps(stats), run_id))
    log.info("stripe_match %s: %s", run_id, stats)
    return len(result.findings)
