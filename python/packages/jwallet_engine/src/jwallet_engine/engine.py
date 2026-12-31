"""Who waits for what. Knows neither threads nor files: it is told what happened and says what to do next, so the
simulator can run it one step at a time.

    submit       a request came in; it waits
    next_write   everything that waits becomes one record. The caller puts it on disk
    written      it is there
    apply        now the books change, and everybody in the record gets an answer

One record is on its way to the disk at a time, and whoever arrives meanwhile goes into the next. So nobody waits for
a group to fill, and the busier it is, the more share one sync.
"""

from collections import deque
from dataclasses import dataclass
from typing import Any

from . import log, snapshot, wire
from .books import Books
from .log import Position, Sizes, Storage

# After this long with nothing to do, an empty record goes behind the last one (see log.py).
IDLE = 0.005


@dataclass(slots=True)
class Waiting:
    who: Any  # where the answer goes
    kind: int
    number: int
    body: bytes
    rows: list


@dataclass(slots=True)
class Write:
    segment: int
    offset: int
    data: memoryview
    number: int
    requests: list[Waiting]


class Engine:
    def __init__(
        self, books: Books, position: Position, proven: Position, sizes: Sizes, spare: bool, buffer: memoryview
    ):
        self.books = books
        self.sizes = sizes
        self.applied = position.number - 1  # the last record the books contain
        self.position = position
        self.safe = position  # the end of what is on disk
        self.proven = proven  # the same without the last record: what a copy may have (see copy.py)
        self.spare = spare  # is the next file of the log ready?
        # The newest file of the log that has a record in it. Those before it will not be written to again.
        self.reached = position.segment if position.offset else 0
        self.buffer = buffer
        self.waiting: deque[Waiting] = deque()
        self.waiting_bytes = 0
        self.writing: Write | None = None
        self.unproven = True  # has the last record none after it that shows it was confirmed?
        self.last_busy = 0.0

    @classmethod
    def start(cls, storage: Storage, sizes: Sizes, buffer: memoryview) -> Engine:
        """Reads the books back from disk. Raises log.Damaged if something that was confirmed is gone."""
        for name in storage.list():
            if name.startswith(log.UNFINISHED):
                storage.remove(name)
        books, position = snapshot.load(storage)
        reader = log.Reader(storage, sizes, position)
        snapshot.replay(books, iter(reader))
        position = log.settle(storage, reader)
        spare = log.SEGMENT.format(position.segment + 1) in reader.names
        return cls(books, position, reader.before_last, sizes, spare, buffer)

    # --- requests

    def has_room(self) -> bool:
        """False: read no more from anybody until the disk has caught up."""
        return self.waiting_bytes < 2 * self.sizes.record

    def submit(self, request: Waiting) -> None:
        self.waiting.append(request)
        self.waiting_bytes += len(request.body)

    def read(self, ids: list[bytes]) -> bytes:
        """Balances as of the last record that is on disk: nobody sees money that a crash could still take back."""
        return wire.holdings(self.applied, self.books.balances(ids))

    # --- the log

    def needs_segment(self) -> int | None:
        """The file to make next, ahead of time."""
        return None if self.spare else self.position.segment + 1

    def segment_ready(self) -> None:
        self.spare = True

    def next_write(self, clock: float, micros: int) -> Write | None:
        """The next record to put on disk, if there is anything to write and nothing on its way.

        clock says how long nothing happened. micros is the time on the wall; it may jump, the log's never goes back.
        """
        if self.writing:
            return None
        if not self.waiting and not (self.unproven and clock - self.last_busy >= IDLE):
            return None

        size = log.HEADER.size
        count = 0
        for request in self.waiting:
            more = log.REQUEST.size + len(request.body)
            if size + more > self.sizes.record:
                break
            size += more
            count += 1

        at = self.position
        if at.offset + self.sizes.blocks(size) > self.sizes.segment:
            if not self.spare:
                return None
            at = at._replace(segment=at.segment + 1, offset=0)
            self.spare = False

        requests = [self.waiting.popleft() for _ in range(count)]
        self.waiting_bytes -= sum(len(it.body) for it in requests)
        time = max(at.time + 1, micros)
        length, digest = log.fill(self.buffer, at, time, [(it.kind, it.body) for it in requests], self.sizes)
        self.writing = Write(at.segment, at.offset, self.buffer[:length], at.number, requests)
        self.position = Position(at.segment, at.offset + length, at.number + 1, digest, time)
        return self.writing

    def written(self, clock: float) -> Write:
        """The record is safely on disk. If it could not be written, never call this: stop, and start again from disk.
        After a failed sync nobody knows what is there, and asking once more may say that all is well when it is not."""
        write, self.writing = self.writing, None
        self.unproven = bool(write.requests)
        self.last_busy = clock
        self.reached = write.segment
        self.proven, self.safe = self.safe, self.position
        return write

    # --- the books

    def apply(self, write: Write) -> list[tuple[Any, bytes]]:
        """Changes the books and returns the answers, as (who, frame). Records come in the order they were written."""
        replies = []
        for it in write.requests:
            codes = self.books.apply(it.kind, it.rows)
            replies.append((it.who, wire.frame(it.kind | wire.ANSWERED, it.number, wire.answers(write.number, codes))))
        self.applied = write.number
        return replies
