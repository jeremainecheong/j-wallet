"""Kill the Temporal workers while card payments are in flight at Stripe.

Stripe (the fake) is slowed down so every create is mid-call when the
orchestrator and stripe-bridge workers die. Temporal times the lost activity
out and runs it again on the restarted worker with the same Idempotency-Key,
so Stripe replays its first answer instead of charging again.

Needs CHAOS_WORKERS_KILL_CMD and CHAOS_WORKERS_START_CMD.
"""

import os
import subprocess
import time
import uuid

import pytest
from conftest import CAPTURED, ONCE, card_effects, start_card_payments, wait_until_final, wait_workflows_closed

KILL = os.environ.get("CHAOS_WORKERS_KILL_CMD")
START = os.environ.get("CHAOS_WORKERS_START_CMD")


@pytest.mark.skipif(not (KILL and START), reason="set CHAOS_WORKERS_KILL_CMD and CHAOS_WORKERS_START_CMD")
def test_workers_killed_mid_payment_charge_each_card_once(core, db, fake, temporal, actor):
    merchant = core.create_merchant(actor, str(uuid.uuid4()), "chaos merchant", 290)
    count = 4
    fake.control(
        "POST",
        "faults",
        {
            "match": {"method": "POST", "path_prefix": "/v1/payment_intents"},
            "action": "delay",
            "delay_ms": 4_000,
            "count": count,
        },
    )
    attempts = start_card_payments(core, temporal, actor, merchant, count)
    time.sleep(2)  # every create is now waiting inside Stripe
    subprocess.run(KILL, shell=True, check=True)
    time.sleep(3)  # the creates finish at Stripe; nobody is left to hear the answers
    subprocess.run(START, shell=True, check=True)

    # Core usually hears "succeeded" first from the webhook, which stripe-bridge
    # stored while the workers were down. The workflows themselves only finish
    # once their lost create comes back after its 30 s start-to-close timeout
    # and is replayed with the same key; wait for that too.
    statuses = wait_until_final(core, attempts, timeout=240)
    assert set(statuses.values()) == {CAPTURED}, statuses
    workflows = wait_workflows_closed(temporal, attempts, timeout=240)
    assert set(workflows.values()) == {"WORKFLOW_EXECUTION_STATUS_COMPLETED"}, workflows
    assert sum(r["fired"] for r in fake.control("GET", "faults")["rules"]) == count, "Stripe was never slow"
    for attempt in attempts:
        assert card_effects(db, fake, attempt["attempt_id"]) == ONCE
