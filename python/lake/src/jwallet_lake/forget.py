"""Takes people who left out of the lake, as core takes them out of the database (PersonalData::Erasure).

What was paid stays, as it does there: amounts, dates and shops, which name nobody. What goes is every id of the
person and of their wallets, which are the only things about them that were ever here. New rows never get one of these ids
again. The old files that still have them are deleted by tidy.py, LAKE_KEEP_OLD_FILES_DAYS later.
"""

from functools import reduce

from pyspark.sql import DataFrame, SparkSession
from pyspark.sql import functions as f

from . import engine
from .events import NOBODY
from .store import Lease
from .tables import TABLES, Table


def _list(spark: SparkSession, gone: set[str]) -> DataFrame:
    return f.broadcast(spark.createDataFrame([(each,) for each in sorted(gone)], "person string"))


def without(spark: SparkSession, rows: DataFrame, table: Table, gone: set[str]) -> DataFrame:
    """Rows on their way in, without the ids of those who left."""
    if not gone:
        return rows
    left = _list(spark, gone)
    for column in table.people:
        if table.only_about_them:
            rows = rows.join(left, rows[column] == left.person, "left_anti")
        else:
            joined = rows.join(left, rows[column] == left.person, "left")
            rows = joined.withColumn(column, f.when(f.col("person").isNull(), f.col(column))).drop("person")
    return rows


def take_out(spark: SparkSession, gone: set[str], lease: Lease) -> int:
    """How many rows named one of them."""
    if not gone:
        return 0
    changed = 0
    for table in TABLES:
        if not table.people:
            continue
        full = f"{engine.NAMESPACE}.{table.name}"
        found = _named(spark, table, gone)
        count = found.count()
        if not count:
            continue
        lease.check()
        # Saved as whole new files: marking rows as deleted would leave the ids in the old ones for longer.
        if table.name == "events":
            _events(spark, full, found, gone)
        elif table.only_about_them:
            found.createOrReplaceTempView("leaving")
            spark.sql(f"DELETE FROM {full} WHERE {table.key} IN (SELECT {table.key} FROM leaving)")
        else:
            _list(spark, gone).createOrReplaceTempView("gone")
            for column in table.people:
                spark.sql(f"UPDATE {full} SET {column} = NULL WHERE {column} IN (SELECT person FROM gone)")
        changed += count
    return changed


def _named(spark: SparkSession, table: Table, gone: set[str]) -> DataFrame:
    """The keys of the rows that name one of them."""
    rows, left = spark.table(f"{engine.NAMESPACE}.{table.name}"), _list(spark, gone)
    if table.name == "events":
        by_id = rows.select("event_id", f.explode("people").alias("person")).join(left, "person", "left_semi").select("event_id")
        by_key = rows.join(left, rows.partition_key == left.person, "left_semi").select("event_id")
        return by_id.union(by_key).distinct()
    each = [rows.join(left, rows[column] == left.person, "left_semi").select(table.key) for column in table.people]
    return reduce(DataFrame.union, each).distinct()


def _events(spark: SparkSession, full: str, found: DataFrame, gone: set[str]) -> None:
    left = spark.sparkContext.broadcast(gone)

    @f.udf("struct<payload:string, partition_key:string, people:array<string>>")
    def rid(payload: str, key: str, people: list[str]) -> tuple:
        for person in people:
            if person in left.value:
                payload = payload.replace(person, NOBODY)
        return payload, NOBODY if key in left.value else key, [each for each in people if each not in left.value]

    spark.udf.register("rid", rid)
    found.createOrReplaceTempView("leaving")
    spark.sql(f"""
        UPDATE {full} SET payload = rid(payload, partition_key, people).payload,
               partition_key = rid(payload, partition_key, people).partition_key,
               people = rid(payload, partition_key, people).people
         WHERE event_id IN (SELECT event_id FROM leaving)""")


def still_named(spark: SparkSession, gone: set[str]) -> int:
    """How many rows of the whole lake still name somebody who left. Must be none."""
    if not gone:
        return 0
    return sum(_named(spark, table, gone).count() for table in TABLES if table.people)
