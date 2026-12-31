"""Reads the rows a table already has, as they were at the moment its changefeed begins.

A changefeed could send them itself, but it does so with one processor and with memory that payments need: an hour for
94 million ledger lines instead of nine minutes. So the feed begins at a moment, and a few readers fetch what was there at
that moment, at the lowest priority. They write files like those of the feed, and the loader takes both together.
"""

import logging
import time
import uuid
from concurrent.futures import ThreadPoolExecutor
from decimal import Decimal
from io import BytesIO

import psycopg
import pyarrow as pa
import pyarrow.parquet as parquet
from pyarrow import csv

from .landing import Landing
from .store import Lease, Store
from .tables import SENT, WHOLE, Table

log = logging.getLogger(__name__)
READERS = 3
SLICES = 256
# A table with fewer rows is read in one go.
SMALL = 200_000
BATCH = 16 << 20


class TooLate(RuntimeError):
    """The database has forgotten how the table was then."""


class History:
    def __init__(self, store: Store, landing: Landing, table: Table, feed: int, lease: Lease, since: Decimal | None):
        """`since`: only rows committed after it are needed, because the lake has the others."""
        self.store, self.landing, self.table, self.feed, self.lease = store, landing, table, feed, lease
        self.at = landing.begins(table.name, feed)
        newer = f"crdb_internal_mvcc_timestamp > {since}" if since else "true"
        self.query = f"SELECT {table.asked()} FROM {table.source} WHERE {newer}"
        types = {name + SENT: pa.int64() if kind == WHOLE else pa.string() for name, kind in table.columns.items()}
        self.schema = pa.schema({**types, "committed": pa.string()})

    def read(self) -> int:
        """How many rows. Goes on where an earlier try stopped."""
        began = time.monotonic()
        slices = [None] if self._is_small() else list(range(SLICES))
        done = self.landing.slices_read(self.table.name, self.feed)
        with ThreadPoolExecutor(READERS) as pool:
            try:
                rows = sum(pool.map(self._read, [part for part in slices if (part or 0) not in done]))
            except BaseException:
                pool.shutdown(cancel_futures=True)
                raise
        self.landing.mark_read(self.table.name, self.feed)
        log.info("read the history of %s: %s rows in %.0f s", self.table.name, rows, time.monotonic() - began)
        return rows

    def _connect(self) -> psycopg.Connection:
        conn = self.store.connect()
        # Whoever is paying goes first.
        conn.execute("SET default_transaction_quality_of_service = background")
        conn.execute("BEGIN")
        conn.execute(f"SET TRANSACTION AS OF SYSTEM TIME {self.at}")
        return conn

    def _is_small(self) -> bool:
        with self._connect() as conn:
            count = f"SELECT count(*) FROM (SELECT 1 FROM {self.table.source} LIMIT {SMALL})"
            return conn.execute(count).fetchone()[0] < SMALL

    def _read(self, part: int | None) -> int:
        self.lease.check()
        where = ""
        if part is not None:
            first, last = (uuid.UUID(int=(part << 120) + end) for end in (0, (1 << 120) - 1))
            where = f" AND {self.table.sliced_by} BETWEEN '{first}' AND '{last}'"
        rows = piece = 0
        try:
            with self._connect() as conn, conn.cursor().copy(f"COPY ({self.query}{where}) TO STDOUT WITH CSV") as lines:
                batch, size = [], 0
                for line in lines:  # each is a whole row
                    batch.append(line)
                    size += len(line)
                    if size >= BATCH:
                        rows += self._save(batch, part or 0, piece)
                        batch, size, piece = [], 0, piece + 1
        except psycopg.Error as error:
            if "GC threshold" in str(error):
                raise TooLate(f"{self.table.name} as of {self.at}") from error
            raise
        rows += self._save(batch, part or 0, piece)
        self.landing.mark_slice(self.table.name, self.feed, part or 0)
        return rows

    def _save(self, batch: list[bytes], part: int, piece: int) -> int:
        if not batch:
            return 0
        found = csv.read_csv(
            BytesIO(b"".join(batch)),
            read_options=csv.ReadOptions(column_names=self.schema.names, use_threads=False),
            parse_options=csv.ParseOptions(newlines_in_values=True),
            # An empty text comes in quotes, and nothing at all without.
            convert_options=csv.ConvertOptions(
                column_types=self.schema, null_values=[""], strings_can_be_null=True, quoted_strings_can_be_null=False
            ),
        )
        # In memory first: a file that is sent as it grows would be there although we died half way.
        whole = pa.BufferOutputStream()
        parquet.write_table(found, whole, compression="zstd")
        self.landing.put(self.table.name, self.feed, f"history-{part:03}-{piece:04}.parquet", whole.getvalue())
        return found.num_rows
