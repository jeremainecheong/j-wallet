"""Fake time. Object timestamps use it; webhook signatures use real time, since receivers check those
against their own wall clock."""

import time
from collections.abc import Iterator
from contextlib import contextmanager

PIN_HEADER = "Stripe-Fake-Now"


class Clock:
    def __init__(self) -> None:
        self.offset = 0
        self._pinned: int | None = None
        # While history is being written, only pinned calls let due work happen: by today's clock, a hold
        # placed in June would expire before June is over.
        self.resting = False

    @property
    def runs(self) -> bool:
        return self._pinned is not None or not self.resting

    def now(self) -> int:
        return int(time.time()) + self.offset if self._pinned is None else self._pinned

    def advance(self, seconds: int) -> int:
        if seconds < 0:
            raise ValueError("the clock only moves forward")
        self.offset += seconds
        return self.now()

    @contextmanager
    def pinned(self, at: int | None) -> Iterator[None]:
        """Run one call as if it were ``at`` (unix seconds), so history can be written in the past.

        Callers hold the API lock, so no other request sees the pinned time. None leaves the clock alone.
        """
        self._pinned = at
        try:
            yield
        finally:
            self._pinned = None
