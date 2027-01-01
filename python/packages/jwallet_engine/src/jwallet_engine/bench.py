"""How fast is it? People paying at shops, over real connections, every payment on disk before it is confirmed.

A payment has three lines, as in core: from the buyer, to the shop, and our fee. Afterwards every balance is compared
with what the clients were told.
"""

import json
import multiprocessing
import os
import random
import selectors
import socket
import time
from collections import Counter

from . import wire
from .client import Client

USD = b"USD"
SHOPS, BUYERS = 200, 10_000
FEE = b"fees".ljust(16, b"\0")
FUNDS = b"funds".ljust(16, b"\0")


def shop(number: int) -> bytes:
    return b"shop" + number.to_bytes(12, "big")


def buyer(number: int) -> bytes:
    return b"buyer" + number.to_bytes(11, "big")


def prepare(client: Client) -> None:
    client.open([wire.account(it, USD, False) for it in (FEE, FUNDS, *map(shop, range(SHOPS)))])
    client.open([wire.account(buyer(it), USD, True) for it in range(BUYERS)])
    funds = [wire.journal(os.urandom(16), USD, [(FUNDS, -(10**9)), (buyer(it), 10**9)]) for it in range(BUYERS)]
    assert not any(client.post(funds))


def payments(random: random.Random, count: int, moved: Counter) -> bytes:
    rows = []
    for _ in range(count):
        amount = random.randrange(100, 10_000)
        fee = amount // 50
        lines = [(buyer(random.randrange(BUYERS)), -amount), (shop(random.randrange(SHOPS)), amount - fee), (FEE, fee)]
        rows.append(wire.journal(random.randbytes(16), USD, lines))
        for account, change in lines:
            moved[account] += change
    return b"".join(rows)


def people(address: tuple[str, int], connections: int, each: int, seconds: float, start, results) -> None:
    """One process of clients. Everybody asks again as soon as they have their answer."""
    chance = random.Random(os.urandom(8))
    selector = selectors.DefaultSelector()
    moved: Counter = Counter()

    # Made beforehand, so that making requests is not what is measured.
    def make() -> tuple[bytes, Counter]:
        change: Counter = Counter()
        return payments(chance, each, change), change

    ready = [make() for _ in range(max(2 * connections, 60_000 // each))]
    clients = []
    for _ in range(connections):
        sock = socket.create_connection(address)
        sock.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1)
        clients.append([sock, wire.Frames(1 << 24), 0.0, None])
        selector.register(sock, selectors.EVENT_READ, clients[-1])
    start.wait()
    began = time.perf_counter()
    end = began + seconds
    waits, answered = [], []

    def ask(client: list) -> None:
        body, change = ready.pop() if ready else make()
        client[3] = change
        client[2] = time.perf_counter()
        client[0].sendall(wire.frame(wire.POST, 1, body))

    for client in clients:
        ask(client)
    waiting = len(clients)
    while waiting:
        for key, _ in selector.select():
            client = key.data
            for _, _, body in client[1].feed(client[0].recv(1 << 18)):
                now = time.perf_counter()
                waits.append(now - client[2])
                answered.append(now)
                assert not any(wire.read_answers(body)[1]), "a payment was refused"
                moved.update(client[3])
                if now < end:
                    ask(client)
                else:
                    waiting -= 1
    results.put((len(waits) * each, time.perf_counter() - began, waits, moved, began, answered))


def so_far(parts: list, each: int, every: float = 0.02) -> list[int]:
    """How many payments had been confirmed after each 20 ms, for /demo/race."""
    began = min(it[4] for it in parts)
    ticks = Counter(int((at - began) / every) for it in parts for at in it[5])
    counts, total = [], 0
    for tick in range(max(ticks) + 1):
        total += ticks[tick] * each
        counts.append(total)
    return counts


def bench(
    address: tuple[str, int], connections: int, each: int, seconds: float, processes: int, times: str | None = None
) -> None:
    client = Client(*address)
    prepare(client)
    accounts = [FEE, *map(shop, range(SHOPS)), *map(buyer, range(BUYERS))]
    before = client.balances(accounts)
    start, results = multiprocessing.Barrier(processes + 1), multiprocessing.Queue()
    for _ in range(processes):
        arguments = address, connections // processes, each, seconds, start, results
        multiprocessing.Process(target=people, args=arguments, daemon=True).start()
    start.wait()
    parts = [results.get() for _ in range(processes)]
    if times:
        with open(times, "w") as file:
            json.dump({"every": 20, "counts": so_far(parts, each)}, file)
    count = sum(it[0] for it in parts)
    waits = sorted(wait for it in parts for wait in it[2])
    moved: Counter = Counter()
    for part in parts:
        moved.update(part[3])
    after = client.balances(accounts)
    wrong = sum(b + moved[id] != a for id, b, a in zip(accounts, before, after, strict=True))
    at = [1000 * waits[min(len(waits) - 1, int(len(waits) * it))] for it in (0.5, 0.99, 0.999)]
    print(
        f"{connections:>5} connections, {each:>5} at a time: {count / max(it[1] for it in parts):>9,.0f} payments/s; "
        f"wait {at[0]:.2f} / {at[1]:.2f} / {at[2]:.2f} ms (median, 99%, 99.9%); "
        f"{len(accounts):,} balances checked, {wrong} wrong"
    )
