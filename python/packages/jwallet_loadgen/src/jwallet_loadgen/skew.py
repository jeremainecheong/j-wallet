"""Gives one running process a wrong clock, and nobody else.

CockroachDB is a Go program, so tools that replace libc's clock (libfaketime) do not reach it. Like every
Linux program it reads the time from the vDSO, a small library the kernel puts into its memory. We
write our own clock_gettime over that one: it asks the kernel, then adds an offset that sits next to it and
can be changed at any time. Chaos Mesh's TimeChaos works the same way.

Only the wall clock is moved. The monotonic clock, which timeouts use, stays right, as it does on a real
machine whose clock is wrong. A restart brings the real clock back. x86-64 Linux and root only; for
throwaway test databases.
"""

import struct
from pathlib import Path

# int clock_gettime(clockid_t id, struct timespec *ts), then the offset it adds (seconds, nanoseconds).
CODE = bytes.fromhex(
    "b8e4000000"  # mov eax, 228             the system call, not the vDSO's shortcut
    "0f05"  # syscall
    "85ff"  # test edi, edi            only CLOCK_REALTIME (0) is wrong
    "7530"  # jne end
    "85c0"  # test eax, eax
    "752c"  # jne end
    "488b0d2a000000"  # mov rcx, [rip+seconds]
    "48010e"  # add [rsi], rcx
    "488b4e08"  # mov rcx, [rsi+8]
    "48030d24000000"  # add rcx, [rip+nanoseconds]
    "4881f900ca9a3b"  # cmp rcx, 1000000000
    "7c0a"  # jl store
    "4881e900ca9a3b"  # sub rcx, 1000000000
    "48ff06"  # inc qword [rsi]
    "48894e08"  # store: mov [rsi+8], rcx
    "c3"  # end: ret
    "0f1f4000"  # padding, so that the offset is aligned
)


class Skew:
    def __init__(self, pid: int):
        self.pid = pid
        self.entry = self._find_clock()
        self.offset_at = self.entry + len(CODE)
        self._write(self.offset_at, bytes(16))
        self._write(self.entry, CODE)

    def set(self, milliseconds: float) -> None:
        seconds, nanoseconds = divmod(int(milliseconds * 1_000_000), 1_000_000_000)
        self._write(self.offset_at, struct.pack("<qq", seconds, nanoseconds))

    def _write(self, address: int, data: bytes) -> None:
        with open(f"/proc/{self.pid}/mem", "r+b", buffering=0) as memory:
            memory.seek(address)
            memory.write(data)

    def _find_clock(self) -> int:
        maps = Path(f"/proc/{self.pid}/maps").read_text().splitlines()
        start, end = next([int(x, 16) for x in line.split()[0].split("-")] for line in maps if line.endswith("[vdso]"))
        with open(f"/proc/{self.pid}/mem", "rb", buffering=0) as memory:
            memory.seek(start)
            image = memory.read(end - start)
        return start + symbol(image, b"__vdso_clock_gettime")


def symbol(elf: bytes, name: bytes) -> int:
    """Where a function starts in a 64-bit ELF image, from its section headers."""
    (table,) = struct.unpack_from("<Q", elf, 0x28)
    size, count = struct.unpack_from("<HH", elf, 0x3A)
    sections = [struct.unpack_from("<IIQQQQII", elf, table + i * size) for i in range(count)]
    for _, kind, _, _, at, length, link, _ in sections:
        if kind != 11:  # SHT_DYNSYM
            continue
        strings = sections[link][4]
        for entry in range(at, at + length, 24):
            named, _, _, _, value, _ = struct.unpack_from("<IBBHQQ", elf, entry)
            if elf[strings + named : elf.index(b"\0", strings + named)] == name:
                return value
    raise LookupError(f"no {name.decode()} in this vDSO")
