"""A world made of one number. The seed decides how the disk behaves, when the power goes, which messages are lost and
what people ask for, so the same seed is the same story, to the last bit, on any machine.

What runs in it is the real engine: wire, books, log, snapshot and engine, unchanged. What is made up is the disk, the
network, the clock and the people. In most worlds a second machine must have everything before it counts, in the others
the engine is alone. Time jumps from one event to the next, so an hour passes in no time.
"""

from collections import Counter, deque
from heapq import heappop, heappush
from random import Random
from zlib import crc32

from .. import copy, log, snapshot, wire
from ..books import Books
from ..engine import IDLE, Engine, Waiting, Write
from ..log import Position, Sizes
from .clients import Ask, People
from .disk import Died, Disk
from .judge import Wrong, judge

CALM = 60.0  # when everything works again, everybody must have an answer within this many seconds


class World:
    def __init__(self, seed: int, story: list[str] | None = None):
        self.seed = seed
        self.random = random = Random(seed)
        self.story = story
        self.trace = 0
        self.counts: Counter[str] = Counter()
        self.now = 0.0
        self.order = 0
        self.events: list = []

        # Every seed has troubles of its own. With all of them always on, some would hide others.
        def sometimes(most: float) -> float:
            return random.random() * most if random.random() < 0.5 else 0.0

        block = random.choice((128, 256, 512))
        record = random.choice((8192, 16384))
        self.sizes = Sizes(block, record * random.choice((1, 2, 4)), record)
        self.lose, self.double, self.damage = sometimes(0.3), sometimes(0.3), sometimes(0.1)
        self.late = sometimes(0.2)
        self.slow = sometimes(0.3)
        self.write_fails, self.call_fails = sometimes(0.02), sometimes(0.02)
        self.kills, self.cuts, self.rots, self.jumps = (sometimes(1.0) for _ in range(4))
        self.unlucky = sometimes(0.5)  # the power goes again right after a start
        self.snapshots = sometimes(2.0)
        self.trouble_ends = random.uniform(2, 10)
        self.length = random.randint(5, 40)
        self.alone = random.random() < 0.3
        self.losses = 0.0 if self.alone else sometimes(0.3)

        self.disk = Disk(random, self.sizes)
        self.other_disk = Disk(random, self.sizes)  # another machine, with a copy of the log
        self.questions: list[bytes] = []
        self.kept: tuple[int, bytes] | None = None  # the copier's question that has no answer yet
        self.new_partner = False
        self.refused = 0  # times in a row that the engine did not start
        self.two = False  # does the other machine have everything that ever counted?
        self.copier: copy.Copier | None = None
        self.buffer = memoryview(bytearray(self.sizes.record))
        self.people = People(random, self.sizes.body)
        self.asks: list[Ask] = []
        self.open: dict[int, Ask] = {}
        self.finished = 0
        self.clock_error = 0
        self.engine: Engine | None = None
        self.life = 0  # events of an earlier life of the engine mean nothing to a later one
        self.to_books: deque = deque()
        self.making_segment = False

    # --- time

    def after(self, seconds: float, what, *args) -> None:
        self.order += 1
        heappush(self.events, (self.now + seconds, self.order, what, args))

    def after_in_life(self, seconds: float, what, *args) -> None:
        life = self.life
        self.after(seconds, lambda: life == self.life and what(*args))

    def say(self, what: str, count: str | None = None) -> None:
        if count:
            self.counts[count] += 1
        self.trace = crc32(f"{self.now!r} {what}".encode(), self.trace)
        if self.story is not None:
            self.story.append(f"{self.now:10.6f}  {what}")

    @property
    def calm(self) -> bool:
        return self.now >= self.trouble_ends

    def happens(self, chance: float) -> bool:
        return self.random.random() < chance and not self.calm

    def pause(self, usual: float) -> float:
        return self.random.expovariate(1 / usual)

    def run(self) -> None:
        """Raises Wrong if the engine ever did something it must not."""
        self.start()
        clients = self.random.randint(1, 6)
        for client in range(clients):
            self.after(self.pause(0.01), self.next_ask, client, 1)
        for rate, what in (
            (self.kills, self.kill),
            (self.cuts, self.cut_power),
            (self.rots, self.rot),
            (self.jumps, self.jump),
            (self.losses, self.lose_machine),
            (0.0 if self.alone else 2.0, self.stranger),
        ):
            if rate:
                self.after(self.pause(1 / rate), self.again, 1 / rate, what)
        self.after(self.pause(0.1), self.ask_for_copy)
        self.after(self.trouble_ends, self.all_well)
        while self.events and not self.done(clients):
            self.now, _, what, args = heappop(self.events)
            if self.now > self.trouble_ends + CALM:
                raise Wrong(f"{CALM:.0f} seconds after everything worked again, somebody still waits")
            what(*args)
        if not self.done(clients):
            raise Wrong("nothing happens any more, but somebody still waits")
        self.verdict()

    def done(self, clients: int) -> bool:
        """Everybody has all their answers, and the engine has nothing left to do."""
        engine = self.engine
        return (
            self.finished == clients
            and self.calm
            and engine is not None
            and self.copier is not None
            and self.copier.position == (engine.proven if self.alone else engine.safe)
            and not engine.unconfirmed
            and not (engine.unproven or engine.writing or engine.waiting or self.to_books or self.making_segment)
        )

    def again(self, usual: float, what) -> None:
        if not self.calm:
            what()
            self.after(self.pause(usual), self.again, usual, what)

    # --- people

    def next_ask(self, client: int, number: int) -> None:
        if number > self.length:
            self.finished += 1
        else:
            ask = self.people.ask(client, number)
            ask.asked_at = self.order
            self.asks.append(ask)
            self.open[client] = ask
            self.send(ask)

    def send(self, ask: Ask) -> None:
        if ask.answered_at is None:
            self.say(f"client {ask.client} sends request {ask.number}", "requests sent")
            self.carry(wire.frame(ask.kind, ask.number, ask.body), self.arrive, ask.client)
            self.after(self.random.uniform(0.05, 0.4), self.send, ask)

    def carry(self, data: bytes, to, client: int) -> None:
        """The network: loses, doubles, delays and damages. Whatever is delayed is also overtaken."""
        for _ in range(2 if self.happens(self.double) else 1):
            if self.happens(self.lose):
                self.say("a message is lost", "messages lost")
                continue
            if self.happens(self.damage):
                self.say("a message is damaged", "messages damaged")
                data = bytearray(data)
                data[self.random.randrange(len(data))] ^= 1 << self.random.randrange(8)
            self.after(self.pause(3.0 if self.happens(self.late) else 0.0005), to, client, bytes(data))

    def frames(self, data: bytes) -> list[tuple[int, int, bytes]]:
        """Bytes arrive in pieces."""
        frames = wire.Frames(self.sizes.record * 2)
        cut = self.random.randrange(len(data) + 1)
        try:
            return [*frames.feed(data[:cut]), *frames.feed(data[cut:])]
        except wire.Malformed:
            return []

    def hear(self, client: int, data: bytes) -> None:
        for kind, number, body in self.frames(data):
            ask = self.open[client]
            if number != ask.number or ask.answered_at is not None:
                continue
            read = wire.read_holdings if kind == wire.READ | wire.ANSWERED else wire.read_answers
            ask.moment, ask.answers = read(body)
            self.order += 1
            ask.answered_at = self.order
            self.say(
                f"client {client} hears about request {number}: {ask.answers} as of record {ask.moment}",
                "answers heard",
            )
            self.after(self.pause(0.05), self.next_ask, client, number + 1)

    # --- the server: what server.py does with threads, one step at a time

    def start(self) -> None:
        self.disk.steps = self.random.randrange(60) if self.happens(0.1) else None
        self.disk.failing = 0.0 if self.calm else self.call_fails
        try:
            life = self.random.randbytes(8)
            self.engine = Engine.start(self.disk, self.sizes, self.buffer, life, self.alone, self.new_partner)
        except log.Damaged as error:
            self.refuse(error)
            return
        except (Died, OSError) as error:
            self.say(f"dies while starting: {error!r}", "died while starting")
            self.down(power=self.random.random() < 0.5)
            return
        finally:
            self.disk.steps = None
        self.life += 1
        self.refused = 0
        self.kept = None
        self.to_books.clear()
        self.making_segment = False
        self.say(f"the engine is up, with {self.engine.safe.number - 1} records", "starts")
        if self.happens(self.unlucky):
            self.ask_once()
            self.after_in_life(self.pause(0.003), self.cut_power_again)
        self.pump()

    def refuse(self, error: log.Damaged) -> None:
        """The engine says that something is gone. Somebody brings it back from the copy, or goes on with the copy."""
        if not (self.disk.damaged and self.disk.rotten[0].startswith("log-")):
            raise Wrong(f"refuses to work although nothing was damaged: {error}") from None
        self.say(f"refuses to work: {error}", "refused to work with a damaged log")
        self.refused += 1
        if self.refused > 1 and not self.alone:
            self.go_on_with_copy()
        else:
            self.mend()
        self.after(1.0, self.start)

    def arrive(self, client: int, data: bytes) -> None:
        for kind, number, body in self.frames(data):
            if not self.engine:
                return
            if kind == wire.COPY:
                self.question(number, body)
                continue
            if not self.engine.ready or not self.engine.has_room():
                continue
            request = Waiting(client, kind, number, body, wire.decode(kind, body))
            if kind == wire.READ:
                self.for_books([request])
            else:
                self.engine.submit(request)
        if self.engine:
            self.pump()

    def question(self, number: int, body: bytes) -> None:
        """From a copy."""
        engine = self.engine
        try:
            found = copy.hear(engine, self.disk, body)
        except log.Damaged as error:
            self.counts["lost records that only the copy knew of"] += 1
            self.engine = None
            self.life += 1
            self.refuse(error)
            return
        except OSError:
            self.say("who the copy is could not be written down; it asks again")
            return
        if engine.ready and engine.partner:
            self.new_partner = False
            self.two = True
        self.confirm(found)
        self.kept = number, body
        self.answer_copier()

    def answer_copier(self) -> None:
        if self.kept and (found := copy.answer(self.engine, self.disk, self.kept[1])) is not None:
            self.carry(wire.frame(wire.COPY | wire.ANSWERED, self.kept[0], found), self.write_copy, -1)
            self.kept = None

    def confirm(self, writes: list[Write]) -> None:
        for write in writes:
            self.for_books(write)

    def pump(self) -> None:
        """Starts whatever can start now."""
        engine = self.engine
        if engine.needs_segment() is not None and not self.making_segment:
            self.making_segment = True
            self.after_in_life(self.pause(0.003), self.make_segment)
        if write := engine.next_write(self.now, max(0, int(self.now * 1e6) + self.clock_error)):
            self.say(f"record {write.number} with {len(write.requests)} requests goes to the disk", "records")
            self.after_in_life(self.pause(0.2 if self.happens(self.slow) else 0.0005), self.on_disk, write)
        elif engine.unproven and not (engine.writing or engine.waiting or engine.waits_for_partner):
            self.after_in_life(IDLE * 1.01, self.pump)

    def make_segment(self) -> None:
        self.disk.failing = 0.0 if self.calm else self.call_fails * 5
        try:
            log.make_segment(self.disk, self.engine.needs_segment(), self.sizes)
        except OSError:
            self.say("no file for the log could be made; tries again", "files that could not be made")
            self.after_in_life(0.1, self.make_segment)
            return
        finally:
            self.disk.failing = 0.0
        self.making_segment = False
        self.engine.segment_ready()
        self.pump()

    def on_disk(self, write: Write) -> None:
        if self.happens(self.write_fails):
            self.write_failed(write)
            return
        self.disk.finish(write)
        self.say(f"record {write.number} is on disk")
        self.confirm(self.engine.written(self.now))
        self.answer_copier()
        if self.happens(self.snapshots / 20):
            self.after_in_life(self.pause(0.01), self.snapshot)
        self.pump()

    def write_failed(self, write: Write) -> None:
        self.say(f"writing record {write.number} fails; the engine stops", "failed writes")
        self.down(power=False)

    def for_books(self, work: Write | list[Waiting]) -> None:
        self.to_books.append(work)
        self.after_in_life(self.pause(0.0001), self.books)

    def books(self) -> None:
        work = self.to_books.popleft()
        if isinstance(work, Write):
            replies = self.engine.apply(work)
        else:
            replies = [
                (it.who, wire.frame(it.kind | wire.ANSWERED, it.number, self.engine.read(it.rows))) for it in work
            ]
        for client, data in replies:
            self.carry(data, self.hear, client)

    def snapshot(self) -> None:
        self.disk.steps = self.random.randrange(20) if self.happens(0.1) else None
        self.disk.failing = 0.0 if self.calm else self.call_fails
        try:
            name = snapshot.advance(self.disk, self.sizes, self.engine.reached)
            self.say(f"saved {name}", "snapshots")
        except log.Damaged as error:
            if not self.disk.rotten:
                raise Wrong(f"a snapshot finds damage where there is none: {error}") from None
            self.say(f"a snapshot finds damage: {error}", "damage found by a snapshot")
        except OSError:
            self.say("a snapshot fails")
        except Died:
            self.say("dies while saving a snapshot", "died while saving a snapshot")
            self.down(power=self.random.random() < 0.5)
        finally:
            self.disk.steps = None
            self.disk.failing = 0.0

    # --- the copy

    def ask_for_copy(self) -> None:
        """Another machine that asks for what is new, and forgets everything but its disk now and then."""
        if self.copier and self.happens(0.02):
            self.say("the copier dies", "the copier died")
            if self.random.random() < 0.5:
                self.other_disk.cut_power()
            self.copier = None
        self.ask_once()
        self.after(self.pause(0.05), self.ask_for_copy)

    def ask_once(self) -> None:
        if not self.copier:
            self.copier = copy.Copier(self.other_disk, self.sizes, self.random.randbytes(16))
        self.questions.append(self.copier.request())
        self.carry(wire.frame(wire.COPY, len(self.questions) - 1, self.questions[-1]), self.arrive, -1)

    def write_copy(self, _: int, data: bytes) -> None:
        for _, number, body in self.frames(data):
            try:
                if self.copier:
                    before = self.copier.request()
                    self.copier.take(self.questions[number], body)
                    if self.copier.request() != before:
                        self.ask_once()
            except log.Damaged as error:
                if not self.counts["blocks rotted"]:
                    raise Wrong(f"the copier finds damage where there is none: {error}") from None
                self.say(f"the copier finds damage: {error}", "damage found by the copier")
                self.copier = None
                if self.engine and not self.alone:
                    self.down(power=False)  # somebody starts it again, and it looks at its log

    def mend(self) -> None:
        """A block of the log went bad. The copy has it, unless that was in the last moment."""
        self.disk.steps, self.disk.failing = None, 0.0
        mended = copy.repair(self.disk, self.other_disk, self.sizes)
        if mended:
            self.say(f"records {mended} come back from the copy", "damaged logs mended from the copy")
        if self.alone:
            self.disk.repair()

    def go_on_with_copy(self) -> None:
        """The copy is the engine's log now, and a new machine gets a copy of it."""
        self.say("the copy takes over", "the copy took over")
        if self.random.random() < 0.5:
            self.other_disk.cut_power()
        self.disk = self.other_disk
        self.new_copy()

    def new_copy(self) -> None:
        self.other_disk = Disk(self.random, self.sizes)
        self.copier = None
        self.new_partner = True
        self.two = False

    def nothing_missing(self) -> bool:
        """Two machines survive one fault at a time. So the next one waits until both have everything again."""
        return self.two and not (self.disk.damaged or self.other_disk.damaged)

    def stranger(self) -> None:
        """Another copy, that nobody waits for, has everything. That must not count."""
        if self.engine and self.engine.partner:
            end = self.engine.safe
            place = end.number, end.previous, end.segment, end.offset
            copy_of_it = copy.ASK.pack(bytes(16), self.engine.life, *place)
            self.confirm(copy.hear(self.engine, self.disk, copy_of_it))

    # --- trouble

    def lose_machine(self) -> None:
        """One of the two burns down, with its disk."""
        if not self.nothing_missing():
            return
        if self.engine:
            self.down(power=False)
        if self.random.random() < 0.5:
            self.say("the engine's machine is gone", "machines lost for good")
            self.go_on_with_copy()
        else:
            self.say("the copy's machine is gone", "machines lost for good")
            self.new_copy()

    def down(self, power: bool) -> None:
        engine, self.engine = self.engine, None
        self.life += 1
        if engine and engine.writing:
            self.disk.spoil(engine.writing)
        if power:
            self.disk.cut_power()
        self.after(self.pause(0.2), self.start)

    def kill(self) -> None:
        if self.engine:
            self.say("the engine is killed", "kills")
            self.down(power=False)

    def cut_power(self) -> None:
        if self.engine:
            self.say("the power goes", "power cuts")
            self.down(power=True)

    def cut_power_again(self) -> None:
        """Right after a start, and now and then the newest block does not survive it."""
        if self.random.random() < 0.5:
            self.rot(newest=True)
        self.cut_power()

    def rot(self, newest: bool = False) -> None:
        if not self.alone:
            self.rot_one_of_two(newest)
            return
        self.disk.repair()
        last = self.last_record()
        where = self.disk.rot(newest)
        if where and self.disk.rotten[1] is last[0] and self.disk.rotten[2] in last[1]:
            # The last confirmed record, with nothing behind it yet: nobody could tell it from one that was
            # half written. docs/architecture says so.
            self.disk.repair()
        elif where:
            self.say(f"{where} rots", "blocks rotted")

    def rot_one_of_two(self, newest: bool) -> None:
        """Any block of either, above all the newest, and often its program starts again and has to notice."""
        if not self.nothing_missing():
            return
        ours = newest or self.random.random() < 0.5
        disk = self.disk if ours else self.other_disk
        if where := disk.rot(newest or self.random.random() < 0.5):
            self.say(f"{where} rots {'at the engine' if ours else 'at the copy'}", "blocks rotted")
            if self.random.random() < 0.7:
                self.after(self.pause(0.02), self.kill if ours else self.kill_copier)

    def kill_copier(self) -> None:
        """It has to notice what its disk lost, and now and then the engine's newest record goes just after that."""
        self.copier = None
        self.ask_once()
        if self.happens(0.5):
            self.after(self.pause(0.02), self.rot, True)

    def last_record(self) -> tuple[object, range]:
        """The last record on disk, unless it is an empty one: its file and its blocks."""
        disk = self.disk
        names = sorted(it for it in disk.names if it.startswith("log-"))
        last = None, range(0)
        for name in reversed(names):
            data = memoryview(disk._read(disk.names[name], only_safe=True))
            offset = number = 0
            while offset < len(data):
                found = log.parse(data, 0, offset, self.sizes)
                if found:
                    number, end = found[0].number, found[0].after.offset
                    last = disk.names[name], range(offset // self.sizes.block, end // self.sizes.block)
                    offset = end
                    if not found[0].requests:
                        last = None, range(0)
                else:
                    offset += self.sizes.block
            if number:  # a file may also hold nothing but half a record; then the last one is in the file before
                break
        return last

    def jump(self) -> None:
        self.clock_error = self.random.randint(-(10**9), 10**9)
        self.say(f"the clock jumps to {self.clock_error / 1e6:.0f} seconds off", "clock jumps")

    def all_well(self) -> None:
        self.say("from now on everything works")
        if self.alone:
            self.disk.repair()
        self.disk.failing = 0.0

    # --- the end

    def verdict(self) -> None:
        # What went bad and was not noticed yet has to come back from the other machine.
        if not self.alone:
            copy.repair(self.disk, self.other_disk, self.sizes)
            copy.repair(self.other_disk, self.disk, self.sizes)
        reader = log.Reader(self.disk, self.sizes, Position())
        plain = judge(self.asks, self.people.meant, reader)
        reader.finish()

        # Read back from the last snapshot, and from the very first record, the books are the same.
        whole = Books()
        snapshot.replay(whole, iter(log.Reader(self.disk, self.sizes, Position())))
        copied = Books()
        snapshot.replay(copied, iter(log.Reader(self.other_disk, self.sizes, Position())))
        again = Engine.start(self.disk, self.sizes, self.buffer).books
        all_of_them = {
            "in memory": self.engine.books,
            "read from the log": whole,
            "after a start": again,
            "in the copy": copied,
        }
        for name, books in all_of_them.items():
            if {id: it.balance for id, it in books.accounts.items()} != plain.balances:
                raise Wrong(f"the balances {name} are not what the log says")
            if books.known != whole.known:
                raise Wrong(f"the answers {name} are not those of the log")
            if books.moment != whole.moment:
                raise Wrong(f"the books {name} say record {books.moment}, but it is {whole.moment}")
        self.counts["journals"] += len(whole.known)
        self.counts["simulated seconds"] += int(self.now)
        self.say(f"{len(whole.known)} journals, all as they should be")
