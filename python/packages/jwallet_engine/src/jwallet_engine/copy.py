"""A second copy of the log on another machine, a moment behind.

The copier asks the engine for whatever comes after its own last record and writes it to the same place in a file of
the same name, so the two logs are the same, byte for byte. That has three uses: if a block of the original goes bad,
repair() brings it back; if the whole disk is gone, an engine can start from the copy; and a reader of the copy does
not disturb anybody.

The engine only gives away what has another record after it. The last one is not yet beyond doubt: should its block go
bad just now, the next start takes it for half written and puts another in its place, and the two logs would differ
for ever. The simulator found that.

The engine does not wait for the copy. Whoever starts from the copy may miss the last moment, and has to know that.
"""

import struct
import time

from . import log, wire
from .engine import Engine
from .log import Damaged, Position, Reader, Sizes, Storage

PLACE = struct.Struct("<IQ")  # file, offset


def answer(engine: Engine, storage: Storage, body: bytes) -> bytes:
    """What the engine's log holds from a place on, as far as it is beyond doubt, and how many records that are."""
    segment, offset = PLACE.unpack(body)
    proven = engine.proven
    end = proven.offset if segment == proven.segment else engine.sizes.segment
    size = min(max(0, end - offset), engine.sizes.record) if segment <= proven.segment else 0
    data = storage.read(log.SEGMENT.format(segment), offset, size) if size else b""
    return wire.MOMENT.pack(proven.number - 1) + data


class Copier:
    def __init__(self, storage: Storage, sizes: Sizes):
        self.storage = storage
        self.sizes = sizes
        reader = Reader(storage, sizes, Position())
        for _ in reader:
            pass
        self.position = log.settle(storage, reader)
        self.next_file = False  # the next record is not where the last one ended: is it at the start of the next file?
        self.behind = True

    def request(self) -> bytes:
        at = self.position
        return PLACE.pack(at.segment + 1, 0) if self.next_file else PLACE.pack(at.segment, at.offset)

    def take(self, request: bytes, answer: bytes) -> None:
        """Writes down what the engine answered. An answer to an older question, or the same one twice, does nothing."""
        if request != self.request():
            return
        (there,) = wire.MOMENT.unpack_from(answer)
        data = memoryview(answer)[wire.MOMENT.size :]
        self.behind = there >= self.position.number
        if not self.behind:
            return
        segment, start = PLACE.unpack(request)
        offset = 0
        while found := log.parse(data, segment, offset, self.sizes):
            record, previous = found
            at = self.position
            if (record.number, previous) != (at.number, at.previous):
                raise Damaged(f"record {at.number} of the original cannot be read, but record {record.number} can")
            name = log.SEGMENT.format(segment)
            if segment != at.segment and name not in self.storage.list():
                log.make_segment(self.storage, segment, self.sizes)
            self.storage.write(name, start + offset, data[offset : record.after.offset])
            self.storage.sync(name)  # one at a time, so that this log too shows where it ends
            offset = record.after.offset
            self.position = record.after._replace(offset=start + offset)
        if offset:
            self.next_file = False
        elif self.next_file:
            self.next_file = False
            raise Damaged(f"record {self.position.number} of the original cannot be read")
        else:
            self.next_file = True


def follow(copier: Copier, client, pause: float = 0.05) -> None:
    """Keeps a copy up to date. Raises Damaged when something is wrong with either log: a person has to look."""
    while True:
        request = copier.request()
        copier.take(request, client.ask(wire.COPY, request))
        if not copier.behind:
            time.sleep(pause)


def repair(storage: Storage, copy: Storage, sizes: Sizes) -> list[int]:
    """Puts records from the copy where the original cannot be read. Returns their numbers.

    Only for a stopped engine. Refuses if the two logs ever disagree about a record that both can read.
    """
    mended = []
    names = set(storage.list())
    for record in Reader(copy, sizes, Position()):
        name = log.SEGMENT.format(record.segment)
        good = copy.read(name, record.offset, record.after.offset - record.offset)
        if name not in names:
            log.make_segment(storage, record.segment, sizes)
            names.add(name)
        there = storage.read(name, record.offset, len(good))
        if there == good:
            continue
        found = log.parse(memoryview(there), record.segment, 0, sizes)
        if found and found[0].after.previous != record.after.previous:
            raise Damaged(f"record {record.number} is another one in the copy: these are not the same log")
        storage.write(name, record.offset, good)
        storage.sync(name)
        mended.append(record.number)
    return mended
