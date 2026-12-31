"""The cables between regions, for a region that is really a few containers on one machine.

Runs in the network namespace that everything in one region shares. The region gets an address of its own on a
virtual network card (TUN). Whatever is sent to another region's address goes inside a UDP packet to the same
program over there, which holds it back for as long as the trip would have taken. So connections open slowly,
answers come late, and a region that is lost goes silent instead of refusing: as between real regions, without
needing a kernel that can delay packets by itself (tc netem), which many do not have.

    cable.py ME NAME=HOST:VIRTUAL_IP:ROUND_TRIP_MS ...    (one for each other region)

SIGUSR1 cuts every cable, both ways. SIGHUP moves the other regions next door: no distance, to measure what the distance
costs. SIGUSR2 puts everything back as it was.
"""

import contextlib
import fcntl
import os
import select
import signal
import socket
import struct
import sys
import time
from collections import deque
from collections.abc import Callable, Iterator

PORT = 7000
MTU = 8900  # the network underneath carries 9000
TUNSETIFF, IFF_TUN, IFF_NO_PI = 0x400454CA, 0x1, 0x1000
SIOCSIFADDR, SIOCSIFNETMASK, SIOCSIFFLAGS, SIOCSIFMTU, SIOCSIFTXQLEN = 0x8916, 0x891C, 0x8914, 0x8922, 0x8943
NAME = b"region0"


def network_card(address: str) -> int:
    if not os.path.exists("/dev/net/tun"):
        sys.exit("no /dev/net/tun in this container")
    tun = os.open("/dev/net/tun", os.O_RDWR | os.O_NONBLOCK)
    fcntl.ioctl(tun, TUNSETIFF, struct.pack("16sH22x", NAME, IFF_TUN | IFF_NO_PI))
    with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as s:

        def ip(text: str) -> bytes:
            return struct.pack("16sHH4s8x", NAME, socket.AF_INET, 0, socket.inet_aton(text))

        fcntl.ioctl(s, SIOCSIFADDR, ip(address))
        fcntl.ioctl(s, SIOCSIFNETMASK, ip("255.255.255.0"))
        fcntl.ioctl(s, SIOCSIFMTU, struct.pack("16si20x", NAME, MTU))
        fcntl.ioctl(s, SIOCSIFTXQLEN, struct.pack("16si20x", NAME, 10_000))
        fcntl.ioctl(s, SIOCSIFFLAGS, struct.pack("16sH22x", NAME, 0x1 | 0x40))  # up, running
    return tun


def main(me: str, others: list[str]) -> None:
    tun = network_card(me)
    udp = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    udp.setsockopt(socket.SOL_SOCKET, socket.SO_RCVBUF, 8 << 20)
    udp.setsockopt(socket.SOL_SOCKET, socket.SO_SNDBUF, 8 << 20)
    udp.bind(("0.0.0.0", PORT))  # noqa: S104 - a container's own network
    udp.setblocking(False)

    # Every packet leaves at once with the time written on it, and waits where it arrives: all regions are on one
    # machine and share its clock, so whatever the trip really took is part of the wait and not on top of it.
    # Each cable delays everything by the same time, so its packets stay in order and a queue is enough.
    hosts: dict[bytes, str] = {}
    cables: dict[bytes, tuple[float, deque]] = {}
    for other in others:
        host, address, round_trip = other.partition("=")[2].split(":")
        hosts[socket.inet_aton(address)] = host
        cables[socket.inet_aton(address)] = (float(round_trip) / 2_000, deque())

    cut, distance = [False], [1]

    def normal(*_: object) -> None:
        cut[0], distance[0] = False, 1

    signal.signal(signal.SIGUSR1, lambda *_: cut.__setitem__(0, True))
    signal.signal(signal.SIGHUP, lambda *_: distance.__setitem__(0, 0))
    signal.signal(signal.SIGUSR2, normal)
    signal.signal(signal.SIGTERM, lambda *_: sys.exit(0))
    print("ready", flush=True)

    clock = time.monotonic
    while True:
        due = min((queue[0][0] for _, queue in cables.values() if queue), default=None)
        ready, _, _ = select.select([tun, udp], [], [], None if due is None else max(0.0, due - clock()))
        if tun in ready:
            for packet in waiting(lambda: os.read(tun, 65_535)):
                host = hosts.get(packet[16:20])
                if host and not cut[0]:
                    with contextlib.suppress(OSError):  # the other side is not there; a cable does not tell
                        udp.sendto(struct.pack("d", clock()) + packet, (host, PORT))
        if udp in ready:
            for sent in waiting(lambda: udp.recv(65_535)):
                cable = cables.get(sent[20:24])
                if cable and not cut[0]:
                    cable[1].append((struct.unpack_from("d", sent)[0] + cable[0] * distance[0], sent[8:]))
        now = clock()
        for _, queue in cables.values():
            while queue and queue[0][0] <= now:
                packet = queue.popleft()[1]
                if not cut[0]:
                    os.write(tun, packet)


def waiting(read: Callable[[], bytes]) -> Iterator[bytes]:
    """What has arrived, but not so much of it that the other side has to wait."""
    with contextlib.suppress(BlockingIOError):
        for _ in range(64):
            yield read()


if __name__ == "__main__":
    main(sys.argv[1], sys.argv[2:])
