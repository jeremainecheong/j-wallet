"""Stripe misbehaving during a card payment: the payment still happens once.

stripe_fake injects the fault on the PaymentIntent create. PaymentWorkflow's
Stripe activity retries with the same Idempotency-Key ("<attempt>:create"), so
whatever Stripe did the first time, it does exactly once.
"""

import uuid

import pytest
from conftest import CAPTURED, ONCE, card_effects, start_card_payments, wait_until_final

FAULTS = [
    # The PaymentIntent is created, then the connection closes with no answer.
    pytest.param({"action": "commit_then_drop"}, id="commit-then-drop"),
    # The connection closes before Stripe does anything.
    pytest.param({"action": "drop_before_commit"}, id="drop-before-commit"),
    # Stripe answers 500 before doing anything, then 409 lock_timeout.
    pytest.param({"action": "fail_before_commit", "status": 500}, id="500"),
    pytest.param({"action": "fail_before_commit", "status": 409, "count": 2}, id="409-lock-timeout"),
]


@pytest.mark.parametrize("fault", FAULTS)
def test_card_payment_survives_stripe_fault_with_one_charge(core, db, fake, temporal, actor, fault):
    merchant = core.create_merchant(actor, str(uuid.uuid4()), "chaos merchant", 290)
    fake.control("POST", "faults", {"match": {"method": "POST", "path_prefix": "/v1/payment_intents"}, **fault})

    [attempt] = start_card_payments(core, temporal, actor, merchant, 1)
    status = wait_until_final(core, [attempt])[attempt["attempt_id"]]

    assert status == CAPTURED
    assert card_effects(db, fake, attempt["attempt_id"]) == ONCE
    fired = [rule["fired"] for rule in fake.control("GET", "faults")["rules"]]
    assert sum(fired) >= 1, "the fault never fired, so this test proved nothing"
