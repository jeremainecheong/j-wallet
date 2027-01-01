"""Talks to an engine. If the connection breaks, it asks again: every row has an id, so nothing happens twice."""

import socket
import time

from . import wire


class Rejected(Exception):
    pass


class Client:
    def __init__(self, host: str = "127.0.0.1", port: int = 7070, patience: float = 10.0):
        self.address = host, port
        self.patience = patience
        self.socket: socket.socket | None = None
        self.number = 0

    def open(self, accounts: list[bytes]) -> list[int]:
        return wire.read_answers(self.ask(wire.OPEN, b"".join(accounts)))[1]

    def post(self, journals: list[bytes]) -> list[int]:
        return wire.read_answers(self.ask(wire.POST, b"".join(journals)))[1]

    def balances(self, ids: list[bytes]) -> list[int | None]:
        return wire.read_holdings(self.ask(wire.READ, b"".join(ids)))[1]

    def ask(self, kind: int, body: bytes) -> bytes:
        self.number += 1
        give_up = time.monotonic() + self.patience
        while True:
            try:
                return self._ask(kind, body)
            except OSError, wire.Malformed:
                self.close()
                if time.monotonic() > give_up:
                    raise
                time.sleep(0.05)

    def _ask(self, kind: int, body: bytes) -> bytes:
        if self.socket is None:
            self.socket = socket.create_connection(self.address, timeout=self.patience)
            self.socket.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1)
            self.frames = wire.Frames(1 << 30)
        self.socket.sendall(wire.frame(kind, self.number, body))
        while data := self.socket.recv(1 << 18):
            for answered, number, answer in self.frames.feed(data):
                if answered == wire.REJECTED:
                    self.close()
                    raise Rejected(answer.decode())
                if number == self.number:
                    return answer
        raise ConnectionError("the engine hung up")

    def close(self) -> None:
        if self.socket:
            self.socket.close()
        self.socket = None
