"""Questions that need all of history. Anything else: `jwallet-lake sql`."""

from datetime import date

from pyspark.sql import DataFrame, SparkSession


def books_on(spark: SparkSession, day: date) -> DataFrame:
    """What every kind of account held at the end of a day (UTC). Lines are only ever added, so the past is there."""
    return spark.sql(f"""
        SELECT a.owner_type, a.purpose, l.currency, count(DISTINCT l.ledger_account_id) AS accounts,
               count(*) AS lines, sum(l.amount) AS balance
          FROM lines l JOIN accounts a ON a.id = l.ledger_account_id
         WHERE l.created_at < DATE '{day}' + INTERVAL 1 DAY
         GROUP BY ALL ORDER BY ALL""")


def regulars(spark: SparkSession) -> DataFrame:
    """Of the customers who first paid a shop in a month, how many were back on another day within 30, 60 and 90 days.

    A month is left empty until its last customer has had that long.
    """
    within = ", ".join(
        f"CASE WHEN last_day(month) + INTERVAL {days} DAY < (SELECT max(day) FROM visits) "
        f"THEN round(100 * avg(CASE WHEN days_until_back <= {days} THEN 1 ELSE 0 END), 1) END AS back_in_{days}_days"
        for days in (30, 60, 90)
    )
    return spark.sql(f"""
        WITH visits AS (
          SELECT DISTINCT o.merchant_id, COALESCE(p.buyer_id, w.owner_id) AS buyer_id, to_date(p.created_at) AS day
            FROM payments p JOIN orders o ON o.id = p.order_id LEFT JOIN wallets w ON w.id = p.wallet_id
           WHERE COALESCE(p.buyer_id, w.owner_id) IS NOT NULL AND p.status = 'SUCCEEDED' AND o.subscription_charge_id IS NULL),
        firsts AS (
          SELECT merchant_id, buyer_id, min(day) AS first, min_by(day, day) FILTER (WHERE place = 2) AS second
            FROM (SELECT *, row_number() OVER (PARTITION BY merchant_id, buyer_id ORDER BY day) AS place FROM visits)
           WHERE place <= 2 GROUP BY ALL),
        waits AS (SELECT to_date(trunc(first, 'MM')) AS month, datediff(second, first) AS days_until_back FROM firsts)
        SELECT month, count(*) AS new_customers, {within} FROM waits GROUP BY month ORDER BY month""")
