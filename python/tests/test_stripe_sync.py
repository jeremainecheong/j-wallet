from datetime import UTC, datetime, timedelta

from jwallet_recon.stripe_sync import covered_after, gaps, slices, txn_row

T = datetime(2026, 12, 1, tzinfo=UTC)
D = timedelta(days=1)


def test_nothing_mirrored_fetches_everything():
    assert gaps((T, T + 3 * D), None) == [(T, T + 3 * D)]


def test_fully_cached_range_fetches_nothing():
    assert gaps((T + D, T + 2 * D), (T, T + 3 * D)) == []


def test_extends_on_both_sides():
    assert gaps((T, T + 4 * D), (T + D, T + 2 * D)) == [(T, T + D), (T + 2 * D, T + 4 * D)]
    assert covered_after((T, T + 4 * D), (T + D, T + 2 * D)) == (T, T + 4 * D)


def test_disjoint_range_replaces_coverage():
    assert gaps((T + 5 * D, T + 6 * D), (T, T + D)) == [(T + 5 * D, T + 6 * D)]
    assert covered_after((T + 5 * D, T + 6 * D), (T, T + D)) == (T + 5 * D, T + 6 * D)


def test_slices_cover_range_exactly():
    parts = slices((T, T + 4 * D), 4)
    assert parts[0][0] == T and parts[-1][1] == T + 4 * D
    assert all(a[1] == b[0] for a, b in zip(parts, parts[1:], strict=False))


def test_txn_row_reads_expanded_charge():
    row = txn_row(
        {
            "id": "txn_1",
            "type": "charge",
            "amount": 1000,
            "fee": 59,
            "net": 941,
            "currency": "usd",
            "status": "pending",
            "created": 1_764_000_000,
            "available_on": 1_764_172_800,
            "reporting_category": "charge",
            "source": {"id": "ch_1", "payment_intent": "pi_1", "metadata": {"jwallet_attempt_id": "att-1"}},
        },
        "platform",
    )
    assert row[:9] == ("txn_1", "charge", "ch_1", "pi_1", 1000, 59, 941, "usd", "pending")
    assert row[-1] == "att-1" and row[-2] == "platform"
