"""What is watched, one query per question.

Every query:
- reads only the monitoring.* views (ids, states, amounts, times; no payloads
  or personal data);
- reads a few seconds in the past (AS OF SYSTEM TIME), so it never waits for a
  payment's locks and never makes a payment retry;
- reports zero rather than nothing when all is well, so that an alert can tell
  "no problem" from "no data".

Money is in minor units, always beside its currency label.
"""

from collections.abc import Callable
from dataclasses import dataclass

from psycopg import Connection

from .metrics import Sample

# In-flight payment states and what is normal is decided in the alert rules;
# the monitor only reports ages.
OPEN_ATTEMPTS = (
    "PENDING",
    "UNKNOWN",
    "REQUIRES_ACTION",
    "PROCESSING",
    "AUTHORIZED",
    "CAPTURE_REQUESTED",
    "CANCEL_REQUESTED",
)
FINISHED_ATTEMPTS = ("CAPTURED", "DECLINED", "FAILED", "CANCELED")
OPEN_PAYOUTS = ("PENDING", "TRANSFERRED", "FAILED")
BANK_CURRENCY = {"currency": "USD"}  # US bank accounts only
RUN_TYPES = ("ledger_integrity", "stripe_match", "ledger_log")

HELP = {
    "jwallet_fraud_reviews_waiting": "Payments, transfers, top-ups and payouts waiting for staff to decide.",
    "jwallet_fraud_reviews_waiting_minor": "Money in them.",
    "jwallet_fraud_reviews_oldest_seconds": "How long the oldest of them has waited.",
    "jwallet_fraud_checks_recent": "Fraud checks in the last hour, by what they answered.",
    "jwallet_subscriptions": "Subscriptions that have not ended, by status.",
    "jwallet_subscriptions_due": "Subscriptions waiting for a renewal or a reminder.",
    "jwallet_subscriptions_oldest_due_seconds": "How long the most overdue subscription has waited.",
    "jwallet_subscriptions_set_aside": "Subscriptions whose renewal failed unexpectedly and is tried again hourly.",
    "jwallet_ledger_imbalance_minor": "Sum of every ledger balance. Double entry means exactly zero",
    "jwallet_ledger_negative_accounts": "Accounts below zero that must never be",
    "jwallet_ledger_accounts": "Ledger accounts",
    "jwallet_ledger_balance_minor": "Platform-wide money by whose it is and what it is for",
    "jwallet_recon_last_success_timestamp_seconds": "When this kind of run last finished",
    "jwallet_recon_failed_runs": "Runs that failed in the last day",
    "jwallet_recon_queue_age_seconds": "Age of the oldest run nobody has finished",
    "jwallet_recon_open_exceptions": "Differences nobody has explained yet",
    "jwallet_recon_open_exceptions_minor": "Money in unexplained differences (absolute amounts)",
    "jwallet_recon_oldest_exception_seconds": "Age of the oldest unexplained difference",
    "jwallet_ledger_log_entries": "Journals sealed into the ledger log",
    "jwallet_ledger_log_behind_seconds": "How far the log is behind the ledger",
    "jwallet_card_attempts_open": "Card payments not finished, by state",
    "jwallet_card_attempts_open_minor": "Money in unfinished card payments",
    "jwallet_card_attempts_oldest_seconds": "Longest any card payment has sat in this state",
    "jwallet_card_attempts_recent": "Card payments that finished in the last 15 minutes, by result",
    "jwallet_bank_topups_on_their_way": "Bank top-ups the bank has not answered yet",
    "jwallet_bank_topups_on_their_way_minor": "Money in them",
    "jwallet_bank_topups_oldest_overdue_seconds": "How long past its date the latest bank top-up is",
    "jwallet_bank_topups_recent": "Bank top-ups that ended in the last 7 days, by result",
    "jwallet_bank_advances_minor": "What wallets were given ahead of their banks: lost if none of them pays",
    "jwallet_bank_advances_difference_minor": "Those advances against the ledger account that holds them. Exactly zero",
    "jwallet_clearing_minor": "Money between two events, such as a payout on its way, by ledger account",
    "jwallet_clearing_unexplained_minor": "The part of it that no open payout, refund, hold or dispute explains. Zero",
    "jwallet_wallet_debts": "Wallets that owe money for a top-up that came back",
    "jwallet_wallet_debts_minor": "What they owe",
    "jwallet_refunds_pending": "Card refunds Stripe has not confirmed",
    "jwallet_refunds_pending_minor": "Money in unconfirmed refunds",
    "jwallet_refunds_oldest_pending_seconds": "Age of the oldest unconfirmed refund",
    "jwallet_payouts_open": "Payouts that have not reached the merchant, by state",
    "jwallet_payouts_open_minor": "Money in unfinished payouts",
    "jwallet_payouts_oldest_seconds": "Longest any payout has sat in this state",
    "jwallet_disputes_due_soon": "Disputes with no evidence submitted and under 3 days left",
    "jwallet_disputes_due_soon_minor": "Money that will be lost if those deadlines pass",
    "jwallet_stripe_events_unapplied": "Stripe webhooks stored but not acted on",
    "jwallet_stripe_events_oldest_unapplied_seconds": "Age of the oldest one",
    "jwallet_merchant_webhooks_due": "Merchant webhooks waiting to be sent now",
    "jwallet_merchant_webhooks_waiting": "The same, but one shop counts for 500 at most",
    "jwallet_merchant_webhooks_oldest_due_seconds": "How overdue the most overdue one is",
    "jwallet_merchant_webhooks_retrying": "Merchant webhooks that failed at least once and will be retried",
    "jwallet_merchant_webhooks_gave_up": "Merchant webhooks given up on in the last day",
    "jwallet_emails_due": "Emails waiting to be sent now",
    "jwallet_emails_oldest_due_seconds": "How overdue the most overdue email is",
    "jwallet_emails_failed": "Emails given up on in the last day",
    "jwallet_events_held": "Events kept from Kafka because they do not fit their schema",
    "jwallet_data_cleanup_oldest_seconds": "Longest any rule for removing old personal data has gone without running",
    "jwallet_monitor_check_success": "1 when this check last ran without an error",
    "jwallet_monitor_check_last_success_timestamp_seconds": "When this check last worked",
    "jwallet_monitor_check_duration_seconds": "How long the check took",
    "jwallet_monitor_gil_enabled": "1 when the GIL is on (this should run without it)",
}

Collector = Callable[[Connection], list[Sample]]


@dataclass(frozen=True)
class Check:
    name: str
    every_seconds: int
    collect: Collector


def _by_state(
    conn: Connection, view: str, states: tuple[str, ...], prefix: str, oldest: str, since: str
) -> list[Sample]:
    """Count, money and age of unfinished work per state, zeros included.

    view, states and since are constants from this module, never input.
    """
    listed = ", ".join(f"'{state}'" for state in states)
    rows = conn.execute(
        f"""SELECT status, currency, count(*), sum(amount)::INT8,
                   extract(epoch FROM now() - min({since}))::FLOAT8
              FROM monitoring.{view} WHERE status IN ({listed}) GROUP BY status, currency"""
    ).fetchall()
    counts = dict.fromkeys(states, 0)
    ages = dict.fromkeys(states, 0.0)
    samples = []
    for status, currency, count, amount, age in rows:
        counts[status] += count
        ages[status] = max(ages[status], age, 0.0)
        samples.append(Sample(f"{prefix}_minor", amount, {"status": status, "currency": currency}))
    samples += [Sample(prefix, count, {"status": status}) for status, count in counts.items()]
    samples += [Sample(oldest, age, {"status": status}) for status, age in ages.items()]
    return samples


def ledger(conn: Connection) -> list[Sample]:
    rows = conn.execute(
        """SELECT owner_type, purpose, currency, count(*), sum(amount)::INT8,
                  count(*) FILTER (WHERE non_negative AND amount < 0)
             FROM monitoring.balances GROUP BY owner_type, purpose, currency"""
    ).fetchall()
    totals: dict[str, int] = {}
    samples = []
    for owner, purpose, currency, _, amount, _ in rows:
        totals[currency] = totals.get(currency, 0) + amount
        samples.append(
            Sample("jwallet_ledger_balance_minor", amount, {"owner": owner, "purpose": purpose, "currency": currency})
        )
    samples += [Sample("jwallet_ledger_imbalance_minor", total, {"currency": cur}) for cur, total in totals.items()]
    samples.append(Sample("jwallet_ledger_accounts", sum(row[3] for row in rows)))
    samples.append(Sample("jwallet_ledger_negative_accounts", sum(row[5] for row in rows)))
    return samples


def recon(conn: Connection) -> list[Sample]:
    samples = []
    for run_type in RUN_TYPES:
        last, failed, waiting = conn.execute(
            """SELECT extract(epoch FROM max(finished_at) FILTER (WHERE status = 'DONE'))::FLOAT8,
                      count(*) FILTER (WHERE status = 'FAILED' AND finished_at > now() - INTERVAL '1 day'),
                      extract(epoch FROM now() - min(created_at) FILTER (WHERE status IN ('QUEUED', 'CLAIMED')))::FLOAT8
                 FROM monitoring.recon_runs WHERE run_type = %s""",
            (run_type,),
        ).fetchone()
        labels = {"run_type": run_type}
        if last is not None:  # never having run is absence, not a date in 1970
            samples.append(Sample("jwallet_recon_last_success_timestamp_seconds", last, labels))
        samples.append(Sample("jwallet_recon_failed_runs", failed, labels))
        samples.append(Sample("jwallet_recon_queue_age_seconds", max(waiting or 0.0, 0.0), labels))
    rows = conn.execute(
        """SELECT kind, source, COALESCE(currency, ''), count(*), COALESCE(sum(abs(amount_minor)), 0)::INT8,
                  extract(epoch FROM now() - min(opened_at))::FLOAT8
             FROM monitoring.recon_exceptions WHERE resolved_at IS NULL GROUP BY 1, 2, 3"""
    ).fetchall()
    # The one kind that means our own books disagree with themselves.
    if not any(kind == "drift" for kind, *_ in rows):
        samples.append(
            Sample("jwallet_recon_open_exceptions", 0, {"kind": "drift", "source": "ledger", "currency": ""})
        )
    for kind, source, currency, count, amount, _ in rows:
        labels = {"kind": kind, "source": source, "currency": currency}
        samples.append(Sample("jwallet_recon_open_exceptions", count, labels))
        if currency:
            samples.append(Sample("jwallet_recon_open_exceptions_minor", amount, labels))
    samples.append(Sample("jwallet_recon_oldest_exception_seconds", max([0.0, *(row[5] for row in rows)])))
    return samples


def ledger_log(conn: Connection) -> list[Sample]:
    """Nothing where no log is kept (LEDGER_LOG_KEY is not set)."""
    rows = conn.execute(
        """SELECT size, extract(epoch FROM now() - cursor_at)::FLOAT8
             FROM monitoring.ledger_log ORDER BY log_id DESC LIMIT 1"""
    ).fetchall()
    return [
        sample
        for size, behind in rows
        for sample in (
            Sample("jwallet_ledger_log_entries", size or 0),
            Sample("jwallet_ledger_log_behind_seconds", max(behind, 0.0)),
        )
    ]


def card_payments(conn: Connection) -> list[Sample]:
    samples = _by_state(
        conn,
        "payment_attempts",
        OPEN_ATTEMPTS,
        "jwallet_card_attempts_open",
        "jwallet_card_attempts_oldest_seconds",
        "updated_at",
    )
    listed = ", ".join(f"'{state}'" for state in FINISHED_ATTEMPTS)
    recent = dict(
        conn.execute(
            f"""SELECT status, count(*) FROM monitoring.payment_attempts
                 WHERE status IN ({listed}) AND updated_at > now() - INTERVAL '15 minutes' GROUP BY status"""
        ).fetchall()
    )
    samples += [Sample("jwallet_card_attempts_recent", recent.get(s, 0), {"status": s}) for s in FINISHED_ATTEMPTS]
    return samples


def bank_topups(conn: Connection) -> list[Sample]:
    count, amount, ahead, late, cleared, returned = conn.execute(
        """SELECT count(*) FILTER (WHERE status = 'PENDING'),
                  COALESCE(sum(amount) FILTER (WHERE status = 'PENDING'), 0)::INT8,
                  COALESCE(sum(advanced) FILTER (WHERE status = 'PENDING'), 0)::INT8,
                  COALESCE(extract(epoch FROM now() - min(expected_on::TIMESTAMPTZ + INTERVAL '1 day')
                             FILTER (WHERE status = 'PENDING')), 0)::FLOAT8,
                  count(*) FILTER (WHERE status = 'SUCCEEDED' AND completed_at > now() - INTERVAL '7 days'),
                  count(*) FILTER (WHERE status = 'RETURNED' AND returned_at > now() - INTERVAL '7 days')
             FROM monitoring.bank_topups"""
    ).fetchone()
    (booked,) = conn.execute(
        """SELECT COALESCE(sum(amount), 0)::INT8 FROM monitoring.balances
            WHERE owner_type = 'platform' AND purpose = 'bank_in_transit'"""
    ).fetchone()
    debts, owed = conn.execute(
        "SELECT count(*), COALESCE(sum(amount), 0)::INT8 FROM monitoring.wallet_debts"
    ).fetchone()
    return [
        Sample("jwallet_bank_topups_on_their_way", count),
        Sample("jwallet_bank_topups_on_their_way_minor", amount, BANK_CURRENCY),
        Sample("jwallet_bank_topups_oldest_overdue_seconds", max(late, 0.0)),
        Sample("jwallet_bank_topups_recent", cleared, {"result": "cleared"}),
        Sample("jwallet_bank_topups_recent", returned, {"result": "returned"}),
        Sample("jwallet_bank_advances_minor", ahead, BANK_CURRENCY),
        Sample("jwallet_bank_advances_difference_minor", ahead + booked, BANK_CURRENCY),
        Sample("jwallet_wallet_debts", debts),
        Sample("jwallet_wallet_debts_minor", owed, BANK_CURRENCY),
    ]


def clearing(conn: Connection) -> list[Sample]:
    """Money that waits somewhere without a reason. The idea is Stripe's Ledger; see 0470_clearing.sql."""
    samples = []
    for purpose, currency, amount, unexplained in conn.execute(
        "SELECT purpose, currency, amount, unexplained FROM monitoring.clearing"
    ):
        labels = {"account": purpose, "currency": currency}
        samples += [
            Sample("jwallet_clearing_minor", amount, labels),
            Sample("jwallet_clearing_unexplained_minor", unexplained, labels),
        ]
    return samples


def refunds(conn: Connection) -> list[Sample]:
    samples = _by_state(
        conn,
        "refunds",
        ("PENDING",),
        "jwallet_refunds_pending",
        "jwallet_refunds_oldest_pending_seconds",
        "created_at",
    )
    return [Sample(s.name, s.value, {k: v for k, v in s.labels.items() if k != "status"}) for s in samples]


def payouts(conn: Connection) -> list[Sample]:
    return _by_state(
        conn, "payouts", OPEN_PAYOUTS, "jwallet_payouts_open", "jwallet_payouts_oldest_seconds", "updated_at"
    )


def disputes(conn: Connection) -> list[Sample]:
    rows = conn.execute(
        """SELECT currency, count(*), sum(amount)::INT8 FROM monitoring.disputes
            WHERE status IN ('NEEDS_RESPONSE', 'WARNING_NEEDS_RESPONSE') AND evidence_submitted_at IS NULL
              AND closed_at IS NULL AND evidence_due_by BETWEEN now() AND now() + INTERVAL '3 days'
            GROUP BY currency"""
    ).fetchall()
    samples = [Sample("jwallet_disputes_due_soon", sum(count for _, count, _ in rows))]
    samples += [Sample("jwallet_disputes_due_soon_minor", amount, {"currency": cur}) for cur, _, amount in rows]
    return samples


def subscriptions(conn: Connection) -> list[Sample]:
    rows = conn.execute(
        "SELECT status, count(*) FROM monitoring.subscriptions WHERE status != 'CANCELED' GROUP BY status"
    ).fetchall()
    due, overdue = conn.execute(
        """SELECT count(*), COALESCE(extract(epoch FROM now() - min(due_at)), 0)::FLOAT8
             FROM monitoring.subscriptions WHERE due_at <= now()"""
    ).fetchone()
    (set_aside,) = conn.execute(
        "SELECT count(*) FROM monitoring.subscriptions WHERE set_aside_at IS NOT NULL AND status != 'CANCELED'"
    ).fetchone()
    return [
        *(Sample("jwallet_subscriptions", count, {"status": status}) for status, count in rows),
        Sample("jwallet_subscriptions_due", due),
        Sample("jwallet_subscriptions_oldest_due_seconds", max(overdue, 0.0)),
        Sample("jwallet_subscriptions_set_aside", set_aside),
    ]


def fraud(conn: Connection) -> list[Sample]:
    waiting, money, oldest = conn.execute(
        """SELECT count(*), COALESCE(sum(amount), 0)::INT8,
                  COALESCE(extract(epoch FROM now() - min(created_at)), 0)::FLOAT8
             FROM monitoring.risk_reviews WHERE status = 'OPEN'"""
    ).fetchone()
    checks = dict(
        conn.execute(
            """SELECT action, count(*) FROM monitoring.risk_assessments
                WHERE enforced AND created_at > now() - INTERVAL '1 hour' GROUP BY action"""
        ).fetchall()
    )
    return [
        Sample("jwallet_fraud_reviews_waiting", waiting),
        Sample("jwallet_fraud_reviews_waiting_minor", money),
        Sample("jwallet_fraud_reviews_oldest_seconds", max(oldest, 0.0)),
        *(
            Sample("jwallet_fraud_checks_recent", checks.get(action, 0), {"action": action.lower()})
            for action in ("ALLOW", "HOLD", "BLOCK")
        ),
    ]


def stripe_events(conn: Connection) -> list[Sample]:
    count, age = conn.execute(
        """SELECT count(*), COALESCE(extract(epoch FROM now() - min(received_at)), 0)::FLOAT8
             FROM monitoring.stripe_events WHERE applied_at IS NULL"""
    ).fetchone()
    return [
        Sample("jwallet_stripe_events_unapplied", count),
        Sample("jwallet_stripe_events_oldest_unapplied_seconds", max(age, 0.0)),
    ]


def merchant_webhooks(conn: Connection) -> list[Sample]:
    # A delivery waiting for its next retry is the merchant's outage; one that
    # is due and not sent is ours. Only the second is a backlog.
    due, overdue, retrying = conn.execute(
        """SELECT count(*) FILTER (WHERE next_attempt_at <= now()),
                  COALESCE(extract(epoch FROM now() - min(next_attempt_at)
                                                        FILTER (WHERE next_attempt_at <= now())), 0)::FLOAT8,
                  count(*) FILTER (WHERE attempts > 0)
             FROM monitoring.webhook_deliveries WHERE status = 'PENDING'"""
    ).fetchone()
    (gave_up,) = conn.execute(
        """SELECT count(*) FROM monitoring.webhook_deliveries
            WHERE status = 'FAILED' AND last_attempt_at > now() - INTERVAL '1 day'"""
    ).fetchone()
    return [
        Sample("jwallet_merchant_webhooks_due", due),
        Sample("jwallet_merchant_webhooks_oldest_due_seconds", max(overdue, 0.0)),
        Sample("jwallet_merchant_webhooks_retrying", retrying),
        Sample("jwallet_merchant_webhooks_gave_up", gave_up),
    ]


def webhooks_waiting(conn: Connection) -> list[Sample]:
    # KEDA reads this one every 15 seconds and adds senders by it (deploy/k8s/components/autoscale).
    (waiting,) = conn.execute("SELECT waiting FROM monitoring.webhooks_waiting").fetchone()
    return [Sample("jwallet_merchant_webhooks_waiting", waiting)]


def emails(conn: Connection) -> list[Sample]:
    due, overdue, failed = conn.execute(
        """SELECT count(*) FILTER (WHERE status = 'PENDING' AND next_attempt_at <= now()),
                  COALESCE(extract(epoch FROM now() - min(next_attempt_at)
                             FILTER (WHERE status = 'PENDING' AND next_attempt_at <= now())), 0)::FLOAT8,
                  count(*) FILTER (WHERE status = 'FAILED' AND created_at > now() - INTERVAL '1 day')
             FROM monitoring.emails WHERE status IN ('PENDING', 'FAILED')"""
    ).fetchone()
    return [
        Sample("jwallet_emails_due", due),
        Sample("jwallet_emails_oldest_due_seconds", max(overdue, 0.0)),
        Sample("jwallet_emails_failed", failed),
    ]


def held_events(conn: Connection) -> list[Sample]:
    # Written, but kept from Kafka because they do not fit their schema (ADR 0026).
    (count,) = conn.execute("SELECT count(*) FROM monitoring.held_events").fetchone()
    return [Sample("jwallet_events_held", count)]


def data_cleanup(conn: Connection) -> list[Sample]:
    (age,) = conn.execute(
        "SELECT COALESCE(extract(epoch FROM now() - min(ran_at)), 0)::FLOAT8 FROM monitoring.data_cleanups"
    ).fetchone()
    return [Sample("jwallet_data_cleanup_oldest_seconds", max(age, 0.0))]


CHECKS = (
    # Reads every balance row, so it runs least often.
    Check("ledger", 60, ledger),
    Check("recon", 30, recon),
    Check("ledger_log", 15, ledger_log),
    Check("card_payments", 15, card_payments),
    Check("bank_topups", 30, bank_topups),
    Check("clearing", 300, clearing),
    Check("refunds", 30, refunds),
    Check("payouts", 30, payouts),
    Check("disputes", 60, disputes),
    Check("subscriptions", 30, subscriptions),
    Check("fraud", 60, fraud),
    Check("stripe_events", 15, stripe_events),
    Check("merchant_webhooks", 15, merchant_webhooks),
    Check("webhooks_waiting", 5, webhooks_waiting),
    Check("emails", 30, emails),
    Check("held_events", 30, held_events),
    Check("data_cleanup", 300, data_cleanup),
)
