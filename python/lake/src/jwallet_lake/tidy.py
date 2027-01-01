"""Keeps the lake quick to read, and makes "deleted" mean deleted.

Every load adds small files, and a changed row leaves its old version in the old file. Here small files become large ones
without old versions, and files no reader can need any more are deleted from the storage.
"""

from datetime import UTC, datetime, timedelta

from pyspark.sql import SparkSession

from . import engine
from .store import Cut, Lease, Store
from .tables import TABLES


def tidy(spark: SparkSession, store: Store, keep_days: float) -> dict[str, int]:
    """{what: how many files}"""
    done = {"rewritten": 0, "deleted": 0}
    with store.lease() as lease:
        cut = store.newest()
        if cut is None:
            return done
        for table in TABLES:
            done["rewritten"] += _rewrite(spark, table.name, lease)
        now = {table.name: snap for table in TABLES if (snap := engine.snapshot(spark, table))}
        # A load that was interrupted has saved rows nobody may read yet; the next one finishes it.
        if all(_same_rows(spark, name, cut.snapshots.get(name), snap) for name, snap in now.items()):
            store.replace_snapshots(Cut(cut.at, now), lease)
            store.forget_old_cuts(keep_days)
            before = (datetime.now(UTC) - timedelta(days=keep_days)).strftime("%Y-%m-%d %H:%M:%S.%f")
            for table in TABLES:
                done["deleted"] += _delete_old(spark, table.name, before, keep_days, lease)
    return done


def _rewrite(spark: SparkSession, name: str, lease: Lease) -> int:
    if engine.read(spark, name).limit(1).count() == 0:
        return 0
    lease.check()
    row = spark.sql(f"""CALL lake.system.rewrite_data_files(table => '{engine.NAMESPACE}.{name}', options => map(
        'max-concurrent-file-group-rewrites', '1', 'partial-progress.enabled', 'false',
        'delete-file-threshold', '1', 'remove-dangling-deletes', 'true'))""").first()
    spark.sql(f"CALL lake.system.rewrite_manifests(table => '{engine.NAMESPACE}.{name}')")
    return row.rewritten_data_files_count


def _same_rows(spark: SparkSession, name: str, published: int | None, now: int) -> bool:
    """Only tidying up lies between the two."""
    if published == now:
        return True
    rows = spark.sql(f"""SELECT s.snapshot_id, s.parent_id, s.operation FROM {engine.NAMESPACE}.{name}.snapshots s""").collect()
    parents = {row.snapshot_id: (row.parent_id, row.operation) for row in rows}
    at: int | None = now
    while at is not None and at != published:
        parent, operation = parents.get(at, (None, ""))
        if operation != "replace":
            return False
        at = parent
    return at == published


def _delete_old(spark: SparkSession, name: str, before: str, keep_days: float, lease: Lease) -> int:
    lease.check()
    full = f"{engine.NAMESPACE}.{name}"
    row = spark.sql(
        f"CALL lake.system.expire_snapshots(table => '{full}', older_than => TIMESTAMP '{before}', retain_last => 1)"
    ).first()
    deleted = sum(value for key, value in row.asDict().items() if key.startswith("deleted_"))
    # What a load that was killed wrote and never named. Younger files may belong to one that is still running.
    if keep_days >= 1:
        lost = spark.sql(f"""CALL lake.system.remove_orphan_files(table => '{full}', older_than => TIMESTAMP '{before}',
                                                                  prefix_listing => true)""")
        deleted += lost.count()
    return deleted
