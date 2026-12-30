"""Moves money while everything breaks, writes down what every client saw, and has verdict.py judge it.

A few wallets with little in them, so that everybody wants the same money: transfers, payments that race for one
order, refunds that race for one payment, and people looking at their balance all the time. Requests go to both
copies of core. Some answers are not waited for, some requests are sent again elsewhere, some copies are sent
seconds after everything was settled, and some clients walk away and never learn what happened.

fuzz.py asks whether two sets of books agree at the end. This asks whether anybody was told something untrue on the way.
"""

import json
import random
import threading
import time
import uuid
from collections import Counter
from concurrent.futures import ThreadPoolExecutor
from dataclasses import asdict, dataclass, field
from pathlib import Path

from . import proto, verify
from .core import FUNDS, ORDERS, REFUNDS, WALLET, Core, CoreError, Outcome, classify
from .fuzz import fee_for
from .verdict import NEVER, NO, UNKNOWN, YES, Commit, History, Op, Verdict, judge

USD = "USD"
FEE_BPS = 290


@dataclass(slots=True)
class Order:
    id: str
    shop: str
    amount: int
    wallet: str = ""  # who paid
    tries: int = 0


# Payments that arrive together share a transaction in core. This many clients who mostly pay make sure they do.
RUSH = {"wallets": 40, "threads": 120, "dearest": 150, "mix": (8, 55, 25, 12)}


@dataclass
class Torture:
    cores: list[Core]
    seed: int
    wallets: int = 8
    shops: int = 3
    threads: int = 24
    dearest: int = 500  # what an order costs at most
    mix: tuple[int, int, int, int] = (35, 18, 12, 35)  # transfers, payments, refunds, looks
    actor: str = field(default_factory=lambda: f"torture-{uuid.uuid4()}")

    def __post_init__(self) -> None:
        self.ops: list[Op] = []
        self.first: dict[str, int] = {}
        self.orders: list[Order] = []
        self.wallet_ids: list[str] = []
        self.shop_ids: list[str] = []
        self.counts: Counter = Counter()
        self.gave_up: Counter = Counter()  # answers that are neither yes, no, nor "try again"
        self.lock = threading.Lock()
        self.late = ThreadPoolExecutor(8)
        self.waiting: list = []
        self.began = time.monotonic()

    def now(self) -> float:
        return time.monotonic() - self.began

    def setup(self) -> None:
        core = self.cores[0]
        for _ in range(self.wallets):
            wallet = core.open_wallet(str(uuid.uuid4()), USD)
            core.fund_for_test(self.actor + "-setup", str(uuid.uuid4()), wallet, proto.Money(1_000, USD))
            self.wallet_ids.append(wallet)
            self.first[wallet] = 1_000
        for i in range(self.shops):
            shop = core.create_merchant(self.actor + "-setup", str(uuid.uuid4()), f"torture {i}", FEE_BPS)
            self.shop_ids.append(shop)
            self.first[shop] = 0

    # -- one request, with whatever happens to it --------------------------------------

    def ask(self, rng: random.Random, kind: str, method: str, request, moves: tuple) -> Op:
        key = str(uuid.UUID(int=rng.getrandbits(128)))
        payload = request(proto.idempotency(self.actor, key))
        op = Op(kind, key, self.now(), NEVER, UNKNOWN, moves)
        gives_up = self.now() + (rng.uniform(0.005, 0.5) if rng.random() < 0.06 else 60)
        if rng.random() < 0.08:
            self.later(rng, op, method, payload)
        while op.answer == UNKNOWN and self.now() < gives_up:
            # Sometimes too short to hear the answer, though the request arrives.
            patience = rng.choice((0.005, 0.02, 0.05)) if rng.random() < 0.12 else 4.0
            reply = rng.choice(self.cores).call(method, payload, timeout=patience)
            outcome = classify(reply)
            if outcome in (Outcome.COMMITTED, Outcome.DECLINED):
                op.answer = YES if outcome is Outcome.COMMITTED else NO
                op.end = self.now()
                self.heard(op, method, reply)
                break
            if outcome is Outcome.FAILED:  # a caller would give up here, although nobody knows what happened
                with self.lock:
                    self.gave_up[f"{method}: {reply.code_name}: {reply.message.strip()[:200]}"] += 1
            self.count("sent again")
            time.sleep(rng.uniform(0, 0.1))
        with self.lock:
            self.ops.append(op)
        if op.answer != UNKNOWN and rng.random() < 0.1:
            self.later(rng, op, method, payload)
        return op

    def later(self, rng: random.Random, op: Op, method: str, payload: bytes) -> None:
        """A copy that the network kept for a while. Its answer has to be the one everybody else got."""
        due, core = self.now() + rng.uniform(0, 6), rng.choice(self.cores)

        def send() -> None:
            time.sleep(max(0, due - self.now()))
            reply = core.call(method, payload)
            self.count("late copies")
            if classify(reply) in (Outcome.COMMITTED, Outcome.DECLINED):
                self.heard(op, method, reply)

        self.waiting.append(self.late.submit(send))

    def heard(self, op: Op, method: str, reply) -> None:
        if reply.ok:
            fields = proto.decode(reply.body)
            said = (
                YES,
                proto.text(proto.decode(fields[1]), 1) if method.startswith(REFUNDS) else proto.text(fields, 1),
            )
        else:
            said = (NO, reply.message)
        with self.lock:
            op.replies.append(said)

    def count(self, what: str) -> None:
        with self.lock:
            self.counts[what] += 1

    # -- what clients do ------------------------------------------------------------------

    def transfer(self, rng: random.Random) -> None:
        source, dest = rng.sample(self.wallet_ids, 2)
        amount = rng.randint(1, 700)
        self.ask(
            rng, "transfer", WALLET + "Transfer",
            lambda key: proto.encode({1: key, 2: source, 3: dest, 4: proto.Money(amount, USD).wire()}),
            ((source, -amount), (dest, amount)),
        )  # fmt: skip

    def pay(self, rng: random.Random) -> None:
        """An order is an account too: it is owed its price once, and what was paid may be refunded once."""
        with self.lock:
            open_orders = [o for o in self.orders[-12:] if not o.wallet and o.tries < 3]
        if open_orders and rng.random() < 0.5:
            order = rng.choice(open_orders)
        else:
            shop, amount = rng.choice(self.shop_ids), rng.randint(1, self.dearest)
            try:
                order = Order(self.create_order(shop, amount), shop, amount)
            except CoreError as e:
                with self.lock:
                    self.gave_up[str(e)[:250]] += classify(e.reply) is Outcome.FAILED
                return
            with self.lock:
                self.first |= {f"due {order.id}": amount, f"paid {order.id}": 0}
                self.orders.append(order)
        order.tries += 1
        wallet, amount = rng.choice(self.wallet_ids), order.amount
        op = self.ask(
            rng, "pay", ORDERS + "PayWithWallet",
            lambda key: proto.encode({1: key, 2: order.id, 3: wallet}),
            ((wallet, -amount), (order.shop, amount - fee_for(amount, FEE_BPS)), (f"due {order.id}", -amount),
             (f"paid {order.id}", amount)),
        )  # fmt: skip
        if op.answer == YES:
            order.wallet = wallet

    def create_order(self, shop: str, amount: int) -> str:
        return self.cores[0].create_order(self.actor + "-setup", str(uuid.uuid4()), shop, proto.Money(amount, USD))

    def refund(self, rng: random.Random) -> None:
        with self.lock:
            paid = [o for o in self.orders[-60:] if o.wallet]
        if not paid:
            return
        order = rng.choice(paid)
        amount = rng.randint(1, order.amount)
        self.ask(
            rng, "refund", REFUNDS + "CreateRefund",
            lambda key: proto.encode({1: key, 3: proto.Money(amount, USD).wire(), 4: "torture", 5: order.id}),
            ((order.shop, -amount), (order.wallet, amount), (f"paid {order.id}", -amount)),
        )  # fmt: skip

    def look(self, rng: random.Random) -> None:
        shop = rng.random() < 0.25
        account = rng.choice(self.shop_ids if shop else self.wallet_ids)
        core, start = rng.choice(self.cores), self.now()
        if shop:
            reply = core.call(FUNDS + "GetMerchantBalances", proto.encode({1: account, 2: USD}))
        else:
            reply = core.call(WALLET + "GetBalance", proto.get_balance(account))
        if not reply.ok:
            self.count("reads that failed")
            return
        value = proto.Money.parse(proto.decode(reply.body).get(5 if shop else 1, b"")).amount_minor
        op = Op("read", f"read-{start:.6f}", start, self.now(), YES, account=account, value=value)
        with self.lock:
            self.ops.append(op)

    def run(self, seconds: float) -> None:
        until, failed = self.now() + seconds, []
        moves = (self.transfer, self.pay, self.refund, self.look)

        def client(i: int) -> None:
            rng = random.Random(self.seed * 1_000_003 + i)
            try:
                while self.now() < until:
                    rng.choices(moves, self.mix)[0](rng)
            except Exception as e:  # noqa: BLE001 - a dead client must fail the run, not shorten it
                failed.append(e)
            finally:
                for core in self.cores:
                    core.close_thread_channel()

        clients = [threading.Thread(target=client, args=(i,)) for i in range(self.threads)]
        for t in clients:
            t.start()
        for t in clients:
            t.join()
        if failed:
            raise failed[0]

    # -- what the database has ---------------------------------------------------------------

    def history(self, db_url: str) -> History:
        self.late.shutdown(wait=True)
        for sent in self.waiting:
            sent.result()
        accounts = [*self.wallet_ids, *self.shop_ids]
        with verify.connect(db_url) as conn:
            asked = dict(conn.execute(REQUESTS_SQL, (self.actor,)).fetchall())
            moved: dict[str, Commit] = {}
            for journal, at, account, amount in conn.execute(JOURNALS_SQL, (accounts,)):
                commit = moved.setdefault(journal, Commit(asked.get(journal, ""), at, (), journal))
                commit.moves += ((account, amount),)
            last = {account: int(amount) for account, amount in conn.execute(BALANCES_SQL, (accounts,))}
        with self.lock:
            floored = self.first.keys() - set(self.shop_ids)
            return History(list(self.ops), list(moved.values()), dict(self.first), last, floored)


# The journal that each settled request made. A key is stored with its answer.
REQUESTS_SQL = """
SELECT COALESCE(response->>'journal_id', response->'refunds'->0->>'journal_id'), idem_key
  FROM integration.idempotency_requests WHERE actor = %s AND status = 'DONE'"""
# Journals are never updated, so the timestamp of the row is the one its transaction committed at.
JOURNALS_SQL = """
SELECT j.id::STRING, j.crdb_internal_mvcc_timestamp, a.owner_id::STRING, p.amount
  FROM ledger.ledger_accounts a
  JOIN ledger.postings p ON p.ledger_account_id = a.id
  JOIN ledger.journals j ON j.id = p.journal_id
 WHERE a.owner_id = ANY(%s::UUID[]) AND j.kind != 'test_funding'"""
BALANCES_SQL = """
SELECT a.owner_id::STRING, sum(b.amount) FROM ledger.ledger_accounts a
  JOIN (SELECT ledger_account_id, amount FROM ledger.balances
        UNION ALL SELECT ledger_account_id, amount FROM ledger.balance_shards) b ON b.ledger_account_id = a.id
 WHERE a.owner_id = ANY(%s::UUID[]) GROUP BY 1"""


def save(history: History, faults: list, path: Path) -> None:
    doc = {**asdict(history), "floored": sorted(history.floored), "faults": faults}
    for commit in doc["commits"]:
        commit["at"] = str(commit["at"])
    path.write_text(json.dumps(doc))


def load(path: Path) -> History:
    from decimal import Decimal

    doc = json.loads(path.read_text())
    ops = [Op(**{**op, "moves": _pairs(op["moves"]), "replies": _pairs(op["replies"], list)}) for op in doc["ops"]]
    commits = [Commit(c["key"], Decimal(c["at"]), _pairs(c["moves"]), c["id"]) for c in doc["commits"]]
    return History(ops, commits, doc["first"], doc["last"], set(doc["floored"]))


def _pairs(rows: list, kind=tuple):
    return kind(tuple(row) for row in rows)


def run(cores: list[Core], db_url: str, seed: int, seconds: float, threads: int, nemesis=None, keep: Path | None = None,
        books: bool = True, rush: bool = False):  # fmt: skip
    torture = Torture(cores, seed, **({"threads": threads} | (RUSH if rush else {})))
    torture.setup()
    if books:
        with verify.connect(db_url) as conn:
            before = verify.unexplained(conn)
    breaking = threading.Thread(target=nemesis.run, args=(seconds, torture.now)) if nemesis else None
    if breaking:
        breaking.start()
    try:
        torture.run(seconds)
    finally:
        if breaking:
            breaking.join()
            nemesis.heal()
    history = torture.history(db_url)
    faults = nemesis.log if nemesis else []
    if keep:
        save(history, faults, keep)
    verdict = judge(history)
    verdict.problems += [f"told to give up {times} times: {answer}" for answer, times in (+torture.gave_up).items()]
    if books:
        with verify.connect(db_url) as conn:
            verdict.problems += verify.ledger_problems(conn)
            after = verify.unexplained(conn)
        verdict.problems += [f"{after[a]} in {a} has no reason" for a in after if after[a] != before.get(a, 0)]
    return verdict, {"seed": seed, "seconds": seconds, "faults": during(history, faults), **torture.counts}


def during(history: History, faults: list[tuple[float, float, str]]) -> list[dict]:
    """What was broken, and how many got their answer meanwhile."""
    ends = [op.end for op in history.ops if op.end != NEVER]
    return [
        {"what": what, "seconds": round(to - since, 1), "answered": sum(since <= end <= to for end in ends)}
        for since, to, what in faults
    ]


def markdown(verdict: Verdict, facts: dict) -> str:
    lines = [f"## Torture, seed {facts['seed']}: {'nothing wrong' if verdict.ok else 'WRONG'}", ""]
    lines += [f"- {number:,} {what}" for what, number in verdict.checked.items()]
    lines += [f"- {facts.get(what, 0):,} {what}" for what in ("sent again", "late copies", "reads that failed")]
    if facts["faults"]:
        lines += ["", "| what was broken | seconds | answers meanwhile |", "| --- | ---: | ---: |"]
        lines += [f"| {f['what']} | {f['seconds']} | {f['answered']:,} |" for f in facts["faults"]]
    lines += [f"- WRONG: {problem}" for problem in verdict.problems[:40]]
    return "\n".join(lines)
