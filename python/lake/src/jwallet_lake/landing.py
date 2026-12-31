"""The files CockroachDB writes for us, before they are in the lake.

Each table has a changefeed, and each changefeed a directory of its own: landing/<table>/<number>/. Beside the rows the database
now and then writes an empty file that ends in RESOLVED. Its name is a moment, and the promise is that every change
committed up to that moment is in the files that are there.
"""

import re
from collections.abc import Iterable
from contextlib import suppress
from dataclasses import dataclass
from datetime import UTC, datetime
from decimal import Decimal

import pyarrow.parquet as parquet
from pyarrow import fs

from .settings import Settings

RESOLVED = re.compile(r"/(\d{14})(\d{9})(\d{10})\.RESOLVED$")


@dataclass(frozen=True)
class Arrived:
    # What changed since the feed began, and what was there at that moment: [(file, size)].
    files: list[str]
    history: list[tuple[str, int]]
    resolved: Decimal | None
    markers: list[str]


def moment(name: str) -> Decimal | None:
    """The database's time in the name of a RESOLVED file: the second, nanoseconds, and the counter."""
    found = RESOLVED.search(name)
    if not found:
        return None
    second = int(datetime.strptime(found[1], "%Y%m%d%H%M%S").replace(tzinfo=UTC).timestamp())
    return Decimal(f"{second}{found[2]}.{found[3]}")


class Landing:
    def __init__(self, settings: Settings):
        self.root = f"{settings.bucket}/landing"
        self.fs = fs.S3FileSystem(
            access_key=settings.access_key,
            secret_key=settings.secret_key,
            endpoint_override=settings.storage,
            region=settings.region,
            allow_bucket_creation=True,
        )
        self.bucket = settings.bucket

    def make_bucket(self) -> None:
        self.fs.create_dir(self.bucket)

    def _look(self, path: str) -> list[fs.FileInfo]:
        found = self.fs.get_file_info(fs.FileSelector(path, recursive=True, allow_not_found=True))
        return [info for info in found if info.type == fs.FileType.File]

    def _list(self, path: str) -> list[str]:
        return [info.path for info in self._look(path)]

    def put(self, table: str, feed: int, name: str, content: bytes = b"") -> None:
        with self.fs.open_output_stream(f"{self.root}/{table}/{feed}/{name}") as file:
            file.write(content)

    # A feed sends what changes after the moment it begins. What was there before is read by history.py, in slices.

    def begin(self, table: str, feed: int, at: Decimal) -> None:
        self.put(table, feed, f"BEGINS-{at}")

    def begins(self, table: str, feed: int) -> Decimal:
        return next(Decimal(name.split("BEGINS-")[1]) for name in self._list(f"{self.root}/{table}/{feed}") if "/BEGINS-" in name)

    def mark_slice(self, table: str, feed: int, part: int) -> None:
        self.put(table, feed, f"READ-{part}")

    def slices_read(self, table: str, feed: int) -> set[int]:
        return {int(name.split("READ-")[1]) for name in self._list(f"{self.root}/{table}/{feed}") if "/READ-" in name}

    def mark_read(self, table: str, feed: int) -> None:
        self.put(table, feed, "HISTORY-READ")

    def is_read(self, table: str, feed: int) -> bool:
        return self.fs.get_file_info(f"{self.root}/{table}/{feed}/HISTORY-READ").type == fs.FileType.File

    def arrived(self, table: str, feed: int) -> Arrived:
        """What one feed has sent. Looks for the promise first and for files afterwards, so that no file it is about is missed."""
        path = f"{self.root}/{table}/{feed}"
        moments = [at for at in map(moment, self._list(path)) if at is not None]
        found = self._look(path)
        rows = [(info.path, info.size) for info in found if info.path.endswith(".parquet")]
        return Arrived(
            [name for name, _ in rows if "/history-" not in name],
            sorted((name, size) for name, size in rows if "/history-" in name),
            max(moments, default=None),
            [info.path for info in found if info.path.endswith(".RESOLVED")],
        )

    def newest_change(self, file: str) -> Decimal:
        """The latest commit in a file. From the end of the file, where Parquet keeps the largest value of each column."""
        about = parquet.read_metadata(file, filesystem=self.fs)
        column = about.schema.names.index("committed")
        latest = []
        for group in range(about.num_row_groups):
            stats = about.row_group(group).column(column).statistics
            if stats is None or not stats.has_min_max:
                raise RuntimeError(f"{file} does not say what is in it")
            latest.append(Decimal(stats.max))
        return max(latest, default=Decimal(0))

    def delete(self, files: Iterable[str]) -> None:
        for file in files:
            with suppress(FileNotFoundError):
                self.fs.delete_file(file)

    def clear_all(self) -> None:
        """The whole bucket, the lake's own files included."""
        self.make_bucket()
        self.fs.delete_dir_contents(self.bucket)

    def feeds(self, table: str) -> set[int]:
        return {int(name.removeprefix(f"{self.root}/{table}/").split("/")[0]) for name in self._list(f"{self.root}/{table}")}

    def clear(self, table: str, feed: int) -> None:
        self.delete(self._list(f"{self.root}/{table}/{feed}"))
