"""Spark, with Iceberg tables in our storage and their catalog in CockroachDB."""

import os
import sys
import threading
from pathlib import Path
from urllib.parse import unquote, urlsplit

from pyspark.sql import DataFrame, SparkSession

from . import login
from .settings import Settings
from .store import Cut
from .tables import TABLES, Table

NAMESPACE = "lake.books"
# Each task holds this much, unpacked, until it is written. Four times the usual 128 MB does not fit beside the rest.
ROW_GROUP = 24 << 20
USER, PASSWORD = "spark.sql.catalog.lake.jdbc.user", "spark.sql.catalog.lake.jdbc.password"
_newest: SparkSession | None = None
_replacing = threading.Lock()


def start(settings: Settings) -> SparkSession:
    os.environ.setdefault("PYSPARK_PYTHON", sys.executable)
    jars = settings.jars or str(Path(__file__).parents[2] / ".jars")
    database = urlsplit(settings.database)
    query = "&".join(filter(None, [database.query, "currentSchema=lake", "ApplicationName=jwallet-lake"]))
    conf = {
        "spark.jars": ",".join(sorted(map(str, Path(jars).glob("*.jar")))) if Path(jars).is_dir() else "",
        "spark.driver.memory": settings.memory,
        # What Spark sorts goes to disk when it is too much. The files that are open meanwhile are not counted: more room for
        # them than usual (0.6).
        "spark.memory.fraction": "0.4",
        # And less for a task to sort at once: each time it has to put something on disk takes 2 MB more to read it back.
        "spark.sql.iceberg.advisory-partition-size": str(64 << 20),
        "spark.unsafe.sorter.spill.read.ahead.enabled": "false",
        "spark.driver.extraJavaOptions": "-Duser.timezone=UTC",
        "spark.ui.enabled": "false",
        "spark.ui.showConsoleProgress": "false",
        "spark.sql.session.timeZone": "UTC",
        "spark.sql.shuffle.partitions": "64",
        # Ids written as text take half the scratch disk this way.
        "spark.io.compression.codec": "zstd",
        # A load says when it failed; asking again is the loader's business.
        "spark.sql.extensions": "org.apache.iceberg.spark.extensions.IcebergSparkSessionExtensions",
        "spark.sql.catalog.lake": "org.apache.iceberg.spark.SparkCatalog",
        "spark.sql.catalog.lake.type": "jdbc",
        # Always the table as it is, not as this process last saw it.
        "spark.sql.catalog.lake.cache-enabled": "false",
        "spark.sql.catalog.lake.uri": f"jdbc:postgresql://{database.hostname}:{database.port or 26257}{database.path}?{query}",
        USER: unquote(database.username or ""),
        PASSWORD: unquote(database.password or ""),
        "spark.sql.catalog.lake.jdbc.schema-version": "V1",
        "spark.sql.catalog.lake.warehouse": f"s3://{settings.bucket}/warehouse",
        "spark.sql.catalog.lake.io-impl": "org.apache.iceberg.aws.s3.S3FileIO",
        "spark.sql.catalog.lake.s3.endpoint": settings.storage,
        "spark.sql.catalog.lake.s3.path-style-access": "true",
        "spark.sql.catalog.lake.s3.access-key-id": settings.access_key,
        "spark.sql.catalog.lake.s3.secret-access-key": settings.secret_key,
        "spark.sql.catalog.lake.client.region": settings.region,
        "spark.hadoop.fs.s3a.endpoint": settings.storage,
        "spark.hadoop.fs.s3a.endpoint.region": settings.region,
        "spark.hadoop.fs.s3a.path.style.access": "true",
        "spark.hadoop.fs.s3a.access.key": settings.access_key,
        "spark.hadoop.fs.s3a.secret.key": settings.secret_key,
        "spark.sql.defaultCatalog": "lake",
    }
    builder = SparkSession.builder.appName("jwallet-lake").master(settings.master)
    for key, value in conf.items():
        builder = builder.config(key, value)
    spark = builder.getOrCreate()
    spark.sparkContext.setLogLevel(os.environ.get("LAKE_SPARK_LOG_LEVEL", "WARN"))
    return logged_in(spark)


def logged_in(spark: SparkSession) -> SparkSession:
    """The same Spark, with a login to the catalog that is good for a while yet. A catalog never changes the one it has."""
    global _newest
    if (logins := login.of_process()) is None:
        return spark
    now = logins.current()
    with _replacing:
        if _newest is None or _newest.conf.get(USER) != now.user:
            _newest = spark.newSession()
            _newest.conf.set(USER, now.user)
            _newest.conf.set(PASSWORD, now.password)
        return _newest


def make_tables(spark: SparkSession) -> None:
    spark.sql(f"CREATE NAMESPACE IF NOT EXISTS {NAMESPACE}")
    there = {row.tableName for row in spark.sql(f"SHOW TABLES IN {NAMESPACE}").collect()}
    for table in TABLES:
        if table.name in there:
            continue
        columns = ", ".join(f"{name} {kind}" for name, kind in table.stored.items())
        by_month = "PARTITIONED BY (month(created_at))" if table.name not in ("accounts", "shops", "wallets") else ""
        # The smallest and largest value of a column stand in files that live on after a row is changed. Not those of people.
        private = [*table.people, *(["payload", "partition_key"] if table.name == "events" else [])]
        quiet = ", ".join(f"'write.metadata.metrics.column.{name}' = 'none'" for name in private)
        spark.sql(f"""
            CREATE TABLE {NAMESPACE}.{table.name} ({columns}) USING iceberg {by_month} TBLPROPERTIES (
              'format-version' = '3', 'write.parquet.compression-codec' = 'zstd',
              'write.parquet.row-group-size-bytes' = '{ROW_GROUP}',
              'write.merge.mode' = 'merge-on-read', 'write.update.mode' = 'copy-on-write', 'write.delete.mode' = 'copy-on-write',
              'write.metadata.delete-after-commit.enabled' = 'true', 'write.metadata.previous-versions-max' = '50'
              {"," + quiet if quiet else ""})""")
        spark.sql(f"ALTER TABLE {NAMESPACE}.{table.name} WRITE ORDERED BY created_at")


def snapshot(spark: SparkSession, table: Table) -> int | None:
    row = spark.sql(f"SELECT snapshot_id FROM {NAMESPACE}.{table.name}.refs WHERE name = 'main'").first()
    return row.snapshot_id if row else None


def read(spark: SparkSession, name: str, cut: Cut | None = None) -> DataFrame:
    """A table as it is now, or as it was at a cut."""
    full = f"{NAMESPACE}.{name}"
    if cut is None:
        return spark.table(full)
    if name not in cut.snapshots:
        return spark.table(full).limit(0)
    return spark.sql(f"SELECT * FROM {full} VERSION AS OF {cut.snapshots[name]}")


def open_views(spark: SparkSession, cut: Cut) -> None:
    """Every table under its own name, all of them as of the same moment."""
    for table in TABLES:
        read(spark, table.name, cut).createOrReplaceTempView(table.name)
