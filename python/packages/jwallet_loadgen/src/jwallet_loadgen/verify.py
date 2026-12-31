"""After every run: does the ledger still count? If not, the run is void.

A faster path that loses or doubles money is not faster, it is broken
(MaplePay guide, chapter 05, "Prove the faster path still counts"). So the
numbers from a run are only reported as valid when all of these hold:

1. Every materialised balance equals the sum of its postings, and every
   journal sums to zero (the same checks as jwallet_recon's integrity job).
2. Every wallet the run touched holds exactly what the committed requests
   say it should: no lost effect, no doubled effect.
3. One transfer or payment row per committed request, and one DONE
   idempotency record per committed request, none left IN_PROGRESS.

Loadgen reads with a session forced read-only, so it cannot change the books
it is checking, whatever URL it is given.
"""

import psycopg
from jwallet_common import db_login
from jwallet_recon.ledger_integrity import BALANCE_DRIFT_SQL, SHARDS, UNBALANCED_JOURNALS_SQL, stretch

from .scenarios import Expected


def connect(url: str) -> psycopg.Connection:
    conn = db_login.Connection.connect(url, autocommit=True)
    conn.execute("SET default_transaction_read_only = on")
    return conn


def ledger_problems(conn: psycopg.Connection) -> list[str]:
    problems = []
    for shard in range(SHARDS):
        for account_id, balance, posted in conn.execute(BALANCE_DRIFT_SQL, stretch(shard)):
            problems.append(f"ledger account {account_id}: balance {balance} but postings sum to {posted}")
        for journal_id, currency, total in conn.execute(UNBALANCED_JOURNALS_SQL, stretch(shard)):
            problems.append(f"journal {journal_id} sums to {total} {currency}, not zero")
    return problems


def unexplained(conn: psycopg.Connection) -> dict[str, int]:
    """Money on its way that no open payout, refund, hold or dispute explains (0470_clearing.sql), by ledger account."""
    rows = conn.execute(
        "SELECT purpose || ' ' || currency, unexplained FROM monitoring.clearing WHERE unexplained != 0"
    )
    return dict(rows.fetchall())


def run_problems(conn: psycopg.Connection, actor: str, wallets: list[str], exp: Expected) -> list[str]:
    problems = []
    rows = conn.execute(
        """SELECT w.id::STRING, b.amount FROM wallet.wallets w
             JOIN ledger.balances b ON b.ledger_account_id = w.ledger_account_id
            WHERE w.id = ANY(%s::UUID[])""",
        (wallets,),
    ).fetchall()
    actual = dict(rows)
    for wallet_id, want in exp.wallet_balances.items():
        got = actual.get(wallet_id)
        if got != want:
            problems.append(f"wallet {wallet_id}: ledger says {got}, committed requests say {want}")

    (transfers,) = conn.execute(
        "SELECT count(*) FROM wallet.transfers WHERE from_wallet_id = ANY(%s::UUID[])", (wallets,)
    ).fetchone()
    if transfers != exp.transfers:
        problems.append(f"{transfers} transfer rows for {exp.transfers} committed transfers")

    if exp.payments or exp.merchant_net:
        payments, orders = conn.execute(
            "SELECT count(*), count(DISTINCT order_id) FROM payments.payments WHERE wallet_id = ANY(%s::UUID[])",
            (wallets,),
        ).fetchone()
        if payments != exp.payments or orders != payments:
            problems.append(f"{payments} payments over {orders} orders for {exp.payments} committed payments")
        for merchant_id, want in exp.merchant_net.items():
            accounts = [
                account
                for (account,) in conn.execute(
                    "SELECT id FROM ledger.ledger_accounts WHERE owner_type = 'merchant' AND owner_id = %s::UUID",
                    (merchant_id,),
                )
            ]
            (got,) = conn.execute(
                """SELECT COALESCE(sum(amount), 0)::INT8 FROM (
                     SELECT amount FROM ledger.balances WHERE ledger_account_id = ANY(%(accounts)s)
                     UNION ALL SELECT amount FROM ledger.balance_shards WHERE ledger_account_id = ANY(%(accounts)s))""",
                {"accounts": accounts},
            ).fetchone()
            if got != want:
                problems.append(f"merchant {merchant_id}: ledger holds {got}, committed payments less fees {want}")

    done: dict[str, int] = {}
    for operation, status, count in conn.execute(
        """SELECT operation, status, count(*) FROM integration.idempotency_requests
            WHERE actor = %s GROUP BY operation, status""",
        (actor,),
    ):
        if status == "REFUSED":
            continue  # the final answer to a declined request
        if status != "DONE":
            problems.append(f"{count} {operation} requests left {status}")
        else:
            done[operation] = count
    for operation, want in exp.done_by_operation.items():
        if done.get(operation, 0) != want:
            problems.append(f"{done.get(operation, 0)} DONE {operation} records for {want} committed requests")
    return problems
