"""The ledger engine: its rules, its log on real files, the simulator, and the whole program."""

import subprocess
import sys

import pytest
from jwallet_engine import copy, log, snapshot, wire
from jwallet_engine.books import Books
from jwallet_engine.disk import Folder, InUse, buffer
from jwallet_engine.engine import IDLE, Engine, Waiting
from jwallet_engine.log import Damaged, Position, Reader, Sizes
from jwallet_engine.simulator import run
from jwallet_engine.simulator.mistakes import MISTAKES

SIZES = Sizes(segment=1 << 20, record=1 << 18)
BANK, ANN, BEN, DOLLARS = (bytes([it]) * 16 for it in range(1, 5))
PAID, NO_FUNDS = wire.APPLIED, wire.INSUFFICIENT_FUNDS


def move(id: int, *lines, currency: bytes = b"USD", more: bool = False) -> bytes:
    return wire.journal(id.to_bytes(16), currency, list(lines), more=more)


def post(books: Books, *journals: bytes) -> list[int]:
    return books.apply(wire.POST, wire.decode(wire.POST, b"".join(journals)))


@pytest.fixture
def books() -> Books:
    books = Books()
    accounts = wire.account(BANK, b"USD", False) + wire.account(ANN, b"USD", True) + wire.account(BEN, b"USD", True)
    accounts += wire.account(DOLLARS, b"SGD", True)
    assert books.apply(wire.OPEN, wire.decode(wire.OPEN, accounts)) == [PAID] * 4
    assert post(books, move(1, (BANK, -100), (ANN, 100))) == [PAID]
    return books


def test_moves_money(books):
    assert post(books, move(2, (ANN, -30), (BEN, 28), (BANK, 2))) == [PAID]
    assert books.balances([BANK, ANN, BEN, bytes(16)]) == [-98, 70, 28, None]


@pytest.mark.parametrize(
    ("lines", "answer"),
    [
        ([(ANN, -101), (BEN, 101)], NO_FUNDS),
        ([(BEN, 101), (ANN, -101)], NO_FUNDS | 1 << 8),
        ([(ANN, -1), (BEN, 2)], wire.UNBALANCED),
        ([(ANN, -1)], wire.TOO_FEW_LINES),
        ([(ANN, 1), (ANN, 0), (BEN, -1)], wire.ZERO_AMOUNT | 1 << 8),
        ([(ANN, -1), (bytes(16), 1)], wire.UNKNOWN_ACCOUNT | 1 << 8),
        ([(ANN, -1), (DOLLARS, 1)], wire.WRONG_CURRENCY | 1 << 8),
        ([(BANK, 1 - 2**63), (ANN, 2**63 - 1)], wire.TOO_LARGE),
    ],
)
def test_a_no_moves_nothing_and_is_final(books, lines, answer):
    before = books.balances([BANK, ANN, BEN, DOLLARS])
    assert post(books, move(2, *lines)) == [answer]
    assert books.balances([BANK, ANN, BEN, DOLLARS]) == before
    # Even if it would be possible by now.
    post(books, move(3, (BANK, -1000), (ANN, 1000)))
    assert post(books, move(2, *lines)) == [answer]


def test_the_same_journal_twice_moves_money_once(books):
    pay = move(2, (ANN, -30), (BEN, 30))
    assert post(books, pay, pay) == [PAID, PAID]
    assert books.balances([ANN]) == [70]
    assert post(books, move(2, (ANN, -31), (BEN, 31))) == [wire.ID_REUSED]


def test_a_group_is_all_or_nothing_and_counts_as_one_step(books):
    # Ben spends what he only gets later in the same group.
    assert post(books, move(2, (BEN, -40), (BANK, 40), more=True), move(3, (ANN, -50), (BEN, 50))) == [PAID, PAID]
    assert books.balances([ANN, BEN]) == [50, 10]
    # The first of those who took from Ann is named, and none of them moves anything.
    late = move(4, (ANN, -5), (BEN, 5), more=True), move(5, (ANN, -500), (BEN, 500))
    assert post(books, *late) == [NO_FUNDS, wire.GROUP_REFUSED]
    assert post(books, *late) == [NO_FUNDS, wire.GROUP_REFUSED]
    assert books.balances([ANN, BEN]) == [50, 10]


@pytest.mark.parametrize(
    "body",
    [
        b"x",
        move(2, (ANN, -1), (BEN, 1))[:-1],
        move(2, (ANN, -1), (BEN, 1), more=True),
        move(2, (ANN, -1), (BEN, 1), more=True) + move(2, (ANN, -1), (BEN, 1)),
    ],
)
def test_nonsense_never_reaches_the_books(body):
    with pytest.raises(wire.Malformed):
        wire.decode(wire.POST, body)


def test_frames_arrive_in_pieces_and_damage_is_noticed():
    data = wire.frame(wire.POST, 7, b"abc") + wire.frame(wire.READ, 8, b"")
    frames = wire.Frames(100)
    assert [it for at in range(len(data)) for it in frames.feed(data[at : at + 1])] == [(2, 7, b"abc"), (3, 8, b"")]
    for at in range(len(data)):
        damaged = bytearray(data)
        damaged[at] ^= 4
        try:
            assert list(wire.Frames(100).feed(damaged)) != [(2, 7, b"abc"), (3, 8, b"")]
        except wire.Malformed:
            pass


# --- on real files


class Running:
    """An engine on a real folder, driven by hand."""

    def __init__(self, folder: Folder):
        self.folder = folder
        self.engine = Engine.start(folder, SIZES, buffer(SIZES.record))
        self.clock = 0.0

    def ask(self, kind: int, body: bytes) -> list[int]:
        self.engine.submit(Waiting("me", kind, 1, body, wire.decode(kind, body)))
        ((_, answer),) = self.write()
        ((_, _, body),) = wire.Frames(1 << 20).feed(answer)
        return wire.read_answers(body)[1]

    def write(self) -> list:
        self.clock += IDLE
        if self.engine.needs_segment() is not None:
            log.make_segment(self.folder, self.engine.needs_segment(), SIZES)
            self.engine.segment_ready()
        self.folder.append(self.engine.next_write(self.clock, 0))
        return [reply for it in self.engine.written(self.clock) for reply in self.engine.apply(it)]


@pytest.fixture
def folder(tmp_path) -> Folder:
    return Folder(tmp_path / "engine")


@pytest.fixture
def running(folder) -> Running:
    running = Running(folder)
    accounts = wire.account(BANK, b"USD", False) + wire.account(ANN, b"USD", True)
    assert running.ask(wire.OPEN, accounts) == [PAID, PAID]
    for number in range(1, 31):  # long enough for several files
        body = b"".join(move(number * 1000 + it, (BANK, -1), (ANN, 1)) for it in range(1000))
        assert running.ask(wire.POST, body) == [PAID] * 1000
    return running


def test_a_new_start_reads_the_same_books(folder, running):
    assert running.engine.position.segment >= 2
    again = Running(folder)
    assert again.engine.read([BANK, ANN]) == running.engine.read([BANK, ANN])
    assert again.engine.books.known == running.engine.books.known


def test_a_snapshot_gives_the_same_books_as_the_whole_log(folder, running):
    name = snapshot.advance(folder, SIZES, running.engine.reached)
    books, position = snapshot.load(folder)
    assert position.segment == running.engine.reached - 1 and 0 < len(books.known) < 30_000
    again = Running(folder)
    assert again.engine.books.known == running.engine.books.known
    path = folder.path / name
    data = bytearray(path.read_bytes())
    data[len(data) // 2] ^= 1
    path.write_bytes(data)
    assert snapshot.load(folder)[1] == Position()  # a damaged one is not used
    assert Running(folder).engine.books.known == running.engine.books.known


def damage(folder: Folder, record: log.Record) -> None:
    path = folder.path / log.SEGMENT.format(record.segment)
    data = bytearray(path.read_bytes())
    data[record.offset + 5000] ^= 1
    path.write_bytes(data)


def test_a_half_written_last_record_is_dropped_and_a_damaged_older_one_is_not(folder, running):
    records = list(Reader(folder, SIZES, Position()))
    damage(folder, records[-1])
    assert Running(folder).engine.books.moment == len(records) - 1
    damage(folder, records[10])
    with pytest.raises(Damaged, match=f"record {records[10].number} cannot be read"):
        Running(folder)


def test_an_empty_record_puts_the_last_one_beyond_doubt(folder, running):
    records = list(Reader(folder, SIZES, Position()))
    running.write()
    damage(folder, records[-1])
    with pytest.raises(Damaged):
        Running(folder)


def catch_up(engine: Engine, folder: Folder, copier: copy.Copier) -> list:
    """Until there is nothing new. Returns what was confirmed on the way."""
    confirmed = []
    while True:
        request = copier.request()
        confirmed += copy.hear(engine, folder, request)
        if (answer := copy.answer(engine, folder, request)) is None:
            return confirmed
        copier.take(request, answer)


def test_the_copy_is_the_same_byte_for_byte_and_brings_back_what_was_lost(folder, running, tmp_path):
    running.write()
    other = Folder(tmp_path / "copy")
    copier = copy.Copier(other, SIZES, b"c" * 16)
    catch_up(running.engine, folder, copier)
    assert copier.position == running.engine.proven
    first = log.SEGMENT.format(0)
    assert other.read(first) == folder.read(first)
    victim = list(Reader(folder, SIZES, Position()))[10]
    damage(folder, victim)
    assert copy.repair(folder, other, SIZES) == [victim.number]
    assert Running(folder).engine.books.known == running.engine.books.known


def test_after_a_start_the_copy_waits_until_the_last_record_is_beyond_doubt(folder, running):
    running.write()
    records = list(Reader(folder, SIZES, Position()))
    again = Running(folder)
    assert again.engine.position.number == records[-1].number + 1
    assert again.engine.proven.number == records[-1].number
    again.write()
    assert again.engine.proven.number == records[-1].number + 1


@pytest.fixture
def paired(folder, tmp_path):
    """An engine that waits for its copy, and the copy. Ann has 5 dollars, and both have that on disk."""

    def start(life: bytes, **options) -> Engine:
        return Engine.start(folder, SIZES, buffer(SIZES.record), life, alone=False, **options)

    engine = start(b"1" * 8)
    copier = copy.Copier(Folder(tmp_path / "copy"), SIZES, b"c" * 16)
    assert not engine.ready
    catch_up(engine, folder, copier)
    assert engine.ready
    accounts = wire.account(BANK, b"USD", False) + wire.account(ANN, b"USD", True)
    write(engine, folder, wire.OPEN, accounts)
    write(engine, folder, wire.POST, move(1, (BANK, -500), (ANN, 500)))
    assert [it.number for it in catch_up(engine, folder, copier)] == [1, 2]
    return start, engine, copier


def write(engine: Engine, folder: Folder, kind: int, body: bytes) -> list:
    engine.submit(Waiting("me", kind, 1, body, wire.decode(kind, body)))
    folder.append(engine.next_write(0.0, 0))
    return engine.written(0.0)


def test_nothing_is_confirmed_before_the_copy_has_it(folder, paired):
    _, engine, copier = paired
    assert write(engine, folder, wire.POST, move(2, (BANK, -1), (ANN, 1))) == []
    assert write(engine, folder, wire.POST, move(3, (BANK, -1), (ANN, 1))) == []
    engine.submit(Waiting("me", wire.POST, 1, b"", []))
    assert engine.next_write(1.0, 0) is None  # not too far ahead of the copy
    assert [it.number for it in catch_up(engine, folder, copier)] == [3, 4]
    assert engine.next_write(1.0, 0)


def test_the_copy_notices_when_the_very_last_record_is_lost(folder, paired):
    start, _, copier = paired
    victim = list(Reader(folder, SIZES, Position()))[-1]
    folder.write(log.SEGMENT.format(victim.segment), victim.offset, bytes(100))
    old = copier.request()
    engine = start(b"2" * 8)  # alone it cannot tell
    assert engine.position.number == victim.number
    assert copy.hear(engine, folder, old) == [] and not engine.ready  # said to the engine before
    with pytest.raises(Damaged, match=f"the copy has record {victim.number}"):
        catch_up(engine, folder, copier)
    assert copy.repair(folder, copier.storage, SIZES) == [victim.number]
    engine = start(b"3" * 8)
    catch_up(engine, folder, copier)
    assert engine.ready and engine.books.balances([ANN])[0] == 500


def test_only_the_one_copy_counts(folder, paired, tmp_path):
    start, engine, _ = paired
    other = copy.Copier(Folder(tmp_path / "other"), SIZES, b"o" * 16)
    assert write(engine, folder, wire.POST, move(2, (BANK, -1), (ANN, 1))) == []
    assert catch_up(engine, folder, other) == []
    assert other.position == engine.proven != engine.safe
    engine = start(b"2" * 8, new_partner=True)
    catch_up(engine, folder, other)
    assert engine.ready and other.position == engine.safe
    (folder.path / "partner").unlink()
    with pytest.raises(Damaged, match="does not know its partner"):
        start(b"3" * 8)


def test_a_damaged_copy_fetches_what_it_lost(folder, paired):
    _, engine, copier = paired
    victim = next(iter(Reader(copier.storage, SIZES, Position())))
    copier.storage.write(log.SEGMENT.format(0), victim.offset, bytes(100))
    again = copy.Copier(copier.storage, SIZES, b"n" * 16)
    assert again.id == copier.id and "record 1 cannot be read" in again.damage and again.position.number == 1
    request = again.request()
    copy.hear(engine, folder, request)
    again.take(request, copy.answer(engine, folder, request))  # hears which start of the engine this is
    request = again.request()
    again.take(request, copy.answer(engine, folder, request)[: copy.ANSWER.size + SIZES.block])  # one record
    assert not again.damage and again.position == engine.safe
    assert copier.storage.read(log.SEGMENT.format(0)) == folder.read(log.SEGMENT.format(0))


def test_a_damaged_copy_does_not_say_that_its_log_ends_there(folder, paired):
    start, _, copier = paired
    first, last = Reader(folder, SIZES, Position())
    copier.storage.write(log.SEGMENT.format(0), first.offset, bytes(100))
    for record in first, last:
        folder.write(log.SEGMENT.format(0), record.offset, bytes(100))
    engine = start(b"2" * 8)  # has nothing left, and the copy cannot read its first record either
    with pytest.raises(Damaged):
        catch_up(engine, folder, copy.Copier(copier.storage, SIZES, b""))
    assert not engine.ready


def test_a_question_that_makes_no_sense_is_refused(folder, paired):
    with pytest.raises(wire.Malformed):
        copy.hear(paired[1], folder, b"what?")


def test_an_empty_record_is_not_a_moment_that_anybody_hears_of(folder, running):
    before = running.engine.read([ANN])
    running.write()
    assert running.engine.read([ANN]) == Running(folder).engine.read([ANN]) == before
    snapshot.advance(folder, SIZES, running.engine.reached)
    assert Running(folder).engine.read([ANN]) == before


def test_two_engines_cannot_share_a_folder(folder, tmp_path):
    folder.lock()
    with pytest.raises(InUse):
        Folder(tmp_path / "engine").lock()


# --- the simulator


def test_nothing_goes_wrong_in_many_worlds():
    failures, counts = run.many(range(1, 201))
    assert failures == []
    assert (
        counts["power cuts"]
        and counts["refused to work with a damaged log"]
        and counts["damaged logs mended from the copy"]
        and counts["lost records that only the copy knew of"]
        and counts["the copy took over"]
    )


def test_a_seed_is_always_the_same_story():
    stories = [[], []]
    for story in stories:
        assert run.one(7, story)[0] is None
    assert stories[0] == stories[1]


def test_a_seed_is_the_same_story_in_another_process():
    told = {
        subprocess.run(
            [sys.executable, "-m", "jwallet_engine", "simulate", "--seed", "7"],
            capture_output=True,
            text=True,
            check=True,
        ).stdout
        for _ in range(2)
    }
    assert len(told) == 1


# These two take thousands of worlds (`make engine-mistakes`). Each has a test of its own above.
RARE = "a start believes the last record at once", "a damaged copy says less than it has"


@pytest.mark.parametrize("mistake", [it for it in MISTAKES if it.name not in RARE], ids=lambda it: it.name)
def test_planted_mistakes_are_noticed(mistake):
    with mistake.made():
        assert any(run.one(seed)[0] for seed in range(1, 600))


# --- the whole program


def test_the_program_survives_being_killed(tmp_path):
    from jwallet_engine.drill import drill

    drill(tmp_path, seconds=4, clients=4, seed=1)
