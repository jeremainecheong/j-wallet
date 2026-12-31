"""Was anybody told something that is not true?

Gets what every client asked and heard, and the log. Works the books out again in the simplest way there is, sharing
no code with books.py, and from what the clients meant, not from the bytes they sent. Then:

    whatever was answered is in the log, in the record the answer names, and the answer is the right one
    nothing is in the log that nobody asked for
    who asks after somebody else has heard an answer sees at least what that answer said (strict serializability)
    no wallet is ever below zero, and all money together is always zero
"""

from collections import defaultdict
from collections.abc import Iterable

from .. import wire
from ..log import Record
from .clients import Ask, Move


class Wrong(Exception):
    """The engine did something it must never do."""


class Plain:
    """The books, written to be obviously right."""

    def __init__(self) -> None:
        self.accounts: dict[bytes, tuple[str, bool]] = {}
        self.balances: dict[bytes, int] = {}
        self.told: dict[bytes, tuple[Move, tuple, int]] = {}

    def open(self, id: bytes, currency: str, floor: bool) -> int:
        self.balances.setdefault(id, 0)
        return wire.APPLIED if self.accounts.setdefault(id, (currency, floor)) == (currency, floor) else wire.ID_REUSED

    def group(self, group: list[Move]) -> list[int]:
        # Whether more journals follow is part of what a journal is.
        shapes = [(move, number < len(group) - 1) for number, move in enumerate(group)]
        if any(move.id in self.told for move in group):
            answers = []
            for shape in shapes:
                before, answer = self.told.setdefault(shape[0].id, (shape, wire.GROUP_REFUSED))
                answers.append(answer if before == shape else wire.ID_REUSED)
            return answers

        after, culprit, code = self._after(group)
        if code:
            answers = [code if number == culprit else wire.GROUP_REFUSED for number in range(len(group))]
        else:
            answers = [wire.APPLIED] * len(group)
            self.balances = after
        for shape, answer in zip(shapes, answers, strict=True):
            self.told.setdefault(shape[0].id, (shape, answer))
        return answers

    def _after(self, group: list[Move]) -> tuple[dict[bytes, int], int, int]:
        """The balances after the group, or which move is at fault and why."""
        after = dict(self.balances)
        for number, move in enumerate(group):
            if len(move.lines) < 2:
                return {}, number, wire.TOO_FEW_LINES
            for line, (_, amount) in enumerate(move.lines):
                if amount == 0:
                    return {}, number, wire.ZERO_AMOUNT + 256 * line
            if sum(amount for _, amount in move.lines) != 0:
                return {}, number, wire.UNBALANCED
            for line, (id, amount) in enumerate(move.lines):
                if id not in self.accounts:
                    return {}, number, wire.UNKNOWN_ACCOUNT + 256 * line
                if self.accounts[id][0] != move.currency:
                    return {}, number, wire.WRONG_CURRENCY + 256 * line
                after[id] += amount
                if abs(after[id]) >= 2**63:
                    return {}, number, wire.TOO_LARGE + 256 * line
        for number, move in enumerate(group):
            for line, (id, amount) in enumerate(move.lines):
                if amount < 0 and after[id] < 0 and self.accounts[id][1]:
                    return {}, number, wire.INSUFFICIENT_FUNDS + 256 * line
        return after, 0, 0

    def check(self, number: int) -> None:
        totals: dict[str, int] = defaultdict(int)
        for id, balance in self.balances.items():
            currency, floor = self.accounts[id]
            totals[currency] += balance
            if floor and balance < 0:
                raise Wrong(f"after record {number} a wallet holds {balance}")
        if any(totals.values()):
            raise Wrong(f"after record {number} all accounts together hold {dict(totals)}, not zero")


def judge(asks: list[Ask], meant: dict[tuple[int, bytes], list], records: Iterable[Record]) -> Plain:
    """Raises Wrong. Returns the books as they should be at the end."""
    answered = [it for it in asks if it.answered_at is not None]
    by_moment: dict[int, list[Ask]] = defaultdict(list)
    for ask in answered:
        by_moment[ask.moment].append(ask)

    plain = Plain()
    last = 0
    for ask in by_moment.pop(0, []):
        _compare(ask, None, plain)
    for record in records:
        last = record.number
        right: dict[tuple[int, bytes], list[int]] = {}
        for kind, body in record.requests:
            if (kind, body) not in meant:
                raise Wrong(f"record {last} holds a request nobody made")
            rows = meant[kind, body]
            if kind == wire.POST:
                codes = [code for group in rows for code in plain.group(group)]
            else:
                codes = [plain.open(*row) for row in rows]
            right[kind, body] = codes  # twice in one record: the same answers
        plain.check(last)
        for ask in by_moment.pop(last, []):
            _compare(ask, right, plain)
    if by_moment:
        lost = min(by_moment)
        raise Wrong(f"client {by_moment[lost][0].client} got an answer from record {lost}, but the log ends at {last}")
    _in_order(answered)
    return plain


def _compare(ask: Ask, right: dict[tuple[int, bytes], list[int]] | None, plain: Plain) -> None:
    who = f"request {ask.number} of client {ask.client}, answered from record {ask.moment}"
    if ask.kind == wire.READ:
        balances = [plain.balances.get(id) for id in ask.meant]
        if ask.answers != balances:
            raise Wrong(f"{who}: was shown {ask.answers}, but it was {balances}")
        return
    expected = (right or {}).get((ask.kind, ask.body))
    if expected is None:
        raise Wrong(f"{who}: that record knows nothing of it")
    if ask.answers != expected:
        raise Wrong(f"{who}: was told {_names(ask.answers)}, but it is {_names(expected)}")


def _names(codes: list[int]) -> str:
    return ", ".join(wire.NAMES[code & 0xFF] for code in codes)


def _in_order(answered: list[Ask]) -> None:
    """Time in the log agrees with time in the world."""
    by_answer = sorted(answered, key=lambda it: it.answered_at)
    seen = 0
    at = 0
    for ask in sorted(answered, key=lambda it: it.asked_at):
        while by_answer[at].answered_at < ask.asked_at:
            seen = max(seen, by_answer[at].moment)
            at += 1
        if ask.moment < seen + (ask.kind != wire.READ):
            raise Wrong(
                f"request {ask.number} of client {ask.client} was answered from record {ask.moment}, "
                f"but before it was sent somebody had already heard from record {seen}"
            )
