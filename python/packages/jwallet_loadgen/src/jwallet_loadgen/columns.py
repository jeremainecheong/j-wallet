"""Tables as CSV, a few hundred thousand rows at a time, without a Python object for each value.

Every column is a matrix of characters, one line for each row, and a table is its columns side by side. That works
because a column's values all take the same room: ids do, times do, and numbers are filled up with spaces.
"""

from functools import cache
from hashlib import blake2b

import numpy as np

DAY = 86_400
_HEX = np.array([list(f"{b:02x}".encode()) for b in range(256)], np.uint8)
_DIGITS = np.array([list(f"{n:04}".encode()) for n in range(10_000)], np.uint8)
_TENS = 10 ** np.arange(1, 16, dtype=np.int64)


def mix(numbers: np.ndarray, salt: str) -> np.ndarray:
    """64 random-looking bits for each number, always the same ones (splitmix64)."""
    x = np.asarray(numbers).astype(np.uint64) * np.uint64(0x9E3779B97F4A7C15) + np.uint64(_salt(salt)[0])
    return _scramble(x)


def chance(numbers: np.ndarray, salt: str) -> np.ndarray:
    """The same as a number from 0 to 1."""
    return (mix(numbers, salt) >> np.uint64(11)).astype(np.float64) / (1 << 53)


def _scramble(x: np.ndarray) -> np.ndarray:
    x = (x ^ (x >> np.uint64(30))) * np.uint64(0xBF58476D1CE4E5B9)
    x = (x ^ (x >> np.uint64(27))) * np.uint64(0x94D049BB133111EB)
    return x ^ (x >> np.uint64(31))


@cache
def _salt(name: str) -> tuple[int, int]:
    digest = blake2b(name.encode(), digest_size=16).digest()
    return int.from_bytes(digest[:8]), int.from_bytes(digest[8:])


def ids(kind: str, numbers: np.ndarray) -> np.ndarray:
    """A version 4 UUID for each number, as 32 hex digits. Different kinds never share one."""
    first = mix(numbers, kind)
    second = _scramble(first ^ np.uint64(_salt(kind)[1]))
    raw = np.stack([first, second], axis=1).view(np.uint8).reshape(-1, 16)
    raw[:, 6] = raw[:, 6] & 0x0F | 0x40
    raw[:, 8] = raw[:, 8] & 0x3F | 0x80
    return _HEX[raw].reshape(-1, 32)


def line(kind: str, leg: int, numbers: np.ndarray) -> np.ndarray:
    """The id of a journal's line: the journal's, ending in the line's number, as Ledger::Book makes them."""
    found = ids(kind, numbers)
    found[:, 28:] = np.frombuffer(b"%04x" % leg, np.uint8)
    return found


def fixed(digits: list[str]) -> np.ndarray:
    """Ids that exist already, as the same kind of matrix."""
    return np.array([list(d.replace("-", "").encode()) for d in digits], np.uint8).reshape(-1, 32)


def whole(values: np.ndarray) -> np.ndarray:
    """Numbers, filled up with spaces on the left: a leading zero would make them octal."""
    values = np.asarray(values, np.int64)
    size = np.abs(values)
    digits = 1 + np.searchsorted(_TENS, size, side="right")
    width = int(digits.max(initial=1)) + 1
    blocks = -(-width // 4)
    out = np.empty((len(values), blocks * 4), np.uint8)
    for block in range(blocks - 1, -1, -1):
        size, rest = np.divmod(size, 10_000)
        out[:, block * 4 : block * 4 + 4] = _DIGITS[rest]
    out = out[:, -width:]
    out[np.arange(width) < (width - digits)[:, None]] = ord(" ")
    minus = np.flatnonzero(values < 0)
    out[minus, width - digits[minus] - 1] = ord("-")
    return out


class Calendar:
    """Times as text. They are given as seconds since `start`, a midnight, and a number that decides the microsecond."""

    def __init__(self, start: int, days: int):
        self.dates = np.frombuffer(
            b"".join(
                str(d).encode()
                for d in np.datetime64(start, "s").astype("datetime64[D]") + np.arange(days).astype("timedelta64[D]")
            ),
            np.uint8,
        ).reshape(-1, 10)
        self.minutes = np.frombuffer(b"".join(b" %02d:%02d:" % divmod(m, 60) for m in range(1440)), np.uint8).reshape(
            -1, 7
        )

    def stamp(self, seconds: np.ndarray, numbers: np.ndarray) -> np.ndarray:
        day, rest = np.divmod(np.asarray(seconds, np.int64), DAY)
        minute, second = np.divmod(rest, 60)
        micro = (mix(numbers, "microsecond") % np.uint64(1_000_000)).astype(np.int64)
        out = np.empty((len(day), 29), np.uint8)
        out[:, :10] = self.dates[day]
        out[:, 10:17] = self.minutes[minute]
        out[:, 17:19] = _DIGITS[second][:, 2:]
        out[:, 19] = ord(".")
        out[:, 20:22] = _DIGITS[micro // 10_000][:, 2:]
        out[:, 22:26] = _DIGITS[micro % 10_000]
        out[:, 26:] = list(b"+00")
        return out


def table(count: int, *columns: np.ndarray | str) -> bytes:
    """The rows. A column given as text has that value everywhere."""
    if not count:
        return b""
    parts = []
    for i, column in enumerate(columns):
        if isinstance(column, str):
            column = np.broadcast_to(np.frombuffer(column.encode(), np.uint8), (count, len(column.encode())))
        parts += [column, np.full((count, 1), ord("\n" if i == len(columns) - 1 else ","), np.uint8)]
    return np.hstack(parts).tobytes()
