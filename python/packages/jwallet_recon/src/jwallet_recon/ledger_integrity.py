"""Ledger integrity: does every materialised balance (its row plus any
shards) equal the sum of its postings,
does every journal sum to zero per currency, do every shop's rewards and
prepaid accounts hold what its customers can spend there, and do every shop's
reports add up to what the ledger moved?

Any difference becomes a recon.exceptions row. Nothing is ever corrected here:
fixing the books is a human decision followed by a new correcting journal.
"""

import json
from concurrent.futures import ThreadPoolExecutor
from uuid import UUID

from psycopg_pool import ConnectionPool

SHARDS = 16

# account_totals is a view that the migrations keep in step with how balances are stored (0241),
# so this process need not be replaced together with core when that changes.
# Accounts and postings are both read in the order of the account's id, a stretch of ids at a time, so nothing is
# read twice and nothing is kept in memory, however many years of postings there are.
BALANCE_DRIFT_SQL = """
SELECT a.id::STRING AS account_id, b.amount AS balance, COALESCE(p.amount, 0)::INT8 AS posted
  FROM ledger.ledger_accounts a
  JOIN ledger.account_totals b ON b.ledger_account_id = a.id
  LEFT JOIN (SELECT ledger_account_id, sum(amount) AS amount FROM ledger.postings
              WHERE ledger_account_id BETWEEN %(first)s AND %(last)s GROUP BY ledger_account_id) p
    ON p.ledger_account_id = a.id
 WHERE a.id BETWEEN %(first)s AND %(last)s AND b.amount <> COALESCE(p.amount, 0)
"""

UNBALANCED_JOURNALS_SQL = """
SELECT journal_id::STRING AS journal_id, currency, sum(amount)::INT8 AS total
  FROM ledger.postings
 WHERE journal_id BETWEEN %(first)s AND %(last)s
 GROUP BY journal_id, currency
HAVING sum(amount) <> 0
"""


def stretch(shard: int) -> dict[str, UUID]:
    """The ids that begin with this hexadecimal digit, one of SHARDS."""
    return {"first": UUID(f"{shard:x}" + "0" * 31), "last": UUID(f"{shard:x}" + "f" * 31)}


# What a shop's account of this purpose holds, against what its customers can spend there.
SET_ASIDE_SQL = """
WITH credit AS ({credit}), held AS (
  SELECT a.owner_id AS merchant_id, a.currency, sum(b.amount)::INT8 AS amount
    FROM ledger.ledger_accounts a
    JOIN ledger.account_totals b ON b.ledger_account_id = a.id
   WHERE a.owner_type = 'merchant' AND a.purpose = '{purpose}'
   GROUP BY 1, 2
)
SELECT COALESCE(c.merchant_id, h.merchant_id)::STRING, COALESCE(c.currency, h.currency),
       COALESCE(h.amount, 0)::INT8, COALESCE(c.amount, 0)::INT8
  FROM credit c FULL JOIN held h ON h.merchant_id = c.merchant_id AND h.currency = c.currency
 WHERE COALESCE(h.amount, 0) <> COALESCE(c.amount, 0)
"""
SET_ASIDE = {
    "rewards": """
        SELECT merchant_id, currency, sum(greatest(credit, 0) + held)::INT8 AS amount
          FROM rewards.members GROUP BY 1, 2
    """,
    "prepaid": """
        SELECT merchant_id, currency, sum(balance + held)::INT8 AS amount FROM prepaid.credits GROUP BY 1, 2
    """,
}

# A shop's finished report days, as accounts and as the rows its reports are drawn from,
# against the postings up to the end of the last of those days at the shop.
REPORTS_SQL = """
WITH shops AS (
  SELECT merchant_id, built_through, ((built_through + 1)::TIMESTAMP AT TIME ZONE time_zone) AS ends
    FROM reports.shops WHERE built_through IS NOT NULL
), ledger AS (
  SELECT s.merchant_id, a.currency, a.purpose, sum(p.amount)::INT8 AS amount
    FROM shops s
    JOIN ledger.ledger_accounts a ON a.owner_type = 'merchant' AND a.owner_id = s.merchant_id
    JOIN ledger.postings p ON p.ledger_account_id = a.id AND p.created_at < s.ends
   GROUP BY 1, 2, 3
), expected AS (
  SELECT * FROM ledger
  UNION ALL SELECT merchant_id, currency, 'all', sum(amount)::INT8 FROM ledger GROUP BY 1, 2
), reported AS (
  SELECT s.merchant_id, r.currency, r.purpose, sum(r.change)::INT8 AS amount
    FROM shops s JOIN reports.accounts r ON r.merchant_id = s.merchant_id AND r.day <= s.built_through GROUP BY 1, 2, 3
  UNION ALL
  SELECT s.merchant_id, r.currency, 'all', sum(r.net)::INT8
    FROM shops s JOIN reports.hours r ON r.merchant_id = s.merchant_id AND r.day <= s.built_through GROUP BY 1, 2
)
SELECT merchant_id::STRING, currency, purpose, COALESCE(e.amount, 0)::INT8, COALESCE(r.amount, 0)::INT8
  FROM expected e FULL JOIN reported r USING (merchant_id, currency, purpose)
 WHERE COALESCE(e.amount, 0) <> COALESCE(r.amount, 0)
"""

INSERT_EXCEPTION_SQL = """
INSERT INTO recon.exceptions (run_id, kind, reference, detail) VALUES (%s, 'drift', %s, %s::JSONB)
"""


def _check_shard(pool: ConnectionPool, shard: int) -> list[tuple[str, dict]]:
    with pool.connection() as conn:
        accounts = conn.execute(BALANCE_DRIFT_SQL, stretch(shard)).fetchall()
        journals = conn.execute(UNBALANCED_JOURNALS_SQL, stretch(shard)).fetchall()
    return [
        (f"ledger_account:{account_id}", {"check": "balance_vs_postings", "balance": bal, "posted": posted})
        for account_id, bal, posted in accounts
    ] + [
        (f"journal:{journal_id}", {"check": "journal_sums_to_zero", "currency": currency, "total": total})
        for journal_id, currency, total in journals
    ]


def run(pool: ConnectionPool, run_id: str, threads: int = 8) -> int:
    """Check every shard in parallel threads; returns the number of exceptions raised."""
    with ThreadPoolExecutor(max_workers=threads, thread_name_prefix="integrity") as ex:
        findings = [
            f for shard_findings in ex.map(lambda s: _check_shard(pool, s), range(SHARDS)) for f in shard_findings
        ]

    with pool.connection() as conn:
        for purpose, credit_sql in SET_ASIDE.items():
            for merchant_id, currency, held, credit in conn.execute(
                SET_ASIDE_SQL.format(purpose=purpose, credit=credit_sql)
            ).fetchall():
                findings.append(
                    (
                        f"{purpose}:{merchant_id}",
                        {"check": f"{purpose}_set_aside", "currency": currency, "held": held, "credit": credit},
                    )
                )
        for merchant_id, currency, purpose, ledger, reports in conn.execute(REPORTS_SQL).fetchall():
            detail = {"currency": currency, "account": purpose, "ledger": ledger, "reports": reports}
            findings.append((f"reports:{merchant_id}", {"check": "reports_vs_postings"} | detail))
        with conn.transaction():
            for reference, detail in findings:
                conn.execute(INSERT_EXCEPTION_SQL, (run_id, reference, json.dumps(detail)))
    return len(findings)
