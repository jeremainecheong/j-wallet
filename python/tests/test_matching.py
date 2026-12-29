from datetime import UTC, datetime, timedelta

from jwallet_recon.matching import ExternalItem, InternalItem, Policy, match
from jwallet_recon.stripe_match import external_from_txn, fail_returned_refunds, settle_bank_payments

NOW = datetime(2026, 12, 6, 12, tzinfo=UTC)
START = NOW - timedelta(days=1)
OLD = NOW - timedelta(hours=5)  # past the 1h grace
NEW = NOW - timedelta(minutes=10)  # within grace
POLICY = Policy(START, NOW, NOW)


def ours(source="capture", sid="pi_1", amount=1000, status="succeeded", at=OLD, currency="usd", iid="i1"):
    return InternalItem(source, iid, sid, amount, currency, status, at, journal_id="j1")


def theirs(source="capture", sid="pi_1", amount=1000, status="succeeded", at=OLD, currency="usd", type_="charge"):
    return ExternalItem(source, sid, f"txn_{sid}", amount, currency, status, at, type_)


def kinds(result):
    return sorted((f.kind, f.reference) for f in result.findings)


def test_capture_matches_by_payment_intent():
    r = match([ours()], [theirs()], POLICY)
    assert r.counts["matched"] == 1 and not r.findings
    assert r.matches[0].object_id == "txn_pi_1" and r.matches[0].journal_id == "j1"


def test_refund_and_transfer_are_negative_at_stripe():
    r = match(
        [ours("refund", "re_1", 300), ours("transfer", "tr_1", 700, iid="i2")],
        [theirs("refund", "re_1", -300, type_="refund"), theirs("transfer", "tr_1", -700, type_="transfer")],
        POLICY,
    )
    assert r.counts["matched"] == 2 and not r.findings


def test_amount_mismatch_carries_both_sides():
    r = match([ours(amount=1000)], [theirs(amount=990)], POLICY)
    [f] = r.findings
    assert f.kind == "mismatch" and f.detail["expected_amount"] == 1000 and f.detail["actual_amount"] == 990
    assert f.detail["internal"][0]["internal_id"] == "i1" and f.detail["stripe"][0]["object_id"] == "txn_pi_1"
    assert f.amount == 1000 and f.currency == "usd"


def test_currency_mismatch():
    r = match([ours(currency="usd")], [theirs(currency="eur")], POLICY)
    assert "currency differs" in r.findings[0].detail["reasons"]


def test_missing_at_stripe_only_after_grace():
    assert kinds(match([ours(at=OLD)], [], POLICY)) == [("missing_external", "capture:pi_1")]
    young = match([ours(at=NEW)], [], POLICY)
    assert not young.findings and young.counts["in_flight"] == 1


def test_missing_internal():
    r = match([], [theirs(sid="pi_9")], POLICY)
    assert kinds(r) == [("missing_internal", "capture:pi_9")]
    assert r.findings[0].internal_id is None and r.findings[0].amount == 1000


def test_topups_are_ignored_but_other_unknown_types_are_not():
    r = match([], [theirs("other", "txn_a", type_="topup"), theirs("other", "txn_b", type_="adjustment")], POLICY)
    assert kinds(r) == [("missing_internal", "other:txn_b")] and r.counts["ignored"] == 1


def test_failed_internal_without_stripe_is_fine():
    r = match([ours("refund", None, status="failed")], [], POLICY)
    assert not r.findings and r.counts["failed_no_stripe"] == 1


def test_pending_refund_without_reference_is_flagged_after_grace():
    r = match([ours("refund", None, status="pending", iid="r1")], [], POLICY)
    assert kinds(r) == [("missing_external", "refund:internal:r1")]
    assert r.findings[0].detail["reasons"] == ["no Stripe reference recorded"]


def test_payout_status_mismatch():
    r = match([ours("payout", "po_1", status="succeeded")], [theirs("payout", "po_1", status="failed")], POLICY)
    assert r.findings[0].kind == "mismatch"
    assert "Stripe shows a failure" in r.findings[0].detail["reasons"][0]


def test_payout_in_transit_is_in_flight_for_days():
    r = match(
        [ours("payout", "po_1", status="pending", at=NOW - timedelta(days=2))],
        [theirs("payout", "po_1", status="pending", at=NOW - timedelta(days=2))],
        Policy(NOW - timedelta(days=7), NOW, NOW),
    )
    assert not r.findings and r.counts["matched"] == 1


def test_payout_paid_by_stripe_but_still_pending_with_us_is_in_flight_then_flagged():
    early = match(
        [ours("payout", "po_1", status="pending", at=NOW - timedelta(days=1))],
        [theirs("payout", "po_1", at=NOW - timedelta(days=1))],
        POLICY,
    )
    assert early.counts["in_flight"] == 1
    late_policy = Policy(NOW - timedelta(days=30), NOW, NOW)
    late = match(
        [ours("payout", "po_1", status="pending", at=NOW - timedelta(days=9))],
        [theirs("payout", "po_1", at=NOW - timedelta(days=9))],
        late_policy,
    )
    assert late.findings[0].kind == "mismatch"


def test_duplicate_internal_records():
    r = match([ours(amount=500, iid="a"), ours(amount=500, iid="b")], [theirs(amount=1000)], POLICY)
    assert "more than one internal record" in r.findings[0].detail["reasons"][-1]


def test_outside_window_is_not_reported():
    before = START - timedelta(hours=3)
    r = match([ours(at=before)], [], POLICY)
    assert not r.findings and r.counts["out_of_window"] == 1


def test_parallel_result_equals_serial():
    ins = [ours(sid=f"pi_{k}", iid=f"i{k}", amount=k + 1) for k in range(2000)]
    exs = [theirs(sid=f"pi_{k}", amount=k + 1 + (k % 97 == 0)) for k in range(100, 2100)]
    one = match(ins, exs, POLICY, threads=1)
    many = match(ins, exs, POLICY, threads=8, shards=32)
    assert one.counts == many.counts
    assert kinds(one) == kinds(many)


def test_disputes_and_returned_transfers_match_their_adjustments():
    def txn(id_, type_, source, amount, category):
        return external_from_txn(id_, type_, source, None, amount, "usd", OLD, "platform", category)

    r = match(
        [
            ours("dispute", "du_1", 500),
            ours("dispute_reversal", "du_1", 500, iid="i2"),
            ours("transfer_reversal", "trr_1", 900, iid="i3"),
        ],
        [
            txn("txn_1", "adjustment", "du_1", -500, "dispute"),
            txn("txn_2", "adjustment", "du_1", 500, "dispute_reversal"),
            txn("txn_3", "transfer_refund", "trr_1", 900, "transfer_reversal"),
            txn("txn_4", "adjustment", None, -40, "adjustment"),
        ],
        POLICY,
    )
    assert r.counts["matched"] == 3
    assert kinds(r) == [("missing_internal", "other:txn_4")]


def test_a_refund_the_bank_returned_has_failed_on_both_sides():
    out = theirs("refund", "re_1", -500, type_="refund")
    back = theirs("refund", "re_1", 500, type_="refund_failure")
    kept = theirs("refund", "re_2", -700, type_="refund")
    marked = fail_returned_refunds([out, back, kept])
    assert [i.status for i in marked] == ["failed", "failed", "succeeded"]
    r = match([ours("refund", "re_1", 500, "failed"), ours("refund", "re_2", 700, iid="i2")], marked, POLICY)
    assert not r.findings


def bank_payment(age_days, takes_days=5, failed_after=None):
    """Stripe's side of a bank payment, as the mirror gives it."""
    made = NOW - timedelta(days=age_days)
    items = [external_from_txn("txn_1", "payment", "py_1", "pi_1", 1000, "usd", made, "platform")]
    due = {"txn_1": made + timedelta(days=takes_days)}
    if failed_after is not None:
        at = made + timedelta(days=failed_after)
        items.append(external_from_txn("txn_2", "payment_failure_refund", "py_1", "pi_1", -1000, "usd", at, "platform"))
        due["txn_2"] = due["txn_1"]
    return settle_bank_payments(items, due, NOW)


def bank_result(status, external, age_days):
    policy = Policy(NOW - timedelta(days=1), NOW, NOW)
    return match([ours(status=status, at=NOW - timedelta(days=age_days))], external, policy)


def test_a_bank_payment_is_in_flight_until_the_bank_answers():
    r = bank_result("pending", bank_payment(0.5), 0.5)
    assert not r.findings and r.counts["in_flight"] == 1 and not r.matches


def test_a_bank_payment_matches_days_later_when_it_arrives():
    r = bank_result("succeeded", bank_payment(5.5), 5.5)
    assert not r.findings and r.counts["matched"] == 1


def test_a_bank_payment_we_missed_the_answer_to_is_found():
    assert bank_result("pending", bank_payment(5.01), 5.01).counts["in_flight"] == 1  # within the grace period
    [f] = bank_result("pending", bank_payment(5.5), 5.5).findings
    assert f.detail["reasons"] == ["still pending on one side after the grace period"]


def test_a_returned_bank_payment_is_undone_on_both_sides():
    assert bank_result("failed", bank_payment(5.5, failed_after=5), 5.5).counts["matched"] == 1
    [f] = bank_result("succeeded", bank_payment(5.5, failed_after=5), 5.5).findings
    assert f.detail["reasons"] == ["Stripe shows a failure that we recorded as succeeded"]
