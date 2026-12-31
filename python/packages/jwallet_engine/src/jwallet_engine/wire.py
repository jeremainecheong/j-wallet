"""How requests and answers look as bytes.

A frame is a header (checksum, length, kind, number) and a body. The number is the caller's own; the answer
carries it back. Bodies hold fixed-size rows, little-endian, so Ruby or anything else can write them.
"""

import struct
from collections.abc import Iterator
from typing import NamedTuple
from zlib import crc32

FRAME = struct.Struct("<IIB3xQ")  # checksum of all that follows, length of the body, kind, number
ACCOUNT = struct.Struct("<16s3sB4x")  # id, currency, flags
JOURNAL = struct.Struct("<16s16sHHI3s5x")  # id, reference, code, flags, how many lines, currency
LINE = struct.Struct("<16sq")  # account, signed amount in minor units
HOLDING = struct.Struct("<qB7x")  # balance, whether there is such an account
MOMENT = struct.Struct("<Q")  # an answer begins with the number of the record it is true as of
ANSWER = struct.Struct("<I")  # code, and the line it is about << 8

OPEN, POST, READ = 1, 2, 3
COPY = 4  # what the log holds from a place on (copy.py)
ANSWERED = 0x80
REJECTED = 0xFF  # not a request we understand; the body says why

FLOOR = 1  # account: may not go below zero
MORE = 1  # journal: belongs together with the next one, all or nothing

MOST_LINES = 0x10000

# What became of a journal or an account. Kept for good: the same id gets the same answer for ever.
APPLIED = 0
TOO_FEW_LINES = 1
ZERO_AMOUNT = 2
UNBALANCED = 3
UNKNOWN_ACCOUNT = 4
WRONG_CURRENCY = 5
INSUFFICIENT_FUNDS = 6
TOO_LARGE = 7
GROUP_REFUSED = 8  # nothing wrong with this one, but it belongs together with one that was refused
ID_REUSED = 9  # the id is known, with other contents. The only answer that is not kept: the id has one already
NAMES = (
    "applied",
    "too few lines",
    "a line of zero",
    "does not add up to zero",
    "unknown account",
    "wrong currency",
    "insufficient funds",
    "too large",
    "refused with its group",
    "id used before for something else",
)


class Malformed(ValueError):
    """Bytes that are not a request, or were damaged on their way."""


class Journal(NamedTuple):
    id: bytes
    currency: bytes
    more: int
    lines: list[tuple[bytes, int]]
    stamp: int  # checksum of its bytes: tells a repeated journal from another one under the same id
    fault: int  # an answer that is certain without looking at any account, or 0


def frame(kind: int, number: int, body: bytes) -> bytes:
    rest = FRAME.pack(0, len(body), kind, number)[4:]
    return crc32(body, crc32(rest)).to_bytes(4, "little") + rest + body


class Frames:
    """Cuts a stream of bytes into frames."""

    def __init__(self, longest: int):
        self.longest = longest
        self.held = bytearray()

    def feed(self, data: bytes) -> Iterator[tuple[int, int, bytes]]:
        """Yields (kind, number, body) of each frame that is complete."""
        held = self.held
        held += data
        at = 0
        try:
            while len(held) - at >= FRAME.size:
                checksum, length, kind, number = FRAME.unpack_from(held, at)
                if length > self.longest:
                    raise Malformed(f"a body of {length} bytes; at most {self.longest} are allowed")
                end = at + FRAME.size + length
                if len(held) < end:
                    break
                body = bytes(memoryview(held)[at + FRAME.size : end])
                if crc32(body, crc32(held[at + 4 : at + FRAME.size])) != checksum:
                    raise Malformed("wrong checksum")
                at = end
                yield kind, number, body
        finally:
            del held[:at]


def account(id: bytes, currency: bytes, floor: bool) -> bytes:
    return ACCOUNT.pack(id, currency, FLOOR if floor else 0)


def journal(
    id: bytes,
    currency: bytes,
    lines: list[tuple[bytes, int]],
    reference: bytes = bytes(16),
    code: int = 0,
    more: bool = False,
) -> bytes:
    head = JOURNAL.pack(id, reference, code, MORE if more else 0, len(lines), currency)
    return head + b"".join([LINE.pack(*line) for line in lines])


def decode(kind: int, body: bytes) -> list:
    """The rows of a request. Raises Malformed; whatever it returns, the books can answer."""
    if kind == POST:
        return journals(body)
    if kind == OPEN and len(body) % ACCOUNT.size == 0:
        return list(ACCOUNT.iter_unpack(body))
    if kind == READ and len(body) % 16 == 0:
        return [body[at : at + 16] for at in range(0, len(body), 16)]
    if kind == COPY and len(body) == 12:
        return []
    raise Malformed(f"not a request: kind {kind} with {len(body)} bytes")


def journals(body: bytes) -> list[Journal]:
    found = []
    at, end, more = 0, len(body), 0
    together = set()  # the ids of a group
    while at < end:
        if end - at < JOURNAL.size:
            raise Malformed("ends within a journal")
        id, _, _, more, count, currency = JOURNAL.unpack_from(body, at)
        stop = at + JOURNAL.size + count * LINE.size
        if count > MOST_LINES or stop > end or more > MORE:
            raise Malformed("a journal's header is wrong")
        lines = list(LINE.iter_unpack(body[at + JOURNAL.size : stop]))
        found.append(Journal(id, currency, more, lines, crc32(body[at:stop]), _fault(lines)))
        at = stop
        if more or together:
            if id in together:
                raise Malformed("an id twice in one group")
            together.add(id)
            if not more:
                together = set()
    if more:
        raise Malformed("the last journal says that more belong to it")
    return found


def _fault(lines: list[tuple[bytes, int]]) -> int:
    if len(lines) < 2:
        return TOO_FEW_LINES
    total = 0
    for number, (_, amount) in enumerate(lines):
        if not amount:
            return ZERO_AMOUNT | number << 8
        total += amount
    return UNBALANCED if total else 0


def answers(moment: int, codes: list[int]) -> bytes:
    return MOMENT.pack(moment) + struct.pack(f"<{len(codes)}I", *codes)


def holdings(moment: int, balances: list[int | None]) -> bytes:
    return MOMENT.pack(moment) + b"".join([HOLDING.pack(it or 0, it is not None) for it in balances])


def read_answers(body: bytes) -> tuple[int, list[int]]:
    return MOMENT.unpack_from(body)[0], [code for (code,) in ANSWER.iter_unpack(body[MOMENT.size :])]


def read_holdings(body: bytes) -> tuple[int, list[int | None]]:
    rows = HOLDING.iter_unpack(body[MOMENT.size :])
    return MOMENT.unpack_from(body)[0], [balance if known else None for balance, known in rows]
