"""A second copy of the log on another machine.

The copier asks the engine for whatever comes after its own last record and writes it to the same place in a file of
the same name, so the two logs are the same, byte for byte. Its next question says that this is on its disk, and the
engine confirms nothing before it has heard that from its partner (engine.py). So if one of the two machines is lost,
the other has everything that anybody was ever told: repair() brings back what went bad in one of them, and an engine
can start from the copy.

There may be more copies than the one that counts. They get only what has another record after it, because the last one
is not yet beyond doubt: should its block go bad just now, the next start could put another in its place, and the two
logs would differ for ever. The simulator found that.
"""

import logging
import struct

from . import log, wire
from .engine import PARTNER, Engine, Write
from .log import Damaged, Position, Reader, Sizes, Storage

logger = logging.getLogger("jwallet_engine")

# Who asks, the start of the engine it has last heard of, the number and hash that its log ends with, file, offset.
ASK = struct.Struct("<16s8sQ32sIQ")
ANSWER = struct.Struct("<8sQ")  # this start of the engine, the last record there is to have
ID = "id"
NO_END = b"\xff" * 32


def hear(engine: Engine, storage: Storage, ask: bytes) -> list[Write]:
    """What the question itself says: how far the copy is. Returns the records that are confirmed by it."""
    who, life, number, previous, _, _ = _parts(ask)
    if engine.alone or life != engine.life:
        return []
    if engine.partner is None:
        log.remember(storage, PARTNER, who)
        engine.partner = who
    return engine.copied_to(number, previous) if counts(engine, ask) else []


def counts(engine: Engine, ask: bytes) -> bool:
    """Is this the copy that has to have everything?"""
    return not engine.alone and engine.partner in (None, ask[:16])


def answer(engine: Engine, storage: Storage, ask: bytes) -> bytes | None:
    """The records from there on, as bytes. None if there are none yet: keep the question until something is written."""
    _, life, number, _, segment, offset = _parts(ask)
    if life != engine.life:
        return ANSWER.pack(engine.life, 0)
    end = engine.safe if engine.partner and counts(engine, ask) else engine.proven
    if number >= end.number:
        return None
    until = end.offset if segment == end.segment else engine.sizes.segment
    size = min(max(0, until - offset), engine.sizes.record) if segment <= end.segment else 0
    data = storage.read(log.SEGMENT.format(segment), offset, size) if size else b""
    return ANSWER.pack(engine.life, end.number - 1) + data


def nothing_new(engine: Engine) -> bytes:
    """For a question that was kept for long: the copier shall not think that we are gone."""
    return ANSWER.pack(engine.life, 0)


def _parts(ask: bytes) -> tuple:
    if len(ask) != ASK.size:
        raise wire.Malformed("not a copier's question")
    return ASK.unpack(ask)


class Copier:
    def __init__(self, storage: Storage, sizes: Sizes, id: bytes):
        """The id is for a new copy. One that is there already keeps its own."""
        self.storage = storage
        self.sizes = sizes
        if ID not in storage.list():
            log.remember(storage, ID, id)
        self.id = bytes(storage.read(ID))
        self.life = bytes(8)
        self.damage = ""  # what our own disk has lost, until we have it again
        self.position = log.settle(storage, self._read_on(Position()))
        self.next_file = False  # the next record is not where the last one ended: is it at the start of the next file?

    def _read_on(self, position: Position) -> Reader:
        """Reads our own log to its end, or to a record that went bad. The engine has that one: we ask for it again,
        write it to its place, and read on from there."""
        reader = Reader(self.storage, self.sizes, position)
        for _ in reader:
            pass
        try:
            reader.finish()
            self.damage = ""
        except Damaged as error:
            self.damage = str(error)
        return reader

    def request(self) -> bytes:
        """If our log is damaged it does not end here, and it would be wrong to say so: the engine could believe that
        it has everything. A hash that fits nothing keeps it from that."""
        at = self.position
        previous = NO_END if self.damage else at.previous
        place = (at.segment + 1, 0) if self.next_file else (at.segment, at.offset)
        return ASK.pack(self.id, self.life, at.number, previous, *place)

    def take(self, request: bytes, answer: bytes) -> None:
        """Writes down what the engine answered. An answer to an older question, or the same one twice, does nothing."""
        if request != self.request():
            return
        self.life, there = ANSWER.unpack_from(answer)
        if there < self.position.number:
            return
        data = memoryview(answer)[ANSWER.size :]
        *_, segment, start = ASK.unpack(request)
        offset = 0
        while found := log.parse(data, segment, offset, self.sizes):
            record, previous = found
            at = self.position
            if (record.number, previous) != (at.number, at.previous):
                raise Damaged(f"record {at.number} of the original cannot be read, but record {record.number} can")
            self._keep(segment, start + offset, data[offset : record.after.offset])
            offset = record.after.offset
            self.position = record.after._replace(offset=start + offset)
        if offset:
            self.next_file = False
            if self.damage:
                self.position = self._read_on(self.position).position
        elif self.next_file:
            self.next_file = False
            raise Damaged(f"record {self.position.number} of the original cannot be read")
        else:
            self.next_file = True

    def _keep(self, segment: int, offset: int, record: memoryview) -> None:
        name = log.SEGMENT.format(segment)
        if segment != self.position.segment and name not in self.storage.list():
            log.make_segment(self.storage, segment, self.sizes)
        self.storage.write(name, offset, record)
        self.storage.sync(name)  # one at a time, so that this log too shows where it ends


def follow(copier: Copier, client) -> None:
    """Keeps a copy up to date. Raises Damaged when something is wrong with either log: a person has to look."""
    if copier.damage:
        logger.warning("this copy is damaged and asks for what it lost: %s", copier.damage)
    while True:
        request = copier.request()
        try:
            answer = client.ask(wire.COPY, request)
        except OSError as error:
            logger.warning("no answer from the engine, asking on: %s", error)
            continue
        copier.take(request, answer)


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
