"""Compares the whole lake with the database, both as of the same moment.

For each table and each day: how many rows, and a sum over all of what they say. A row that is missing, there twice or
different changes one of the two. What is in an event is left out, because the lake keeps less of it on purpose.
"""

import json
import logging
from decimal import Decimal

from pyspark.sql import SparkSession
from pyspark.sql import functions as f

from . import engine, forget
from .store import Cut, Store
from .tables import MOMENT, TABLES, Table

log = logging.getLogger(__name__)
NOT_COMPARED = {"payload", "partition_key"}


def compare(spark: SparkSession, store: Store, cut: Cut) -> tuple[int, list[dict]]:
    """(rows compared, what differs)"""
    rows, differences = 0, []
    for table in TABLES:
        ours, theirs = _in_the_lake(spark, table, cut), _in_the_database(store, table, cut.at)
        rows += sum(count for count, _ in theirs.values())
        for day in sorted(ours.keys() | theirs.keys()):
            if ours.get(day) != theirs.get(day):
                (lake, _), (database, _) = ours.get(day, (0, 0)), theirs.get(day, (0, 0))
                differences.append({"table": table.name, "day": day, "rows_in_lake": lake, "rows_in_database": database})
    if named := forget.still_named(spark, store.gone(cut.at)):
        differences.append({"table": "any", "rows_that_name_somebody_who_left": named})
    store.ask(
        "INSERT INTO lake.checks (cut, rows_read, differences) VALUES (%s, %s, %s) RETURNING id",
        (cut.at, rows, json.dumps(differences[:1000])),
    )
    return rows, differences


def _columns(table: Table) -> list[tuple[str, str]]:
    return [(name, kind) for name, kind in table.columns.items() if name not in NOT_COMPARED]


def _in_the_lake(spark: SparkSession, table: Table, cut: Cut) -> dict[str, tuple[int, int]]:
    said = [
        f.coalesce(f.unix_micros(name).cast("string") if kind == MOMENT else f.col(name).cast("string"), f.lit(""))
        for name, kind in _columns(table)
    ]
    rows = engine.read(spark, table.name, cut)
    by_day = rows.groupBy(f.date_format("created_at", "yyyy-MM-dd").alias("day"))
    sums = by_day.agg(f.count("*").alias("rows"), f.sum(f.crc32(f.concat_ws("|", *said).cast("binary"))).alias("sum"))
    return {row.day: (row.rows, int(row["sum"])) for row in sums.collect()}


def _in_the_database(store: Store, table: Table, at: Decimal) -> dict[str, tuple[int, int]]:
    said, joins = [], ""
    for name, kind in _columns(table):
        if kind == MOMENT:
            said.append(f"COALESCE(round(extract(epoch FROM r.{name}) * 1000000)::INT8::STRING, '')")
        elif name in table.people:
            joins += f" LEFT JOIN lake.gone gone_{name} ON gone_{name}.person = r.{name}"
            said.append(f"CASE WHEN gone_{name}.person IS NULL THEN COALESCE(r.{name}::STRING, '') ELSE '' END")
        else:
            said.append(f"COALESCE(r.{name}::STRING, '')")
    stays = " AND ".join(f"gone_{name}.person IS NULL" for name in table.people) if table.only_about_them else "true"
    sql = f"""
        SELECT to_char(r.created_at AT TIME ZONE 'UTC', 'YYYY-MM-DD'), count(*),
               sum(crc32ieee(concat_ws('|', {", ".join(said)})))::INT8
          FROM {table.source} r {joins} AS OF SYSTEM TIME {at} WHERE {stays} GROUP BY 1"""
    with store.connect() as conn:
        # Whoever is paying goes first.
        conn.execute("SET default_transaction_quality_of_service = background")
        return {day: (rows, int(total)) for day, rows, total in conn.execute(sql).fetchall()}
