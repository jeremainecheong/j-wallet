"""What of an event the lake may keep.

The shape of each event (ruby/gems/jwallet-shared/events) says which fields it has. Numbers, moments and fixed words
stay. Text and ids stay only when a list below names them, and everything else is left out and counted, so a new
field that names somebody can never slip in. `tests/test_events.py` fails until somebody has decided about it.
"""

import json
import os
from collections.abc import Container
from functools import cache
from pathlib import Path

# Ids of people and of their wallets. They stay while the person does.
PEOPLE = {
    "buyer_id",
    "customer",
    "counterparty_id",
    "owner_id",
    "wallet_id",
    "from_wallet_id",
    "to_wallet_id",
}
# Ids of everything else.
THINGS = {
    "account_id",
    "ask_id",
    "billing_merchant_id",
    "budget_id",
    "check_id",
    "dispute_id",
    "funding_plan_id",
    "hold_id",
    "id",
    "invoice",
    "journal_id",
    "merchant_id",
    "next_plan",
    "order",
    "order_id",
    "payment_attempt_id",
    "payment_id",
    "payment_link",
    "payout_id",
    "plan",
    "pot_id",
    "previous_plan",
    "quote",
    "refund_id",
    "release_id",
    "request_id",
    "restriction_id",
    "schedule_id",
    "store_order_id",
    "topup_id",
    "transfer_id",
}
# In place of the id of somebody who left, so that the event still has the shape it promises.
NOBODY = "00000000-0000-0000-0000-000000000000"

# Text that is neither an id, a moment nor one of a few fixed words, and names nobody.
PLAIN_TEXT = {
    "cancel_reason",
    "capabilities",
    "code",
    "description",
    "failure_code",
    "invoice_id",
    "last_error_code",
    "next_actions",
    "number",
    "payment_intent_id",
    "plan",
    "plan_name",
    "reason",
    "reasons",
    "return_code",
    "source",
    "stripe_account_id",
    "stripe_payment_intent_id",
    "stripe_payout_id",
    "stripe_reversal_id",
    "why",
}
# Who, where, or whatever a shop chose to write about its customer.
LEFT_OUT = {"bank_name", "customer_email", "customer_name", "invoice_url", "last4", "merchant_reference"}

SHAPES = Path(os.environ.get("EVENT_SHAPES", Path(__file__).parents[4] / "ruby/gems/jwallet-shared/events"))


def fields(shape: dict) -> dict[str, dict]:
    """{name: what the shape says of it}, of a shape and everything inside it."""
    found: dict[str, dict] = {}
    if "$ref" in shape:
        return fields(json.loads((SHAPES / shape["$ref"]).read_text()))
    for name, inner in shape.get("properties", {}).items():
        found[name] = inner
        found |= fields(inner)
    for inner in [*([shape["items"]] if "items" in shape else []), *shape.get("anyOf", []), *shape.get("oneOf", [])]:
        found |= fields(inner)
    return found


def decided(name: str, shape: dict) -> bool:
    """May it stay? Only when nothing but numbers, moments and fixed words can be in it, or a list says so."""
    if name in PEOPLE or name in THINGS or name in PLAIN_TEXT:
        return True
    if "items" in shape:
        return decided(name, shape["items"])
    kinds = shape.get("type", "object")
    if "string" not in (kinds if isinstance(kinds, list) else [kinds]):
        return True
    return any(word in shape for word in ("x-values", "enum", "const", "pattern")) or shape.get("format") in ("date", "date-time")


@cache
def known_fields() -> dict[tuple[str, int], frozenset[str]]:
    known = {}
    for file in SHAPES.glob("jwallet.*/*.json"):
        event_type, version = file.stem.rsplit(".v", 1)
        shape = json.loads(file.read_text())
        known[event_type, int(version)] = frozenset(name for name, says in fields(shape).items() if decided(name, says))
    if not known:
        raise RuntimeError(f"no event shapes in {SHAPES}")
    return known


def clean(payload: str, partition_key: str, known: Container[str], gone: Container[str]) -> tuple[str, str, list[str], int]:
    """(payload, partition key, ids of people in them, how many fields were left out because nobody knows them)."""
    people: set[str] = set()
    unknown = 0

    def person(value: object) -> object:
        if value is None:
            return None
        if value in gone:
            return NOBODY
        if value != NOBODY:
            people.add(str(value))
        return value

    def keep(value: object) -> object:
        nonlocal unknown
        if isinstance(value, list):
            return [keep(each) for each in value]
        if not isinstance(value, dict):
            return value
        kept = {}
        for name, inner in value.items():
            if name in LEFT_OUT:
                continue
            if name not in known:
                unknown += 1
                continue
            kept[name] = person(inner) if name in PEOPLE else keep(inner)
        return kept

    cleaned = keep(json.loads(payload))
    # Events about a wallet or a buyer travel under its id. An id of anything else is just that.
    if partition_key in gone:
        partition_key = NOBODY
    return json.dumps(cleaned, separators=(",", ":"), ensure_ascii=False), partition_key, sorted(people), unknown
