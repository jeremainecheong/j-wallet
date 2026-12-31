"""One fraud check of core's, as the changefeed on risk.assessments sends it.

A check is sent again when something becomes of it: a guest's card payment
arrives first without an outcome and a moment later as DECLINED. The same
version can also come twice, or an old one after a new one, because changefeeds
deliver at least once. So nothing here counts messages. Patterns keep checks by
id and give the same answer in whatever order the versions came.
"""

import json
import math
from datetime import datetime
from typing import NamedTuple

PAYMENTS = ("card_payment", "wallet_payment")


class Check(NamedTuple):
    id: str
    at: int  # event time: when core checked it, in milliseconds
    operation: str
    amount: int
    currency: str
    stopped: bool  # core did not let it happen
    outcome: str | None
    buyer: str | None
    merchant: str | None
    recipient: str | None
    address: str | None
    at_till: bool
    signals: dict

    @property
    def happened(self) -> bool:
        return not self.stopped and self.outcome != "DECLINED"


class NotACheck(ValueError):
    """A message that cannot be read. Skipped and counted, never retried."""


# A check from further ahead than this comes from a computer whose clock is
# wrong. Believed, it would make everything on time look late, and Kafka
# refuses findings with such a time, for ever.
AHEAD = 5 * 60_000


def parse(message: str, now: float = math.inf) -> Check | None:
    """now: our own clock, in milliseconds. None for a deleted row, which says nothing new."""
    try:
        row = json.loads(message)
        if row.get("operation") is None:
            return None
        signals = row.get("signals") or {}
        if isinstance(signals, str):
            signals = json.loads(signals)
        at = milliseconds(row["created_at"])
        if at > now + AHEAD:
            raise ValueError("from the future")
        return Check(
            id=str(row["id"]),
            at=at,
            operation=row["operation"],
            amount=int(row["amount"]),
            currency=row["currency"],
            stopped=stopped(row),
            outcome=row.get("outcome"),
            buyer=row.get("buyer_id"),
            merchant=row.get("merchant_id"),
            recipient=row.get("counterparty_id"),
            address=row.get("address_key"),
            at_till=row.get("sale_id") is not None,
            signals=dict(signals),
        )
    except (ValueError, KeyError, TypeError, AttributeError) as error:
        raise NotACheck(f"{type(error).__name__}: {error}") from error


def stopped(row: dict) -> bool:
    """Mirrors Risk::Past#stopped?. A held payment goes through; a held transfer does not."""
    if not row["enforced"]:
        return False
    return row["action"] == "BLOCK" or (row["action"] == "HOLD" and row["operation"] not in PAYMENTS)


def milliseconds(text: str) -> int:
    at = datetime.fromisoformat(text)
    if at.tzinfo is None:
        raise ValueError(f"no time zone: {text}")
    return round(at.timestamp() * 1000)
