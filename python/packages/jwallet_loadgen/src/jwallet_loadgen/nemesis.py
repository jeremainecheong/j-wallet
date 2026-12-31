"""Breaks a running copy of jwallet on purpose, one thing at a time, and puts it right again.

It works on the three database servers and two copies of core of `make copies` (test/recovery/copies_drill.sh).
Needs Docker and root on the same machine: servers are cut off with iptables inside their own network
namespace, and get a wrong clock by the trick in skew.py.
"""

import json
import os
import random
import shlex
import subprocess
import threading
import time
from collections.abc import Callable, Iterable
from contextlib import suppress

from .skew import Skew

SERVERS = {n: f"jwallet-copies-db-{n}-1" for n in (1, 2, 3)}
ADDRESS = {n: f"172.30.77.1{n}" for n in SERVERS}
FRONT = "172.30.77.1"  # this machine, as the servers see it


def sh(*command: str, check: bool = True) -> str:
    done = subprocess.run(command, capture_output=True, text=True)
    if check and done.returncode:
        raise RuntimeError(f"{shlex.join(command)}: {done.stderr.strip() or done.stdout.strip()}")
    return done.stdout


class Nemesis:
    servers = SERVERS
    KINDS = ("kill_core", "freeze_core", "kill_database", "freeze_database", "cut_off", "cut_one_way", "cut_from_core",
             "bend_clock", "break_clock")  # fmt: skip
    LASTS = (4, 9)  # seconds, each of them

    def __init__(self, stack: str, kinds: list[str], rng: random.Random):
        self.stack = shlex.split(stack)  # what starts and kills core, as test/stress/stack.sh does
        self.rng = rng
        self.kinds = kinds
        self.log: list[tuple[float, float, str]] = []  # (from, to, what)
        self.clocks: dict[int, tuple[int, Skew]] = {}

    # -- each of these breaks something and returns how to put it right ----------

    def kill_core(self) -> tuple[str, Callable[[], None]]:
        """Dies between any two steps, also after a commit and before the answer."""
        name = self.rng.choice(("core", "core-2"))
        sh(*self.stack, "--kill", name)
        return f"{name} killed", lambda: sh(*self.stack, name)

    def freeze_core(self) -> tuple[str, Callable[[], None]]:
        """Stops in the middle of what it does and carries on later, as if no time had passed."""
        name = self.rng.choice(("core", "core-2"))
        sh(*self.stack, "--signal", "STOP", name)
        return f"{name} frozen", lambda: sh(*self.stack, "--signal", "CONT", name)

    def kill_database(self) -> tuple[str, Callable[[], None]]:
        n = self.rng.choice(list(self.servers))
        sh("docker", "kill", self.servers[n])
        return f"database {n} killed", lambda: sh("docker", "start", self.servers[n])

    def freeze_database(self) -> tuple[str, Callable[[], None]]:
        n = self.rng.choice(list(self.servers))
        sh("docker", "pause", self.servers[n])
        return f"database {n} frozen", lambda: sh("docker", "unpause", self.servers[n])

    def cut_off(self) -> tuple[str, Callable[[], None]]:
        """One server cannot reach the other two, but core still reaches all three."""
        n = self.rng.choice(list(self.servers))
        for peer in self.servers.keys() - {n}:
            self._drop(n, ADDRESS[peer])
        return f"database {n} cut off from the others", lambda: self._undrop(n)

    def cut_one_way(self) -> tuple[str, Callable[[], None]]:
        """One server does not hear a second one, which still hears it."""
        n, peer = self.rng.sample(list(self.servers), 2)
        self._drop(n, ADDRESS[peer])
        return f"database {n} deaf to {peer}", lambda: self._undrop(n)

    def cut_from_core(self) -> tuple[str, Callable[[], None]]:
        """Core cannot reach one server any more, in the middle of whatever it was doing there."""
        n = self.rng.choice(list(self.servers))
        self._drop(n, FRONT)
        return f"database {n} out of core's reach", lambda: self._undrop(n)

    def bend_clock(self) -> tuple[str, Callable[[], None]]:
        """Within what CockroachDB is set up to bear: 500 ms between any two servers."""
        n, offset = self.rng.choice(list(self.servers)), self.rng.choice((-350, -200, 200, 350))
        clock = self._clock(n)
        clock.set(offset)
        return f"clock of database {n} off by {offset} ms", lambda: self._quietly(clock.set, 0)

    def break_clock(self) -> tuple[str, Callable[[], None]]:
        """Far beyond it, jumping to and fro. The server should notice and stop itself."""
        n = self.rng.choice(list(self.servers))
        clock, stop = self._clock(n), threading.Event()

        def jump() -> None:
            while not stop.wait(0.2):
                self._quietly(clock.set, self.rng.uniform(-5_000, 5_000))

        thread = threading.Thread(target=jump)
        thread.start()

        def heal() -> None:
            stop.set()
            thread.join()
            self._quietly(clock.set, 0)

        return f"clock of database {n} jumping by up to 5 s", heal

    # -- running --------------------------------------------------------------------

    def run(self, seconds: float, now: Callable[[], float]) -> None:
        """Goes through all kinds in a random order, again and again, with quiet moments in between."""
        until, queue = time.monotonic() + seconds, []
        while True:
            time.sleep(self.rng.uniform(1.5, 3))
            lasts = self.rng.uniform(*self.LASTS)
            if time.monotonic() + lasts > until:
                return
            queue = queue or self.rng.sample(self.kinds, len(self.kinds))
            began = now()
            what, heal = getattr(self, queue.pop())()
            try:
                time.sleep(lasts)
            finally:
                heal()
                self.revive()
            self.log.append((began, now(), what))

    def revive(self) -> None:
        """A server that stopped by itself, as it must when its clock is wrong, is started again."""
        for n, name in self.servers.items():
            if not self._running(n):
                sh("docker", "start", name)

    def heal(self) -> None:
        """Everything back to normal, whatever state an interrupted run left it in."""
        for n, name in self.servers.items():
            sh("docker", "unpause", name, check=False)
            sh("docker", "start", name)
            self._undrop(n)
        self.right_clocks()

    def right_clocks(self) -> None:
        for _, clock in self.clocks.values():
            self._quietly(clock.set, 0)

    # -- helpers ----------------------------------------------------------------------

    def pid(self, container: str) -> int:
        return int(json.loads(sh("docker", "inspect", container))[0]["State"]["Pid"])

    def _running(self, n: int) -> bool:
        return bool(json.loads(sh("docker", "inspect", self.servers[n]))[0]["State"]["Running"])

    def _drop(self, n: int, source: str) -> None:
        sh("nsenter", "-t", str(self.pid(self.servers[n])), "-n", "iptables", "-A", "INPUT", "-s", source, "-j", "DROP")

    def _undrop(self, n: int) -> None:
        if self._running(n):
            sh("nsenter", "-t", str(self.pid(self.servers[n])), "-n", "iptables", "-F", "INPUT")

    def _clock(self, n: int) -> Skew:
        pid = self.pid(self.servers[n])
        if self.clocks.get(n, (0, None))[0] != pid:  # a new process has the real clock again
            self.clocks[n] = (pid, Skew(pid))
        return self.clocks[n][1]

    @staticmethod
    def _quietly(change: Callable[[float], None], milliseconds: float) -> None:
        with suppress(OSError):  # the server has stopped itself, and its clock with it
            change(milliseconds)


KINDS = list(Nemesis.KINDS)


def possible(servers: Iterable[str] = SERVERS.values(), start: str = "make copies") -> str:
    """Why this machine cannot do it, or nothing."""
    if os.geteuid():
        return "breaking the network and the clocks needs root"
    if any(not sh("docker", "ps", "-q", "-f", f"name={name}", check=False).strip() for name in servers):
        return f"the database servers are not running; start them with {start}"
    return ""
