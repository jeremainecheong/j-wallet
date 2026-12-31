"""Invented checks: honest people, and thieves who keep every single check harmless."""

import json
import random
import uuid
from datetime import UTC, datetime

START = 1_790_000_000_000
SECOND, MINUTE, HOUR = 1000, 60_000, 3_600_000


class World:
    def __init__(self, seed: int = 1, start: int = START):
        self.random = random.Random(seed)
        self.start = start
        self.rows: list[dict] = []

    def id(self) -> str:
        return str(uuid.UUID(int=self.random.getrandbits(128), version=4))

    def check(self, at: int, operation: str, amount: int, **row) -> dict:
        signals = {"amount": amount, "account_age_days": 200, "new_device": False, **row.pop("signals", {})}
        row = {
            "id": self.id(),
            "operation": operation,
            "action": "ALLOW",
            "enforced": True,
            "outcome": None,
            "amount": amount,
            "currency": "USD",
            "buyer_id": None,
            "merchant_id": None,
            "counterparty_id": None,
            "address_key": self.id(),
            "sale_id": None,
            "signals": signals,
            "created_at": datetime.fromtimestamp((self.start + at) / 1000, UTC).isoformat(),
            **row,
        }
        self.rows.append(row)
        return row

    def card(self, at: int, shop: str, declined: bool, amount: int = 200, **row) -> None:
        """As core writes it: first the try, and once the bank has said no, the same row again."""
        first = self.check(at, "card_payment", amount, merchant_id=shop, signals={"guest": True}, **row)
        if declined:
            self.rows.append({**first, "outcome": "DECLINED"})

    def send(self, at: int, sender: str, to: str, amount: int, *, new: bool = True, **row) -> dict:
        signals = {"new_recipient": new, "card_money_today": 0, **row.pop("signals", {})}
        return self.check(at, "transfer", amount, buyer_id=sender, counterparty_id=to, signals=signals, **row)

    def stolen(self, at: int, sender: str, to: str, amount: int = 150_00, **row) -> dict:
        return self.send(at, sender, to, amount, signals={"new_device": True}, **row)

    def topped_up(self, at: int, sender: str, to: str, amount: int = 80_00) -> dict:
        return self.send(at, sender, to, amount, signals={"card_money_today": amount, "account_age_days": 1})

    # What each pattern is for.

    def wave(self, at: int = 0, shops: int = 12) -> None:
        for n in range(shops):
            self.card(at + n * 20 * SECOND, self.id(), declined=True, amount=100 + n)

    def chain(self, at: int = 0, amount: int = 400_00) -> list[str]:
        people = [self.id() for _ in range(4)]
        for n in range(3):
            self.send(at + n * 9 * MINUTE, people[n], people[n + 1], int(amount * 0.95**n))
        return people

    def honest(self, hours: int, a_minute: int) -> None:
        """People who pay, get declined now and then, split dinners and change phones."""
        shops = [self.id() for _ in range(60)]
        people = [self.id() for _ in range(3000)]
        dice = self.random
        for n in range(hours * 60 * a_minute):
            at = n * MINUTE // a_minute
            kind = dice.random()
            person = dice.choice(people)
            if kind < 0.70:
                self.check(at, "wallet_payment", dice.randrange(300, 9000), buyer_id=person, merchant_id=dice.choice(shops))
            elif kind < 0.90:
                self.card(at, dice.choice(shops), dice.random() < 0.12, dice.randrange(300, 9000))
            else:
                new = dice.random() < 0.3
                signals = {"new_device": dice.random() < 0.03, "account_age_days": dice.randrange(400)}
                self.send(at, person, dice.choice(people), dice.randrange(500, 12000), new=new, signals=signals)

    def messages(self) -> list[str]:
        return [json.dumps({**row, "event_type": "risk.assessed", "schema_version": 1}) for row in self.rows]


def everything(seed: int) -> World:
    """Every pattern at once, among honest people."""
    world = World(seed)
    world.chain()
    world.chain(3 * MINUTE, 90_00)
    network, thief = world.id(), world.id()
    for n in range(4):
        world.stolen(n * MINUTE, world.id(), world.id(), address_key=network)
        world.topped_up(n * MINUTE, world.id(), thief)
    world.wave()
    world.honest(hours=1, a_minute=2)
    return world
