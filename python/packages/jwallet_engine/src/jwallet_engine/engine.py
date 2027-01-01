"""Who waits for what. Knows neither threads nor files: it is told what happened and says what to do next, so the
simulator can run it one step at a time.

    submit       a request came in; it waits
    next_write   everything that waits becomes one record. The caller puts it on disk
    written      it is there
    copied_to    the second machine has it as well. Only now it counts
    apply        the books change, and everybody in the record gets an answer

One record is on its way to the disk at a time, and whoever arrives meanwhile goes into the next. So nobody waits for
a group to fill, and the busier it is, the more share one sync.

**Why two machines.** The last record of a log has nothing after it. If it was confirmed and its block goes bad, it
looks just like one that was half written, and no single log can tell the two apart. So one other machine, the partner,
keeps a copy, and nothing is confirmed before both have it. After a start the engine says and writes nothing until the
partner has told where its log ends: if that is further than ours, we have lost something. `alone` turns all this off.
"""

from collections import deque
from dataclasses import dataclass
from typing import Any

from . import log, snapshot, wire
from .books import Books
from .log import Position, Sizes, Storage

# After this long with nothing to do, an empty record goes behind the last one (see log.py).
IDLE = 0.005
# So many records may be on our disk and not yet on the partner's. Beyond that new ones wait, and share.
AHEAD = 2
PARTNER = "partner"  # the file that says which copy counts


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
        self,
        books: Books,
        position: Position,
        proven: Position,
        sizes: Sizes,
        spare: bool,
        buffer: memoryview,
        life: bytes,
        alone: bool,
        partner: bytes | None,
    ):
        self.books = books
        self.sizes = sizes
        self.position = position
        self.safe = position  # the end of what is on disk
        self.proven = proven  # the same without the last record: what any other copy may have (see copy.py)
        self.spare = spare  # is the next file of the log ready?
        # The newest file of the log with a record that counts. A snapshot goes up to here: were it to hold what the
        # partner lacks, a start would not look whether that can still be read.
        self.reached = position.segment if alone else 0
        self.buffer = buffer
        self.waiting: deque[Waiting] = deque()
        self.waiting_bytes = 0
        self.writing: Write | None = None
        self.unproven = True  # has the last record none after it that shows it was confirmed?
        self.last_busy = 0.0
        self.life = life  # of this start. What the partner said to an earlier one does not count
        self.alone = alone
        self.partner = partner  # the only copy that counts, or None: the first one that asks
        self.ready = alone  # may we speak?
        self.copied = position.number - 1 if alone else 0  # the last record that the partner has
        self.unconfirmed: deque[Write] = deque()  # on our disk, not known to be on the partner's

    @classmethod
    def start(
        cls,
        storage: Storage,
        sizes: Sizes,
        buffer: memoryview,
        life: bytes = bytes(8),
        alone: bool = True,
        new_partner: bool = False,
    ) -> Engine:
        """Reads the books back from disk. Raises log.Damaged if something that was confirmed is gone."""
        for name in storage.list():
            if name.startswith(log.UNFINISHED):
                storage.remove(name)
        if new_partner and PARTNER in storage.list():
            storage.remove(PARTNER)
            storage.sync_folder()
        books, position = snapshot.load(storage)
        reader = log.Reader(storage, sizes, position)
        snapshot.replay(books, iter(reader))
        reader.finish()
        position = log.settle(storage, reader)
        spare = log.SEGMENT.format(position.segment + 1) in reader.names
        partner = storage.read(PARTNER) if PARTNER in storage.list() else None
        if not (alone or partner or new_partner or position.number == 1):
            raise log.Damaged("this log does not know its partner. Is the right copy there? Then start with --new-copy")
        return cls(books, position, reader.before_last, sizes, spare, buffer, life, alone, partner)

    # --- requests

    def has_room(self) -> bool:
        """False: read no more from anybody until the disk has caught up."""
        return self.waiting_bytes < 2 * self.sizes.record

    def submit(self, request: Waiting) -> None:
        self.waiting.append(request)
        self.waiting_bytes += len(request.body)

    def read(self, ids: list[bytes]) -> bytes:
        """Balances as of the last record that is on disk: nobody sees money that a crash could still take back."""
        return wire.holdings(self.books.moment, self.books.balances(ids))

    # --- the log

    def needs_segment(self) -> int | None:
        """The file to make next, ahead of time."""
        return None if self.spare else self.position.segment + 1

    def segment_ready(self) -> None:
        self.spare = True

    @property
    def waits_for_partner(self) -> bool:
        return not self.ready or len(self.unconfirmed) >= AHEAD

    def next_write(self, clock: float, micros: int) -> Write | None:
        """The next record to put on disk, if there is anything to write and nothing on its way.

        clock says how long nothing happened. micros is the time on the wall; it may jump, the log's never goes back.
        """
        if self.writing or self.waits_for_partner:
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

    def written(self, clock: float) -> list[Write]:
        """The record is safely on our disk. Returns what may be applied now.

        If it could not be written, never call this: stop, and start again from disk. After a failed sync nobody knows
        what is there, and asking once more may say that all is well when it is not.
        """
        write, self.writing = self.writing, None
        self.unproven = bool(write.requests)
        self.last_busy = clock
        self.proven, self.safe = self.safe, self.position
        self.unconfirmed.append(write)
        return self._confirmed()

    def copied_to(self, number: int, previous: bytes) -> list[Write]:
        """The partner has everything before this number on its disk, and the hash of the last one is `previous`.
        Returns what may be applied now. Raises log.Damaged if the partner has something that we do not."""
        end = self.safe
        if number > end.number:
            raise log.Damaged(f"the copy has record {number - 1}, and we do not have it any more")
        if number == end.number and previous != end.previous:
            raise log.Damaged(f"record {number - 1} is another one in the copy: these are not the same log")
        self.copied = max(self.copied, number - 1)
        if number == end.number and not self.ready:
            self.ready = True
            self.reached = end.segment
        return self._confirmed()

    def _confirmed(self) -> list[Write]:
        found = []
        while self.unconfirmed and (self.alone or self.unconfirmed[0].number <= self.copied):
            found.append(self.unconfirmed.popleft())
            self.reached = found[-1].segment
        return [it for it in found if it.requests]

    # --- the books

    def apply(self, write: Write) -> list[tuple[Any, bytes]]:
        """Changes the books and returns the answers, as (who, frame). Records come in the order they were written."""
        replies = []
        for it in write.requests:
            codes = self.books.apply(it.kind, it.rows)
            replies.append((it.who, wire.frame(it.kind | wire.ANSWERED, it.number, wire.answers(write.number, codes))))
        if write.requests:
            self.books.moment = write.number
        return replies
