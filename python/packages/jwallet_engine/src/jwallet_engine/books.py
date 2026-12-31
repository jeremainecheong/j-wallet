"""The rules of the money, and nothing else: no disk, no clock, no network, nothing random.

The same requests in the same order always give the same books and the same answers. Everything else rests on that:
the log holds requests, not results, and after a crash the books are made again by reading it.
"""

from . import wire
from .wire import Journal

LARGEST = 2**63 - 1


class Account:
    __slots__ = ("balance", "currency", "floor")

    def __init__(self, currency: bytes, floor: bool, balance: int = 0):
        self.currency = currency
        self.floor = floor
        self.balance = balance


class Books:
    def __init__(self) -> None:
        self.accounts: dict[bytes, Account] = {}
        # What was answered to each journal, yes or no: its stamp << 24 | the answer.
        # A no is kept too. Otherwise a late copy could go through after its sender was told that it did not.
        self.known: dict[bytes, int] = {}
        # The last record that changed anything here. Empty ones do not count: they may be dropped after a crash.
        self.moment = 0

    def apply(self, kind: int, rows: list) -> list[int]:
        """One answer for each row: a code, and the line it is about << 8."""
        return self.post(rows) if kind == wire.POST else [self.open(*row) for row in rows]

    def balances(self, ids: list[bytes]) -> list[int | None]:
        get = self.accounts.get
        return [account and account.balance for account in map(get, ids)]

    def open(self, id: bytes, currency: bytes, flags: int) -> int:
        floor = bool(flags & wire.FLOOR)
        there = self.accounts.setdefault(id, Account(currency, floor))
        return wire.APPLIED if (there.currency, there.floor) == (currency, floor) else wire.ID_REUSED

    def post(self, journals: list[Journal]) -> list[int]:
        known = self.known
        answers = []
        group: list[Journal] = []
        for journal in journals:
            group.append(journal)
            if journal.more:
                continue
            for it in group:
                if it.id in known:
                    answers += self._seen_before(group)
                    break
            else:
                culprit, answer = self._move(group)
                for number, it in enumerate(group):
                    mine = answer if number == culprit or not answer else wire.GROUP_REFUSED
                    known[it.id] = it.stamp << 24 | mine
                    answers.append(mine)
            group = []
        return answers

    def _seen_before(self, group: list[Journal]) -> list[int]:
        """At least one id is known: nothing moves. Each gets the answer it got then, and a new one is refused."""
        answers = []
        for journal in group:
            before = self.known.setdefault(journal.id, journal.stamp << 24 | wire.GROUP_REFUSED)
            answers.append(before & 0xFFFFFF if before >> 24 == journal.stamp else wire.ID_REUSED)
        return answers

    def _move(self, group: list[Journal]) -> tuple[int, int]:
        """Moves the money of a group, or none of it. Returns which journal was at fault and its answer; 0 is yes."""
        accounts = self.accounts
        moved = []
        fault = 0, 0
        for number, journal in enumerate(group):
            if journal.fault:
                fault = number, journal.fault
                break
            currency = journal.currency
            code = 0
            for line, (id, amount) in enumerate(journal.lines):
                account = accounts.get(id)
                if account is None:
                    code = wire.UNKNOWN_ACCOUNT
                elif account.currency != currency:
                    code = wire.WRONG_CURRENCY
                elif not -LARGEST <= account.balance + amount <= LARGEST:
                    code = wire.TOO_LARGE
                else:
                    account.balance += amount
                    moved.append((account, amount, number, line))
                    continue
                fault = number, code | line << 8
                break
            if code:
                break
        else:
            # Floors are looked at once everything has moved: a group counts as one step.
            for account, amount, number, line in moved:
                if account.balance < 0 and account.floor and amount < 0:
                    fault = number, wire.INSUFFICIENT_FUNDS | line << 8
                    break
            else:
                return 0, 0

        for account, amount, _, _ in moved:
            account.balance -= amount
        return fault
