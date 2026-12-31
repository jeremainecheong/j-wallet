"""The parts of the region drill that need no regions: who is asked, and what is counted."""

import re
from pathlib import Path

import pytest
from jwallet_loadgen import nemesis, regions
from jwallet_loadgen.core import Outcome
from jwallet_loadgen.grpc_h2 import FAILED_PRECONDITION, OK, UNAVAILABLE, Reply
from jwallet_loadgen.regions import DOWN, FAR, NEAR, Answer, Front, RegionNemesis, summary
from jwallet_loadgen.scenarios import Op

PAY = Op("payment", "/pay", b"the same bytes", "key")


class Region:
    def __init__(self, *codes: int):
        self.codes, self.asked = list(codes), []

    def call(self, method: str, payload: bytes, timeout: float) -> Reply:
        self.asked.append(payload)
        return Reply(self.codes.pop(0) if self.codes else OK, "", b"")


@pytest.mark.parametrize(
    ("states", "current", "goes_to"),
    [
        ((NEAR, FAR, FAR), 1, 0),  # the leaders are back in the first region
        ((FAR, FAR, FAR), 1, 1),  # it is back, but they are not: stay
        ((FAR, NEAR, FAR), 0, 1),
        ((DOWN, FAR, FAR), 0, 1),  # gone, and nobody leads yet
        ((DOWN, DOWN, FAR), 1, 2),
        ((DOWN, DOWN, DOWN), 1, 1),
    ],
)
def test_people_go_where_the_ledger_is_led_from_and_otherwise_stay(states, current, goes_to):
    front = Front([Region(), Region(), Region()])
    front.state, front.current = list(states), current
    front.settle()
    assert front.current == goes_to


def test_a_region_that_does_not_answer_is_followed_by_another_with_the_same_request():
    home, next_one, last = Region(UNAVAILABLE), Region(UNAVAILABLE), Region(OK)
    reply, region, failed = Front([home, next_one, last]).ask(PAY, give_up_after=10)
    assert (reply.ok, region, failed) == (True, 2, 2)
    assert home.asked == next_one.asked == last.asked == [PAY.payload]


def test_a_refusal_is_an_answer_and_is_not_taken_elsewhere():
    regions_asked = [Region(FAILED_PRECONDITION), Region()]
    reply, region, _ = Front(regions_asked).ask(PAY, give_up_after=10)
    assert (reply.code, region, regions_asked[1].asked) == (FAILED_PRECONDITION, 0, [])


def test_silence_is_the_longest_time_in_which_nobody_was_told_that_a_payment_worked():
    def paid(due: float, at: float, failed: int = 0) -> Answer:
        return Answer(due, at, "payment", 0, failed, Outcome.COMMITTED)

    answers = [paid(1, 1.1), paid(9.9, 15, 2), paid(11, 15.2, 1), *(paid(t, t + 0.1) for t in range(16, 50))]
    found = summary("singapore", "Singapore lost", answers, [(10.0, 10.2), (30.0, 30.5)], until=50)
    assert found["waited_over_1s"] == 2
    assert found["trouble_s"] == 1.0
    assert found["longest_wait_s"] == 5.1
    assert found["sent_again"] == 2
    assert found["silence_s"] == 5.0
    assert found["latency_ms"]["without it"]["p50"] == 100.0


def test_every_kind_of_breaking_exists():
    for breaker in (nemesis.Nemesis, RegionNemesis):
        assert all(callable(getattr(breaker, kind)) for kind in breaker.KINDS)
    assert len(RegionNemesis.servers) == 2 * len(regions.REGIONS)


def test_every_table_with_settings_of_its_own_is_put_aside_first():
    """CockroachDB refuses to spread a database over regions while any table or index has some."""
    db = Path(__file__).parents[2] / "db"
    regions = (db / "regions.sql").read_text()
    for migration in sorted((db / "migrations").glob("*.sql")):
        for name in re.findall(
            r"^ALTER (?:TABLE|INDEX)\s+(\S+)\s+CONFIGURE ZONE USING", migration.read_text(), re.MULTILINE
        ):
            for change in ("DISCARD", "USING"):
                assert re.search(rf"jwallet\.{re.escape(name)}\s+CONFIGURE ZONE {change}", regions), (
                    f"{migration.name}: {name}"
                )
