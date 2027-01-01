import json
import uuid
from datetime import UTC, date, datetime, timedelta

import psycopg
import pyarrow.fs as fs
import pyarrow.parquet as parquet
import pytest

from jwallet_lake import asks, engine, forget, history, load, replay
from jwallet_lake.store import Lost
from jwallet_lake.tables import TABLES
from jwallet_lake.tidy import tidy


def test_history_and_what_happens_after_it_are_there_once(world, lake):
    shop, buyer = world.shop(), world.buyer()
    for _ in range(5):
        world.pay(shop, buyer)
    waiting = world.order(shop[0], 700)
    lake.catch_up(world)
    assert lake.differences() == []
    assert lake.table("orders").where(f"id = '{waiting}'").first().status == "CREATED"

    world.pay(shop, buyer, 700, order=waiting)
    world.conn.execute("UPDATE onboarding.merchants SET name = 'Fern' WHERE id = %s", (shop[0],))
    done = lake.catch_up(world)
    assert (done.added["lines"], done.added["journals"]) == (3, 1)
    assert lake.table("orders").where(f"id = '{waiting}'").first().status == "COMPLETED"
    assert lake.table("shops").where(f"id = '{shop[0]}'").first().name == "Fern"
    assert lake.differences() == []


def test_nothing_that_was_typed_ever_reaches_the_storage(world, lake):
    world.pay(world.shop(), world.buyer())
    world.event("jwallet.payments.v1", uuid.uuid4(), "invoice.sent", merchant_id=uuid.uuid4(),
                invoice={"customer_name": "Bob Smith", "customer_email": "bob@example.com", "total": 5})  # fmt: skip
    lake.catch_up(world)
    assert anywhere(lake, "bob@example.com") == [] and anywhere(lake, "Bob Smith") == []
    assert lake.table("events").where("event_type = 'invoice.sent'").first().payload.count("total") == 1


@pytest.mark.parametrize("dies_at", ["lines", "orders", "publish"])
def test_a_load_that_dies_half_way_is_finished_by_the_next(world, lake, monkeypatch, dies_at):
    shop, buyer = world.shop(), world.buyer()
    lake.catch_up(world)
    before = lake.store.newest()
    seen = lake.table("lines").count()
    world.pay(shop, buyer)
    real = load._bring_in

    def dying(spark, table, *rest):
        if table.name == dies_at:
            raise KeyboardInterrupt
        return real(spark, table, *rest)

    with monkeypatch.context() as patch, pytest.raises((KeyboardInterrupt, AssertionError)):
        patch.setattr(load, "_bring_in", dying)
        if dies_at == "publish":
            patch.setattr(lake.store, "publish", lambda *_: (_ for _ in ()).throw(KeyboardInterrupt))
        lake.catch_up(world)
    assert lake.store.newest() == before
    assert lake.table("lines").count() == seen  # readers saw nothing of it
    world.pay(shop, buyer)
    lake.catch_up(world)
    assert lake.table("lines").count() == seen + 6
    assert lake.differences() == []


def test_a_feed_that_died_is_replaced_and_nothing_is_missing_or_twice(world, lake):
    shop, buyer = world.shop(), world.buyer()
    lake.catch_up(world)
    for job, *_ in world.conn.execute("SELECT job_id FROM [SHOW CHANGEFEED JOBS] WHERE status = 'running'").fetchall():
        world.conn.execute(f"CANCEL JOB {job}")
    world.pay(shop, buyer)
    lake.catch_up(world)
    assert lake.differences() == []


def test_history_is_read_in_slices_and_goes_on_where_it_stopped(world, lake, monkeypatch):
    shop, buyer = world.shop('Two\nlines, "quoted" and ünusual'), world.buyer()
    for _ in range(20):
        world.pay(shop, buyer)
    monkeypatch.setattr(history, "SMALL", 1)
    monkeypatch.setattr(history, "BATCH", 200)
    lake.store.start_over()
    real, reads = history.History._read, []

    def dying(self, part):
        reads.append((self.table.name, part))
        if len(reads) == 700:
            raise KeyboardInterrupt
        return real(self, part)

    monkeypatch.setattr(history.History, "_read", dying)
    with pytest.raises(KeyboardInterrupt):
        lake.load()
    world.pay(shop, buyer)
    lake.catch_up(world)
    assert len(reads) < 700 + 7 * 256  # the first two tables, and some of the third, were not read again
    assert lake.table("shops").where(f"id = '{shop[0]}'").first().name == 'Two\nlines, "quoted" and ünusual'
    assert lake.differences() == []


def test_history_is_saved_in_pieces_and_goes_on_after_the_last_one(world, lake, monkeypatch):
    shop, stays, leaver = world.shop(), world.buyer(), world.buyer()
    for buyer in (stays, leaver) * 5:
        world.pay(shop, buyer)
    waiting = world.order(shop[0], 700)
    monkeypatch.setattr(history, "BATCH", 1500)
    monkeypatch.setattr(load, "PIECE", 1)  # every file is a piece
    lake.store.start_over()
    real, saves = load._add_history, []

    def dying(spark, table, *rest):
        saves.append(table.name)
        if saves.count("orders") == 2:
            raise KeyboardInterrupt
        return real(spark, table, *rest)

    with monkeypatch.context() as patch, pytest.raises(KeyboardInterrupt):
        patch.setattr(load, "_add_history", dying)
        lake.catch_up(world)
    assert lake.store.newest() is None
    before = len(saves)
    world.pay(shop, stays, 700, order=waiting)
    world.leaves(leaver)
    patch = lambda spark, table, *rest: (saves.append(table.name), real(spark, table, *rest))[1]  # noqa: E731
    monkeypatch.setattr(load, "_add_history", patch)
    lake.catch_up(world)
    assert "lines" not in saves[before:] and "orders" in saves[before:]  # what was saved is not saved again
    assert lake.table("orders").where(f"id = '{waiting}'").first().status == "COMPLETED"
    assert forget.still_named(lake.spark, {str(each) for each in leaver[:2]}) == 0
    assert lake.differences() == []


def test_history_the_database_has_forgotten_begins_anew(world, lake, monkeypatch):
    lake.store.start_over()
    with monkeypatch.context() as patch, pytest.raises(history.TooLate):
        patch.setattr(psycopg.Cursor, "copy", forgotten)
        lake.load()
    lake.catch_up(world)
    assert lake.differences() == []


def test_rows_the_database_wrote_again_are_not_there_twice(world, lake):
    world.pay(world.shop(), world.buyer())
    lake.catch_up(world)
    # As a migration does that rebuilds a table: the same rows, with a new time of commit.
    world.conn.execute("UPDATE ledger.postings SET amount = amount WHERE true")
    world.conn.execute("UPDATE payments.payments SET amount = amount WHERE true")
    done = lake.catch_up(world)
    assert done.added["lines"] == 0
    assert lake.differences() == []


def test_books_that_do_not_balance_are_refused_until_they_do(world, lake):
    lake.catch_up(world)
    journal = world.journal("p2p_transfer", uuid.uuid4(), [(world.fees, 5)])
    try:
        with pytest.raises(load.Unbalanced, match="1 journals that do not cancel out"):
            lake.catch_up(world)
        assert lake.table("journals").where(f"id = '{journal}'").count() == 0
    finally:
        world.line(journal, world.fees, -5)
    for _ in range(20):  # what the database hands over first may still end between the two lines
        try:
            lake.catch_up(world)
            break
        except load.Unbalanced:
            pass
    assert lake.differences() == []


def test_somebody_who_left_is_in_no_file_any_more(world, lake):
    shop, leaver, stays = world.shop(), world.buyer(), world.buyer()
    world.pay(shop, leaver)
    world.pay(shop, stays)
    lake.catch_up(world)
    ids = [str(each) for each in leaver[:2]]
    assert all(anywhere(lake, each) for each in ids)

    world.leaves(leaver)
    lake.catch_up(world)
    assert forget.still_named(lake.spark, set(ids)) == 0
    world.event("jwallet.ledger.v1", leaver[1], "wallet.opened", wallet_id=leaver[1], owner_id=leaver[0], currency="USD")
    lake.catch_up(world)
    tidy(lake.spark, lake.store, keep_days=0)
    assert [anywhere(lake, each) for each in ids] == [[], []]
    assert anywhere(lake, str(stays[1]))
    assert lake.differences() == []  # and what was paid is still there, to the cent


def test_a_database_that_starts_over_gets_an_empty_lake(world, lake):
    world.pay(world.shop(), world.buyer())
    lake.catch_up(world)
    old = {info.path for info in files(lake)}
    lake.store.start_over()  # and a load that dies while it throws everything away
    lake.landing.clear_all()
    world.pay(world.shop(), world.buyer())
    lake.catch_up(world)
    assert lake.differences() == []
    assert old & {info.path for info in files(lake)} <= {"lake/landing/crdb_external_storage_location"}  # the database's mark


def test_only_one_load_at_a_time(world, lake):
    with lake.store.lease(), pytest.raises(Lost):
        lake.load()


@pytest.mark.parametrize("harm", [
    "DELETE FROM {} WHERE id = '{}'",
    "INSERT INTO {} SELECT * FROM {0} WHERE id = '{}'",
    "UPDATE {} SET amount = amount + 1 WHERE id = '{}'",
])  # fmt: skip
def test_the_comparison_notices_a_row_that_is_missing_twice_or_different(world, lake, harm):
    world.pay(world.shop(), world.buyer())
    lake.catch_up(world)
    good = engine.snapshot(lake.spark, TABLES[2])
    line = lake.table("lines").first().id
    lake.spark.sql(harm.replace("{0}", "lake.books.lines").format("lake.books.lines", line))
    cut = lake.store.newest()
    cut.snapshots["lines"] = engine.snapshot(lake.spark, TABLES[2])
    from jwallet_lake.audit import compare

    found = compare(lake.spark, lake.store, cut)[1]
    lake.spark.sql(f"CALL lake.system.rollback_to_snapshot('books.lines', {good})")
    assert [each["table"] for each in found] == ["lines"]


def test_past_events_come_back_as_they_were(world, lake):
    start = datetime.now(UTC)
    world.pay(world.shop(), world.buyer())
    lake.catch_up(world)
    engine.open_views(lake.spark, lake.store.newest())
    sent = list(replay.messages(replay.past(lake.spark, start, datetime.now(UTC), ["payment.succeeded"])))
    row = world.conn.execute(
        """SELECT event_id::STRING, partition_key, payload, created_at FROM integration.outbox
            WHERE event_type = 'payment.succeeded' ORDER BY created_at DESC LIMIT 1""").fetchone()  # fmt: skip
    assert len(sent) == 1
    key, value = (json.loads(part) for part in sent[0])
    assert key == [row[1]]
    assert (value["event_id"], value["payload"], value["schema_version"]) == (row[0], row[2], 1)
    assert datetime.fromisoformat(value["created_at"]) == row[3]
    with pytest.raises(SystemExit, match="live topic"):
        replay.send(None, "", "jwallet.payments.v1")


def test_the_books_of_a_past_day_and_who_came_back(world, lake):
    shop = world.shop()
    once, again = world.buyer(), world.buyer()
    year = 1971 + uuid.uuid4().int % 49  # one this database has not seen, when it is used again
    then = datetime(year, 3, 10, 12, tzinfo=UTC)
    world.pay(shop, once, 1000, then)
    world.pay(shop, again, 2000, then)
    world.pay(shop, again, 4000, then + timedelta(days=40))
    lake.catch_up(world)
    engine.open_views(lake.spark, lake.store.newest())
    before, after = (held(lake, date(year, month, 1)) for month in (3, 4))
    assert {who: after[who] - before.get(who, 0) for who in after} == {"wallet": -3000, "merchant": 2940, "platform": 60}
    march = next(row for row in asks.regulars(lake.spark).collect() if row.month == date(year, 3, 1))
    assert (march.new_customers, march.back_in_30_days, march.back_in_60_days) == (2, 0, 50)


def forgotten(*_):
    raise psycopg.errors.InternalError_("batch timestamp 1 must be after replica GC threshold 2")


def held(lake, day: date) -> dict[str, int]:
    return {row.owner_type: row.balance for row in asks.books_on(lake.spark, day).collect()}


def files(lake) -> list[fs.FileInfo]:
    found = lake.landing.fs.get_file_info(fs.FileSelector(lake.settings.bucket, recursive=True))
    return [info for info in found if info.type == fs.FileType.File]


def anywhere(lake, text: str) -> list[str]:
    """Every file in the storage with this text in it, compressed or not."""
    disk, found = lake.landing.fs, []
    for info in files(lake):
        with disk.open_input_file(info.path) as file:
            raw = file.read()
        if info.path.endswith((".parquet",)):
            raw += json.dumps(parquet.read_table(info.path, filesystem=disk).to_pylist(), default=str).encode()
        if text.encode() in raw:
            found.append(info.path)
    return found
