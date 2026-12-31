"""Mistakes that somebody writing such an engine could make, put into ours on purpose. A simulator that finds nothing
proves little; one that finds each of these, quickly, is worth believing."""

from collections.abc import Callable, Iterator
from contextlib import contextmanager
from dataclasses import dataclass, replace
from unittest.mock import patch

from .. import copy, log, snapshot, wire
from ..books import Books
from ..engine import Engine
from ..log import Damaged, Reader
from .world import World


@dataclass(frozen=True)
class Mistake:
    name: str
    where: object
    what: str
    instead: Callable

    @contextmanager
    def made(self) -> Iterator[None]:
        with patch.object(self.where, self.what, self.instead):
            yield


def _answer_first(pump):
    """The books change and everybody gets an answer while the record is still on its way."""

    def instead(self: World) -> None:
        before = self.engine.writing
        pump(self)
        write = self.engine.writing
        if write and write is not before and write.requests:
            self.for_books(replace(write))
            write.requests = []

    return instead


def _early_look(pump):
    """Reads see a record that is still on its way to the disk."""

    def instead(self: World) -> None:
        before = self.engine.writing
        pump(self)
        write = self.engine.writing
        if write and write is not before:
            for it in write.requests:
                self.engine.books.apply(it.kind, it.rows)
            self.engine.books.moment = write.number

    return instead


def _ignore_failure(self: World, write) -> None:
    self.disk.spoil(write)
    self.confirm(self.engine.written(self.now))
    self.pump()


def _forget_refusals(post):
    def instead(self: Books, journals):
        answers = post(self, journals)
        for journal, answer in zip(journals, answers, strict=True):
            if answer and answer != wire.ID_REUSED:
                self.known.pop(journal.id, None)
        return answers

    return instead


def _no_floor(self: Books, id: bytes, currency: bytes, flags: int) -> int:
    answer = _open(self, id, currency, flags)
    self.accounts[id].floor = False
    return answer


_open = Books.open


def _half_group(move):
    """A group that fails halfway keeps what it has done so far."""

    def instead(self: Books, group):
        for number, journal in enumerate(group):
            _, answer = move(self, [journal])
            if answer:
                return number, answer
        return 0, 0

    return instead


def _end_at_damage(finish):
    def instead(self: Reader):
        try:
            return finish(self)
        except Damaged:
            return None

    return instead


def _settle_unsynced(storage, reader):
    if log.SEGMENT.format(reader.position.segment) not in reader.names:
        log.make_segment(storage, reader.position.segment, reader.sizes)
    return reader.position


def _name_unsynced(storage, segment, sizes) -> None:
    name = f"{log.UNFINISHED}{segment}"
    storage.create(name)
    storage.write(name, 0, bytes(sizes.segment))
    storage.sync(name)
    storage.rename(name, log.SEGMENT.format(segment))


def _snapshot_without_answers(save):
    def instead(storage, books, at):
        fewer = Books()
        fewer.accounts = books.accounts
        fewer.moment = books.moment
        return save(storage, fewer, at)

    return instead


def _one_record_too_few(books, records, before_segment=None) -> bool:
    last = None
    for record in records:
        if record.segment == before_segment:
            return True
        if record.requests:
            books.moment = record.number
        for kind, body in last.requests if last else ():
            books.apply(kind, wire.decode(kind, body))
        last = record
    for kind, body in last.requests if last else ():
        books.apply(kind, wire.decode(kind, body))
    return False


def _all_proven(start):
    """After a start the copy may have the last record at once. We made this one ourselves (docs/correctness.md)."""

    def instead(cls, *args):
        engine = start(*args)
        engine.proven = engine.position
        return engine

    return classmethod(instead)


def _count_empty(start):
    """After a start, readers hear the number of an empty record, which a crash may still take back. Ours, too."""

    def instead(cls, *args):
        engine = start(*args)
        engine.books.moment = engine.position.number - 1
        return engine

    return classmethod(instead)


def _wait_for_nobody(confirmed):
    """Confirms what is on one disk. The limit that this engine had at first."""

    def instead(self: Engine):
        self.copied = self.safe.number - 1
        return confirmed(self)

    return instead


def _start_at_once(start):
    """Does not ask the copy whether something is missing."""

    def instead(cls, *args):
        engine = start(*args)
        engine.ready = True
        return engine

    return classmethod(instead)


def _hear_old_messages(hear):
    """What the copy said to the engine before it was started again counts too."""

    def instead(engine, storage, ask: bytes):
        return hear(engine, storage, ask[:16] + engine.life + ask[24:])

    return instead


def _hear_anybody(hear):
    def instead(engine, storage, ask: bytes):
        return hear(engine, storage, (engine.partner or ask[:16]) + ask[16:])

    return instead


def _keep_unsynced(self: copy.Copier, segment: int, offset: int, record: memoryview) -> None:
    """The copy says that it has what is only in its memory."""
    with patch.object(self.storage, "sync", lambda name: None):
        _keep(self, segment, offset, record)


_keep = copy.Copier._keep


def _end_copy_at_damage(read_on):
    """A damaged copy says that its log ends there, and the engine believes that it has all there is. Ours, too."""

    def instead(self: copy.Copier, position):
        reader = read_on(self, position)
        self.damage = ""
        return reader

    return instead


def _unchecked_snapshot(data: bytes):
    from hashlib import sha256

    return _parse(data[:-32] + sha256(data[:-32]).digest())


_parse = snapshot.parse


def _unchecked_frames(self, data: bytes):
    self.held += data
    while len(self.held) >= wire.FRAME.size:
        _, length, kind, number = wire.FRAME.unpack_from(self.held)
        end = wire.FRAME.size + length
        if len(self.held) < end:
            return
        body = bytes(self.held[wire.FRAME.size : end])
        del self.held[:end]
        yield kind, number, body


MISTAKES = [
    Mistake("everybody gets an answer before the record is on disk", World, "pump", _answer_first(World.pump)),
    Mistake("a failed write counts as written", World, "write_failed", _ignore_failure),
    Mistake("balances are shown before they are on disk", World, "pump", _early_look(World.pump)),
    Mistake("a refusal is not remembered", Books, "post", _forget_refusals(Books.post)),
    Mistake("a wallet may go below zero", Books, "open", _no_floor),
    Mistake("a group that fails halfway keeps its first half", Books, "_move", _half_group(Books._move)),
    Mistake("a damaged record always counts as the end of the log", Reader, "finish", _end_at_damage(Reader.finish)),
    Mistake("what a start reads is not synced again", log, "settle", _settle_unsynced),
    Mistake("a new file's name is not synced", log, "make_segment", _name_unsynced),
    Mistake("a snapshot forgets which journals there were", snapshot, "save", _snapshot_without_answers(snapshot.save)),
    Mistake("a snapshot lacks the last record it claims to have", snapshot, "replay", _one_record_too_few),
    Mistake("a damaged snapshot is used", snapshot, "parse", _unchecked_snapshot),
    Mistake("a start believes the last record at once", Engine, "start", _all_proven(Engine.start)),
    Mistake("a start shows the number of an empty record", Engine, "start", _count_empty(Engine.start)),
    Mistake("the engine does not wait for the copy", Engine, "_confirmed", _wait_for_nobody(Engine._confirmed)),
    Mistake("a start does not ask the copy whether something is lost", Engine, "start", _start_at_once(Engine.start)),
    Mistake("what the copy said before a start still counts", copy, "hear", _hear_old_messages(copy.hear)),
    Mistake("any copy counts, not only the one", copy, "hear", _hear_anybody(copy.hear)),
    Mistake("the copy speaks before its disk has it", copy.Copier, "_keep", _keep_unsynced),
    Mistake("a damaged copy says less than it has", copy.Copier, "_read_on", _end_copy_at_damage(copy.Copier._read_on)),
    Mistake("a damaged message is used", wire.Frames, "feed", _unchecked_frames),
]
