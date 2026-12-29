"""Ledger integrity: does every materialised balance (its row plus any
shards) equal the sum of its postings,
does every journal sum to zero per currency, and does every shop's rewards
account hold what its customers can spend there?

Any difference becomes a recon.exceptions row. Nothing is ever corrected here:
fixing the books is a human decision followed by a new correcting journal.
"""

import json
from concurrent.futures import ThreadPoolExecutor

from psycopg_pool import ConnectionPool

SHARDS = 16

BALANCE_DRIFT_SQL = """
WITH held AS (
  SELECT ledger_account_id, sum(amount)::INT8 AS amount
    FROM (SELECT ledger_account_id, amount FROM ledger.balances
          UNION ALL SELECT ledger_account_id, amount FROM ledger.balance_shards)
   GROUP BY ledger_account_id
)
SELECT a.id::STRING AS account_id, b.amount AS balance, COALESCE(sum(p.amount), 0)::INT8 AS posted
  FROM ledger.ledger_accounts a
  JOIN held b ON b.ledger_account_id = a.id
  LEFT JOIN ledger.postings p ON p.ledger_account_id = a.id
 WHERE mod(crc32ieee(a.id::STRING), %(shards)s) = %(shard)s
 GROUP BY a.id, b.amount
HAVING b.amount <> COALESCE(sum(p.amount), 0)
"""

UNBALANCED_JOURNALS_SQL = """
SELECT journal_id::STRING AS journal_id, currency, sum(amount)::INT8 AS total
  FROM ledger.postings
 GROUP BY journal_id, currency
HAVING sum(amount) <> 0
"""

REWARDS_DRIFT_SQL = """
WITH credit AS (
  SELECT merchant_id, currency, sum(greatest(credit, 0))::INT8 AS amount FROM rewards.members GROUP BY 1, 2
), held AS (
  SELECT a.owner_id AS merchant_id, a.currency, sum(b.amount)::INT8 AS amount
    FROM ledger.ledger_accounts a
    JOIN (SELECT ledger_account_id, amount FROM ledger.balances
          UNION ALL SELECT ledger_account_id, amount FROM ledger.balance_shards) b ON b.ledger_account_id = a.id
   WHERE a.owner_type = 'merchant' AND a.purpose = 'rewards'
   GROUP BY 1, 2
)
SELECT COALESCE(c.merchant_id, h.merchant_id)::STRING, COALESCE(c.currency, h.currency),
       COALESCE(h.amount, 0)::INT8, COALESCE(c.amount, 0)::INT8
  FROM credit c FULL JOIN held h ON h.merchant_id = c.merchant_id AND h.currency = c.currency
 WHERE COALESCE(h.amount, 0) <> COALESCE(c.amount, 0)
"""

INSERT_EXCEPTION_SQL = """
INSERT INTO recon.exceptions (run_id, kind, reference, detail) VALUES (%s, 'drift', %s, %s::JSONB)
"""


def _check_shard(pool: ConnectionPool, shard: int) -> list[tuple[str, dict]]:
    with pool.connection() as conn:
        rows = conn.execute(BALANCE_DRIFT_SQL, {"shards": SHARDS, "shard": shard}).fetchall()
    return [
        (f"ledger_account:{account_id}", {"check": "balance_vs_postings", "balance": bal, "posted": posted})
        for account_id, bal, posted in rows
    ]


def run(pool: ConnectionPool, run_id: str, threads: int = 8) -> int:
    """Check every shard in parallel threads; returns the number of exceptions raised."""
    with ThreadPoolExecutor(max_workers=threads, thread_name_prefix="integrity") as ex:
        findings = [
            f for shard_findings in ex.map(lambda s: _check_shard(pool, s), range(SHARDS)) for f in shard_findings
        ]

    with pool.connection() as conn:
        for journal_id, currency, total in conn.execute(UNBALANCED_JOURNALS_SQL).fetchall():
            findings.append(
                (f"journal:{journal_id}", {"check": "journal_sums_to_zero", "currency": currency, "total": total})
            )
        for merchant_id, currency, held, credit in conn.execute(REWARDS_DRIFT_SQL).fetchall():
            findings.append(
                (
                    f"rewards:{merchant_id}",
                    {"check": "rewards_set_aside", "currency": currency, "held": held, "credit": credit},
                )
            )
        with conn.transaction():
            for reference, detail in findings:
                conn.execute(INSERT_EXCEPTION_SQL, (run_id, reference, json.dumps(detail)))
    return len(findings)
