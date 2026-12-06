"""Faults whose targets are still being built in sibling PRs. Each test says
what it will assert, so filling it in is the only work left when they land."""

import pytest


@pytest.mark.skip(reason="needs the Temporal payment workflow (Build Stripe payment workflow)")
def test_worker_killed_mid_workflow_completes_once():
    """Start N card payments; kill the orchestrator worker after the Stripe call
    but before the result is recorded (CHAOS_WORKER_KILL_CMD); restart it.
    Assert every workflow completes, Stripe saw one PaymentIntent per order
    (stripe_fake GET /_fake/effects), and verify.run_problems is empty."""


@pytest.mark.skip(reason="needs stripe_fake fault hooks (Build Stripe fake for tests)")
def test_stripe_commit_then_drop_is_resolved_by_retry():
    """POST /_fake/faults {action: commit_then_drop} on /v1/payment_intents,
    capture a card order, assert the workflow retries with the same Stripe
    idempotency key and the fake reports the effect applied once."""


@pytest.mark.skip(reason="needs the projector and webhook dispatcher consumers (sibling PRs)")
def test_consumer_falling_behind_catches_up_without_duplicates():
    """Pause the consumer (CHAOS_CONSUMER_PAUSE_CMD), drive load until its lag
    exceeds 1,000 events, resume it. Assert lag returns to zero, reporting
    totals equal ledger totals, and each merchant webhook was delivered once
    per event id."""
