"""Our side of the reconciliation: captures, refunds, transfers, payouts and disputes.

Each source is one read-only query over a table that the Ruby core owns. The
tables arrive in different pull requests, so a source whose table or columns
do not exist yet is skipped and reported in the run's stats instead of failing.

Agreed shapes (contracts with the owning threads):
- captures: payments.payments with method = 'CARD' (contracts/card-payments.md), plus
  wallet top-ups: captured TOPUP payment attempts, which charge a card but create no payment,
  plus paid plan invoices: billing.invoices
- refunds: payments.refunds joined to its card payment; stripe_refund_id is set on success
- transfers and payouts: funds.payouts, one row with both legs (tr_ and po_)
- disputes: cases.dispute_movements, one row when the money leaves and one when it returns
"""

import logging
from dataclasses import dataclass
from datetime import datetime

from psycopg import Connection

from .matching import FAILED, PENDING, SUCCEEDED, InternalItem

log = logging.getLogger(__name__)

DISPUTE_NEEDS = {
    "cases.disputes": {"id", "stripe_dispute_id"},
    "cases.dispute_movements": {"dispute_id", "kind", "amount", "currency", "journal_id", "created_at"},
}
DISPUTE_SQL = """
        SELECT d.id::STRING, d.stripe_dispute_id, m.amount, lower(m.currency), m.kind, m.created_at,
               m.journal_id::STRING, NULL::STRING
          FROM cases.dispute_movements m JOIN cases.disputes d ON d.id = m.dispute_id
         WHERE m.kind = '{kind}' AND m.created_at >= %(lo)s AND m.created_at < %(hi)s
        """


@dataclass(frozen=True)
class Source:
    name: str
    needs: dict[str, set[str]]  # "schema.table" -> columns that must exist
    sql: str  # parameters: window_lo, window_hi; columns as in to_item
    status_map: dict[str, str]


SOURCES = [
    Source(
        "capture",
        {
            "payments.payments": {
                "id",
                "method",
                "stripe_payment_intent_id",
                "amount",
                "currency",
                "status",
                "created_at",
                "journal_id",
            }
        },
        """
        SELECT id::STRING, stripe_payment_intent_id, amount, lower(currency), status, created_at,
               journal_id::STRING, NULL::STRING
          FROM payments.payments
         WHERE method = 'CARD' AND created_at >= %(lo)s AND created_at < %(hi)s
        """,
        {"SUCCEEDED": SUCCEEDED},
    ),
    # A wallet top-up is a Stripe charge with no payments.payments row: the
    # attempt itself carries the PaymentIntent. Only captured ones count; one
    # Stripe captured but core never recorded stays a missing_internal exception.
    # A bank top-up is at Stripe from the day it is made, whatever becomes of it.
    Source(
        "capture",
        {
            "payments.payment_attempts": {
                "id",
                "kind",
                "method",
                "stripe_payment_intent_id",
                "amount",
                "currency",
                "status",
                "created_at",
            }
        },
        """
        SELECT id::STRING, stripe_payment_intent_id, amount, lower(currency), status, created_at,
               NULL::STRING, NULL::STRING
          FROM payments.payment_attempts
         WHERE kind = 'TOPUP'
           AND (status = 'CAPTURED' OR method = 'BANK' AND status IN ('PROCESSING', 'DECLINED', 'CANCELED'))
           AND created_at >= %(lo)s AND created_at < %(hi)s
        """,
        {"CAPTURED": SUCCEEDED, "PROCESSING": PENDING, "DECLINED": FAILED, "CANCELED": FAILED},
    ),
    # A plan invoice paid by card: money J-Wallet earned, not a merchant's payment.
    # An invoice settled by credit charged nothing, so Stripe has nothing to match.
    Source(
        "capture",
        {
            "billing.invoices": {
                "id",
                "stripe_payment_intent_id",
                "amount_charged",
                "currency",
                "status",
                "paid_at",
                "journal_id",
            }
        },
        """
        SELECT id::STRING, stripe_payment_intent_id, amount_charged, lower(currency), status, paid_at,
               journal_id::STRING, NULL::STRING
          FROM billing.invoices
         WHERE status = 'PAID' AND amount_charged > 0 AND paid_at >= %(lo)s AND paid_at < %(hi)s
        """,
        {"PAID": SUCCEEDED},
    ),
    Source(
        "refund",
        {
            "payments.refunds": {
                "id",
                "payment_id",
                "stripe_refund_id",
                "amount",
                "currency",
                "status",
                "created_at",
                "journal_id",
            },
            "payments.payments": {"id", "method"},
        },
        """
        SELECT r.id::STRING, r.stripe_refund_id, r.amount, lower(r.currency), r.status, r.created_at,
               r.journal_id::STRING, NULL::STRING
          FROM payments.refunds r JOIN payments.payments p ON p.id = r.payment_id
         WHERE p.method = 'CARD' AND r.created_at >= %(lo)s AND r.created_at < %(hi)s
        """,
        {"SUCCEEDED": SUCCEEDED, "PENDING": PENDING, "FAILED": FAILED},
    ),
    Source(
        "transfer",
        {
            "funds.payouts": {
                "id",
                "stripe_account_id",
                "stripe_transfer_id",
                "transferred_at",
                "transfer_journal_id",
                "amount",
                "currency",
                "status",
            }
        },
        """
        SELECT id::STRING, stripe_transfer_id, amount, lower(currency), status, transferred_at,
               transfer_journal_id::STRING, stripe_account_id
          FROM funds.payouts
         WHERE stripe_transfer_id IS NOT NULL AND transferred_at >= %(lo)s AND transferred_at < %(hi)s
        """,
        # Once transferred, the transfer stands even if the payout later fails
        # (that is a separate reversal), so every status here means it succeeded.
        {"TRANSFERRED": SUCCEEDED, "PAID": SUCCEEDED, "FAILED": SUCCEEDED, "RELEASED": SUCCEEDED},
    ),
    Source(
        "payout",
        {
            "funds.payouts": {
                "id",
                "stripe_account_id",
                "stripe_payout_id",
                "created_at",
                "settle_journal_id",
                "amount",
                "currency",
                "status",
            }
        },
        """
        SELECT id::STRING, stripe_payout_id, amount, lower(currency), status, created_at,
               settle_journal_id::STRING, stripe_account_id
          FROM funds.payouts
         WHERE status IN ('TRANSFERRED', 'PAID', 'FAILED', 'RELEASED')
           AND created_at >= %(lo)s AND created_at < %(hi)s
        """,
        # TRANSFERRED: the payout was requested but not settled; PENDING has no Stripe payout yet.
        {"TRANSFERRED": PENDING, "PAID": SUCCEEDED, "FAILED": FAILED, "RELEASED": FAILED},
    ),
    # A payout the bank sent back: the transfer to the merchant's Stripe account is undone.
    Source(
        "transfer_reversal",
        {"funds.payouts": {"id", "stripe_reversal_id", "released_at", "release_journal_id", "amount", "currency"}},
        """
        SELECT id::STRING, stripe_reversal_id, amount, lower(currency), status, released_at,
               release_journal_id::STRING, stripe_account_id
          FROM funds.payouts
         WHERE stripe_reversal_id IS NOT NULL AND released_at >= %(lo)s AND released_at < %(hi)s
        """,
        {"RELEASED": SUCCEEDED},
    ),
    Source("dispute", DISPUTE_NEEDS, DISPUTE_SQL.format(kind="WITHDRAWAL"), {"WITHDRAWAL": SUCCEEDED}),
    Source("dispute_reversal", DISPUTE_NEEDS, DISPUTE_SQL.format(kind="REINSTATEMENT"), {"REINSTATEMENT": SUCCEEDED}),
]

COLUMNS_SQL = """
SELECT table_schema || '.' || table_name, column_name
  FROM information_schema.columns
 WHERE table_schema IN ('payments', 'funds', 'cases', 'billing')
"""


def available(conn: Connection) -> tuple[list[Source], list[str]]:
    """Sources whose tables and columns exist, and the names of those skipped."""
    have: dict[str, set[str]] = {}
    for table, column in conn.execute(COLUMNS_SQL).fetchall():
        have.setdefault(table, set()).add(column)
    ready, skipped = [], []
    for s in SOURCES:
        if all(cols <= have.get(table, set()) for table, cols in s.needs.items()):
            ready.append(s)
        else:
            skipped.append(s.name)
    return ready, skipped


def load(conn: Connection, sources: list[Source], lo: datetime, hi: datetime) -> list[InternalItem]:
    items: list[InternalItem] = []
    for s in sources:
        for iid, stripe_id, amount, currency, status, at, journal, account in conn.execute(
            s.sql, {"lo": lo, "hi": hi}
        ).fetchall():
            items.append(
                InternalItem(
                    source=s.name,
                    internal_id=iid,
                    stripe_id=stripe_id,
                    amount=int(amount),
                    currency=currency,
                    status=s.status_map.get(status, PENDING),
                    occurred_at=at,
                    journal_id=journal,
                    account=account,
                )
            )
    return items


def payout_accounts(items: list[InternalItem]) -> list[str]:
    return sorted({i.account for i in items if i.source == "payout" and i.account})
