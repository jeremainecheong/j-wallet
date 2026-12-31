"""Brings what the database sent into the lake, so that every change is there exactly once.

Three things make that so, whatever is killed in between:

1. The database promises "everything committed up to this moment is in these files". A load takes the changes after
   the last such moment up to the newest one, for all tables the same (the cut).
2. Iceberg saves the rows and the cut they go up to in one step. A load that is repeated sees how far each table got.
3. Readers go by lake.cuts, one row that names a snapshot of every table. It is written last, after the new part of
   the books was added up. So nobody reads half a load, or a load that does not balance.
"""

import time
from concurrent.futures import ThreadPoolExecutor
from dataclasses import dataclass
from decimal import Decimal

from pyspark.sql import DataFrame, SparkSession
from pyspark.sql import functions as f

from . import engine, events, forget
from .feeds import Feeds
from .landing import Arrived, Landing, moment
from .store import Cut, Lease, Lost, Store
from .tables import COMMITTED, SENT, TABLES, Table

NEVER = Decimal(0)
AT_ONCE = 4


class Unbalanced(RuntimeError):
    """What arrived does not add up. Readers stay with the last load that did."""


@dataclass
class Loaded:
    cut: Cut
    added: dict[str, int]
    left_out: int
    seconds: float

    def report(self) -> dict:
        added = {name: count for name, count in self.added.items() if count}
        return {"cut": str(self.cut.at), "added": added, "left_out": self.left_out, "seconds": round(self.seconds, 1)}


def load(spark: SparkSession, store: Store, feeds: Feeds, landing: Landing) -> Loaded | None:
    """One load. None when the database has not promised anything new yet."""
    began = time.monotonic()
    spark = engine.logged_in(spark)
    with store.lease() as lease:
        if began_anew := store.beginning():
            _throw_away(store, feeds, landing)
            store.begun(began_anew)
        published = store.newest()
        since = published.at if published else NEVER
        alive = feeds.keep_running(store, lease, published.at if published else None)
        arrived = {table.name: landing.arrived(table.name, alive[table.name]) for table in TABLES}
        promises = [each.resolved for each in arrived.values()]
        if None in promises or min(promises) <= since:
            return None
        at = min(promises)
        engine.make_tables(spark)
        gone = store.gone(at)
        left_out = spark.sparkContext.accumulator(0)
        any_spark = spark

        def bring_in(table: Table) -> int:
            spark = engine.logged_in(any_spark)  # the one before this table may have taken an hour
            spark.conf.set("spark.sql.iceberg.snapshot-property.cut", str(at))  # MERGE takes it from here
            rows = _arrived_rows(spark, table, arrived[table.name].files, gone, left_out)
            return _bring_in(spark, table, rows, since, at, lease)

        # Side by side, because most of a small load is waiting. The first one has all of history, and needs the memory.
        with ThreadPoolExecutor(AT_ONCE if published else 1) as pool:
            added = dict(zip([table.name for table in TABLES], pool.map(bring_in, TABLES), strict=True))
        spark = engine.logged_in(spark)
        balanced(spark, since, at)
        if published:
            forget.take_out(spark, store.gone(at, since=published.at), lease)
        cut = Cut(at, {table.name: snap for table in TABLES if (snap := engine.snapshot(spark, table))})
        store.publish(cut, added, lease)
        _sweep(landing, arrived, alive, at)
    return Loaded(cut, added, left_out.value, time.monotonic() - began)


def _throw_away(store: Store, feeds: Feeds, landing: Landing) -> None:
    """Everything there is. Repeated from the start when it is interrupted."""
    with store.connect() as conn:
        feeds.stop(conn)
    store.forget_tables()
    landing.clear_all()


def _arrived_rows(spark: SparkSession, table: Table, files: list[str], gone: set[str], left_out) -> DataFrame | None:
    if not files:
        return None
    sent = ", ".join(f"{name}{SENT} {'bigint' if kind == 'bigint' else 'string'}" for name, kind in table.columns.items())
    rows = spark.read.schema(f"{sent}, committed string").parquet(*(f"s3a://{file}" for file in files))
    rows = rows.select(
        *(f.col(name + SENT).cast(kind).alias(name) for name, kind in table.columns.items()), f.col("committed").cast(COMMITTED)
    )
    if table.name == "events":
        return _clean_events(spark, rows, gone, left_out)
    return forget.without(spark, rows, table, gone)


def _clean_events(spark: SparkSession, rows: DataFrame, gone: set[str], left_out) -> DataFrame:
    known, left = spark.sparkContext.broadcast(events.known_fields()), spark.sparkContext.broadcast(gone)

    @f.udf("struct<payload:string, partition_key:string, people:array<string>>")
    def clean(event_type: str, version: int, payload: str, key: str) -> tuple:
        kept, key, people, unknown = events.clean(payload, key, known.value.get((event_type, version), ()), left.value)
        if unknown:
            left_out.add(unknown)
        return kept, key, people

    cleaned = rows.withColumn("clean", clean("event_type", "schema_version", "payload", "partition_key"))
    return (
        cleaned.withColumn("payload", f.col("clean.payload"))
        .withColumn("partition_key", f.col("clean.partition_key"))
        .withColumn("people", f.col("clean.people"))
        .drop("clean")
    )


def _bring_in(spark: SparkSession, table: Table, rows: DataFrame | None, since: Decimal, at: Decimal, lease: Lease) -> int:
    """How many rows were new or changed. `since` is the last published cut; this table may be further than that."""
    if rows is None:
        return 0
    full = f"{engine.NAMESPACE}.{table.name}"
    before = engine.snapshot(spark, table)
    since = max(since, _reached(spark, table))
    if since >= at:
        return 0
    rows = rows.where((f.col("committed") > f.lit(since)) & (f.col("committed") <= f.lit(at))).select(*table.stored)
    if table.changes:
        rows = rows.groupBy(table.key).agg(f.max_by(f.struct(*table.stored), "committed").alias("newest")).select("newest.*")
    else:
        rows = rows.dropDuplicates([table.key])
    if before is None:
        lease.check()
        rows.writeTo(full).option("snapshot-property.cut", str(at)).append()
    else:
        rows = rows.persist()
        try:
            count, first, last = rows.agg(f.count("*"), f.min("created_at"), f.max("created_at")).first()
            if count == 0:
                return 0
            # A row keeps the moment it was made, so only files from that time can have it already.
            near = f"created_at BETWEEN TIMESTAMP '{first}' AND TIMESTAMP '{last}'"
            lease.check()
            if table.changes:
                _merge(spark, table, rows, near)
            else:
                # The database sends old rows again when a table is rebuilt.
                known = spark.table(full).where(near).select(table.key)
                fresh = rows.join(known, table.key, "left_anti").select(*table.stored)
                fresh.writeTo(full).option("snapshot-property.cut", str(at)).append()
        finally:
            rows.unpersist()
    return _committed(spark, table, before)


def _merge(spark: SparkSession, table: Table, rows: DataFrame, near: str) -> None:
    rows.createOrReplaceTempView(f"arrived_{table.name}")
    spark.sql(f"""
        MERGE INTO {engine.NAMESPACE}.{table.name} t USING arrived_{table.name} a
        ON t.{table.key} = a.{table.key} AND t.{near}
        WHEN MATCHED AND a.committed > t.committed THEN UPDATE SET *
        WHEN NOT MATCHED THEN INSERT *""")


def _reached(spark: SparkSession, table: Table) -> Decimal:
    """Up to which cut this table's rows are saved. A load that was interrupted leaves some tables further than others."""
    full = f"{engine.NAMESPACE}.{table.name}"
    row = spark.sql(f"""
        SELECT max(CAST(s.summary['cut'] AS {COMMITTED})) AS cut
          FROM {full}.snapshots s JOIN {full}.history h ON h.snapshot_id = s.snapshot_id AND h.is_current_ancestor""").first()
    return row.cut or NEVER


def _committed(spark: SparkSession, table: Table, before: int | None) -> int:
    """The rows of the save just made, once it is sure that nobody else saved in between."""
    full = f"{engine.NAMESPACE}.{table.name}"
    after = engine.snapshot(spark, table)
    if after == before:
        return 0
    row = spark.sql(f"SELECT parent_id, summary FROM {full}.snapshots WHERE snapshot_id = {after}").first()
    if row.parent_id != before:
        raise Lost(f"somebody else wrote to {table.name}; `jwallet-lake check` says whether a row is there twice")
    return int(row.summary.get("added-records", 0))


def balanced(spark: SparkSession, since: Decimal, at: Decimal) -> None:
    """Every journal that is new has all its lines, they cancel out, and their accounts are known."""
    new = (f.col("committed") > f.lit(since)) & (f.col("committed") <= f.lit(at))
    lines = spark.table(f"{engine.NAMESPACE}.lines").where(new)
    journals = spark.table(f"{engine.NAMESPACE}.journals").where(new).select(f.col("id").alias("journal_id"))
    accounts = spark.table(f"{engine.NAMESPACE}.accounts").select(f.col("id").alias("ledger_account_id"))
    sums = lines.groupBy("journal_id", "currency").agg(f.sum("amount").alias("sum"))
    wrong = {
        "journals that do not cancel out": sums.where("sum != 0"),
        "journals without lines": journals.join(sums, "journal_id", "left_anti"),
        "lines without a journal": sums.join(journals, "journal_id", "left_anti"),
        "lines of an unknown account": lines.join(accounts, "ledger_account_id", "left_anti"),
    }
    found = {what: count for what, rows in wrong.items() if (count := rows.count())}
    if found:
        raise Unbalanced(", ".join(f"{count} {what}" for what, count in found.items()))


def _sweep(landing: Landing, arrived: dict[str, Arrived], alive: dict[str, int], at: Decimal) -> None:
    """Deletes the files that are in the lake now. What fails here is done by the next load."""
    for name, each in arrived.items():
        landing.delete(file for file in each.files if landing.newest_change(file) <= at)
        landing.delete(marker for marker in each.markers if (moment(marker) or at) < at)
        for number in landing.feeds(name) - {alive[name]}:
            landing.clear(name, number)
