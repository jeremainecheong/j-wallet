import json

import pytest
from world import World

from fraud_watch.checks import NotACheck, milliseconds, parse


def row(**changes) -> str:
    world = World()
    world.send(0, "a", "b", 100_00)
    return json.dumps({**json.loads(world.messages()[0]), **changes})


def test_reads_what_the_changefeed_sends():
    check = parse(row(created_at="2026-12-31T17:57:54.123456Z", something_new=1))
    assert (check.buyer, check.recipient, check.amount) == ("a", "b", 100_00)
    assert check.at == milliseconds("2026-12-31T17:57:54.123Z")
    assert check.signals["new_recipient"] is True


def test_reads_times_as_the_database_shortens_them():
    assert parse(row(created_at="2026-12-31T18:11:32.5988Z")).at % 1000 == 599
    assert parse(row(created_at="2026-12-31T18:11:32Z")).at % 1000 == 0


def test_a_wrong_clock_is_not_believed():
    now = milliseconds("2026-12-31T18:00:00Z")
    assert parse(row(created_at="2026-12-31T18:04:00Z"), now)
    with pytest.raises(NotACheck, match="future"):
        parse(row(created_at="2026-12-31T18:06:00Z"), now)


def test_a_deleted_row_says_nothing():
    assert parse('{"id": "x", "operation": null}') is None


@pytest.mark.parametrize(
    "message",
    ["", "null", "[]", "not json", "{}x", '{"operation": "transfer"}', row(amount="many"), row(created_at="yesterday"),
     row(created_at="2026-12-31T17:57:54"), row(signals=[1])],
)  # fmt: skip
def test_what_cannot_be_read_is_one_kind_of_error(message):
    with pytest.raises(NotACheck):
        parse(message)


@pytest.mark.parametrize(
    ("operation", "action", "enforced", "stopped"),
    [
        ("transfer", "HOLD", True, True),
        ("transfer", "HOLD", False, False),
        ("wallet_payment", "HOLD", True, False),
        ("card_payment", "BLOCK", True, True),
        ("card_payment", "BLOCK", False, False),
        ("transfer", "ALLOW", True, False),
    ],
)
def test_what_core_stopped(operation, action, enforced, stopped):
    assert parse(row(operation=operation, action=action, enforced=enforced)).stopped is stopped
