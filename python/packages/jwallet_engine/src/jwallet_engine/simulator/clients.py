"""What the people in the simulated world want. They have little money and much bad luck: there mistakes happen."""

from dataclasses import dataclass, field
from random import Random

from .. import wire


@dataclass(frozen=True)
class Move:
    """A journal as its sender meant it, not as bytes: the judge works with these."""

    id: bytes
    currency: str
    lines: tuple[tuple[bytes, int], ...]


@dataclass(eq=False)
class Ask:
    """One request, from the first try to the answer."""

    client: int
    number: int
    kind: int
    body: bytes
    meant: list  # POST: groups of Moves. OPEN: (id, currency, floor). READ: ids
    asked_at: int = 0
    answered_at: int | None = None
    moment: int = 0
    answers: list = field(default_factory=list)


class People:
    def __init__(self, random: Random, longest: int):
        self.random = random
        self.longest = longest
        self.accounts = [(self._id(), "USD", False)]
        self.accounts += [(self._id(), "USD", True) for _ in range(random.randint(2, 6))]
        self.accounts += [(self._id(), "SGD", False), (self._id(), "SGD", True)]
        self.wallets = [id for id, currency, floor in self.accounts if floor and currency == "USD"]
        self.sent: list[list[Move]] = []
        self.meant: dict[tuple[int, bytes], list] = {}  # by the bytes that were sent

    def _id(self) -> bytes:
        return self.random.randbytes(16)

    def ask(self, client: int, number: int) -> Ask:
        chance = self.random.random()
        if number == 1 or chance < 0.04:
            kind, meant = wire.OPEN, self._opening()
            body = b"".join(wire.account(id, currency.encode(), floor) for id, currency, floor in meant)
        elif chance < 0.3:
            kind, meant = wire.READ, [it[0] for it in self.accounts] + [self._id()]
            body = b"".join(meant)
        else:
            kind, meant = wire.POST, self._groups()
            body = b"".join(_bytes(group) for group in meant)
        self.meant[kind, body] = meant
        return Ask(client, number, kind, body, meant)

    def _opening(self) -> list[tuple[bytes, str, bool]]:
        some = self.random.sample(self.accounts, self.random.randint(1, len(self.accounts)))
        if self.random.random() < 0.05:  # the same id for another kind of account
            id, currency, floor = some[0]
            some[0] = id, currency, not floor
        return some

    def _groups(self) -> list[list[Move]]:
        random = self.random
        groups = []
        size = 0
        # Now and then a request so long that few fit into a file of the log.
        for _ in range(random.choice((1, 1, 1, 2, 3, 30))):
            chance = random.random()
            if self.sent and chance < 0.08:
                group = random.choice(self.sent)  # once more, perhaps years later
            else:
                group = [self._move() for _ in range(random.choice((1, 1, 1, 2, 3)))]
                if self.sent and chance < 0.12:  # an id that was used before, by mistake
                    used = random.choice(random.choice(self.sent)).id
                    group[-1] = Move(used, group[-1].currency, group[-1].lines)
            size += len(_bytes(group))
            if size > self.longest:
                break
            self.sent.append(group)
            groups.append(group)
        return groups

    def _move(self) -> Move:
        random = self.random
        bank = self.accounts[0][0]
        amount = random.randint(1, 100)
        chance = random.random()
        if chance < 0.3:
            lines = [(bank, -amount), (random.choice(self.wallets), amount)]
        elif chance < 0.88:
            payer, shop = random.sample(self.wallets, 2)
            fee = random.randint(0, amount - 1)
            lines = [(payer, -amount), (shop, amount - fee)] + ([(bank, fee)] if fee else [])
        else:
            lines = random.choice(
                (
                    [(bank, -amount), (self.wallets[0], amount + 1)],
                    [(bank, -amount)],
                    [(bank, 0), (self.wallets[0], 0)],
                    [(bank, -amount), (self._id(), amount)],
                    [(bank, -amount), (self.accounts[-1][0], amount)],
                    [(bank, 1 - 2**63), (self.accounts[-2][0], 2**63 - 1)],
                    [(bank, 1 - 2**63), (self.wallets[0], 2**63 - 1)],
                    [],
                )
            )
        return Move(self._id(), "USD", tuple(lines))


def _bytes(group: list[Move]) -> bytes:
    last = len(group) - 1
    return b"".join(
        wire.journal(it.id, it.currency.encode(), list(it.lines), more=number < last) for number, it in enumerate(group)
    )
