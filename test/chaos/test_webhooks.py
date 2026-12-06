"""Stripe webhooks arriving duplicated, concurrently and out of order.

stripe-bridge stores each event once by Stripe's event id; workflows apply the
business effect later. These tests sign events the way Stripe does and replay
them at stripe-bridge directly, so they need no Stripe account and no fake.
The last test drives real card payments through PaymentWorkflow and
stripe_fake, then floods stripe-bridge with their events.
"""

import hashlib
import hmac
import json
import os
import random
import time
import urllib.request
import uuid
from concurrent.futures import ThreadPoolExecutor

import pytest
from conftest import CAPTURED, ONCE, card_effects, start_card_payments, wait_for, wait_until_final

BRIDGE = os.environ.get("STRIPE_BRIDGE_URL")
SECRET = os.environ.get("STRIPE_WEBHOOK_SECRET")

pytestmark = pytest.mark.skipif(not (BRIDGE and SECRET), reason="set STRIPE_BRIDGE_URL and STRIPE_WEBHOOK_SECRET")


def stripe_event(event_type: str, object_id: str, created: int) -> bytes:
    return json.dumps(
        {
            "id": f"evt_chaos_{uuid.uuid4().hex[:24]}",
            "object": "event",
            "type": event_type,
            "created": created,
            "data": {"object": {"id": object_id, "object": "payment_intent"}},
        }
    ).encode()


def post(payload: bytes, secret: str | None = None) -> tuple[int, dict]:
    ts = int(time.time())
    signature = hmac.new((secret or SECRET).encode(), f"{ts}.".encode() + payload, hashlib.sha256).hexdigest()
    request = urllib.request.Request(
        f"{BRIDGE}/stripe/webhooks",
        data=payload,
        headers={"content-type": "application/json", "stripe-signature": f"t={ts},v1={signature}"},
        method="POST",
    )
    try:
        with urllib.request.urlopen(request, timeout=10) as response:
            return response.status, json.loads(response.read())
    except urllib.error.HTTPError as e:
        return e.code, json.loads(e.read() or b"{}")


def stored(db, event_ids: list[str]) -> dict[str, int]:
    rows = db.execute(
        "SELECT stripe_event_id, count(*) FROM integration.stripe_events WHERE stripe_event_id = ANY(%s) GROUP BY 1",
        (event_ids,),
    ).fetchall()
    return dict(rows)


def test_duplicated_and_reordered_events_are_stored_once(db):
    intent = f"pi_chaos_{uuid.uuid4().hex[:16]}"
    now = int(time.time())
    # The life of one PaymentIntent, then delivered 4 times each, shuffled, from 12 threads.
    events = [
        stripe_event(t, intent, now + i)
        for i, t in enumerate(("payment_intent.created", "payment_intent.processing", "payment_intent.succeeded"))
    ]
    deliveries = [e for e in events for _ in range(4)]
    random.Random(3).shuffle(deliveries)

    with ThreadPoolExecutor(max_workers=12) as ex:
        answers = list(ex.map(post, deliveries))

    assert {status for status, _ in answers} == {200}
    ids = [json.loads(e)["id"] for e in events]
    assert stored(db, ids) == dict.fromkeys(ids, 1)
    # Exactly one delivery per event was the first; every other copy was told it was a duplicate.
    assert sum(1 for _, body in answers if body.get("duplicate") is False) == len(events)


def test_badly_signed_event_is_refused_and_not_stored(db):
    payload = stripe_event("payment_intent.succeeded", "pi_forged", int(time.time()))
    status, _ = post(payload, secret="whsec_wrong")
    assert status == 400
    assert stored(db, [json.loads(payload)["id"]]) == {}


def test_duplicated_and_reordered_events_apply_one_financial_effect(core, db, fake, temporal, actor):
    """Card payments whose Stripe events arrive late, shuffled and three extra times each."""
    merchant = core.create_merchant(actor, str(uuid.uuid4()), "chaos merchant", 290)
    fake.control("POST", "webhooks/hold")
    try:
        attempts = start_card_payments(core, temporal, actor, merchant, 5)
        # Workflows learn the outcome from the API answer while every webhook is held.
        assert set(wait_until_final(core, attempts).values()) == {CAPTURED}
    finally:
        fake.control("POST", "webhooks/release", {"order": "shuffle"})
    fake.control("POST", "webhooks/flush", {"timeout": 30})

    intents = [core.card_payment(a["attempt_id"])["payment_intent_id"] for a in attempts]
    event_ids = [
        row[0]
        for row in db.execute(
            "SELECT stripe_event_id FROM integration.stripe_events WHERE object_id = ANY(%s)", (intents,)
        ).fetchall()
    ]
    assert event_ids, "no Stripe events reached stripe-bridge"
    for event_id in event_ids:
        fake.control("POST", "webhooks/replay", {"event_id": event_id, "times": 3, "shuffle": True})
    fake.control("POST", "webhooks/flush", {"timeout": 30})

    def all_applied() -> bool:
        (pending,) = db.execute(
            "SELECT count(*) FROM integration.stripe_events WHERE stripe_event_id = ANY(%s) AND applied_at IS NULL",
            (event_ids,),
        ).fetchone()
        return pending == 0

    assert wait_for(all_applied, timeout=60), "stored events were never applied"
    assert stored(db, event_ids) == dict.fromkeys(event_ids, 1)
    for attempt in attempts:
        assert core.card_payment(attempt["attempt_id"])["status"] == CAPTURED
        assert card_effects(db, fake, attempt["attempt_id"]) == ONCE
