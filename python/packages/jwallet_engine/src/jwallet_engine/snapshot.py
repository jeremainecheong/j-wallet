"""The books at one moment, in a file, so that a start reads only the log after it.

A snapshot is made by reading, not by stopping: whoever makes one takes the snapshot before, reads the finished files
of the log, and writes down where that leads. The engine goes on meanwhile and shares nothing with it. As the same
requests always give the same books, that is the same as if the engine had written down its own.

A snapshot is never needed. If one is damaged, an older one or the whole log gives the same books.
"""

import struct
from collections.abc import Iterator
from hashlib import sha256
from itertools import batched, chain

from . import wire
from .books import Account, Books
from .log import UNFINISHED, Damaged, Position, Reader, Sizes, Storage

HEADER = struct.Struct("<4sIQQ32sQQQQ")  # magic, segment, offset, number, previous, time, moment, accounts, journals
ACCOUNT = struct.Struct("<16s3sBq")
KNOWN = struct.Struct("<16sQ")
MAGIC = b"JWS1"
NAME = "snapshot-{:020d}"
KEEP = 2
ROWS = 50_000


def load(storage: Storage) -> tuple[Books, Position]:
    """The newest snapshot that can be read, or empty books at the start of the log."""
    for name in sorted((it for it in storage.list() if it.startswith("snapshot-")), reverse=True):
        if found := parse(storage.read(name)):
            return found
    return Books(), Position()


def newest(storage: Storage) -> int:
    """The file of the log that the newest snapshot goes up to, without reading all of it."""
    names = sorted(it for it in storage.list() if it.startswith("snapshot-"))
    return HEADER.unpack(storage.read(names[-1], 0, HEADER.size))[1] if names else 0


def parse(data: bytes) -> tuple[Books, Position] | None:
    view = memoryview(data)
    if len(data) < HEADER.size + 32 or sha256(view[:-32]).digest() != view[-32:]:
        return None
    magic, segment, offset, number, previous, time, moment, accounts, journals = HEADER.unpack_from(data)
    middle = HEADER.size + accounts * ACCOUNT.size
    if magic != MAGIC or middle + journals * KNOWN.size + 32 != len(data):
        return None
    books = Books()
    books.moment = moment
    for id, currency, floor, balance in ACCOUNT.iter_unpack(view[HEADER.size : middle]):
        books.accounts[id] = Account(currency, bool(floor), balance)
    books.known = dict(KNOWN.iter_unpack(view[middle:-32]))
    return books, Position(segment, offset, number, previous, time)


def save(storage: Storage, books: Books, at: Position) -> str:
    name = NAME.format(at.number)
    storage.create(UNFINISHED + name)
    digest = sha256()
    offset = 0
    for part in _parts(books, at):
        digest.update(part)
        storage.write(UNFINISHED + name, offset, part)
        offset += len(part)
    storage.write(UNFINISHED + name, offset, digest.digest())
    storage.sync(UNFINISHED + name)
    storage.rename(UNFINISHED + name, name)
    storage.sync_folder()
    return name


def _parts(books: Books, at: Position) -> Iterator[bytes]:
    counts = len(books.accounts), len(books.known)
    yield HEADER.pack(MAGIC, at.segment, at.offset, at.number, at.previous, at.time, books.moment, *counts)
    accounts = (ACCOUNT.pack(id, it.currency, it.floor, it.balance) for id, it in books.accounts.items())
    known = (KNOWN.pack(*it) for it in books.known.items())
    for rows in batched(chain(accounts, known), ROWS, strict=False):
        yield b"".join(rows)


def replay(books: Books, records: Iterator, before_segment: int | None = None) -> bool:
    """Applies records to the books, up to a file. Returns whether that file was reached."""
    for record in records:
        if record.segment == before_segment:
            return True
        for kind, body in record.requests:
            books.apply(kind, wire.decode(kind, body))
        if record.requests:
            books.moment = record.number
    return False


def advance(storage: Storage, sizes: Sizes, before_segment: int) -> str:
    """Makes a snapshot of everything up to a file of the log which has at least one record. Returns its name.

    Reads each finished file once more on the way, so a damaged one is noticed now and not at the next start.
    """
    books, position = load(storage)
    if position.segment >= before_segment:
        return NAME.format(position.number)
    reader = Reader(storage, sizes, position)
    if not replay(books, iter(reader), before_segment):
        raise Damaged(f"record {reader.position.number} cannot be read, and it is not the last")
    name = save(storage, books, reader.position)
    old = sorted(it for it in storage.list() if it.startswith("snapshot-"))[:-KEEP]
    for it in old:
        storage.remove(it)
    return name
