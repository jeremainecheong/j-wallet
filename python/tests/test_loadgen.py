"""Unit tests for jwallet_loadgen that need no running services."""

import json
from pathlib import Path

import pytest
from jwallet_common import runtime
from jwallet_loadgen import edge, grpc_h2, metrics, probe, proto, targets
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
    known = {*edge.JOURNEYS, "webhooks"}
    path = Path(__file__).parents[2] / "test/load/targets.json"
    assert targets.load(path, known).keys() == known


@pytest.mark.parametrize("content", [{}, {"about": "x"}, {"pya": {"p50_ms": 1}}, {"pay": {"p5_ms": 1}}, {"pay": {}}])
def test_targets_that_would_check_nothing_are_refused(tmp_path, content):
    path = tmp_path / "targets.json"
    path.write_text(json.dumps(content))
    with pytest.raises(ValueError, match="targets.json"):
        targets.load(path, {"pay"})
