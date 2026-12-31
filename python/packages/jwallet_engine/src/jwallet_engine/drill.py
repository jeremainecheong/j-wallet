"""The real program on a real disk, killed again and again while people move money.

The simulator does not cover server.py and disk.py: threads and system calls. So the same judge looks at them here.
Clients ask over real connections, the engine is killed without warning and started again, and a copier runs beside
it. At the end one block of the log is damaged by hand: the engine has to refuse to start, and to start again after a
repair from the copy.

A killed process leaves what it had written to the system. A power cut does not, and only the simulator tests that.
"""

import random
import signal
import socket
import subprocess
import sys
import threading
import time
from pathlib import Path

from . import log, wire
from .client import Client
from .disk import Folder
from .log import Position, Reader, Sizes
from .simulator.clients import Ask, People
from .simulator.judge import judge

SIZES = Sizes(segment=8 << 20)


class Program:
    """An engine or a copier, as a process of its own."""

    def __init__(self, *arguments: str):
        self.command = [sys.executable, "-m", "jwallet_engine", *arguments, "--segment", str(SIZES.segment >> 20)]
        self.start()

    def start(self) -> None:
        self.process = subprocess.Popen(self.command, stderr=subprocess.PIPE, text=True)

    def kill(self) -> str:
        self.process.send_signal(signal.SIGKILL)
        return self.process.communicate()[1]


def drill(folder: Path, seconds: float, clients: int, seed: int) -> None:
    chance = random.Random(seed)
    people = People(random.Random(seed), 100_000)
    asks: list[Ask] = []
    lock = threading.Lock()
    end = time.monotonic() + seconds
    with socket.create_server(("127.0.0.1", 0)) as free:
        port = free.getsockname()[1]

    def person(number: int) -> None:
        client = Client(port=port, patience=60)
        count = 0
        while time.monotonic() < end:
            count += 1
            with lock:
                ask = people.ask(number, count)
                asks.append(ask)
            ask.asked_at = time.monotonic_ns()
            body = client.ask(ask.kind, ask.body)
            ask.moment, ask.answers = (wire.read_holdings if ask.kind == wire.READ else wire.read_answers)(body)
            ask.answered_at = time.monotonic_ns()

    original, other = str(folder / "engine"), str(folder / "copy")
    engine = Program("serve", original, "--port", str(port), "--snapshot-every", "1")
    copier = Program("copy", other, "--port", str(port))
    threads = [threading.Thread(target=person, args=(number,)) for number in range(clients)]
    for thread in threads:
        thread.start()
    kills = 0
    while time.monotonic() < end:
        time.sleep(chance.uniform(0.2, 1.5))
        said = engine.kill()
        assert "CRITICAL" not in said, said
        engine.start()
        kills += 1
        if chance.random() < 0.3:
            copier.kill()
            copier.start()
    for thread in threads:
        thread.join()
    time.sleep(1)
    said = engine.kill() + copier.kill()
    assert "CRITICAL" not in said and "Traceback" not in said, said

    reader = Reader(Folder(original), SIZES, Position())
    plain = judge(asks, people.meant, reader)
    reader.finish()
    answered = sum(it.answered_at is not None for it in asks)
    assert answered == len(asks), "somebody never got an answer"
    print(
        f"{kills} kills, {answered:,} requests, {len(plain.told):,} journals, "
        f"{reader.position.number - 1:,} records: all right"
    )

    # One block goes bad.
    victim = chance.choice([it for it in Reader(Folder(original), SIZES, Position()) if it.requests][:-1])
    name = Path(original) / log.SEGMENT.format(victim.segment)
    with open(name, "r+b") as file:
        file.seek(victim.offset + chance.randrange(4096))
        byte = file.read(1)
        file.seek(-1, 1)
        file.write(bytes([byte[0] ^ 1]))
    for snapshot in Path(original).glob("snapshot-*"):
        snapshot.unlink()  # or the start would not look that far back
    segment = "--segment", str(SIZES.segment >> 20)
    run = [sys.executable, "-m", "jwallet_engine"]
    refused = subprocess.run(
        [*run, "serve", original, "--port", "0", *segment], capture_output=True, text=True, timeout=60
    )
    assert refused.returncode and f"record {victim.number} cannot be read" in refused.stderr, refused.stderr
    subprocess.run([*run, "repair", original, other, *segment], check=True, timeout=60)
    subprocess.run([*run, "verify", original, *segment], check=True, timeout=60)
    print(f"record {victim.number} damaged: refused to start, brought back from the copy, everything checked")
