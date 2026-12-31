"""How many payments a second core takes from the customers of a long history, at the shops they went to before.

    cd python && uv run python ../test/load/regulars.py --target 127.0.0.1:50051,127.0.0.1:50052 --threads 300

`jwallet-loadgen run --scenarios ready-orders` opens new wallets, which have no past. This picks who pays, and where,
from the payments in the books (`jwallet-loadgen history`). So busy shops are busy here too, and nothing is in the
database's memory only because it was made a moment ago. The orders are written before the clock starts. Afterwards
the balance of every wallet is checked.
"""

import argparse
import os
import random
import threading
import time
import uuid

import psycopg
from jwallet_loadgen import proto
from jwallet_loadgen.core import ORDERS, Core, Outcome

PAST = """
SELECT p.wallet_id::STRING, o.merchant_id::STRING
  FROM (SELECT * FROM payments.payments
         WHERE id >= %s AND status = 'SUCCEEDED' AND method = 'WALLET' ORDER BY id LIMIT 25) AS p
  JOIN orders.orders AS o ON o.id = p.order_id
  JOIN onboarding.merchants AS m ON m.id = o.merchant_id AND m.status = 'ACTIVE'
  JOIN wallet.wallets AS w ON w.id = p.wallet_id
  JOIN ledger.balances AS b ON b.ledger_account_id = w.ledger_account_id
 WHERE b.amount >= 2000"""
BALANCES = """
SELECT w.id::STRING, b.amount
  FROM wallet.wallets AS w JOIN ledger.balances AS b ON b.ledger_account_id = w.ledger_account_id
 WHERE w.id = ANY(%s::UUID[])"""
NEW_ORDERS = """
INSERT INTO orders.orders (id, merchant_id, intent, amount, currency)
SELECT a, b, 'CAPTURE', c, 'USD' FROM unnest(%s::UUID[], %s::UUID[], %s::INT8[]) AS x (a, b, c)"""


def fresh_id() -> str:
    """As core makes them: Jwallet::Shared::Ids.fresh."""
    digits = uuid.uuid4().hex
    return str(uuid.UUID(f"{digits[0]}{int(time.time() * 1000):011x}8{digits[13:]}"))


def pairs_from_the_past(conn: psycopg.Connection, wanted: int) -> list[tuple[str, str]]:
    pairs: set[tuple[str, str]] = set()
    for _ in range(wanted):  # an empty or tiny history cannot give that many
        pairs.update(conn.execute(PAST, (str(uuid.uuid4()),)).fetchall())
        if len(pairs) >= wanted:
            break
    return sorted(pairs)


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--target", default="127.0.0.1:50051", help="core, or several copies with commas between")
    parser.add_argument("--threads", type=int, default=300, help="people who pay at the same time")
    parser.add_argument("--seconds", type=float, default=9)
    parser.add_argument("--orders", type=int, default=9_000, help="must last for all of the time")
    parser.add_argument("--people", type=int, default=20_000, help="different customers and shops, in pairs")
    args = parser.parse_args()
    actor = f"loadgen-{uuid.uuid4()}"
    cores = [Core(target) for target in args.target.split(",")]

    with psycopg.connect(os.environ["ADMIN_DATABASE_URL"], autocommit=True) as conn:
        pairs = pairs_from_the_past(conn, args.people)
        orders = [(fresh_id(), *random.choice(pairs), random.randint(100, 500)) for _ in range(args.orders)]
        for at in range(0, len(orders), 3_000):
            ids, _, shops, amounts = zip(*orders[at : at + 3_000], strict=True)
            conn.execute(NEW_ORDERS, (list(ids), list(shops), list(amounts)))
        wallets = [wallet for wallet, _ in pairs]
        expected = dict(conn.execute(BALANCES, (wallets,)).fetchall())

        waiting, paid, times, refused = iter(orders), [], [], []
        lock, start, stop = threading.Lock(), threading.Barrier(args.threads + 1), threading.Event()

        def person(number: int) -> None:
            core = cores[number % len(cores)]
            core.call("/grpc.health.v1.Health/Check", b"")
            start.wait()
            while not stop.is_set():
                with lock:
                    order = next(waiting, None)
                if order is None:
                    return
                payload = proto.pay_with_wallet(actor, str(uuid.uuid4()), order[0], order[1])
                began = time.perf_counter()
                answer = core.submit(ORDERS + "PayWithWallet", payload)
                times.append(time.perf_counter() - began)
                (paid if answer.outcome is Outcome.COMMITTED else refused).append(order)

        people = [threading.Thread(target=person, args=(n,)) for n in range(args.threads)]
        for one in people:
            one.start()
        start.wait()
        began = time.perf_counter()
        time.sleep(args.seconds)
        stop.set()
        for one in people:
            one.join()
        took = time.perf_counter() - began

        times.sort()
        print(
            f"{len(paid) / took:.0f} payments a second, {times[len(times) // 2] * 1000:.0f} ms at the median, "
            f"{times[int(len(times) * 0.99)] * 1000:.0f} ms at 99%, {len(refused)} refused"
        )
        if len(paid) + len(refused) == len(orders):
            print("the orders ran out: ask for more with --orders")
        for _, wallet, _, amount in paid:
            expected[wallet] -= amount
        wrong = [wallet for wallet, amount in conn.execute(BALANCES, (wallets,)) if expected[wallet] != amount]
        print(f"WRONG: {len(wrong)} balances are not what they should be" if wrong else "every balance is right")


if __name__ == "__main__":
    main()
