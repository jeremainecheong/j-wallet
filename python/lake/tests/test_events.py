import json

from jwallet_lake import events
from jwallet_lake.tables import NEVER_SENT

SHOP, BUYER, WALLET = (f"0000000{n}-0000-4000-8000-000000000000" for n in (1, 2, 3))


def test_every_field_of_every_event_was_decided_about():
    undecided = set()
    for file in events.SHAPES.glob("jwallet.*/*.json"):
        shape = json.loads(file.read_text())
        if file.parent.name not in ("jwallet.payments.v1", "jwallet.ledger.v1"):
            continue  # not from the outbox, so not in the lake
        undecided |= {name for name, says in events.fields(shape).items() if not events.decided(name, says)}
    assert undecided == events.LEFT_OUT, "say in events.py whether it may be kept: PLAIN_TEXT, THINGS, PEOPLE or LEFT_OUT"


def test_the_database_already_leaves_out_what_names_somebody():
    assert {path.split(",")[-1] for path in NEVER_SENT} == events.LEFT_OUT


def test_ids_of_people_are_found_and_go_when_they_do():
    known = {"wallet_id", "merchant_id", "amount", "lines"}
    payload = json.dumps({"merchant_id": SHOP, "wallet_id": WALLET, "amount": 5, "lines": [{"wallet_id": BUYER, "note": "Bob"}]})
    kept, key, people, unknown = events.clean(payload, WALLET, known, set())
    assert json.loads(kept) == {"merchant_id": SHOP, "wallet_id": WALLET, "amount": 5, "lines": [{"wallet_id": BUYER}]}
    assert (key, people, unknown) == (WALLET, [BUYER, WALLET], 1)

    kept, key, people, _ = events.clean(kept, key, known, {WALLET})
    assert WALLET not in kept and SHOP in kept and BUYER in kept
    assert (key, people) == (events.NOBODY, [BUYER])
    assert events.clean(kept, key, known, {WALLET}) == (kept, key, people, 0)


def test_an_event_nobody_knows_keeps_nothing():
    assert events.clean('{"name": "Bob"}', "k", (), set())[0] == "{}"
