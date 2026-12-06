"""Lost responses and duplicate submissions against core: one effect each time."""

import random
import threading
import uuid
from concurrent.futures import ThreadPoolExecutor

from conftest import USD, balance, funded_wallets, idempotency_record
from jwallet_loadgen import grpc_h2, proto
from jwallet_loadgen.core import WALLET, Outcome

TRANSFER = WALLET + "Transfer"


def transfer_rows(db, from_wallet: str) -> int:
    return db.execute("SELECT count(*) FROM wallet.transfers WHERE from_wallet_id = %s", (from_wallet,)).fetchone()[0]


def test_response_lost_after_commit_then_retry_applies_once(core, db, actor):
    source, dest = funded_wallets(core, actor, 2, 0)
    core.fund_for_test(actor, str(uuid.uuid4()), source, proto.Money(10_000, USD))
    key = str(uuid.uuid4())
    payload = proto.transfer(actor, key, source, dest, proto.Money(2_500, USD))

    # Send, wait until core has committed, then hang up without reading the reply.
    def committed() -> bool:
        record = idempotency_record(db, actor, "wallet.transfer", key)
        return record is not None and record[0] == "DONE"

    with grpc_h2.Channel(core.target) as ch:
        assert ch.send_and_drop(TRANSFER, payload, until=committed), "core never committed the first attempt"
    first_answer = idempotency_record(db, actor, "wallet.transfer", key)[1]

    # The client only knows the outcome is unknown, so it retries with the same key.
    retry = core.submit(TRANSFER, payload)
    assert retry.outcome is Outcome.COMMITTED
    assert proto.text(proto.decode(retry.reply.body), 1) == first_answer["transfer_id"]
    assert transfer_rows(db, source) == 1
    assert (balance(core, source), balance(core, dest)) == (7_500, 2_500)


def test_concurrent_duplicates_of_one_request_apply_once(core, db, actor):
    source, dest = funded_wallets(core, actor, 2, 10_000)
    payload = proto.transfer(actor, str(uuid.uuid4()), source, dest, proto.Money(1_000, USD))
    copies = 24
    barrier = threading.Barrier(copies)

    def send(_: int):
        barrier.wait()  # release every copy at once
        result = core.submit(TRANSFER, payload, max_attempts=50)
        core.close_thread_channel()
        return result

    with ThreadPoolExecutor(max_workers=copies) as ex:
        results = list(ex.map(send, range(copies)))

    assert {r.outcome for r in results} == {Outcome.COMMITTED}
    assert len({proto.text(proto.decode(r.reply.body), 1) for r in results}) == 1, "copies saw different transfers"
    assert transfer_rows(db, source) == 1
    assert (balance(core, source), balance(core, dest)) == (9_000, 11_000)


def test_key_reused_with_different_amount_is_refused_without_effect(core, db, actor):
    source, dest = funded_wallets(core, actor, 2, 10_000)
    key = str(uuid.uuid4())
    assert (
        core.submit(TRANSFER, proto.transfer(actor, key, source, dest, proto.Money(100, USD))).outcome
        is Outcome.COMMITTED
    )

    reused = core.submit(TRANSFER, proto.transfer(actor, key, source, dest, proto.Money(9_000, USD)))
    assert reused.outcome is Outcome.FAILED
    assert reused.reply.code == grpc_h2.INVALID_ARGUMENT
    assert transfer_rows(db, source) == 1
    assert balance(core, source) == 9_900


def test_shuffled_duplicate_storm_applies_each_request_once(core, db, actor):
    """Many requests, each sent three times, some dropped mid-flight, all in random order."""
    wallets = funded_wallets(core, actor, 20, 5_000)
    rng = random.Random(7)
    requests = []
    for _ in range(150):
        source, dest = rng.sample(wallets, 2)
        amount = rng.randint(1, 1_500)
        requests.append(
            (source, dest, amount, proto.transfer(actor, str(uuid.uuid4()), source, dest, proto.Money(amount, USD)))
        )
    deliveries = [(i, mode) for i in range(len(requests)) for mode in ("send", "send", "drop")]
    rng.shuffle(deliveries)

    def deliver(item):
        i, mode = item
        payload = requests[i][3]
        if mode == "drop":
            with grpc_h2.Channel(core.target) as ch:
                ch.send_and_drop(TRANSFER, payload)
            return i, None
        return i, core.submit(TRANSFER, payload, max_attempts=50)

    with ThreadPoolExecutor(max_workers=16) as ex:
        results = list(ex.map(deliver, deliveries))

    # Ask once more per request so every outcome is definite, then rebuild the books.
    final = {i: core.submit(TRANSFER, requests[i][3], max_attempts=50) for i in range(len(requests))}
    # Once a key has committed, every later delivery must replay that same
    # transfer. A decline is not final: core rolls the key's claim back with
    # it, so a copy that arrives after the wallet was topped up may commit.
    for i, result in results:
        if result is not None and result.outcome is Outcome.COMMITTED:
            assert final[i].outcome is Outcome.COMMITTED
            assert final[i].reply.body == result.reply.body, "two deliveries of one request saw different transfers"
    expected = {w: 5_000 for w in wallets}
    committed = 0
    for i, (source, dest, amount, _) in enumerate(requests):
        assert final[i].outcome in (Outcome.COMMITTED, Outcome.DECLINED)
        if final[i].outcome is Outcome.COMMITTED:
            committed += 1
            expected[source] -= amount
            expected[dest] += amount
    assert {w: balance(core, w) for w in wallets} == expected
    rows = db.execute("SELECT count(*) FROM wallet.transfers WHERE from_wallet_id = ANY(%s::UUID[])", (wallets,))
    assert rows.fetchone()[0] == committed
