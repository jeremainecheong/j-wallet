"""Match J-Wallet's own records to Stripe's, by reference, amount, currency and period.

Pure functions over plain data, so they are easy to test and to benchmark. The
work is split into shards by a hash of the reference and each shard is matched
in its own thread. On the free-threaded build (3.14t) the shards really run in
parallel; on the default build the GIL serialises them, which is exactly the
comparison the benchmark (jwallet-recon-bench) is for.

Nothing here decides what to do about a difference. A difference becomes a
Finding with both sides' evidence, for a person to own.
"""

import zlib
from collections import Counter
from collections.abc import Iterable
from concurrent.futures import ThreadPoolExecutor
from dataclasses import dataclass, field
from datetime import datetime, timedelta
from typing import Any

# How each source shows up on Stripe's side relative to our positive amount.
# A capture adds to the platform balance; a refund and a transfer take from it;
# a payout object on the connected account carries a positive amount. Stripe takes
# a disputed amount when the dispute opens and gives it back when it is won.
SIGN = {
    "capture": 1,
    "refund": -1,
    "transfer": -1,
    "transfer_reversal": 1,
    "payout": 1,
    "dispute": -1,
    "dispute_reversal": 1,
}

SUCCEEDED, PENDING, FAILED = "succeeded", "pending", "failed"


@dataclass(frozen=True, slots=True)
class InternalItem:
    source: str  # a key of SIGN
    internal_id: str
    stripe_id: str | None  # pi_ for captures, re_, tr_, po_
    amount: int  # positive minor units
    currency: str  # lower case
    status: str  # succeeded | pending | failed
    occurred_at: datetime
    journal_id: str | None = None
    account: str | None = None

    @property
    def key(self) -> str:
        return f"{self.source}:{self.stripe_id}" if self.stripe_id else f"{self.source}:internal:{self.internal_id}"


@dataclass(frozen=True, slots=True)
class ExternalItem:
    source: str  # a key of SIGN, or other
    stripe_id: str  # the reference we match on (pi_, re_, tr_, po_); the txn id for "other"
    object_id: str  # txn_ or po_: where the evidence lives
    amount: int  # signed, as Stripe reports it
    currency: str
    status: str
    occurred_at: datetime
    type: str = ""
    account: str | None = None
    # When a bank payment was decided, days after it was made. Waiting for the other side starts then.
    settled_at: datetime | None = None

    @property
    def key(self) -> str:
        return f"{self.source}:{self.stripe_id}"


@dataclass(frozen=True, slots=True)
class Match:
    source: str
    internal_id: str
    stripe_id: str
    object_id: str
    journal_id: str | None


@dataclass(frozen=True, slots=True)
class Finding:
    kind: str  # missing_internal | missing_external | mismatch
    source: str
    reference: str
    internal_id: str | None
    stripe_id: str | None
    amount: int  # our side if we have it, else Stripe's (absolute)
    currency: str
    occurred_at: datetime
    detail: dict[str, Any] = field(hash=False, compare=False)


@dataclass
class Result:
    matches: list[Match] = field(default_factory=list)
    findings: list[Finding] = field(default_factory=list)
    counts: Counter = field(default_factory=Counter)

    def merge(self, other: Result) -> Result:
        self.matches.extend(other.matches)
        self.findings.extend(other.findings)
        self.counts.update(other.counts)
        return self


@dataclass(frozen=True)
class Policy:
    window_start: datetime
    window_end: datetime
    now: datetime
    # How long an item may wait for its counterpart before it is an exception.
    grace: timedelta = timedelta(hours=1)
    # Payouts take days to arrive; a pending payout is in flight until this long after creation.
    payout_grace: timedelta = timedelta(days=5)
    # Stripe balance transaction types that are expected with no internal record
    # (the sandbox platform balance is funded by test top-ups).
    ignored_types: frozenset[str] = frozenset({"topup"})

    def in_window(self, at: datetime) -> bool:
        return self.window_start <= at < self.window_end

    def overdue(self, source: str, at: datetime) -> bool:
        return self.now - at > (self.payout_grace if source == "payout" else self.grace)


def _evidence_internal(items: list[InternalItem]) -> list[dict]:
    return [
        {
            "internal_id": i.internal_id,
            "stripe_id": i.stripe_id,
            "amount": i.amount,
            "currency": i.currency,
            "status": i.status,
            "at": i.occurred_at.isoformat(),
            "journal_id": i.journal_id,
            "account": i.account,
        }
        for i in items
    ]


def _evidence_external(items: list[ExternalItem]) -> list[dict]:
    return [
        {
            "object_id": e.object_id,
            "type": e.type,
            "amount": e.amount,
            "currency": e.currency,
            "status": e.status,
            "at": e.occurred_at.isoformat(),
            "account": e.account,
        }
        for e in items
    ]


def _status_reason(ins: list[InternalItem], exs: list[ExternalItem], policy: Policy) -> str | None:
    ours = {i.status for i in ins}
    theirs = {e.status for e in exs}
    if FAILED in ours and SUCCEEDED in theirs:
        return "we recorded a failure that Stripe shows as succeeded"
    if SUCCEEDED in ours and FAILED in theirs:
        return "Stripe shows a failure that we recorded as succeeded"
    if PENDING in ours | theirs and ours != theirs:
        oldest = max(min(i.occurred_at for i in ins), *(e.settled_at or e.occurred_at for e in exs))
        if policy.overdue(ins[0].source, oldest):
            return "still pending on one side after the grace period"
        return "in_flight"
    return None


def _match_key(key: str, ins: list[InternalItem], exs: list[ExternalItem], policy: Policy, out: Result) -> None:
    if ins and exs:
        source = ins[0].source
        times = [i.occurred_at for i in ins] + [t for e in exs for t in (e.occurred_at, e.settled_at) if t]
        if not any(policy.in_window(t) for t in times):
            out.counts["out_of_window"] += 1
            return
        live = [i for i in ins if i.status != FAILED] or ins
        expected = SIGN[source] * sum(i.amount for i in live)
        actual = sum(e.amount for e in exs if e.status != FAILED)
        reasons: list[str] = []
        if {i.currency for i in ins} != {e.currency for e in exs}:
            reasons.append("currency differs")
        status = _status_reason(ins, exs, policy)
        if status == "in_flight":
            out.counts["in_flight"] += 1
            return
        if status:
            reasons.append(status)
        elif actual != expected and FAILED not in {i.status for i in ins}:
            reasons.append("amount differs")
        if len(ins) > 1:
            reasons.append("more than one internal record for one Stripe reference")
        if reasons:
            out.findings.append(
                Finding(
                    "mismatch",
                    source,
                    key,
                    ins[0].internal_id,
                    exs[0].stripe_id,
                    sum(i.amount for i in ins),
                    ins[0].currency,
                    ins[0].occurred_at,
                    {
                        "reasons": reasons,
                        "expected_amount": expected,
                        "actual_amount": actual,
                        "internal": _evidence_internal(ins),
                        "stripe": _evidence_external(exs),
                    },
                )
            )
            out.counts["mismatch"] += 1
        elif source == "capture" and PENDING in {i.status for i in ins}:
            out.counts["in_flight"] += 1  # a bank payment both sides are still waiting for
        else:
            e = exs[0]
            out.matches.extend(Match(source, i.internal_id, e.stripe_id, e.object_id, i.journal_id) for i in ins)
            out.counts["matched"] += 1
        return

    if ins:
        first = ins[0]
        if all(i.status == FAILED for i in ins):
            out.counts["failed_no_stripe"] += 1  # nothing was expected at Stripe
        elif not policy.in_window(first.occurred_at):
            out.counts["out_of_window"] += 1
        elif not policy.overdue(first.source, first.occurred_at):
            out.counts["in_flight"] += 1
        else:
            reason = "no Stripe reference recorded" if first.stripe_id is None else "not found at Stripe"
            out.findings.append(
                Finding(
                    "missing_external",
                    first.source,
                    key,
                    first.internal_id,
                    first.stripe_id,
                    sum(i.amount for i in ins),
                    first.currency,
                    first.occurred_at,
                    {"reasons": [reason], "internal": _evidence_internal(ins)},
                )
            )
            out.counts["missing_external"] += 1
        return

    first = exs[0]
    if all(e.status == FAILED for e in exs):
        out.counts["failed_no_internal"] += 1
    elif first.source == "other" and first.type in policy.ignored_types:
        out.counts["ignored"] += 1
    elif not policy.in_window(first.occurred_at):
        out.counts["out_of_window"] += 1
    elif not policy.overdue(first.source, first.occurred_at):
        out.counts["in_flight"] += 1
    else:
        out.findings.append(
            Finding(
                "missing_internal",
                first.source,
                key,
                None,
                first.stripe_id,
                abs(sum(e.amount for e in exs)),
                first.currency,
                first.occurred_at,
                {"reasons": ["Stripe has it and we do not"], "stripe": _evidence_external(exs)},
            )
        )
        out.counts["missing_internal"] += 1


def match_shard(internal: Iterable[InternalItem], external: Iterable[ExternalItem], policy: Policy) -> Result:
    ins: dict[str, list[InternalItem]] = {}
    exs: dict[str, list[ExternalItem]] = {}
    for i in internal:
        ins.setdefault(i.key, []).append(i)
    for e in external:
        exs.setdefault(e.key, []).append(e)
    out = Result()
    for key in ins.keys() | exs.keys():
        _match_key(key, ins.get(key, []), exs.get(key, []), policy, out)
    return out


def shard_of(key: str, shards: int) -> int:
    return zlib.crc32(key.encode()) % shards


def match(
    internal: list[InternalItem], external: list[ExternalItem], policy: Policy, threads: int = 8, shards: int = 0
) -> Result:
    """Match everything, sharded by reference so each shard is independent."""
    shards = shards or max(1, threads)
    if shards == 1:
        return match_shard(internal, external, policy)
    ins: list[list[InternalItem]] = [[] for _ in range(shards)]
    exs: list[list[ExternalItem]] = [[] for _ in range(shards)]
    for i in internal:
        ins[shard_of(i.key, shards)].append(i)
    for e in external:
        exs[shard_of(e.key, shards)].append(e)
    result = Result()
    with ThreadPoolExecutor(max_workers=threads, thread_name_prefix="match") as pool:
        for part in pool.map(lambda s: match_shard(ins[s], exs[s], policy), range(shards)):
            result.merge(part)
    return result
