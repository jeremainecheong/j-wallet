import random

import pytest
from hypothesis import given, settings
from hypothesis import strategies as st
from world import MINUTE, SECOND, World, everything

from fraud_watch.checks import parse
from fraud_watch.patterns import HOUR, PATTERNS, Memory, run


def found(world: World) -> set[tuple[str, str, str]]:
    return {finding[:3] for finding in run(map(parse, world.messages()))}


@pytest.fixture
def world() -> World:
    return World()


# ---- Stolen cards, one try at each shop ----


def test_one_declined_card_at_each_of_many_shops(world):
    world.wave()
    assert found(world) == {("testing_wave", "guests", "USD")}


def test_a_wave_says_how_large_it_is(world):
    world.wave(shops=9)
    finding = run(map(parse, world.messages()))[-1]
    assert finding.evidence == {"shops": 9, "of_shops": 9, "tries": 9, "declined": 9, "amount": 108}
    assert finding.first_at <= finding.seen_at < finding.expires_at


def test_too_few_shops_are_not_a_wave(world):
    world.wave(shops=7)
    assert not found(world)


def test_an_attack_on_one_shop_does_not_close_the_others(world):
    shop = world.id()
    for n in range(200):
        world.card(n * SECOND, shop, declined=True)
    for _ in range(20):
        world.card(MINUTE, world.id(), declined=False)
    assert not found(world)


def test_the_same_shops_over_a_whole_day_are_not_a_wave(world):
    for n in range(60):
        world.card(n * 5 * MINUTE, world.id(), declined=True)
    assert not found(world)


def test_a_wave_must_stand_out_from_the_other_shops(world):
    world.wave(shops=20)
    for _ in range(100):
        world.card(MINUTE, world.id(), declined=False)
    world.rows.sort(key=lambda row: row["merchant_id"])  # so that it has not already passed for one before they came
    ordinary = [row for row in world.rows if row["outcome"] is None]
    world.rows = ordinary + [row for row in world.rows if row["outcome"]]
    assert not found(world)


def test_what_core_refused_or_was_rung_up_at_the_till_does_not_count(world):
    for n in range(12):
        world.card(n * SECOND, world.id(), declined=True, action="BLOCK")
        world.card(n * SECOND, world.id(), declined=True, sale_id="sale")
    assert not found(world)


# ---- Money that does not stay ----


def test_money_passed_along_three_times(world):
    people = world.chain()
    assert found(world) == {("passed_along", "buyer", who) for who in people[1:]}


def test_the_checks_behind_a_chain_are_named(world):
    world.chain()
    finding = run(map(parse, world.messages()))[0]
    assert finding.evidence == {
        "transfers": 3,
        "amount": 400_00,
        "currency": "USD",
        "minutes": 18,
        "checks": [row["id"] for row in world.rows],
    }


def test_two_transfers_are_not_a_chain(world):
    world.chain()
    world.rows.pop()
    assert not found(world)


@pytest.mark.parametrize(
    "change",
    [
        {"counterparty_id": "back"},  # to whoever it came from
        {"amount": 100_00},  # only some of it
        {"action": "HOLD"},  # core did not let it happen
        {"signals": {"new_recipient": False}},  # to somebody they know
        {"currency": "SGD"},
    ],
)
def test_what_does_not_make_a_chain(world, change):
    people = world.chain()
    if change.get("counterparty_id") == "back":
        change = {"counterparty_id": people[0]}
    world.rows[1] |= change
    assert not found(world)


def test_money_that_rests_for_two_hours_is_not_passed_along(world):
    a, b, c, d = (world.id() for _ in range(4))
    world.send(0, a, b, 300_00)
    world.send(2 * HOUR, b, c, 300_00)
    world.send(4 * HOUR, c, d, 300_00)
    assert not found(world)


# ---- Taken-over accounts, and card money in small pieces ----


def test_accounts_emptied_from_one_network(world):
    network = world.id()
    for n in range(4):
        world.stolen(n * MINUTE, world.id(), world.id(), address_key=network)
    assert found(world) == {("takeover_spree", "address", network)}


def test_accounts_emptied_to_one_person_from_everywhere(world):
    thief = world.id()
    for n in range(3):
        world.stolen(n * 5 * HOUR, world.id(), thief)
    assert found(world) == {("takeover_spree", "buyer", thief)}


def test_one_person_with_a_new_phone_is_not_a_spree(world):
    person, network = world.id(), world.id()
    for n in range(10):
        world.stolen(n * MINUTE, person, world.id(), 20_00, address_key=network)
    assert not found(world)


def test_a_full_cafe_on_one_network(world):
    cafe = world.id()
    for n in range(200):
        world.send(n * 20 * SECOND, world.id(), world.id(), 30_00, address_key=cafe)
        world.check(n * 20 * SECOND, "wallet_payment", 6_00, buyer_id=world.id(), address_key=cafe, signals={"new_device": True})
    assert not found(world)


def test_card_money_from_new_accounts_to_one_person(world):
    collector = world.id()
    for n in range(4):
        world.topped_up(n * HOUR, world.id(), collector)
    assert found(world) == {("card_money_moved", "buyer", collector)}


def test_card_money_of_one_new_account_in_small_pieces(world):
    thief = world.id()
    for n in range(4):
        world.topped_up(n * HOUR, thief, world.id())
    assert found(world) == {("card_money_moved", "buyer", thief)}


def test_friends_who_split_a_dinner(world):
    host = world.id()
    for n in range(5):
        world.topped_up(n * MINUTE, world.id(), host, 25_00)
    assert not found(world)


# ---- Together ----


def test_a_day_of_honest_people_finds_nothing():
    world = World(5)
    world.honest(hours=24, a_minute=20)
    assert len(world.rows) > 28_000
    assert not found(world)


@settings(max_examples=60, deadline=None)
@given(st.integers(0, 10_000))
def test_order_and_repeats_change_nothing(seed):
    """Changefeeds and restarts send things twice, late, and older versions after newer ones."""
    world = everything(seed % 7)
    dice = random.Random(seed)
    expected = found(world)
    assert len(expected) == 9
    world.rows += dice.sample(world.rows, len(world.rows) // 2)
    dice.shuffle(world.rows)
    assert found(world) == expected


def test_what_is_forgotten_leaves_nothing_behind():
    world = everything(1)
    memory = Memory()
    for message in world.messages():
        memory.add(parse(message))
    assert any(memory.kept.values())
    steps = {stage.name: stage.step for pattern in PATTERNS for stage in pattern}
    for (stage, _), kept in memory.kept.items():
        steps[stage].forget(kept, 2_000_000_000_000)
    assert not any(memory.kept.values())


def test_no_key_can_fill_the_memory():
    world = World()
    thief = world.id()
    for n in range(2000):
        world.stolen(n * SECOND, world.id(), thief)
    memory = Memory()
    for message in world.messages():
        memory.add(parse(message))
    assert max(len(kept) for kept in memory.kept.values()) == 200
