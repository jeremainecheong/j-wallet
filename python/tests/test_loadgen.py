"""Unit tests for jwallet_loadgen that need no running services."""

import json
from pathlib import Path

import pytest
from jwallet_common import runtime
from jwallet_loadgen import edge, fuzz, grpc_h2, metrics, probe, proto, ramp, shops, steady, subscriptions, targets
from jwallet_loadgen.core import Attempted, Outcome, classify
from jwallet_loadgen.grpc_h2 import Reply
from jwallet_loadgen.scenarios import Expected, Op, Spread


def test_importing_loadgen_keeps_the_gil_off_on_free_threaded_builds():
    import jwallet_loadgen.__main__  # noqa: F401  (pulls in h2, psycopg, everything)

    if runtime.free_threaded_build():
        assert runtime.gil_enabled() is False


def test_transfer_encodes_like_the_protobuf_runtime():
    # Bytes Ruby's google-protobuf (core's own runtime) produces for TransferRequest{idempotency{actor:"a",key:"k"},
    # from_wallet_id:"f",to_wallet_id:"t",amount{amount_minor:300,currency:"USD"}}.
    expected = bytes.fromhex("0a060a016112016b1201661a0174220808ac021203555344")
    assert proto.transfer("a", "k", "f", "t", proto.Money(300, "USD")) == expected
    assert proto.encode(proto.Money(-5, "EUR").wire()) == bytes.fromhex("08fbffffffffffffffff011203455552")


def test_decode_round_trips_nested_and_negative_values():
    encoded = proto.encode({1: "id", 3: {1: -5, 2: "EUR"}, 4: 1})
    fields = proto.decode(encoded)
    assert proto.text(fields, 1) == "id"
    assert proto.Money.parse(fields[3]) == proto.Money(-5, "EUR")
    assert fields[4] == 1


def test_grpc_status_is_read_from_trailers():
    body = b"\x00" + (2).to_bytes(4, "big") + b"\x0a\x00"
    assert grpc_h2._reply({":status": "200", "grpc-status": "0"}, body) == Reply(0, "", b"\x0a\x00")
    reply = grpc_h2._reply({":status": "200", "grpc-status": "9", "grpc-message": "insufficient%20funds"}, b"")
    assert (reply.code_name, reply.message) == ("FAILED_PRECONDITION", "insufficient funds")
    assert grpc_h2._reply({":status": "503"}, b"").code == grpc_h2.UNAVAILABLE


def test_outcomes_separate_declines_errors_and_unknowns():
    assert classify(Reply(grpc_h2.OK)) is Outcome.COMMITTED
    assert classify(Reply(grpc_h2.FAILED_PRECONDITION)) is Outcome.DECLINED
    for code in (grpc_h2.ABORTED, grpc_h2.UNAVAILABLE, grpc_h2.DEADLINE_EXCEEDED):
        assert classify(Reply(code)) is Outcome.UNKNOWN
    assert classify(Reply(grpc_h2.INVALID_ARGUMENT)) is Outcome.FAILED


def test_metrics_count_retries_and_latency_of_committed_only():
    stats = metrics.ThreadStats()
    stats.record(Attempted(Outcome.COMMITTED, Reply(0), 3, 0.020, [10, 14, 0]))
    stats.record(Attempted(Outcome.DECLINED, Reply(9), 1, 0.005, [9]))
    merged = metrics.merge([stats], wall_s=1.0)
    assert (merged["committed"], merged["declined"], merged["retries"]) == (1, 1, 2)
    assert merged["error_codes"] == {"ABORTED": 1, "UNAVAILABLE": 1, "FAILED_PRECONDITION": 1}
    assert merged["latency_ms"]["p99"] == 20.0


def test_percentile_is_nearest_rank():
    values = [float(i) for i in range(1, 101)]
    assert metrics.percentile(values, 99) == 99.0
    assert metrics.percentile(values, 100) == 100.0
    assert metrics.percentile([], 99) == 0.0


def test_expected_balances_come_only_from_committed_requests():
    scenario = Spread("actor", wallets=2, funding_minor=1_000)
    scenario.wallets = ["a", "b"]
    op = Op("transfer", "", b"", "k", {"from": "a", "to": "b", "amount": 300})
    exp: Expected = scenario.expected([(op, Reply(0))])
    assert exp.wallet_balances == {"a": 700, "b": 1_300}
    assert exp.transfers == 1
    assert exp.done_by_operation == {"wallet.fund_for_test": 2, "wallet.transfer": 1}


def test_probe_reports_speedup():
    result = probe.run(threads=2, iterations=20_000, repeats=1)
    assert result["speedup"] > 0
    assert result["gil_enabled"] == runtime.gil_enabled()


def _row(**changes) -> dict:
    latency = {"p50": 10.0, "p95": 20.0, "p99": 30.0}
    row = {"journey": "pay", "status": "VALID", "problems": [], "requests": 100, "failed": 0, "per_s": 50.0}
    return {**row, "latency_ms": latency, **changes}


def test_a_journey_misses_each_limit_it_breaks():
    limits = {"p50_ms": 10, "p99_ms": 30, "per_s": 50}
    assert targets.misses(_row(), limits) == []
    slow = _row(per_s=49.9, latency_ms={"p50": 11.0, "p95": 20.0, "p99": 31.0})
    assert len(targets.misses(slow, limits)) == 3
    assert "failed" in targets.misses(_row(failed=1), limits)[0]
    assert "nothing succeeded" in targets.misses(_row(requests=0), limits)[0]
    assert "broke the ledger" in targets.misses(_row(status="VOID", problems=["lost money"]), {})[0]


def test_the_committed_targets_name_real_journeys():
    known = {*edge.JOURNEYS, *shops.JOURNEYS, *subscriptions.JOURNEYS, "webhooks"}
    path = Path(__file__).parents[2] / "test/load/targets.json"
    assert targets.load(path, known).keys() == known


@pytest.mark.parametrize("content", [{}, {"about": "x"}, {"pya": {"p50_ms": 1}}, {"pay": {"p5_ms": 1}}, {"pay": {}}])
def test_targets_that_would_check_nothing_are_refused(tmp_path, content):
    path = tmp_path / "targets.json"
    path.write_text(json.dumps(content))
    with pytest.raises(ValueError, match="targets.json"):
        targets.load(path, {"pay"})


# -- steady and fuzz ----------------------------------------------------------


@pytest.mark.parametrize(
    ("amount", "bps", "fee"),
    [
        (100, 290, 3),  # 2.9 cents
        (50, 100, 1),  # exactly half a cent goes up
        (49, 100, 0),  # just under stays down
        (17, 0, 0),
        (17, 10_000, 17),  # never more than the amount
        (3 * 10**12, 333, 99_900_000_000),  # past 32 bits
    ],
)
def test_fuzz_works_fees_out_on_its_own(amount, bps, fee):
    assert fuzz.fee_for(amount, bps) == fee


def done(due, first_ok=True, latency=0.05, final_s=None):
    return steady.Done(due, "pay", first_ok, latency, final_s or latency, True, 200 if first_ok else 0)


def test_the_schedule_keeps_the_pace_and_the_burst():
    due = [r.due for r in steady.Plan(rate=50, duration_s=100, burst=(40, 10, 500)).schedule(seed=3)]
    assert due == sorted(due)
    assert sum(40 <= t < 50 for t in due) == pytest.approx(5_000, rel=0.1)
    assert sum(t < 40 for t in due) == pytest.approx(2_000, rel=0.1)


def test_a_fault_is_charged_for_everyone_it_kept_waiting():
    calm = [done(t / 10) for t in range(100)]
    hit = [done(10.0, first_ok=False, final_s=2.5), done(11.0, latency=1.5), done(12.0), done(40.0, first_ok=False)]
    assert steady.trouble_after(calm + hit, at=10, until=60) == {
        "trouble_s": 1.0,
        "failed": 1,
        "failed_or_slow": 2,
        "longest_wait_s": 2.5,
    }
    # The next event's failures are its own.
    assert steady.trouble_after([*calm, done(30.0, first_ok=False)], at=10, until=30)["failed"] == 0


def test_a_leak_shows_as_growth_after_warming_up():
    def sizes(mb):
        return [(t * 10.0, {"core": {"mb": mb(t), "files": 10, "threads": 5}}) for t in range(100)]

    leaking = steady.growth(sizes(lambda t: 200 + t))
    settled = steady.growth(sizes(lambda t: min(100 + 20 * t, 300)))
    assert leaking["core"]["mb_per_hour"] == pytest.approx(360, rel=0.03)
    assert settled["core"]["mb_per_hour"] == 0


def test_ramp_counts_a_wait_as_not_held_and_finds_the_last_pace_that_was():
    def done(kind: str, first_ok: bool, latency: float, status: int, final_s: float) -> steady.Done:
        return steady.Done(1.0, kind, first_ok, latency, final_s, True, status)

    calm = [done("pay", True, 0.1, 200, 0.1), done("balance", True, 0.2, 200, 0.2)]
    busy = [
        done("pay", True, 0.1, 200, 0.1),
        done("balance", False, 0.01, 503, 9.0),
        done("balance", True, 1.5, 200, 1.5),
    ]
    rows = [{"offered_per_s": rate} | ramp.summary(some, 8.0) for rate, some in ((100, calm), (200, busy), (300, calm))]
    assert [(r["held"], r["paid"], r["told_to_wait"]) for r in rows[:2]] == [(1.0, 1.0, 0.0), (0.3333, 1.0, 0.3333)]
    assert rows[1]["failed"] == {}
    assert rows[1]["done_per_s"] == round(2 / 8, 1)
    assert ramp.highest(rows) == 100
