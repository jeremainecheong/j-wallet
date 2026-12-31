"""Real files, in one folder.

The log goes past the system's cache (O_DIRECT), for two reasons. After a failed sync Linux may still show from its
cache what never reached the disk, so a log read back through the cache could confirm something that is not there. And
what is written once and read only at the next start has no use for a cache.
"""

import errno
import fcntl
import mmap
import os
from pathlib import Path

from .engine import Write
from .log import SEGMENT

DIRECT = getattr(os, "O_DIRECT", 0)
PIECE = 1 << 20


class InUse(Exception):
    pass


def buffer(size: int) -> memoryview:
    """Memory that begins on a page, as O_DIRECT wants it."""
    return memoryview(mmap.mmap(-1, size))


class Folder:
    def __init__(self, path: str | Path):
        self.path = Path(path)
        self.path.mkdir(parents=True, exist_ok=True)
        self.direct = bool(DIRECT) and self._takes_direct()
        self.open_segment: tuple[int, int] | None = None

    def lock(self, name: str = "lock") -> None:
        """Two engines on one folder would each write over the other's log."""
        self.lock_file = open(self.path / name, "w")
        try:
            fcntl.flock(self.lock_file, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except OSError:
            raise InUse(f"somebody else works in {self.path}") from None

    def _takes_direct(self) -> bool:
        probe = self.path / "probe"
        try:
            os.close(os.open(probe, os.O_CREAT | os.O_RDWR | DIRECT, 0o600))
            return True
        except OSError as error:
            if error.errno != errno.EINVAL:
                raise
            return False
        finally:
            probe.unlink(missing_ok=True)

    # --- what log.Storage asks for

    def list(self) -> list[str]:
        return [it.name for it in self.path.iterdir()]

    def read(self, name: str, offset: int = 0, size: int | None = None) -> bytes | memoryview:
        if not (self.direct and name.startswith("log-")):
            with open(self.path / name, "rb") as file:
                file.seek(offset)
                return file.read(-1 if size is None else size)
        file = os.open(self.path / name, os.O_RDONLY | DIRECT)
        try:
            size = os.fstat(file).st_size - offset if size is None else size
            data = buffer(max(size, mmap.PAGESIZE))
            at = 0
            while at < size and (count := os.preadv(file, [data[at : at + PIECE]], offset + at)):
                at += count
            return data[:at]
        finally:
            os.close(file)

    def create(self, name: str) -> None:
        os.close(os.open(self.path / name, os.O_CREAT | os.O_WRONLY | os.O_TRUNC, 0o600))

    def write(self, name: str, offset: int, data: bytes) -> None:
        with open(self.path / name, "r+b", buffering=0) as file:
            _write(file.fileno(), offset, memoryview(data))

    def sync(self, name: str) -> None:
        with open(self.path / name, "r+b", buffering=0) as file:
            os.fsync(file.fileno())

    def rename(self, name: str, to: str) -> None:
        os.rename(self.path / name, self.path / to)

    def remove(self, name: str) -> None:
        os.unlink(self.path / name)

    def sync_folder(self) -> None:
        folder = os.open(self.path, os.O_RDONLY)
        try:
            os.fsync(folder)
        finally:
            os.close(folder)

    # --- the way of every record

    def append(self, write: Write) -> None:
        """Returns when the record is safely on disk."""
        if self.open_segment is None or self.open_segment[0] != write.segment:
            if self.open_segment:
                os.close(self.open_segment[1])
            flags = os.O_RDWR | (DIRECT if self.direct else 0)
            self.open_segment = write.segment, os.open(self.path / SEGMENT.format(write.segment), flags)
        file = self.open_segment[1]
        _write(file, write.offset, write.data)
        getattr(os, "fdatasync", os.fsync)(file)


def _write(file: int, offset: int, data: memoryview) -> None:
    while data:
        count = os.pwrite(file, data, offset)
        offset += count
        data = data[count:]
