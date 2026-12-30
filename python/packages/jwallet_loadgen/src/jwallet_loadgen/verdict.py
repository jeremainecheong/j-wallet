"""Was the money ever wrong? Judges a recorded history of a run, in the manner of Jepsen.

The history holds what every client asked, when it asked, when it had an answer and what the answer was, and
what the database committed, in the order in which it says it did. Everything here is arithmetic on those two lists,
so it does not matter what was broken while they were made, nor how jwallet works inside.

What has to hold:

- Nobody was told yes for something that is not in the books, or no for something that is. Nothing moved twice, or
  without having been asked for, and what moved is exactly what was asked for.
- All copies of a request got the same answer.
- Replayed in the database's order, no wallet goes below zero, no order is paid twice or refunded beyond its price,
  and the last balance is the one in the database.
- That order agrees with the clients' clock: what was confirmed before something else on the same account was asked
  comes first.
- Every balance that somebody read was the true one at some moment while they waited, and no later read shows an
  older one. Every refusal was right at some moment while they waited.

Together these say the run was strictly serializable on each account: as if every request had happened at one instant
between question and answer. In general finding such an order is hard (NP-complete). Here the database hands us its
own, and a wrong one does not pass, so checking takes about n log n steps.

Between accounts that share nothing CockroachDB promises a little less: two unrelated payments, one after the other,
may get timestamps the other way round ("causal reverse"). No balance can be wrong because of it. They are counted.
"""

import heapq
import math
from bisect import bisect_left
from collections import defaultdict
from collections.abc import Iterable
from dataclasses import dataclass, field

YES, NO, UNKNOWN = "yes", "no", "unknown"
NEVER = math.inf


@dataclass(slots=True)
class Op:
    """One thing a client wanted. Times are seconds on one clock that all clients share."""

    kind: str  # transfer, pay, refund or read
    key: str
    start: float  # when its first copy was sent
    end: float  # when the client had an answer; NEVER if it had none
    answer: str
    moves: tuple[tuple[str, int], ...] = ()  # (account, amount) if it goes through; only what must be checked
    account: str = ""  # reads: whose balance
    value: int = 0  # reads: what it was said to be
    replies: list[tuple[str, str]] = field(default_factory=list)  # every answer to every copy: (yes or no, id)


@dataclass(slots=True)
class Commit:
    key: str  # the request it was made for; "" if there is none
    at: float  # the database's timestamp: only the order counts, never compared with a client's clock
    moves: tuple[tuple[str, int], ...]
    id: str = ""


@dataclass(slots=True)
class History:
    ops: list[Op]
    commits: list[Commit]
    first: dict[str, int]  # what each account held before the run
    last: dict[str, int]  # what the database says it holds after it
    floored: set[str]  # accounts that may not go below zero; journals on these queue for a lock


@dataclass(slots=True)
class Verdict:
    problems: list[str] = field(default_factory=list)
    checked: dict[str, int] = field(default_factory=dict)

    @property
    def ok(self) -> bool:
        return not self.problems


class Account:
    """What one account held, version by version, and which versions a client could have met."""

    def __init__(self, first: int):
        self.values = [first]
        self.lows = [first]  # the least it may have held inside the transaction that made each version
        self.writes: list[tuple[float, float, int]] = []  # (start, end, version it made)
        self.by_value: dict[int, list[int]] = defaultdict(list)
        self.by_value[first].append(0)

    def write(self, ops: list[Op], amount: int, taken: int) -> None:
        self.lows.append(self.values[-1] + taken)
        self.values.append(self.values[-1] + amount)
        version = len(self.values) - 1
        self.by_value[self.values[-1]].append(version)
        self.writes += [(op.start, op.end, version) for op in ops]

    def close(self) -> None:
        self.ends = sorted((end, version) for _, end, version in self.writes)
        self.newest = _running(max, [v for _, v in self.ends])
        self.starts = sorted((start, version) for start, _, version in self.writes)
        self.oldest = _running(min, [v for _, v in reversed(self.starts)])[::-1]

    def window(self, start: float, end: float) -> tuple[int, int]:
        """The oldest and the newest version that somebody asking from start to end may have met."""
        before = bisect_left(self.ends, (start, -1))
        after = bisect_left(self.starts, (end, len(self.values)))
        return (
            self.newest[before - 1] if before else 0,
            self.oldest[after] - 1 if after < len(self.starts) else len(self.values) - 1,
        )


def _running(pick, values: Iterable[int]) -> list[int]:
    out: list[int] = []
    for value in values:
        out.append(pick(out[-1], value) if out else value)
    return out


def judge(history: History) -> Verdict:
    verdict = Verdict()
    asked = {op.key: op for op in history.ops if op.kind != "read"}
    _answers(history, asked, verdict)
    accounts = _replay(history, asked, verdict)
    _refusals(history, accounts, verdict)
    _reads(history, accounts, verdict)
    return verdict


def _answers(history: History, asked: dict[str, Op], verdict: Verdict) -> None:
    wrong = verdict.problems.append
    done: dict[str, Commit] = {}
    real = history.last.keys()
    for commit in history.commits:
        op = asked.get(commit.key)
        if op is None:
            wrong(f"nobody asked for what journal {commit.id} moved: {commit.moves}")
        elif commit.key in done:
            wrong(f"doubled: {op.kind} {op.key} moved money twice, in {done[commit.key].id} and {commit.id}")
        elif sorted(commit.moves) != sorted(m for m in op.moves if m[0] in real):
            wrong(f"{op.kind} {op.key} asked for {op.moves} but moved {commit.moves}")
        done.setdefault(commit.key, commit)
    for op in asked.values():
        if op.answer == YES and op.key not in done:
            wrong(f"lost: {op.kind} {op.key} was confirmed and is not in the books")
        if op.answer == NO and op.key in done:
            wrong(f"{op.kind} {op.key} was refused, and went through all the same")
        if len(set(op.replies)) > 1:
            wrong(f"{op.kind} {op.key} got different answers: {sorted(set(op.replies))}")
    kinds = [op.answer for op in asked.values()]
    verdict.checked |= {
        "confirmed": kinds.count(YES),
        "refused": kinds.count(NO),
        "never answered": kinds.count(UNKNOWN),
        "never answered, went through": sum(op.answer == UNKNOWN and op.key in done for op in asked.values()),
        "copies answered": sum(len(op.replies) for op in asked.values()),
    }


def _replay(history: History, asked: dict[str, Op], verdict: Verdict) -> dict[str, Account]:
    wrong = verdict.problems.append
    accounts: dict[str, Account] = {name: Account(amount) for name, amount in history.first.items()}
    together: dict[float, list[Commit]] = defaultdict(list)
    for commit in history.commits:
        together[commit.at].append(commit)
    latest_start: dict[str, tuple[float, Op]] = {}  # among what is earlier in the database's order
    latest_of_all: tuple[float, Op] | None = None
    reversed_pairs = 0
    # What has one timestamp is one transaction, or shares nothing: nobody can see the middle of it.
    for at in sorted(together):
        ops = [asked[c.key] for c in together[at] if c.key in asked]
        for op in ops:
            if latest_of_all and op.end < latest_of_all[0]:
                reversed_pairs += 1
            for name, _ in op.moves:
                if name in history.floored and name in latest_start and op.end < latest_start[name][0]:
                    later = latest_start[name][1]
                    wrong(
                        f"out of order on {name}: {op.kind} {op.key} was confirmed before {later.kind} {later.key} "
                        "was sent, but comes after it in the books"
                    )
        net: dict[str, int] = defaultdict(int)
        taken: dict[str, int] = defaultdict(int)  # a batch may refuse somebody before others in it pay in
        touching: dict[str, list[Op]] = defaultdict(list)
        for op in ops:
            for name, amount in op.moves:
                net[name] += amount
                taken[name] += min(amount, 0)
                touching[name].append(op)
        for name, amount in net.items():
            accounts[name].write(touching[name], amount, taken[name])
            if name in history.floored and accounts[name].values[-1] < 0:
                wrong(f"{name} fell to {accounts[name].values[-1]} with {', '.join(op.key for op in touching[name])}")
        for op in ops:
            if latest_of_all is None or op.start > latest_of_all[0]:
                latest_of_all = (op.start, op)
            for name, _ in op.moves:
                if name not in latest_start or op.start > latest_start[name][0]:
                    latest_start[name] = (op.start, op)
    for name, account in accounts.items():
        account.close()
        if name in history.last and account.values[-1] != history.last[name]:
            wrong(f"{name} holds {history.last[name]}, but everything that happened adds up to {account.values[-1]}")
    verdict.checked |= {
        "commits replayed": len(history.commits),
        "of them in one transaction with others": sum(len(some) for some in together.values() if len(some) > 1),
        "in the largest transaction": max(map(len, together.values()), default=0),
        "unrelated pairs in reverse": reversed_pairs,
    }
    return accounts


def _refusals(history: History, accounts: dict[str, Account], verdict: Verdict) -> None:
    for op in history.ops:
        if op.answer != NO:
            continue
        for name, amount in op.moves:
            if amount < 0 and name in history.floored:
                low, high = accounts[name].window(op.start, op.end)
                held = accounts[name].values[low : high + 1] + accounts[name].lows[low + 1 : high + 1]
                if min(held, default=NEVER) < -amount:
                    break
        else:
            verdict.problems.append(f"{op.kind} {op.key} was refused, though at no moment was anything short")


def _reads(history: History, accounts: dict[str, Account], verdict: Verdict) -> None:
    reads = sorted((op for op in history.ops if op.kind == "read" and op.answer == YES), key=lambda op: op.start)
    seen: dict[str, int] = defaultdict(int)  # the newest version that a finished read has shown
    finished: list[tuple[float, str, int]] = []
    for read in reads:
        while finished and finished[0][0] < read.start:
            _, name, version = heapq.heappop(finished)
            seen[name] = max(seen[name], version)
        account = accounts[read.account]
        low, high = account.window(read.start, read.end)
        versions = account.by_value.get(read.value, [])
        # The oldest that fits leaves the most room for the reads that follow, so trying it is enough.
        at = bisect_left(versions, max(low, seen[read.account]))
        if at < len(versions) and versions[at] <= high:
            heapq.heappush(finished, (read.end, read.account, versions[at]))
        elif not versions:
            verdict.problems.append(f"{read.account} was said to hold {read.value}, which it never did")
        else:
            stale = "an old balance" if versions[0] < max(low, seen[read.account]) else "a balance from the future"
            verdict.problems.append(f"{read.account} was said to hold {read.value}, {stale} (read {read.key})")
    verdict.checked["balances read"] = len(reads)
