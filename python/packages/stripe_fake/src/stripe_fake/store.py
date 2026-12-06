"""In-memory state: objects, per-account balance transactions, events and deferred work.

Everything here is guarded by one lock held by the caller (the API layer). Request parsing, JSON
encoding, webhook signing and delivery all happen outside it, so on a free-threaded build those run
truly in parallel while state changes stay serialised and easy to reason about.
"""

import hashlib
import heapq
import itertools
from collections.abc import Callable

from .clock import Clock

_ALPHABET = "0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz"


class Store:
    def __init__(self, seed: str, clock: Clock) -> None:
        self.seed = seed
        self.clock = clock
        self.objects: dict[str, dict] = {}
        self.order: dict[str, list[str]] = {}  # object type -> ids, oldest first
        self.events: list[dict] = []
        self._counter = itertools.count(1)
        self._timers: list[tuple[int, int, Callable[[], None]]] = []
        self._timer_seq = itertools.count()
        # Effects actually applied per (account, idempotency key): replays do not count.
        self.effects: dict[str, int] = {}

    # ids are deterministic for a given seed and request order, so a scripted test sees the same ids.
    def new_id(self, prefix: str) -> str:
        n = next(self._counter)
        digest = hashlib.blake2b(f"{self.seed}:{prefix}:{n}".encode(), digest_size=16).digest()
        num = int.from_bytes(digest)
        chars = []
        for _ in range(24):
            num, r = divmod(num, 62)
            chars.append(_ALPHABET[r])
        return f"{prefix}_{''.join(chars)}"

    def add(self, kind: str, obj: dict) -> dict:
        self.objects[obj["id"]] = obj
        self.order.setdefault(kind, []).append(obj["id"])
        return obj

    def get(self, ident: str, kind: str | None = None) -> dict | None:
        obj = self.objects.get(ident)
        if obj is None or (kind and obj.get("object") != kind) or obj.get("_hidden"):
            return None
        return obj

    def all(self, kind: str) -> list[dict]:
        return [o for i in self.order.get(kind, []) if not (o := self.objects[i]).get("_hidden")]

    def at(self, due: int, fn: Callable[[], None]) -> None:
        heapq.heappush(self._timers, (due, next(self._timer_seq), fn))

    def run_due(self) -> None:
        now = self.clock.now()
        while self._timers and self._timers[0][0] <= now:
            _, _, fn = heapq.heappop(self._timers)
            fn()


def render(value):
    """A deep copy without private keys (those starting with "_"), safe to encode outside the lock."""
    if isinstance(value, dict):
        return {k: render(v) for k, v in value.items() if not k.startswith("_")}
    if isinstance(value, list):
        return [render(v) for v in value]
    return value
