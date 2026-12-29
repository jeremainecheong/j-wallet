"""Tries to make the ledger wrong by a cent.

Threads throw random money movements at core: transfers, savings, order payments,
partial and racing refunds, holds and releases, with awkward amounts and fee
rates. Many requests are sabotaged on the way: the answer is thrown away and
the request sent again, sent twice at once, replayed minutes later, or sent
again under its old key with a different amount.

A second set of books is kept here, in plain integers, from the answers core
gave. Fees are worked out again from the published rule rather than copied from
core. At the end both books must agree on every wallet and every merchant, to
the cent. While it runs, an auditor keeps checking that all the money in the
ledger still adds up to zero and that nothing that may not be negative is.

The same --seed gives the same requests in each thread. Threads still interleave
differently each time, so repeat a failing seed a few times.
"""

import random
import subprocess
import threading
import time
import uuid
from collections import Counter, defaultdict
from concurrent.futures import ThreadPoolExecutor
from dataclasses import dataclass, field

import psycopg

from . import grpc_h2, proto, verify
from .core import FUNDS, ORDERS, REFUNDS, SAVINGS, WALLET, Attempted, Core, Outcome

USD = "USD"
# Rates where rounding goes wrong first: nothing, everything, and shares that land on half a cent.
FEE_BPS = (0, 1, 50, 290, 333, 2_500, 9_999, 10_000)
AMOUNTS = (1, 2, 3, 17, 49, 50, 51, 99, 100, 101, 149, 150, 151, 1_234, 9_999, 10_000)
FUNDING = 50_000
# Answered with how things stand now, so a repeat may differ in that and must only agree on yes or no.
ANSWERED_WITH_STATE = {SAVINGS + "MovePotMoney"}
BIG_FUNDING = 2_000_000_000_000  # one wallet with sums far past 32 bits


def fee_for(amount: int, bps: int) -> int:
    """The published rule: a share of the amount, half a cent rounded up, never more than the amount."""
    whole, rest = divmod(amount * bps, 10_000)
    return min(whole + (1 if rest * 2 >= 10_000 else 0), amount)


@dataclass(slots=True)
class Order:
    id: str
    merchant: int
    wallet: int
    amount: int


@dataclass(slots=True)
class Books:
    """Our own copy of the books. One lock: this is the referee, not the thing being raced."""

    wallets: dict[int, int] = field(default_factory=lambda: defaultdict(int))
    pots: dict[int, int] = field(default_factory=lambda: defaultdict(int))
    merchants: dict[int, int] = field(default_factory=lambda: defaultdict(int))
    held: dict[int, int] = field(default_factory=lambda: defaultdict(int))
    refunded: dict[str, int] = field(default_factory=lambda: defaultdict(int))
    paid: dict[str, Order] = field(default_factory=dict)
    refundable: list[Order] = field(default_factory=list)
    holds: list[tuple[str, int, int]] = field(default_factory=list)  # active: (id, merchant, amount)
    counts: Counter = field(default_factory=Counter)
    problems: list[str] = field(default_factory=list)
    lock: threading.Lock = field(default_factory=threading.Lock)

    def wrong(self, text: str) -> None:
        with self.lock:
            self.problems.append(text)


class Fuzzer:
    def __init__(self, core: Core, seed: int, wallets: int = 24, threads: int = 16):
        self.core, self.seed, self.threads = core, seed, threads
        self.actor = f"fuzz-{uuid.uuid4()}"
        self.books = Books()
        self.wallet_ids: list[str] = []
        self.pot_ids: list[str] = []  # one for each wallet
        self.merchant_ids: list[str] = []
        self.wallet_count = wallets
        self.refused: list[bytes] = []  # requests whose final answer was no
        self.history: list[tuple[str, bytes, bytes]] = []  # committed (method, request, answer), to replay later

    # -- setup --------------------------------------------------------------

    def setup(self) -> None:
        rng = random.Random(self.seed)

        def wallet(i: int) -> str:
            wallet_id = self.core.open_wallet(str(uuid.uuid4()), USD)
            # Few wallets with little money, so they run dry and race for the last cents.
            amount = BIG_FUNDING if i == 0 else rng.choice((1, 100, FUNDING))
            self.core.fund_for_test(self.actor, str(uuid.uuid4()), wallet_id, proto.Money(amount, USD))
            self.books.wallets[i] = amount
            return wallet_id

        self.wallet_ids = [wallet(i) for i in range(self.wallet_count)]
        self.pot_ids = [self.open_pot(wallet_id) for wallet_id in self.wallet_ids]
        self.merchant_ids = [
            self.core.create_merchant(self.actor, str(uuid.uuid4()), f"fuzz {bps}", bps) for bps in FEE_BPS
        ]

    def open_pot(self, wallet_id: str) -> str:
        request = proto.encode({1: proto.idempotency(self.actor, str(uuid.uuid4())), 2: wallet_id, 3: "fuzz"})
        fields = self.core._ok(SAVINGS + "CreatePot", request)
        return proto.text(proto.decode(fields.get(1, b"")), 1)

    # -- sending, with sabotage -----------------------------------------------

    def send(self, rng: random.Random, method: str, request: bytes) -> Attempted:
        """Sends a request to its final answer, whatever happens to it on the way."""
        trouble = rng.random()
        if trouble < 0.15:
            # Nobody hears the answer. It may or may not have committed.
            self.count("answer lost, sent again")
            self.core.call(method, request, timeout=rng.choice((0.002, 0.01, 0.03, 0.08)))
        elif trouble < 0.27:
            self.count("sent twice at once")
            return self.send_twice(method, request)
        return self.finish(method, request)

    def finish(self, method: str, request: bytes) -> Attempted:
        attempted = self.core.submit(method, request, give_up_after_s=120)
        if attempted.outcome is Outcome.COMMITTED:
            with self.books.lock:
                self.history.append((method, request, attempted.reply.body))
        elif attempted.outcome is Outcome.DECLINED:
            with self.books.lock:
                self.refused.append(request)
        else:
            self.books.wrong(f"{method} ended {attempted.outcome}: {attempted.reply}")
        return attempted

    def send_twice(self, method: str, request: bytes) -> Attempted:
        answers: list[Attempted] = []

        def twin() -> None:
            answers.append(self.finish(method, request))
            self.core.close_thread_channel()

        other = threading.Thread(target=twin)
        other.start()
        mine = self.finish(method, request)
        other.join()
        both = [mine, *answers]
        committed = [a for a in both if a.outcome is Outcome.COMMITTED]
        if len({(a.outcome, method in ANSWERED_WITH_STATE or a.reply.body) for a in both}) > 1:
            self.books.wrong(f"{method}: one key, two different answers: {[a.reply for a in both]}")
        return committed[0] if committed else mine

    def count(self, what: str) -> None:
        with self.books.lock:
            self.books.counts[what] += 1

    # -- the moves --------------------------------------------------------------

    def amount(self, rng: random.Random) -> int:
        return rng.choice(AMOUNTS) if rng.random() < 0.6 else rng.randint(1, 30_000)

    def key(self, rng: random.Random) -> str:
        return str(uuid.UUID(int=rng.getrandbits(128)))

    def transfer(self, rng: random.Random) -> None:
        source, dest = rng.sample(range(self.wallet_count), 2)
        amount = rng.randint(1, BIG_FUNDING // 100) if source == 0 and rng.random() < 0.3 else self.amount(rng)

        def request(key: str, minor: int) -> bytes:
            ids = self.wallet_ids[source], self.wallet_ids[dest]
            return proto.transfer(self.actor, key, *ids, proto.Money(minor, USD))

        key = self.key(rng)
        if self.send(rng, WALLET + "Transfer", request(key, amount)).outcome is Outcome.COMMITTED:
            with self.books.lock:
                self.books.wallets[source] -= amount
                self.books.wallets[dest] += amount
                self.books.counts["transfers"] += 1
            if rng.random() < 0.1:
                self.reuse_key(WALLET + "Transfer", request(key, amount + 1))

    def save(self, rng: random.Random) -> None:
        """Into a pot or back out of it, often more than there is."""
        owner, amount, out = rng.randrange(self.wallet_count), self.amount(rng), rng.random() < 0.45
        ids = {2: self.wallet_ids[owner], 3: self.pot_ids[owner]}
        money = proto.Money(amount, USD).wire()
        request = proto.encode({1: proto.idempotency(self.actor, self.key(rng)), **ids, 4: money, 5: int(out)})
        if self.send(rng, SAVINGS + "MovePotMoney", request).outcome is Outcome.COMMITTED:
            with self.books.lock:
                self.books.wallets[owner] += amount if out else -amount
                self.books.pots[owner] -= amount if out else -amount
                self.books.counts["savings moves"] += 1

    def reuse_key(self, method: str, altered: bytes) -> None:
        """An old key with a new amount must be refused, not paid and not answered as if it were the first."""
        reply = self.core.submit(method, altered, give_up_after_s=120).reply
        self.count("old key, different amount")
        if reply.code != grpc_h2.INVALID_ARGUMENT:
            self.books.wrong(f"{method}: a used key with a different amount got {reply.code_name}")

    def pay(self, rng: random.Random) -> None:
        merchant, amount = rng.randrange(len(self.merchant_ids)), self.amount(rng)
        order_id = self.core.create_order(
            self.actor, str(uuid.uuid4()), self.merchant_ids[merchant], proto.Money(amount, USD)
        )
        # Often several wallets, or one wallet with several keys, go for the same order.
        rivals = rng.choice((1, 1, 1, 2, 3))
        payers = [rng.randrange(self.wallet_count) for _ in range(rivals)]
        rngs = [random.Random(rng.getrandbits(64)) for _ in payers]
        requests = [
            proto.pay_with_wallet(self.actor, self.key(r), order_id, self.wallet_ids[p])
            for p, r in zip(payers, rngs, strict=True)
        ]
        results = self.together(lambda i: self.send(rngs[i], ORDERS + "PayWithWallet", requests[i]), rivals)
        won = [(p, a.reply) for p, a in zip(payers, results, strict=True) if a.outcome is Outcome.COMMITTED]
        if len(won) > 1:
            self.books.wrong(f"order {order_id} was paid {len(won)} times")
        for payer, reply in won:
            fee = proto.Money.parse(proto.decode(reply.body).get(3, b"")).amount_minor
            if fee != (wanted := fee_for(amount, FEE_BPS[merchant])):
                self.books.wrong(f"fee on {amount} at {FEE_BPS[merchant]} bps was {fee}, should be {wanted}")
            order = Order(order_id, merchant, payer, amount)
            with self.books.lock:
                self.books.wallets[payer] -= amount
                self.books.merchants[merchant] += amount - wanted
                self.books.paid[order_id] = order
                self.books.refundable.append(order)
                self.books.counts["payments"] += 1

    def refund(self, rng: random.Random) -> None:
        with self.books.lock:
            if not self.books.refundable:
                return
            order = rng.choice(self.books.refundable)
        rivals = rng.choice((1, 1, 2, 4))
        rngs = [random.Random(rng.getrandbits(64)) for _ in range(rivals)]
        requests = []
        for r in rngs:
            part = None if r.random() < 0.3 else r.randint(1, order.amount)  # None: all that is left
            money = proto.Money(part, USD).wire() if part else None
            requests.append(
                proto.encode({1: proto.idempotency(self.actor, self.key(r)), 3: money, 4: "fuzz", 5: order.id})
            )
        for a in self.together(lambda i: self.send(rngs[i], REFUNDS + "CreateRefund", requests[i]), rivals):
            if a.outcome is not Outcome.COMMITTED:
                continue
            given = proto.Money.parse(proto.decode(proto.decode(a.reply.body).get(1, b"")).get(4, b"")).amount_minor
            with self.books.lock:
                self.books.refunded[order.id] += given
                self.books.wallets[order.wallet] += given
                self.books.merchants[order.merchant] -= given
                self.books.counts["refunds"] += 1
                if self.books.refunded[order.id] > order.amount:
                    self.books.problems.append(f"order {order.id} of {order.amount} was refunded more than that")

    def hold(self, rng: random.Random) -> None:
        merchant, amount = rng.randrange(len(self.merchant_ids)), self.amount(rng)
        money = proto.Money(amount, USD).wire()
        request = proto.encode(
            {1: proto.idempotency(self.actor, self.key(rng)), 2: self.merchant_ids[merchant], 3: money, 4: "fuzz", 5: 1}
        )
        a = self.send(rng, FUNDS + "PlaceHold", request)
        if a.outcome is Outcome.COMMITTED:
            with self.books.lock:
                self.books.held[merchant] += amount
                self.books.holds.append((proto.text(proto.decode(a.reply.body), 1), merchant, amount))
                self.books.counts["holds"] += 1

    def release_hold(self, rng: random.Random) -> None:
        with self.books.lock:
            if not self.books.holds:
                return
            hold_id, merchant, amount = self.books.holds.pop(rng.randrange(len(self.books.holds)))
        rivals = rng.choice((1, 2))
        rngs = [random.Random(rng.getrandbits(64)) for _ in range(rivals)]
        requests = [proto.encode({1: proto.idempotency(self.actor, self.key(r)), 2: hold_id}) for r in rngs]
        results = self.together(lambda i: self.send(rngs[i], FUNDS + "ReleaseHold", requests[i]), rivals)
        if not any(a.outcome is Outcome.COMMITTED for a in results):
            self.books.wrong(f"hold {hold_id} could not be released: {results[0].reply}")
            return
        with self.books.lock:
            self.books.held[merchant] -= amount
            self.books.counts["hold releases"] += 1

    def release_funds(self, rng: random.Random) -> None:
        """Pending to available for every merchant: moves money inside a merchant, changes nobody's total."""
        self.core.submit(FUNDS + "RunReleases", proto.encode({1: USD}), give_up_after_s=120)
        self.count("release runs")

    def replay(self, rng: random.Random) -> None:
        """A request from any time earlier in the run, sent again: same answer, no new effect."""
        with self.books.lock:
            if not self.history:
                return
            method, request, first = rng.choice(self.history)
        again = self.core.submit(method, request, give_up_after_s=120)
        self.count("old request replayed")
        if again.reply.body != first and (method not in ANSWERED_WITH_STATE or again.outcome is not Outcome.COMMITTED):
            self.books.wrong(f"{method}: a replay got a different answer: {again.reply}")

    def together(self, fn, n: int) -> list[Attempted]:
        if n == 1:
            return [fn(0)]
        barrier = threading.Barrier(n)

        def go(i: int) -> Attempted:
            barrier.wait()
            try:
                return fn(i)
            finally:
                self.core.close_thread_channel()

        with ThreadPoolExecutor(max_workers=n) as ex:
            return list(ex.map(go, range(n)))

    MOVES = (
        (transfer, 26),
        (save, 10),
        (pay, 28),
        (refund, 16),
        (hold, 6),
        (release_hold, 6),
        (replay, 7),
        (release_funds, 1),
    )

    # -- running ----------------------------------------------------------------

    def run(self, duration_s: float, disrupt: str = "", disrupt_every_s: float = 20.0, db_url: str = "") -> None:
        until = time.monotonic() + duration_s
        stop = threading.Event()
        moves, weights = zip(*self.MOVES, strict=True)

        def worker(i: int) -> None:
            rng = random.Random(self.seed * 1_000_003 + i)
            try:
                while time.monotonic() < until:
                    rng.choices(moves, weights)[0](self, rng)
            except Exception as e:  # noqa: BLE001 - a dead worker must fail the run, not shorten it
                self.books.wrong(f"worker {i} stopped: {type(e).__name__}: {e}")
            finally:
                self.core.close_thread_channel()

        extras = [threading.Thread(target=self.audit, args=(db_url, stop))]
        if disrupt:
            extras.append(threading.Thread(target=self.disrupt, args=(disrupt, disrupt_every_s, until, stop)))
        workers = [threading.Thread(target=worker, args=(i,)) for i in range(self.threads)]
        for t in [*extras, *workers]:
            t.start()
        for t in workers:
            t.join()
        stop.set()
        for t in extras:
            t.join()

    def disrupt(self, command: str, every_s: float, until: float, stop: threading.Event) -> None:
        # Not in the last seconds: the run ends when every request has its answer anyway.
        while not stop.wait(every_s) and time.monotonic() < until - 5:
            subprocess.run(command, shell=True, check=False, capture_output=True)
            self.count("disruptions")

    def audit(self, db_url: str, stop: threading.Event) -> None:
        """Every second, from one consistent snapshot: all balances sum to zero, no floor is broken."""
        conn = None
        while not stop.wait(1.0):
            try:
                conn = conn or verify.connect(db_url)
                ((total, below),) = conn.execute(MOMENT_SQL).fetchall()
            except psycopg.Error:
                conn = None  # the database is being restarted on purpose
                continue
            self.count("snapshots audited")
            if total or below:
                self.books.wrong(f"mid-run the ledger summed to {total}, with {below} accounts below their floor")

    # -- the reckoning ------------------------------------------------------------

    def settle(self, db_url: str) -> list[str]:
        books = self.books
        for i, wallet_id in enumerate(self.wallet_ids):
            if (got := self.core.balance(wallet_id).amount_minor) != books.wallets[i]:
                books.problems.append(f"wallet {wallet_id} holds {got}, should hold {books.wallets[i]}")
            request = proto.encode({1: wallet_id, 2: self.pot_ids[i]})
            pot = proto.decode(self.core._ok(SAVINGS + "GetPot", request).get(1, b""))
            if (saved := proto.Money.parse(pot.get(3, b"")).amount_minor) != books.pots[i]:
                books.problems.append(f"pot of wallet {wallet_id} holds {saved}, should hold {books.pots[i]}")
        for i, merchant_id in enumerate(self.merchant_ids):
            f = self.core._ok(FUNDS + "GetMerchantBalances", proto.encode({1: merchant_id, 2: USD}))
            held, total = (proto.Money.parse(f.get(n, b"")).amount_minor for n in (3, 5))
            if (held, total) != (books.held[i], books.merchants[i]):
                books.problems.append(
                    f"merchant at {FEE_BPS[i]} bps has {total} with {held} held, "
                    f"should have {books.merchants[i]} with {books.held[i]} held"
                )
        with verify.connect(db_url) as conn:
            books.problems += verify.ledger_problems(conn)
            fees, payments = conn.execute(
                "SELECT COALESCE(sum(fee), 0)::INT8, count(*) FROM payments.payments WHERE order_id = ANY(%s::UUID[])",
                (list(books.paid),),
            ).fetchone()
            wanted = sum(fee_for(o.amount, FEE_BPS[o.merchant]) for o in books.paid.values())
            if (fees, payments) != (wanted, len(books.paid)):
                books.problems.append(f"{payments} payments with {fees} in fees, should be {len(books.paid)}, {wanted}")
            (open_requests,) = conn.execute(
                "SELECT count(*) FROM integration.idempotency_requests WHERE actor = %s AND status = 'IN_PROGRESS'",
                (self.actor,),
            ).fetchone()
            # Nobody who was told no may find the money moved anyway, by an earlier try that was still on its way.
            keys = {proto.text(proto.decode(proto.decode(r).get(1, b"")), 2) for r in self.refused}
            for operation, key in conn.execute(
                "SELECT operation, idem_key FROM integration.idempotency_requests "
                "WHERE actor = %s AND status = 'DONE' AND idem_key = ANY(%s)",
                (self.actor, sorted(keys)),
            ):
                books.problems.append(f"{operation} {key} was refused, then took effect")
            if open_requests:
                books.problems.append(f"{open_requests} requests left unfinished")
        return books.problems


MOMENT_SQL = """
SELECT COALESCE(sum(amount), 0)::INT8, count(*) FILTER (WHERE floored AND amount < 0) FROM (
  SELECT b.amount, a.non_negative AS floored
    FROM ledger.balances b JOIN ledger.ledger_accounts a ON a.id = b.ledger_account_id
  UNION ALL SELECT amount, false FROM ledger.balance_shards)
"""


def run(core: Core, db_url: str, seed: int, duration_s: float, threads: int, disrupt: str, every_s: float) -> dict:
    fuzzer = Fuzzer(core, seed, threads=threads)
    fuzzer.setup()
    fuzzer.run(duration_s, disrupt, every_s, db_url)
    problems = fuzzer.settle(db_url)
    return {"seed": seed, "actor": fuzzer.actor, "counts": dict(fuzzer.books.counts), "problems": problems}
