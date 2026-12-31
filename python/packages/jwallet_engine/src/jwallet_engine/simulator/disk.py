"""A disk that lies the way real ones do. Implements log.Storage in memory.

What was written is `fresh` until it is synced: a killed process leaves it there, a power cut keeps some blocks, loses
some and spoils some. A sync can fail, and then nobody knows which blocks made it. A block that was safe for months
can rot.
"""

from random import Random

from .. import log
from ..engine import Write
from ..log import Sizes


class Died(Exception):
    """The process ended in the middle of a call."""


class File:
    def __init__(self) -> None:
        self.safe: dict[int, bytes] = {}
        self.fresh: dict[int, bytes] = {}
        self.size = 0


class Disk:
    def __init__(self, random: Random, sizes: Sizes):
        self.random = random
        self.block = sizes.block
        self.names: dict[str, File] = {}
        self.safe_names: dict[str, File] = {}
        self.unsynced: list[tuple[str, File | None]] = []  # changes of names, in order
        self.steps: int | None = None  # so many calls until the process dies
        self.failing = 0.0  # how likely a call fails
        self.rotten: tuple[str, File, int, bytes, bytes] | None = None

    # --- what log.Storage asks for

    def list(self) -> list[str]:
        self._step()
        return list(self.names)

    def read(self, name: str, offset: int = 0, size: int | None = None) -> bytes:
        self._step()
        data = self._read(self.names[name])
        return data[offset : None if size is None else offset + size]

    def _read(self, file: File, only_safe: bool = False) -> bytes:
        empty = bytes(self.block)
        fresh = {} if only_safe else file.fresh
        blocks = range(-(-file.size // self.block))
        return b"".join([fresh.get(it) or file.safe.get(it, empty) for it in blocks])[: file.size]

    def create(self, name: str) -> None:
        self._step()
        self._name(name, File())

    def write(self, name: str, offset: int, data: bytes) -> None:
        self._step()
        file = self.names[name]
        if self._fails():
            data = data[: self.random.randrange(len(data) + 1)]
            self._write(file, offset, data)
            raise OSError(28, "no space left")
        self._write(file, offset, data)

    def _write(self, file: File, offset: int, data: bytes) -> None:
        end = offset + len(data)
        file.size = max(file.size, end)
        while offset < end:
            number, start = divmod(offset, self.block)
            piece = data[: self.block - start]
            if len(piece) < self.block:
                whole = bytearray(file.fresh.get(number) or file.safe.get(number, bytes(self.block)))
                whole[start : start + len(piece)] = piece
                piece = whole
            file.fresh[number] = bytes(piece)
            data = data[self.block - start :]
            offset += self.block - start

    def sync(self, name: str) -> None:
        self._step()
        file = self.names[name]
        if self._fails():
            self._half_sync(file)
            raise OSError(5, "input/output error")
        self._sync(file)

    def _sync(self, file: File) -> None:
        file.safe.update(file.fresh)
        file.fresh.clear()

    def _half_sync(self, file: File) -> None:
        for number in list(file.fresh):
            match self.random.randrange(3):
                case 0:
                    file.safe[number] = file.fresh.pop(number)
                case 1:
                    del file.fresh[number]

    def rename(self, name: str, to: str) -> None:
        self._step()
        file = self.names[name]
        self._name(to, file)
        self._name(name, None)

    def remove(self, name: str) -> None:
        self._step()
        self._name(name, None)

    def _name(self, name: str, file: File | None) -> None:
        self.unsynced.append((name, file))
        _set(self.names, name, file)

    def sync_folder(self) -> None:
        self._step()
        if self._fails():
            raise OSError(5, "input/output error")
        self.safe_names = dict(self.names)
        self.unsynced.clear()

    def _step(self) -> None:
        if self.steps is not None:
            self.steps -= 1
            if self.steps < 0:
                raise Died

    def _fails(self) -> bool:
        return bool(self.failing) and self.random.random() < self.failing

    # --- the way of every record

    def finish(self, write: Write) -> None:
        file = self.names[log.SEGMENT.format(write.segment)]
        self._write(file, write.offset, bytes(write.data))
        self._sync(file)

    def spoil(self, write: Write) -> None:
        """The write failed or never ended: some of its blocks arrived, or all of them, but none is safe."""
        file = self.names[log.SEGMENT.format(write.segment)]
        data = bytes(write.data)
        share = self.random.choice((0.5, 1.0))
        for at in range(0, len(data), self.block):
            if self.random.random() < share:
                self._write(file, write.offset + at, data[at : at + self.block])

    # --- what can happen to it

    def cut_power(self) -> None:
        kept = self.random.randrange(len(self.unsynced) + 1)
        for name, file in self.unsynced[:kept]:
            _set(self.safe_names, name, file)
        self.names = dict(self.safe_names)
        self.unsynced.clear()
        for file in {id(it): it for it in self.names.values()}.values():
            for number, block in file.fresh.items():
                chance = self.random.random()
                if chance < 0.45:
                    file.safe[number] = block
                elif chance > 0.9:
                    file.safe[number] = self.random.randbytes(self.block)
            file.fresh.clear()

    def rot(self, newest: bool = False) -> str | None:
        """Damages one block that was safely on disk. One at a time: a second one could hide the first."""
        self.repair()
        names = [it for it in self.names if it.startswith(("log-", "snapshot-"))]
        if newest:  # of the log, the last file that something was written to
            logs = sorted(it for it in names if it.startswith("log-"))
            names = [it for it in logs if any(map(any, self.names[it].safe.values()))][-1:]
        name = self.random.choice(names or [""])
        if not name or not (file := self.names[name]).safe:
            return None
        used = [it for it, block in file.safe.items() if block.count(0) < self.block]
        number = max(used, default=0) if newest else self.random.choice(used or list(file.safe))
        before = file.safe[number]
        match self.random.randrange(3):
            case 0:
                after = bytearray(before)
                after[self.random.randrange(self.block)] ^= 1 << self.random.randrange(8)
            case 1:
                after = bytes(self.block)
            case _:
                after = self.random.randbytes(self.block)
        file.safe[number] = bytes(after)
        self.rotten = name, file, number, before, bytes(after)
        return f"{name}, block {number}"

    @property
    def damaged(self) -> bool:
        """Is there something that went bad and was not written again since?"""
        if not self.rotten:
            return False
        name, file, number, _, after = self.rotten
        return self.names.get(name) is file and file.safe.get(number) == after

    def repair(self) -> None:
        if self.rotten:
            _, file, number, before, after = self.rotten
            if file.safe.get(number) == after:
                file.safe[number] = before
        self.rotten = None


def _set(names: dict[str, File], name: str, file: File | None) -> None:
    if file is None:
        names.pop(name, None)
    else:
        names[name] = file
