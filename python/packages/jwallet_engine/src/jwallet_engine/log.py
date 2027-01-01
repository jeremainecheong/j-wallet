"""The log: every request the books have ever answered, in order. It is the ledger; the balances only follow from it.

It is cut into files of one size, made of zeros before they are used, so that writing a record never has to make a
file longer. A record begins on a block of its own (4,096 bytes), so writing one never touches the block of another.
Each record carries the SHA-256 of itself and of the one before.

**Where does the log end?** After a power cut the last record may be half written. Nobody was told that it is done, so
it can go. But a damaged record can also be one that was confirmed long ago, on a disk that lost it, and that must never
be dropped quietly. One rule tells them apart: a record is only written once the one before it is safely on disk. So:

    damaged, and nothing valid after it    it was never confirmed: the log ends before it
    damaged, and something valid after it  it was confirmed, and is lost: Damaged is raised, and we do not start

The last record has none after it. So when nothing else comes, an empty record is written behind it (engine.py).
"""

import struct
from collections.abc import Iterator
from dataclasses import dataclass
from hashlib import sha256
from typing import NamedTuple, Protocol

HEADER = struct.Struct("<4sI32s32sQQ")  # magic, length of the body, hash, hash of the one before, number, time
REQUEST = struct.Struct("<B3xI")  # kind, length
MAGIC = b"JWL1"
START = bytes(32)
SEGMENT = "log-{:010d}"
UNFINISHED = "new-"


class Damaged(Exception):
    """Something that was confirmed cannot be read any more. A person has to bring back that file from a copy."""


class Storage(Protocol):
    """A folder. Nothing is safe until it is synced: a file's bytes with sync, its name with sync_folder."""

    def list(self) -> list[str]: ...
    def read(self, name: str, offset: int = 0, size: int | None = None) -> bytes: ...
    def create(self, name: str) -> None: ...
    def write(self, name: str, offset: int, data: bytes) -> None: ...
    def sync(self, name: str) -> None: ...
    def rename(self, name: str, to: str) -> None: ...
    def remove(self, name: str) -> None: ...
    def sync_folder(self) -> None: ...


@dataclass(frozen=True)
class Sizes:
    block: int = 4096
    segment: int = 64 << 20
    record: int = 4 << 20

    @property
    def body(self) -> int:
        """The longest request that fits into a record."""
        return self.record - HEADER.size - REQUEST.size

    def blocks(self, length: int) -> int:
        return -(-length // self.block) * self.block


class Position(NamedTuple):
    """Where the next record goes, and what it follows."""

    segment: int = 0
    offset: int = 0
    number: int = 1
    previous: bytes = START
    time: int = 0


class Record(NamedTuple):
    segment: int
    offset: int
    number: int
    time: int
    requests: list[tuple[int, bytes]]
    after: Position


def fill(
    buffer: memoryview, at: Position, time: int, requests: list[tuple[int, bytes]], sizes: Sizes
) -> tuple[int, bytes]:
    """Writes a record into the buffer. Returns its length, in whole blocks, and its hash."""
    end = HEADER.size
    for kind, body in requests:
        REQUEST.pack_into(buffer, end, kind, len(body))
        end += REQUEST.size
        buffer[end : end + len(body)] = body
        end += len(body)
    length = sizes.blocks(end)
    buffer[end:length] = bytes(length - end)
    HEADER.pack_into(buffer, 0, MAGIC, end - HEADER.size, START, at.previous, at.number, time)
    digest = _hash(buffer[:length])
    buffer[8:40] = digest
    return length, digest


def _hash(record: memoryview) -> bytes:
    """Of the whole record, the zeros at its end too, except the place of the hash itself."""
    digest = sha256(record[:8])
    digest.update(record[40:])
    return digest.digest()


def parse(data: memoryview, segment: int, offset: int, sizes: Sizes) -> tuple[Record, bytes] | None:
    """The record that begins here and the hash of the one before it, or None if there is no whole one."""
    if len(data) - offset < HEADER.size:
        return None
    magic, length, digest, previous, number, time = HEADER.unpack_from(data, offset)
    end = HEADER.size + length
    whole = sizes.blocks(end)
    if magic != MAGIC or whole > sizes.record or offset + whole > len(data):
        return None
    record = data[offset : offset + whole]
    if _hash(record) != digest:
        return None
    requests = []
    at = HEADER.size
    while at < end:
        kind, size = REQUEST.unpack_from(record, at)
        at += REQUEST.size
        requests.append((kind, bytes(record[at : at + size])))
        at += size
    after = Position(segment, offset + whole, number + 1, digest, time)
    return Record(segment, offset, number, time, requests, after), previous


class Reader:
    """Reads the log from a position on, until there is nothing more that follows."""

    def __init__(self, storage: Storage, sizes: Sizes, position: Position):
        self.storage = storage
        self.sizes = sizes
        self.position = position
        self.before_last = position  # where the last record begins that was read
        self.names = set(storage.list())
        self.opened: tuple[int, memoryview] | None = None

    def data(self, segment: int) -> memoryview:
        if self.opened is None or self.opened[0] != segment:
            name = SEGMENT.format(segment)
            self.opened = segment, memoryview(self.storage.read(name) if name in self.names else b"")
        return self.opened[1]

    def __iter__(self) -> Iterator[Record]:
        while record := self._next():
            yield record
            self.before_last, self.position = self.position, record.after

    def _next(self) -> Record | None:
        at = self.position
        # It follows right behind, or it did not fit there and begins the next file.
        for segment, offset in ((at.segment, at.offset), (at.segment + 1, 0)):
            found = parse(self.data(segment), segment, offset, self.sizes)
            if found and found[0].number == at.number and found[1] == at.previous:
                return found[0]
        return None

    def finish(self) -> None:
        """Makes sure that the log really ends here: nothing behind the end may be a whole record."""
        at = self.position
        segments = sorted(int(name[4:]) for name in self.names if name.startswith("log-"))
        if at.number > 1 and at.segment not in segments:
            raise Damaged(f"{SEGMENT.format(at.segment)} is missing")
        for segment in segments:
            if segment < at.segment:
                continue
            data = self.data(segment)
            for offset in range(at.offset if segment == at.segment else 0, len(data), self.sizes.block):
                if data[offset : offset + len(MAGIC)] != MAGIC:
                    continue
                found = parse(data, segment, offset, self.sizes)
                if found and found[0].number >= at.number:
                    raise Damaged(
                        f"record {at.number} cannot be read, but record {found[0].number} after it can "
                        f"({SEGMENT.format(segment)} at {offset}). It was confirmed, so the log does not end there"
                    )


def make_segment(storage: Storage, segment: int, sizes: Sizes) -> None:
    """A file of zeros. It gets its real name when all of it is on disk, so a file with that name is always whole."""
    name = f"{UNFINISHED}{segment}"
    storage.create(name)
    step = min(sizes.segment, 1 << 20)
    zeros = bytes(step)
    for offset in range(0, sizes.segment, step):
        storage.write(name, offset, zeros)
    storage.sync(name)
    storage.rename(name, SEGMENT.format(segment))
    storage.sync_folder()


def remember(storage: Storage, name: str, data: bytes) -> None:
    """A small file, there with all of it or not at all."""
    storage.create(UNFINISHED + name)
    storage.write(UNFINISHED + name, 0, data)
    storage.sync(UNFINISHED + name)
    storage.rename(UNFINISHED + name, name)
    storage.sync_folder()


def settle(storage: Storage, reader: Reader) -> Position:
    """Called once the reader has read everything: makes the end of the log fit to be written to, and says where it is.

    What was read may have been in the disk's memory only: it is synced before anybody is told about it. What is left
    of a half-written record may stay. It is not whole and never will be, and the next record begins where it began.
    """
    at = reader.position
    if SEGMENT.format(at.segment) not in reader.names:
        make_segment(storage, at.segment, reader.sizes)
    for name in sorted(reader.names):
        if name.startswith("log-") and int(name[4:]) >= at.segment:
            storage.sync(name)
    storage.sync_folder()
    return at
